import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../app/hareket.dart';

import '../app/tema.dart';
import '../core/api.dart';
import '../core/mali_cihaz.dart';
import 'ortak.dart';

/// MALİ CİHAZ BEKLEME PENCERESİ v2 (İnPOS GMP3, 2026-12-06) — web MaliBekleme.vue ile birebir.
///
///   • Büyük tutar + yöntem rozeti, geri sayım halkası
///   • 3 adım: İletildi → Cihazda → Fiş kesildi (sunucu `mali.asama`)
///   • Connect'ten canlı talimat ("Kartı POS cihazına okutun", "Giriş tuşuna basın"…)
///   • Başarılı → fiş no ile 1,6 sn sonra kendiliğinden kapanır; hata → neden + Tamam
/// v3 (2026-12-08): 20 sn geri sayım; süre dolunca "Sonlandır / Beklemeye devam / Kapat" ama yoklama
/// SÜRER (POS'un onayı/reddi/iptali sonradan gelse de anında yansır). Her an "İşlemi iptal et":
/// POST payments/{id}/mali-sonlandir → ödeme ALINMADI sayılır, Connect cihazdaki satışı iptal eder.
enum MaliSonuc { basarili, red, gecikti }

const _sureSn = 20;
const _gecikmeMetni = 'Mali cihaz $_sureSn sn içinde yanıt vermedi. POS\'ta işlem sürüyorsa bekleyebilirsiniz; sonuç gelince '
    'bu pencere kendiliğinden güncellenir. Müşteri ödemediyse "Sonlandır" deyin: ödeme alınmadı sayılır, yeniden alabilirsiniz.';
const _gecikmeFisMetni = 'Mali cihaz $_sureSn sn içinde yanıt vermedi. Bekleyebilir ya da "Sonlandır" ile fiş basımını iptal edebilirsiniz; '
    'ödeme kayıtları değişmez.';

Future<({MaliSonuc sonuc, String? mesaj})> maliBeklemeAc(
  BuildContext context, {
  required List<int> odemeIdleri,
  String aciklama = 'Fiş mali cihazda basılıyor. Kartla ödemede kartı POS cihazına okutun.',
  int? tutarMinor,
  String? yontem,
  int? isId, // SONRADAN FİŞ: ödeme yok, mali iş yoklanır (GET fiscal/is/{id})
  String? altBaslik,
}) async {
  _acikPencere++;
  try {
    return await _ac(context, odemeIdleri: odemeIdleri, aciklama: aciklama, tutarMinor: tutarMinor, yontem: yontem, isId: isId, altBaslik: altBaslik);
  } finally {
    _acikPencere--;
  }
}

/// Bir mali bekleme penceresi açık mı (süren ödeme kancası ikinci pencere açmasın).
bool get maliBeklemeAcik => _acikPencere > 0;
int _acikPencere = 0;

Future<({MaliSonuc sonuc, String? mesaj})> _ac(
  BuildContext context, {
  required List<int> odemeIdleri,
  required String aciklama,
  int? tutarMinor,
  String? yontem,
  int? isId,
  String? altBaslik,
}) async {
  final api = context.api;
  final mali = context.durum.ajan?.mali; // yerel kanal (yalnız Windows + Connect 1.1.2)
  final r = await pencereAc<({MaliSonuc sonuc, String? mesaj})>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: .58),
    builder: (_) => _MaliBekleme(api: api, mali: mali, idler: odemeIdleri, aciklama: aciklama, tutarMinor: tutarMinor, yontem: yontem, isId: isId, altBaslik: altBaslik),
  );
  return r ?? (sonuc: MaliSonuc.gecikti, mesaj: null);
}

class _MaliBekleme extends StatefulWidget {
  const _MaliBekleme({required this.api, this.mali, required this.idler, required this.aciklama, this.tutarMinor, this.yontem, this.isId, this.altBaslik});
  final int? isId;
  final String? altBaslik;
  final Api api;
  final MaliCihaz? mali;
  final List<int> idler;
  final String aciklama;
  final int? tutarMinor;
  final String? yontem;

  @override
  State<_MaliBekleme> createState() => _MaliBeklemeState();
}

class _MaliBeklemeState extends State<_MaliBekleme> with TickerProviderStateMixin {
  static const _sure = Duration(seconds: _sureSn);
  static const _tavan = Duration(minutes: 10);
  late DateTime _bitis = DateTime.now().add(_sure);
  late final DateTime _sonYoklama = DateTime.now().add(_tavan);
  bool _mesgul = false;
  bool _iptalOnay = false;
  late final List<int> _kalan = widget.isId != null ? [-1] : [...widget.idler];
  bool get _fisKipi => widget.isId != null;
  late final AnimationController _don = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  // Halka 20 sn boyunca tek parça akar (setState adımlarıyla değil → kayma yok).
  late final AnimationController _geri = AnimationController(vsync: this, duration: _sure)..forward();
  MaliSonuc? _sonuc;
  String? _mesaj;
  String _asama = 'kuyrukta';
  String? _talimat;
  String? _fis;
  bool _cihazBagli = true;
  late int? _tutar = widget.tutarMinor;
  late String? _yontem = widget.yontem;
  Timer? _saat;
  bool _kapandi = false;
  /// 2026-12-09: cihazın sonucu alınamadı → kasiyer "Fiş çıktı / Fiş çıkmadı" der (web ile aynı).
  bool _karar = false;
  String? _fisTahmini;
  final _fisGiris = TextEditingController();
  /// YEREL KANAL: işin sunucudaki no'su (query → mali.is_id), Connect'ten anlık aşama,
  /// "sonuç sunucuya ulaştı" dürtüsü (sunucu yoklaması beklemeden hemen sorulur).
  int? _isNo;
  String? _yerelAsama;
  Completer<void>? _durt;
  int? _durtulenIs;

  void _durtAt() {
    final c = _durt;
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<void> _bekle(int ms) {
    final c = _durt = Completer<void>();
    return Future.any([Future<void>.delayed(Duration(milliseconds: ms)), c.future]);
  }

  Future<void> _yerelDongu() async {
    final m = widget.mali;
    if (m == null || _fisKipi) return;
    bool surer() => !_kapandi && _kalan.isNotEmpty && (_sonuc == null || _sonuc == MaliSonuc.gecikti);
    while (surer()) {
      final d = await m.yerelDurum();
      if (_kapandi) return;
      if (d == null) {
        if (m.yerelPort == null) return; // eski Connect: yerel kanal yok
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      final no = _isNo;
      if (no != null) {
        final islenen = (d['islenen_is'] as num?)?.toInt();
        final son = d['son_is'] is Map ? d['son_is'] as Map : const {};
        final asama = islenen == no ? d['asama']?.toString() : null;
        if (asama != _yerelAsama && mounted) setState(() => _yerelAsama = asama);
        if ((son['id'] as num?)?.toInt() == no && son['ack'] == true && _durtulenIs != no) {
          _durtulenIs = no; // sonuç sunucuda → hemen sor (pencere beklemeden kapanır)
          _durtAt();
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  @override
  void initState() {
    super.initState();
    // Sayı yalnız saniye değişince yenilenir.
    var son = -1;
    _saat = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final sn = (_bitis.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (mounted && _sonuc == null && sn != son) {
        son = sn;
        setState(() {});
      }
      // Süre doldu: seçenekleri göster, yoklama arka planda sürer.
      if (mounted && _sonuc == null && _kalan.isNotEmpty && DateTime.now().isAfter(_bitis)) {
        setState(() {
          _sonuc = MaliSonuc.gecikti;
          _mesaj = _fisKipi ? _gecikmeFisMetni : _gecikmeMetni;
        });
      }
    });
    unawaited(_yokla());
    unawaited(_yerelDongu());
  }

  @override
  void dispose() {
    _kapandi = true;
    _saat?.cancel();
    _don.dispose();
    _geri.dispose();
    _fisGiris.dispose();
    super.dispose();
  }

  Future<void> _yokla() async {
    var ilk = true;
    bool surer() => !_kapandi && _kalan.isNotEmpty && DateTime.now().isBefore(_sonYoklama)
        && (_sonuc == null || _sonuc == MaliSonuc.gecikti);
    while (surer()) {
      await _bekle(ilk ? 300 : 500); // 2026-12-09: 0,5 sn; yerel kanal "bitti" deyince hemen
      ilk = false;
      if (_fisKipi) {
        try {
          final j = await widget.api.get('/api/v1/fiscal/is/${widget.isId}');
          final m = j is Map ? j : const {};
          final mali = (m['mali'] is Map) ? m['mali'] as Map : const {};
          if (mounted) {
            setState(() {
              _asama = '${mali['asama'] ?? _asama}';
              _talimat = mali['talimat']?.toString();
              _cihazBagli = mali['cihaz_bagli'] != false;
              if (mali['fis'] != null) _fis = '${mali['fis']}';
              _tutar ??= (mali['tutar_minor'] as num?)?.toInt();
            });
          }
          final d = '${m['durum'] ?? ''}';
          if (d == 'done') {
            _kalan.clear();
          } else if (d == 'failed' || d == 'expired') {
            _bitir(MaliSonuc.red, m['hata']?.toString() ?? (d == 'expired' ? 'Mali cihaz işi almadı (Windows bağlantısı yok)' : 'Mali cihaz fişi basamadı'));
            return;
          }
        } on ApiHata catch (_) {}
        continue;
      }
      for (final id in [..._kalan]) {
        if (_kapandi) return;
        try {
          final q = await widget.api.post('/api/v1/payments/$id/query', const {});
          final m = q is Map ? q : const {};
          final p = (m['payment'] is Map) ? m['payment'] as Map : const {};
          final mali = (m['mali'] is Map) ? m['mali'] as Map : null;
          if (mounted && mali != null) {
            setState(() {
              _asama = '${mali['asama'] ?? _asama}';
              _talimat = mali['talimat']?.toString();
              _cihazBagli = mali['cihaz_bagli'] != false;
              if (mali['fis'] != null) _fis = '${mali['fis']}';
              _tutar ??= (mali['tutar_minor'] as num?)?.toInt();
              _karar = mali['karar_gerekli'] == true && '${p['status'] ?? ''}' == 'pending';
              if (_karar) _mesgul = false;
              _isNo = (mali['is_id'] as num?)?.toInt() ?? _isNo;
              _fisTahmini = mali['fis_tahmini']?.toString();
            });
          }
          _yontem ??= p['method_label']?.toString();
          final durum = '${p['status'] ?? ''}';
          // Kart sırası: cihaza son ödemede gider → beklenecek bir şey yok.
          if (durum == 'succeeded' || mali?['asama'] == 'sirada') {
            _kalan.remove(id);
          } else if (durum == 'failed' || durum == 'cancelled') {
            final pr = (m['provider_result'] is Map) ? m['provider_result'] as Map : const {};
            _bitir(
              MaliSonuc.red,
              _iptalIstendi
                  ? 'İşlem iptal edildi — ödeme alınmadı. Başka yöntemle ödeme alabilirsiniz.'
                  : (pr['message']?.toString() ?? 'Mali cihaz işlemi reddetti; ödeme alınmadı.'),
            );
            return;
          }
        } on ApiHata catch (_) {
          // geçici ağ/sunucu hatası → beklemeye devam
        }
      }
    }
    if (_kapandi || _sonuc == MaliSonuc.red) return;
    if (_kalan.isEmpty) {
      _asama = 'tamam';
      _karar = false;
      _bitir(MaliSonuc.basarili, null);
      await Future<void>.delayed(const Duration(milliseconds: 900)); // 2026-12-09: 1,6 sn → 0,9 sn
      if (mounted) Navigator.of(context).pop((sonuc: MaliSonuc.basarili, mesaj: _fis));
    } else {
      _bitir(MaliSonuc.gecikti, _fisKipi ? _gecikmeFisMetni : _gecikmeMetni);
    }
  }

  bool _iptalIstendi = false;

  /// İşlemi iptal et / Sonlandır: ödeme alınmadı sayılır (sunucu Connect'e iptali bildirir).
  Future<void> _sonlandir() async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    try {
      String? son;
      var bekleniyor = false;
      if (_fisKipi) {
        final r = await widget.api.post('/api/v1/fiscal/is/${widget.isId}/sonlandir', const {});
        son = r is Map ? r['hata']?.toString() : null;
      } else {
        for (final id in [..._kalan]) {
          final r = await widget.api.post('/api/v1/payments/$id/mali-sonlandir', const {});
          if (r is Map && r['mesaj'] != null) son = '${r['mesaj']}';
          // 2026-12-09: iptal cihaza iletildi → Connect satışı kapatınca yoklama "alınmadı" görür.
          if (r is Map && (r['iptal_istendi'] == true || (r['payment'] is Map && r['payment']['status'] == 'pending'))) bekleniyor = true;
        }
      }
      if (bekleniyor) {
        _iptalIstendi = true;
        if (mounted) setState(() => _talimat = son ?? 'İptal cihaza iletildi — satış kapatılıyor…');
        _durtAt();
        return; // _mesgul açık kalır: düğmeler kilitli, sonuç yoklamayla gelir
      }
      _kalan.clear();
      if (mounted) setState(() => _mesgul = false);
      _bitir(MaliSonuc.red, son ?? (_fisKipi ? 'Fiş basımı sonlandırıldı.' : 'İşlem sonlandırıldı; ödeme alınmadı.'));
    } on ApiHata catch (e) {
      // Tam o an sonuç gelmiş olabilir (onaylandı) → yoklama netleştirir.
      if (mounted) {
        setState(() {
          _mesgul = false;
          _iptalOnay = false;
          _talimat = e.mesaj;
        });
      }
    }
  }

  /// KASİYER KARARI (2026-12-09): cihazın sonucu alınamadı; kasiyer cihaza / slibe bakıp söyler.
  Future<void> _kararVer(String karar) async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    try {
      final fisNo = int.tryParse(_fisGiris.text.replaceAll(RegExp(r'\D'), ''));
      String? son;
      for (final id in [..._kalan]) {
        final r = await widget.api.post('/api/v1/payments/$id/mali-karar', {
          'karar': karar,
          if (fisNo != null && fisNo > 0) 'fis_no': fisNo,
        });
        final m = r is Map ? r : const {};
        final p = (m['payment'] is Map) ? m['payment'] as Map : const {};
        if (m['mesaj'] != null) son = '${m['mesaj']}';
        final d = '${p['status'] ?? ''}';
        if (d == 'succeeded') {
          _kalan.remove(id);
        } else if (d == 'failed' || d == 'cancelled') {
          if (mounted) setState(() => _mesgul = false);
          _bitir(MaliSonuc.red, son ?? 'Ödeme alınmadı olarak kaydedildi; yeniden alabilirsiniz.');
          return;
        }
      }
      if (mounted) setState(() { _mesgul = false; _karar = false; });
    } on ApiHata catch (e) {
      if (mounted) setState(() { _mesgul = false; _talimat = e.mesaj; });
    }
  }

  void _devam() {
    setState(() {
      _bitis = DateTime.now().add(_sure);
      _sonuc = null;
      _mesaj = null;
    });
    _geri.forward(from: 0);
  }

  void _bitir(MaliSonuc s, String? m) {
    if (!mounted) return;
    setState(() {
      _sonuc = s;
      _mesaj = m;
      _mesgul = false;
      if (s == MaliSonuc.red) {
        _asama = 'red';
        _karar = false;
      }
    });
    // 2026-12-09: başarısız / iptal → pencere kendiliğinden kapanır (kasa meşgul edilmez);
    // deneme ödeme geçmişinde "Başarısız" kalır, kasiyer gerekirse yeniden Kart'a basar.
    if (s == MaliSonuc.red) {
      Future<void>.delayed(const Duration(milliseconds: 3500), () {
        if (mounted && !_kapandi && _sonuc == MaliSonuc.red && Navigator.of(context).canPop()) {
          _kapandi = true;
          Navigator.of(context).pop((sonuc: MaliSonuc.red, mesaj: _mesaj));
        }
      });
    }
  }

  String _tl(int k) {
    final s = (k / 100).toStringAsFixed(2).split('.');
    final b = s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return '₺$b,${s[1]}';
  }

  @override
  Widget build(BuildContext context) {
    final kalanMs = _bitis.difference(DateTime.now()).inMilliseconds.clamp(0, _sure.inMilliseconds);
    final kalanSn = (kalanMs / 1000).ceil();
    final (renk, zemin, baslik) = switch (_sonuc) {
      null => (Renk.marka, Renk.markaAcik, _fisKipi ? 'Mali fiş basılıyor' : 'Mali cihazda ödeme bekleniyor'),
      MaliSonuc.basarili => (Renk.basari, Renk.basariZemin, _fisKipi ? 'Mali fiş kesildi' : 'Ödeme başarılı'),
      MaliSonuc.red => (Renk.hata, Renk.hataZemin, _fisKipi ? 'Fiş basılamadı' : 'Ödeme alınamadı'),
      MaliSonuc.gecikti => (Renk.uyari, Renk.uyariZemin, 'Mali cihaz yanıtı gecikti'),
    };
    final genis = MediaQuery.sizeOf(context).width;
    final dar = genis < 480;
    final halkaBoy = dar ? 120.0 : 150.0;

    // Adımlar
    final sira = switch (_asama) { 'kuyrukta' => 0, 'cihazda' || 'dogrulaniyor' => 1, 'tamam' => 3, _ => 1 };
    final adimlar = [
      ('İletildi', 'BamBumPOS → Windows', sira > 0 ? 'bitti' : 'aktif'),
      ('Cihazda', _asama == 'dogrulaniyor' ? 'Doğrulanıyor' : 'Fiş / kart', sira > 1 ? 'bitti' : (sira == 1 ? (_sonuc == MaliSonuc.red ? 'hata' : 'aktif') : 'bekliyor')),
      ('Fiş kesildi', _fis ?? 'Mali fiş', sira >= 3 ? 'bitti' : 'bekliyor'),
    ];
    final talimat = _sonuc != null
        ? null
        : (_yerelAsama ?? _talimat ?? (_asama == 'kuyrukta' ? (_cihazBagli ? 'Satış mali cihaza iletiliyor…' : 'Mali cihaz bağlantısı bekleniyor…') : null));

    Widget adim(int i, (String, String, String) a) {
      final (ad, alt, d) = a;
      final nokta = switch (d) { 'bitti' => Renk.basari, 'aktif' => renk, 'hata' => Renk.hata, _ => Renk.soluk.withValues(alpha: .25) };
      return Expanded(
        child: Opacity(
          opacity: d == 'bekliyor' ? .55 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            decoration: BoxDecoration(
              color: Renk.ic,
              borderRadius: BorderRadius.circular(16),
              border: d == 'aktif' ? Border.all(color: renk, width: 2) : null,
            ),
            child: Column(children: [
              AnimatedBuilder(
                animation: _don,
                builder: (_, c) => Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: nokta,
                    shape: BoxShape.circle,
                    boxShadow: d == 'aktif'
                        ? [BoxShadow(color: renk.withValues(alpha: .25 * (1 - (_don.value * 2 - 1).abs())), spreadRadius: 6)]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: c,
                ),
                child: d == 'bitti'
                    ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
                    : Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: d == 'bekliyor' ? Renk.ikinci : Colors.white)),
              ),
              const SizedBox(height: 5),
              Text(ad, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
            ]),
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Renk.yuzey,
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dar ? 22 : 28)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AnimatedContainer(duration: Hareket.sure(const Duration(milliseconds: 250)), height: 6, color: renk),
              Padding(
                padding: EdgeInsets.fromLTRB(dar ? 18 : 30, 18, dar ? 18 : 30, dar ? 20 : 26),
                child: Column(children: [
                  Row(children: [
                    Icon(Icons.receipt_long_rounded, size: 16, color: Renk.ikinci),
                    const SizedBox(width: 6),
                    Text('Mali cihaz · İnPOS', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
                    const Spacer(),
                    if (_yontem != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(99)),
                        child: Text(_yontem!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: renk)),
                      ),
                  ]),
                  const SizedBox(height: 14),
                  // Halka
                  SizedBox(
                    width: halkaBoy,
                    height: halkaBoy,
                    child: Stack(alignment: Alignment.center, children: [
                      Container(decoration: BoxDecoration(color: zemin, shape: BoxShape.circle)),
                      if (_sonuc == null)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _geri,
                            builder: (_, _) => CustomPaint(painter: _Halka(oran: 1 - _geri.value, renk: renk)),
                          ),
                        ),
                      if (_sonuc == null)
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          RotationTransition(
                            turns: _don,
                            child: SizedBox(
                              width: 30,
                              height: 30,
                              child: CircularProgressIndicator(strokeWidth: 3.5, color: renk, value: .3),
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Sabit genişlik + eşit genişlikli rakamlar: 20 → 9 geçişinde yazı kaymaz.
                          SizedBox(
                            width: 76,
                            height: 30,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                              SizedBox(
                                width: 34,
                                child: Text('$kalanSn',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: renk, height: 1, fontFeatures: const [FontFeature.tabularFigures()])),
                              ),
                              const SizedBox(width: 3),
                              Text('sn', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: renk.withValues(alpha: .7), height: 1)),
                            ]),
                          ),
                        ])
                      else
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: .4, end: 1),
                          duration: Hareket.sure(const Duration(milliseconds: 350)),
                          curve: Curves.easeOutBack,
                          builder: (_, v, c) => Transform.scale(scale: v, child: c),
                          child: Icon(
                            _sonuc == MaliSonuc.basarili
                                ? Icons.check_rounded
                                : (_sonuc == MaliSonuc.red ? Icons.error_outline_rounded : Icons.schedule_rounded),
                            size: halkaBoy * .52,
                            color: renk,
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  Text(baslik,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: dar ? 20 : 24, fontWeight: FontWeight.w900, color: Renk.yazi, height: 1.2)),
                  if (_tutar != null) ...[
                    const SizedBox(height: 6),
                    Text(_tl(_tutar!),
                        style: TextStyle(fontSize: dar ? 32 : 40, fontWeight: FontWeight.w900, color: Renk.yazi, letterSpacing: -.5)),
                  ],
                  if (widget.altBaslik != null) ...[
                    const SizedBox(height: 4),
                    Text(widget.altBaslik!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.ikinci)),
                  ],
                  const SizedBox(height: 20),
                  Row(children: [
                    for (final (i, a) in adimlar.indexed) ...[if (i > 0) const SizedBox(width: 8), adim(i, a)],
                  ]),
                  if (talimat != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(16)),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        FadeTransition(
                          opacity: Tween(begin: .25, end: 1.0).animate(_don),
                          child: Container(width: 10, height: 10, decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(talimat,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: renk)),
                        ),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    switch (_sonuc) {
                      null => widget.aciklama,
                      MaliSonuc.basarili => '${_fisKipi ? 'Adisyon fişlendi' : 'Mali fiş kesildi'}${_fis != null ? ' · $_fis' : ''}. Pencere kapanıyor…',
                      MaliSonuc.red => '$_mesaj\n${_fisKipi ? 'Ödeme kayıtları değişmedi; tekrar deneyebilirsiniz.' : 'Ödeme alınmadı, adisyon açık. Tekrar denemek için yeniden Kart\'a basın — kartı POS cihazından ayrıca çekmeyin.'}',
                      MaliSonuc.gecikti => _mesaj ?? '',
                    },
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.55,
                      fontWeight: _sonuc == MaliSonuc.red ? FontWeight.w600 : FontWeight.w400,
                      color: _sonuc == MaliSonuc.red ? Renk.hata : Renk.ikinci,
                    ),
                  ),
                  if (_sonuc == MaliSonuc.red) ...[
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: renk,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: () => Navigator.of(context).pop((sonuc: _sonuc!, mesaj: _mesaj)),
                        child: const Text('Tamam', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ],
                  // KARAR: cihazın sonucu alınamadı — "Fiş çıktı / Fiş çıkmadı".
                  if (_karar && !_fisKipi && (_sonuc == null || _sonuc == MaliSonuc.gecikti)) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                      decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(18), border: Border.all(color: Renk.uyariKenar)),
                      child: Column(children: [
                        Text('Cihazın sonucu alınamadı', textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Renk.uyari)),
                        const SizedBox(height: 6),
                        Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: 'POS cihazına ve slibe bakın: '),
                            TextSpan(text: _fisTahmini != null ? '$_fisTahmini numaralı fiş' : 'mali fiş', style: const TextStyle(fontWeight: FontWeight.w800)),
                            const TextSpan(text: ' çıktı mı?'),
                          ]),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14.5, height: 1.45, color: Renk.yazi),
                        ),
                        if (_fisTahmini == null) ...[
                          const SizedBox(height: 10),
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text('Fiş no', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                controller: _fisGiris,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                maxLength: 6,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                decoration: const InputDecoration(counterText: '', hintText: 'ör. 18', isDense: true),
                              ),
                            ),
                          ]),
                        ],
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: _Dugme(metin: 'Fiş çıktı — alındı', tur: _DugmeTuru.ana, renk: Renk.basari, onTap: _mesgul ? null : () => _kararVer('alindi'))),
                          const SizedBox(width: 10),
                          Expanded(child: _Dugme(metin: 'Fiş çıkmadı', tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : () => _kararVer('alinmadi'))),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: _mesgul ? null : () => Navigator.of(context).pop((sonuc: MaliSonuc.gecikti, mesaj: _mesaj)),
                      child: Text('Kapat — sonra karar vereceğim', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.ikinci)),
                    ),
                  ],
                  // Bekliyor: her an iptal (iki adımlı onay).
                  if (_sonuc == null && !_karar) ...[
                    if (_iptalOnay && !_fisKipi) ...[const SizedBox(height: 14), const _IptalBilgi(gecikti: false)],
                    const SizedBox(height: 18),
                    if (!_iptalOnay)
                      _Dugme(metin: 'İşlemi iptal et', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _iptalOnay = true))
                    else
                      Row(children: [
                        Expanded(child: _Dugme(metin: 'Vazgeç', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _iptalOnay = false))),
                        const SizedBox(width: 10),
                        Expanded(child: _Dugme(metin: _mesgul ? 'İptal ediliyor…' : 'Evet, iptal et', tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : _sonlandir)),
                      ]),
                  ],
                  // Süre doldu: sonlandır / beklemeye devam / kapat — yoklama sürer.
                  if (_sonuc == MaliSonuc.gecikti && !_karar) ...[
                    if (!_fisKipi) ...[const SizedBox(height: 14), const _IptalBilgi(gecikti: true)],
                    const SizedBox(height: 18),
                    _Dugme(metin: _mesgul ? 'İptal ediliyor…' : (_fisKipi ? 'Sonlandır' : 'İşlemi iptal et'), tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : _sonlandir),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: _Dugme(metin: 'Beklemeye devam', tur: _DugmeTuru.ana, renk: renk, onTap: _mesgul ? null : _devam)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Dugme(
                          metin: 'Kapat',
                          tur: _DugmeTuru.ikincil,
                          onTap: _mesgul ? null : () => Navigator.of(context).pop((sonuc: MaliSonuc.gecikti, mesaj: _mesaj)),
                        ),
                      ),
                    ]),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

enum _DugmeTuru { ana, ikincil, tehlike }

class _Dugme extends StatelessWidget {
  const _Dugme({required this.metin, required this.tur, required this.onTap, this.renk});
  final String metin;
  final _DugmeTuru tur;
  final VoidCallback? onTap;
  final Color? renk;

  @override
  Widget build(BuildContext context) {
    final (zemin, yazi) = switch (tur) {
      _DugmeTuru.ana => (renk ?? Renk.marka, Colors.white),
      _DugmeTuru.tehlike => (Renk.hata, Colors.white),
      _DugmeTuru.ikincil => (Renk.ic, Renk.yazi),
    };
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: zemin,
          foregroundColor: yazi,
          disabledBackgroundColor: zemin.withValues(alpha: .55),
          disabledForegroundColor: yazi.withValues(alpha: .8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: onTap,
        child: Text(metin, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

class _Halka extends CustomPainter {
  _Halka({required this.oran, required this.renk});
  final double oran;
  final Color renk;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    final iz = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = renk.withValues(alpha: .14);
    final dolu = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = renk;
    canvas.drawArc(r, 0, math.pi * 2, false, iz);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * oran, false, dolu);
  }

  @override
  bool shouldRepaint(_Halka o) => o.oran != oran || o.renk != renk;
}


/// "İşlemi iptal et" ne yapar — kasiyer bilerek bassın (2026-12-09).
class _IptalBilgi extends StatelessWidget {
  const _IptalBilgi({required this.gecikti});
  final bool gecikti;

  @override
  Widget build(BuildContext context) {
    const k = TextStyle(fontWeight: FontWeight.w800);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(14)),
      child: Text.rich(
        TextSpan(style: TextStyle(fontSize: 13.5, height: 1.45, color: Renk.yazi), children: gecikti
            ? const [
                TextSpan(text: 'İşlemi iptal et: ', style: k),
                TextSpan(text: 'cihazdaki satış iptal edilir, ödeme alınmaz. '),
                TextSpan(text: 'Beklemeye devam: ', style: k),
                TextSpan(text: "POS'ta işlem sürüyorsa sonucu bekler."),
              ]
            : const [
                TextSpan(text: 'İşlemi iptal et: ', style: k),
                TextSpan(text: 'cihazdaki satış iptal edilir, bu ödeme '),
                TextSpan(text: 'alınmaz', style: k),
                TextSpan(text: " ve adisyon açık kalır. Müşteri başka yöntemle (ör. nakit) ödeyecekse kullanın. Kart POS'ta okunuyorsa POS cihazında da iptal edin."),
              ]),
      ),
    );
  }
}
