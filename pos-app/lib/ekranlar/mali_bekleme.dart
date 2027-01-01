import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../app/dokun.dart';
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
  /// BAĞLANTI YENİLEME (2027-01-01, Cofil; web MaliBekleme.vue ile aynı): Connect ÖKC'ye yeniden
  /// bağlanırken fiş çoğu zaman BASILMIŞTIR → sayaç dolmaz (en çok 120 sn) ve "iptal etmeyin" uyarısı.
  final DateTime _acilis = DateTime.now();
  static final _yenilemeRe = RegExp(r'yeniden bağlan|bağlantı yenileniyor|yanıtı bekleniyor', caseSensitive: false);
  bool get _yenileniyor => _sonuc == null && !_fisKipi && _asama != 'kuyrukta' && _yenilemeRe.hasMatch(_yerelAsama ?? _talimat ?? '');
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
      if (_yenileniyor && DateTime.now().difference(_acilis) < const Duration(seconds: 120)) {
        final enAz = DateTime.now().add(const Duration(seconds: 8));
        if (_bitis.isBefore(enAz)) _bitis = enAz;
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

  // ÖDEME PENCERESİ v2 (2026-12-24, onaylı tasarım; web MaliBekleme.vue ile birebir) — yalnız görünüm.
  // 620 px; üst şerit (cihaz + bağlantı noktası + yöntem), solda başlık + büyük tutar, sağda 104 px
  // sayaç halkası / durum simgesi, 3 adım, talimat, yardım metni, karar kutusu, alt düğme alanı.
  @override
  Widget build(BuildContext context) {
    final kalanMs = _bitis.difference(DateTime.now()).inMilliseconds.clamp(0, _sure.inMilliseconds);
    final kalanSn = (kalanMs / 1000).ceil();
    // "Tüm animasyonlar kapalı" / cihazda hareket azaltma: halka saniyede bir adım, nabız durağan.
    final hareketsiz = Hareket.yok || Hareket.kapali(context);
    final ekran = MediaQuery.sizeOf(context);
    final dar = ekran.width < 520;
    final kisa = ekran.height < 700; // 1024×600 gibi kısa ekran: boşluklar daralır
    final (c, cZemin, baslik) = switch (_sonuc) {
      null => (Renk.marka, Renk.markaAcik, _fisKipi ? 'Mali fiş basılıyor' : 'Mali cihazda ödeme bekleniyor'),
      MaliSonuc.basarili => (Renk.basari, Renk.basariZemin, _fisKipi ? 'Mali fiş kesildi' : 'Ödeme başarılı'),
      MaliSonuc.red => (Renk.hata, Renk.hataZemin, _fisKipi ? 'Fiş basılamadı' : 'Ödeme alınamadı'),
      MaliSonuc.gecikti => (Renk.uyari, Renk.uyariZemin, 'Mali cihaz yanıtı gecikti'),
    };
    final yatay = dar ? 18.0 : 28.0;
    final halkaBoy = dar ? 84.0 : (kisa ? 80.0 : 104.0);

    // Adımlar (mevcut 3 adım ve metinleri)
    final sira = switch (_asama) { 'kuyrukta' => 0, 'cihazda' || 'dogrulaniyor' => 1, 'tamam' => 3, _ => 1 };
    final adimlar = [
      ('İletildi', 'BamBumPOS → Windows', sira > 0 ? 'bitti' : 'aktif'),
      ('Cihazda', _asama == 'dogrulaniyor' ? 'Doğrulanıyor' : 'Fiş / kart', sira > 1 ? 'bitti' : (sira == 1 ? (_sonuc == MaliSonuc.red ? 'hata' : 'aktif') : 'bekliyor')),
      ('Fiş kesildi', _fis ?? 'Mali fiş', sira >= 3 ? 'bitti' : 'bekliyor'),
    ];
    final talimat = _sonuc != null
        ? null
        : (_yerelAsama ?? _talimat ?? (_asama == 'kuyrukta' ? (_cihazBagli ? 'Satış mali cihaza iletiliyor…' : 'Mali cihaz bağlantısı bekleniyor…') : null));
    final kararAcik = _karar && !_fisKipi && (_sonuc == null || _sonuc == MaliSonuc.gecikti);
    final kapat = _mesgul ? null : () => Navigator.of(context).pop((sonuc: MaliSonuc.gecikti, mesaj: _mesaj));

    // ---- Üst şerit
    final ust = Container(
      padding: EdgeInsets.symmetric(horizontal: dar ? 16 : 28, vertical: dar ? 12 : (kisa ? 10 : 16)),
      decoration: BoxDecoration(color: Renk.zemin, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Expanded(
          child: Row(children: [
        Icon(Icons.receipt_long_outlined, size: 18, color: Renk.soluk),
        const SizedBox(width: 8),
        Flexible(
          child: Text('Mali cihaz · İnPOS',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: dar ? 12.5 : 13.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
        ),
        const SizedBox(width: 8),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _cihazBagli ? Renk.basari : Renk.uyari,
            boxShadow: [BoxShadow(color: (_cihazBagli ? Renk.basari : Renk.uyari).withValues(alpha: .2), spreadRadius: 3)],
          ),
        ),
          ]),
        ),
        if (_yontem != null) ...[
          const SizedBox(width: 12),
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(999), border: Border.all(color: Renk.cizgi)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(RegExp('nakit', caseSensitive: false).hasMatch(_yontem!) ? Icons.payments_outlined : Icons.credit_card_rounded, size: 18, color: Renk.marka),
              const SizedBox(width: 8),
              Text(_yontem!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
            ]),
          ),
        ],
      ]),
    );

    // ---- Halka / durum simgesi
    final halka = SizedBox(
      width: halkaBoy,
      height: halkaBoy,
      child: Stack(alignment: Alignment.center, children: [
        Container(decoration: BoxDecoration(color: cZemin, shape: BoxShape.circle)),
        if (_sonuc == null) ...[
          Positioned.fill(
            child: hareketsiz
                ? CustomPaint(painter: _Halka(oran: kalanSn / _sureSn, renk: c))
                : AnimatedBuilder(
                    animation: _geri,
                    builder: (_, _) => CustomPaint(painter: _Halka(oran: 1 - _geri.value, renk: c)),
                  ),
          ),
          // Sabit genişlikli rakamlar: 20 → 9 geçişinde yazı kaymaz.
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('$kalanSn',
                style: TextStyle(fontSize: dar ? 26 : (kisa ? 28 : 32), fontWeight: FontWeight.w800, color: c, height: 1, letterSpacing: -.6, fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 2),
            Text('sn', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c, height: 1)),
          ]),
        ] else
          Icon(
            _sonuc == MaliSonuc.basarili ? Icons.check_rounded : (_sonuc == MaliSonuc.gecikti ? Icons.schedule_rounded : Icons.close_rounded),
            size: dar || kisa ? 40 : 50,
            color: c,
          ),
      ]),
    );

    // ---- Kahraman: başlık + tutar | halka
    final kahraman = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(baslik,
              style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w700, height: 1.3, color: _sonuc == null ? Renk.ikinci : c)),
          if (_tutar != null) ...[
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_tl(_tutar!),
                  style: TextStyle(
                      fontSize: dar ? 38 : (kisa ? 40 : 48), fontWeight: FontWeight.w800, height: 1.05, letterSpacing: -1.1, color: Renk.yazi,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
          if (widget.altBaslik != null) ...[
            const SizedBox(height: 6),
            Text(widget.altBaslik!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Renk.ikinci)),
          ],
        ]),
      ),
      const SizedBox(width: 20),
      halka,
    ]);

    // ---- Metin
    final Widget metin = switch (_sonuc) {
      MaliSonuc.red => Text.rich(
          TextSpan(style: TextStyle(fontSize: kisa ? 14 : 15, height: kisa ? 1.45 : 1.6, color: Renk.yazi), children: [
            TextSpan(text: _mesaj ?? '', style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
            const TextSpan(text: '\n'),
            TextSpan(
              text: _fisKipi
                  ? 'Ödeme kayıtları değişmedi; tekrar deneyebilirsiniz.'
                  : 'Ödeme alınmadı, adisyon açık. Tekrar denemek için yeniden Kart\'a basın — kartı POS cihazından ayrıca çekmeyin.',
              style: TextStyle(fontWeight: FontWeight.w600, color: Renk.ikinci),
            ),
          ]),
        ),
      _ => Text(
          switch (_sonuc) {
            null => widget.aciklama,
            MaliSonuc.basarili => '${_fisKipi ? 'Adisyon fişlendi' : 'Mali fiş kesildi'}${_fis != null ? ' · $_fis' : ''}. Pencere kapanıyor…',
            _ => _mesaj ?? '',
          },
          style: TextStyle(fontSize: kisa ? 14 : 15, height: kisa ? 1.45 : 1.6, color: Renk.ikinci),
        ),
    };

    // ---- Ek kutu: karar / iptal açıklaması
    Widget ek = const SizedBox.shrink();
    if (kararAcik) {
      ek = Container(
        width: double.infinity,
        margin: EdgeInsets.only(top: kisa ? 10 : 18),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.uyariKenar)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Cihazın sonucu alınamadı', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Renk.uyari)),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'POS cihazına ve slibe bakın: '),
              TextSpan(text: _fisTahmini != null ? '$_fisTahmini numaralı fiş' : 'mali fiş', style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: ' çıktı mı?'),
            ]),
            style: TextStyle(fontSize: 15, height: 1.55, color: Renk.yazi),
          ),
          if (_fisTahmini == null) ...[
            const SizedBox(height: 12),
            Row(children: [
              Text('Fiş no', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.ikinci)),
              const SizedBox(width: 12),
              SizedBox(
                width: 120,
                height: 48,
                child: TextField(
                  controller: _fisGiris,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  maxLength: 6,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Renk.yazi),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'ör. 18',
                    isDense: true,
                    filled: true,
                    fillColor: Renk.yuzey,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.uyariKenar, width: 1.5)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.uyari, width: 2)),
                  ),
                ),
              ),
            ]),
          ],
        ]),
      );
    } else if (_yenileniyor) {
      ek = Container(
        width: double.infinity,
        margin: EdgeInsets.only(top: kisa ? 10 : 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.uyariKenar)),
        child: Text.rich(
          const TextSpan(children: [
            TextSpan(text: 'Mali cihazla bağlantı yenileniyor. ', style: TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: 'Fiş basılmış olabilir — '),
            TextSpan(text: 'işlemi iptal etmeyin', style: TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: ', sonuç birkaç saniye içinde gelir.'),
          ]),
          style: TextStyle(fontSize: 14.5, height: 1.5, color: Renk.yazi),
        ),
      );
    } else if (_sonuc == null && _iptalOnay && !_fisKipi) {
      ek = _IptalBilgi(gecikti: false, kisa: kisa);
    } else if (_sonuc == MaliSonuc.gecikti && !_fisKipi) {
      ek = _IptalBilgi(gecikti: true, kisa: kisa);
    }

    // ---- Alt düğmeler
    Widget ikili(Widget a, Widget b) => dar
        ? Column(children: [a, const SizedBox(height: 12), b])
        : Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    Widget? alt;
    if (_sonuc == MaliSonuc.red) {
      alt = _Dugme(metin: 'Tamam', tur: _DugmeTuru.tehlike, onTap: () => Navigator.of(context).pop((sonuc: _sonuc!, mesaj: _mesaj)));
    } else if (kararAcik) {
      alt = Column(children: [
        ikili(
          _Dugme(metin: 'Fiş çıktı — ödeme alındı', tur: _DugmeTuru.yesil, onTap: _mesgul ? null : () => _kararVer('alindi')),
          _Dugme(metin: 'Fiş çıkmadı — alınmadı', tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : () => _kararVer('alinmadi')),
        ),
        const SizedBox(height: 12),
        _Bag(metin: 'Kapat — sonra karar vereceğim', onTap: kapat),
      ]);
    } else if (_sonuc == null) {
      alt = !_iptalOnay
          ? _Dugme(metin: 'İşlemi iptal et', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _iptalOnay = true))
          : ikili(
              _Dugme(metin: 'Vazgeç', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _iptalOnay = false)),
              _Dugme(metin: _mesgul ? 'İptal ediliyor…' : 'Evet, iptal et', tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : _sonlandir),
            );
    } else if (_sonuc == MaliSonuc.gecikti) {
      alt = Column(children: [
        ikili(
          _Dugme(metin: 'Beklemeye devam', tur: _DugmeTuru.ana, onTap: _mesgul ? null : _devam),
          _Dugme(metin: 'Kapat', tur: _DugmeTuru.ikincil, onTap: kapat),
        ),
        const SizedBox(height: 12),
        _Dugme(metin: _mesgul ? 'İptal ediliyor…' : (_fisKipi ? 'Sonlandır' : 'İşlemi iptal et'), tur: _DugmeTuru.tehlikeInce, onTap: _mesgul ? null : _sonlandir),
      ]);
    }

    final govde = Padding(
      padding: EdgeInsets.fromLTRB(yatay, kisa ? 16 : (dar ? 20 : 24), yatay, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kahraman,
        SizedBox(height: kisa ? 12 : 24),
        _Adimlar(adimlar: adimlar, renk: c, zemin: cZemin, dar: dar),
        if (talimat != null)
          Container(
            margin: EdgeInsets.only(top: kisa ? 12 : 22),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.markaKenar)),
            child: Row(children: [
              if (hareketsiz)
                _nokta(_markaMurekkep)
              else
                FadeTransition(opacity: Tween(begin: 1.0, end: .35).animate(CurvedAnimation(parent: _don, curve: const _Gidip())), child: _nokta(_markaMurekkep)),
              const SizedBox(width: 12),
              Expanded(child: Text(talimat, style: TextStyle(fontSize: dar ? 16 : 17, fontWeight: FontWeight.w700, height: 1.35, color: _markaMurekkep))),
            ]),
          ),
        SizedBox(height: kisa ? 10 : 18),
        metin,
        ek,
      ]),
    );

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Renk.yuzey,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.all(dar || kisa ? 12 : 16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(dar ? 20 : 24), side: BorderSide(color: Renk.cizgi)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ust,
            // Yükseklik yetmezse yalnız içerik kayar; düğmeler hep görünür.
            Flexible(child: SingleChildScrollView(child: govde)),
            if (alt != null)
              Container(
                margin: EdgeInsets.only(top: kisa ? 8 : 20),
                padding: EdgeInsets.fromLTRB(yatay, kisa ? 12 : (dar ? 16 : 20), yatay, kisa ? 14 : (dar ? 18 : 24)),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
                child: alt,
              )
            else
              const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }

  /// Talimat yazısı rengi (web --brand-ink).
  Color get _markaMurekkep => koyuTema.value ? Renk.vurgu : Renk.markaKoyu;

  Widget _nokta(Color r) => Container(width: 10, height: 10, decoration: BoxDecoration(color: r, shape: BoxShape.circle));
}

/// Nabız: 0 → 1 → 0 (web `mb2-nb` 1,8 sn ease-in-out).
class _Gidip extends Curve {
  const _Gidip();
  @override
  double transformInternal(double t) => Curves.easeInOut.transform(t < .5 ? t * 2 : (1 - t) * 2);
}

/// Üç adım: İletildi → Cihazda → Fiş kesildi; aralarda bağlantı çizgisi.
class _Adimlar extends StatelessWidget {
  const _Adimlar({required this.adimlar, required this.renk, required this.zemin, required this.dar});
  final List<(String, String, String)> adimlar;
  final Color renk;
  final Color zemin;
  final bool dar;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, k) {
      final w = k.maxWidth / adimlar.length;
      return Stack(children: [
        for (var i = 1; i < adimlar.length; i++)
          Positioned(
            top: 15,
            left: w * (i - .5) + 22,
            width: w - 44,
            child: Container(height: 2, decoration: BoxDecoration(color: adimlar[i - 1].$3 == 'bitti' ? Renk.basari : Renk.cizgi, borderRadius: BorderRadius.circular(2))),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, a) in adimlar.indexed) Expanded(child: _adim(i, a)),
        ]),
      ]);
    });
  }

  Widget _adim(int i, (String, String, String) a) {
    final (ad, alt, d) = a;
    final yesil = koyuTema.value ? const Color(0xFF16A34A) : const Color(0xFF15803D);
    final (zeminN, yaziN, kenar) = switch (d) {
      'bitti' => (yesil, Colors.white, Colors.transparent),
      'aktif' => (Renk.yuzey, renk, renk),
      'hata' => (const Color(0xFFDC2626), Colors.white, Colors.transparent),
      _ => (Renk.ic, Renk.soluk, Colors.transparent),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: zeminN,
            shape: BoxShape.circle,
            border: Border.all(color: kenar, width: 2),
            boxShadow: d == 'aktif' ? [BoxShadow(color: zemin, spreadRadius: 4)] : null,
          ),
          child: d == 'bitti'
              ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
              : Text(d == 'hata' ? '!' : '${i + 1}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: yaziN, height: 1)),
        ),
        const SizedBox(height: 8),
        Text(ad,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: dar ? 13.5 : 14.5, fontWeight: d == 'bekliyor' ? FontWeight.w600 : FontWeight.w700, color: d == 'bekliyor' ? Renk.soluk : Renk.yazi)),
        const SizedBox(height: 2),
        Text(alt,
            textAlign: TextAlign.center,
            maxLines: dar ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: dar ? 12 : 13, color: Renk.soluk, height: 1.3)),
      ]),
    );
  }
}

enum _DugmeTuru { ana, ikincil, tehlike, tehlikeInce, yesil }

/// Alt alan düğmesi: 56 px, 14 px köşe; dokunma Dokun ile (animasyonsuz modda çıplak dokunma).
class _Dugme extends StatelessWidget {
  const _Dugme({required this.metin, required this.tur, required this.onTap});
  final String metin;
  final _DugmeTuru tur;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = koyuTema.value;
    final kirmizi = k ? const Color(0xFFF58B8B) : const Color(0xFFC81E1E);
    final (zemin, yazi, kenar) = switch (tur) {
      _DugmeTuru.ana => (k ? const Color(0xFF5B55F0) : const Color(0xFF4F46E5), Colors.white, Colors.transparent),
      _DugmeTuru.yesil => (k ? const Color(0xFF16A34A) : const Color(0xFF15803D), Colors.white, Colors.transparent),
      _DugmeTuru.tehlike => (const Color(0xFFDC2626), Colors.white, Colors.transparent),
      _DugmeTuru.tehlikeInce => (Renk.yuzey, kirmizi, Color.alphaBlend(kirmizi.withValues(alpha: .4), Renk.cizgi)),
      _DugmeTuru.ikincil => (Renk.yuzey, Renk.yazi, Renk.cizgi),
    };
    final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: kenar));
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: Material(
        color: zemin,
        shape: sekil,
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        child: Dokun(
          onTap: onTap,
          customBorder: sekil,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            alignment: Alignment.center,
            child: Text(metin, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: yazi, height: 1.25)),
          ),
        ),
      ),
    );
  }
}

/// Altı çizili bağlantı düğmesi ("Kapat — sonra karar vereceğim").
class _Bag extends StatelessWidget {
  const _Bag({required this.metin, required this.onTap});
  final String metin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: Material(
        type: MaterialType.transparency,
        child: Dokun(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            child: Text(metin,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Renk.ikinci, decoration: TextDecoration.underline, decorationColor: Renk.ikinci)),
          ),
        ),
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
    // Web: r=49 / 104 kutu, 6 px çizgi.
    final s = size.width / 104;
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: 49 * s);
    final iz = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6 * s
      ..color = renk.withValues(alpha: .16);
    final dolu = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6 * s
      ..strokeCap = StrokeCap.round
      ..color = renk;
    canvas.drawArc(r, 0, math.pi * 2, false, iz);
    if (oran > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * oran.clamp(0.0, 1.0), false, dolu);
  }

  @override
  bool shouldRepaint(_Halka o) => o.oran != oran || o.renk != renk;
}

/// "İşlemi iptal et" ne yapar — kasiyer bilerek bassın (2026-12-09).
class _IptalBilgi extends StatelessWidget {
  const _IptalBilgi({required this.gecikti, this.kisa = false});
  final bool gecikti;
  final bool kisa;

  @override
  Widget build(BuildContext context) {
    final k = TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi);
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: kisa ? 10 : 16),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: kisa ? 10 : 12),
      decoration: BoxDecoration(color: Renk.zemin, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
      child: Text.rich(
        TextSpan(style: TextStyle(fontSize: kisa ? 13.5 : 14, height: kisa ? 1.45 : 1.55, color: Renk.ikinci), children: gecikti
            ? [
                TextSpan(text: 'İşlemi iptal et: ', style: k),
                const TextSpan(text: 'cihazdaki satış iptal edilir, ödeme alınmaz. '),
                TextSpan(text: 'Beklemeye devam: ', style: k),
                const TextSpan(text: "POS'ta işlem sürüyorsa sonucu bekler."),
              ]
            : [
                TextSpan(text: 'İşlemi iptal et: ', style: k),
                const TextSpan(text: 'cihazdaki satış iptal edilir, bu ödeme '),
                TextSpan(text: 'alınmaz', style: k),
                const TextSpan(text: " ve adisyon açık kalır. Müşteri başka yöntemle (ör. nakit) ödeyecekse kullanın. Kart POS'ta okunuyorsa POS cihazında da iptal edin."),
              ]),
      ),
    );
  }
}
