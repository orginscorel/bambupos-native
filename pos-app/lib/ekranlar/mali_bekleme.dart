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
/// v4 (2027-01-01, web MaliBekleme.vue v4 ile birebir): tek kart, ortada canlı görsel (kart → POS /
/// yazarkasadan çıkan fiş), büyük tutar, tek durum satırı, tam genişlik şerit + düğmeler. 20 sn sayaç
/// kalktı: yoklama 10 dk sürer; "Kontrol et" Connect'e cihazdan HEMEN doğrulat der; 5 sn sonra
/// "Fiş no ile bitir" (sunucu fiş no'yu denetler); başarıda 0,4 sn'de kapanır.
enum MaliSonuc { basarili, red, gecikti }

const _sureSn = 20;
const _gecikmeMetni = 'Mali cihaz uzun süredir yanıt vermiyor. POS\'ta işlem sürüyorsa bekleyebilirsiniz; sonuç gelince '
    'bu pencere kendiliğinden güncellenir. Müşteri ödemediyse "Sonlandır" deyin: ödeme alınmadı sayılır, yeniden alabilirsiniz.';
const _gecikmeFisMetni = 'Mali cihaz uzun süredir yanıt vermiyor. Bekleyebilir ya da "Sonlandır" ile fiş basımını iptal edebilirsiniz; '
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
  late DateTime _sonYoklama = DateTime.now().add(_tavan);
  bool _mesgul = false;
  bool _iptalOnay = false;
  late final List<int> _kalan = widget.isId != null ? [-1] : [...widget.idler];
  bool get _fisKipi => widget.isId != null;
  late final AnimationController _don = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  bool _kontrol = false;
  bool _elle = false;
  String? _elleHata;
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
      // v4: sayaç yok — süre yalnız "Kapat" bağlantısını (20 sn) açar; "gecikti" 10 dk tavanda.
      if (_yenileniyor && DateTime.now().difference(_acilis) < const Duration(seconds: 120)) {
        final enAz = DateTime.now().add(const Duration(seconds: 8));
        if (_bitis.isBefore(enAz)) _bitis = enAz;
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
      await Future<void>.delayed(const Duration(milliseconds: 400)); // v4: 0,9 sn → 0,4 sn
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
      _sonYoklama = DateTime.now().add(_tavan);
      _sonuc = null;
      _mesaj = null;
    });
    if (_kalan.isNotEmpty) unawaited(_yokla());
  }

  /// KONTROL ET (2027-01-01): Connect cihazdan fişi hemen okur (fiş kesildiyse satış kendiliğinden
  /// biter); ardından sunucu beklemeden yoklanır.
  Future<void> _kontrolEt() async {
    if (_kontrol || _mesgul) return;
    setState(() => _kontrol = true);
    if (!_fisKipi) {
      for (final id in [..._kalan]) {
        try {
          await widget.api.post('/api/v1/payments/$id/mali-kontrol', const {});
        } on ApiHata catch (_) {}
      }
    }
    _durtAt();
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    _durtAt();
    if (mounted) setState(() => _kontrol = false);
  }

  /// FİŞ NO İLE BİTİR (2027-01-01): POS'ta fiş çıktı ama sonuç gelmedi → fiş no ile "alındı".
  Future<void> _elleBitir() async {
    final no = int.tryParse(_fisGiris.text.replaceAll(RegExp(r'\D'), ''));
    if (no == null || no <= 0 || _mesgul) return;
    setState(() { _mesgul = true; _elleHata = null; });
    try {
      for (final id in [..._kalan]) {
        final r = await widget.api.post('/api/v1/payments/$id/mali-karar', {'karar': 'alindi', 'fis_no': no});
        final p = (r is Map && r['payment'] is Map) ? r['payment'] as Map : const {};
        if ('${p['status'] ?? ''}' == 'succeeded') _kalan.remove(id);
      }
      if (mounted) setState(() { _mesgul = false; _elle = false; });
      _durtAt();
    } on ApiHata catch (e) {
      if (mounted) setState(() { _mesgul = false; _elleHata = e.mesaj; });
    }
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
      Future<void>.delayed(const Duration(milliseconds: 2500), () {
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

  bool get _nakit => RegExp('nakit', caseSensitive: false).hasMatch(_yontem ?? '');

  // ÖDEME PENCERESİ v4 (2027-01-01; web MaliBekleme.vue v4 ile birebir) — yalnız görünüm.
  @override
  Widget build(BuildContext context) {
    final hareketsiz = Hareket.yok || Hareket.kapali(context);
    final ekran = MediaQuery.sizeOf(context);
    final dar = ekran.width < 520;
    final kisa = ekran.height < 700;
    final gecen = DateTime.now().difference(_acilis).inSeconds;
    final karar = _karar && !_fisKipi && (_sonuc == null || _sonuc == MaliSonuc.gecikti);
    final bekliyor = _sonuc == null;
    final elleAcik = _elle && bekliyor && !karar;
    final c = switch (_sonuc) {
      null => karar ? Renk.uyari : Renk.marka,
      MaliSonuc.basarili => Renk.basari,
      MaliSonuc.red => Renk.hata,
      MaliSonuc.gecikti => Renk.uyari,
    };
    final cZemin = switch (_sonuc) {
      null => karar ? Renk.uyariZemin : Renk.markaAcik,
      MaliSonuc.basarili => Renk.basariZemin,
      MaliSonuc.red => Renk.hataZemin,
      MaliSonuc.gecikti => Renk.uyariZemin,
    };
    final talimat = !bekliyor
        ? null
        : (_yerelAsama ?? _talimat ?? (_asama == 'kuyrukta' ? (_cihazBagli ? 'Satış mali cihaza iletiliyor…' : 'Mali cihaz bağlantısı bekleniyor…') : null));
    final anaMetin = karar
        ? (_fisTahmini != null ? '$_fisTahmini numaralı fiş çıktı mı?' : 'Mali fiş çıktı mı?')
        : elleAcik
            ? "POS'tan çıkan fişin numarasını yazın"
            : switch (_sonuc) {
                MaliSonuc.basarili => _fisKipi ? 'Mali fiş kesildi' : 'Ödeme alındı',
                MaliSonuc.red => _fisKipi ? 'Fiş basılamadı' : 'Ödeme alınamadı',
                MaliSonuc.gecikti => 'Mali cihaz yanıtı gecikti',
                null => talimat ?? (_fisKipi ? 'Mali fiş basılıyor' : 'Ödeme bekleniyor'),
              };
    final String? yardim = karar
        ? 'Cihazın sonucu alınamadı. POS cihazına ve slibe bakıp seçin.'
        : elleAcik
            ? (_elleHata ?? 'Fişteki F numarası (ör. F15 → 15). Sistem fişi doğrular ve satışı bitirir.')
            : switch (_sonuc) {
                MaliSonuc.basarili => _fis != null ? 'Fiş $_fis' : null,
                MaliSonuc.red => '${_mesaj ?? ''} ${_fisKipi ? 'Ödeme kayıtları değişmedi.' : 'Ödeme alınmadı, adisyon açık.'}'.trim(),
                MaliSonuc.gecikti => _mesaj,
                null => talimat != null ? (_fisKipi ? 'Fiş mali cihazda basılıyor.' : 'Ödeme mali cihazda bekleniyor.') : widget.aciklama,
              };
    final yardimHata = _sonuc == MaliSonuc.red || (elleAcik && _elleHata != null);
    final kapat = _mesgul ? null : () => Navigator.of(context).pop((sonuc: MaliSonuc.gecikti, mesaj: _mesaj));

    // ---- Görsel: canlı kart / fiş ya da durum simgesi
    final animBoy = kisa ? 88.0 : 120.0;
    Widget gorsel;
    if (bekliyor && !karar) {
      final kart = !_fisKipi && !_nakit;
      gorsel = SizedBox(
        width: animBoy,
        height: animBoy,
        child: hareketsiz
            ? CustomPaint(painter: _Canli(kart: kart, t: kart ? .5 : .75, c: c))
            : AnimatedBuilder(animation: _don, builder: (_, _) => CustomPaint(painter: _Canli(kart: kart, t: _don.value, c: c))),
      );
    } else {
      gorsel = Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(color: cZemin, shape: BoxShape.circle),
        child: Icon(
          karar || _sonuc == MaliSonuc.gecikti ? Icons.schedule_rounded : (_sonuc == MaliSonuc.basarili ? Icons.check_rounded : Icons.close_rounded),
          size: 34,
          color: c,
        ),
      );
    }

    final ust = Padding(
      padding: EdgeInsets.fromLTRB(dar ? 18 : 28, 16, dar ? 18 : 28, 0),
      child: Row(children: [
        Expanded(
          child: Text((_yontem ?? (_fisKipi ? 'Mali fiş' : 'Ödeme')).toUpperCase(),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: .8, color: Renk.yazi)),
        ),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: _cihazBagli && !_yenileniyor ? Renk.basari : Renk.uyari),
        ),
        const SizedBox(width: 8),
        Text(_yenileniyor ? 'Bağlantı yenileniyor' : (_cihazBagli ? 'İnPOS bağlı' : 'İnPOS bekleniyor'),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Renk.soluk)),
      ]),
    );

    final govde = Padding(
      padding: EdgeInsets.fromLTRB(dar ? 18 : 32, kisa ? 12 : 20, dar ? 18 : 32, kisa ? 16 : 26),
      child: Column(children: [
        gorsel,
        if (_tutar != null) ...[
          SizedBox(height: kisa ? 10 : 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_tl(_tutar!),
                style: TextStyle(
                    fontSize: dar ? 40 : (kisa ? 44 : 52), fontWeight: FontWeight.w700, height: 1.05, letterSpacing: -1, color: Renk.yazi,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
        if (widget.altBaslik != null) ...[
          const SizedBox(height: 4),
          Text(widget.altBaslik!, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Renk.ikinci)),
        ],
        SizedBox(height: kisa ? 8 : 12),
        Text(anaMetin,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: dar ? 19 : (kisa ? 19 : 22), fontWeight: FontWeight.w700, height: 1.3, color: _sonuc == null && !karar ? Renk.yazi : c)),
        if (yardim != null && yardim.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(yardim,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.5, color: yardimHata ? Renk.hata : Renk.ikinci, fontWeight: yardimHata ? FontWeight.w600 : FontWeight.w400)),
        ],
        if ((karar && _fisTahmini == null) || elleAcik) ...[
          const SizedBox(height: 14),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Fiş no', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Renk.ikinci)),
            const SizedBox(width: 12),
            SizedBox(
              width: 140,
              height: 52,
              child: TextField(
                controller: _fisGiris,
                autofocus: elleAcik,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                textAlignVertical: TextAlignVertical.center,
                maxLength: 6,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => elleAcik ? _elleBitir() : null,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Renk.yazi),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'ör. 18',
                  isDense: true,
                  filled: true,
                  fillColor: Renk.yuzey,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgiKoyu, width: 1.5)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 2)),
                ),
              ),
            ),
          ]),
        ],
      ]),
    );

    // ---- Tam genişlik şerit
    Widget? serit;
    if (_yenileniyor && !_fisKipi && bekliyor) {
      serit = _Serit(zemin: Renk.uyariZemin, kenar: Renk.uyariKenar, kalin: 'Fiş basılmış olabilir — işlemi iptal etmeyin.', metin: ' Sonuç birkaç saniye içinde gelir.');
    } else if (bekliyor && _iptalOnay && !_fisKipi) {
      serit = _Serit(zemin: Renk.hataZemin, kenar: Renk.hataKenar, kalin: 'İptal edilsin mi?', metin: ' Cihazdaki satış iptal edilir, ödeme alınmaz ve adisyon açık kalır.');
    }

    // ---- Alt düğmeler
    Widget ikili(Widget a, Widget b) => Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    Widget? alt;
    if (_sonuc == MaliSonuc.red) {
      alt = _Dugme(metin: 'Tamam', tur: _DugmeTuru.ana, onTap: () => Navigator.of(context).pop((sonuc: _sonuc!, mesaj: _mesaj)));
    } else if (karar) {
      alt = Column(children: [
        ikili(
          _Dugme(metin: 'Fiş çıktı — alındı', tur: _DugmeTuru.yesil, onTap: _mesgul ? null : () => _kararVer('alindi')),
          _Dugme(metin: 'Fiş çıkmadı', tur: _DugmeTuru.tehlike, onTap: _mesgul ? null : () => _kararVer('alinmadi')),
        ),
        _Bag(metin: 'Kapat — sonra karar vereceğim', onTap: kapat),
      ]);
    } else if (elleAcik) {
      final dolu = _fisGiris.text.replaceAll(RegExp(r'\D'), '').isNotEmpty;
      alt = ikili(
        _Dugme(metin: 'Vazgeç', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _elle = false)),
        _Dugme(metin: _mesgul ? 'Doğrulanıyor…' : 'Fişle bitir', tur: _DugmeTuru.yesil, onTap: _mesgul || !dolu ? null : _elleBitir),
      );
    } else if (bekliyor) {
      alt = !_iptalOnay
          ? Column(children: [
              ikili(
                _Dugme(metin: _kontrol ? 'Kontrol ediliyor…' : 'Kontrol et', tur: _DugmeTuru.ana, onTap: _mesgul || _kontrol ? null : _kontrolEt),
                _Dugme(metin: _fisKipi ? 'Sonlandır' : 'İşlemi iptal et', tur: _DugmeTuru.ikincil, onTap: _mesgul ? null : () => setState(() => _iptalOnay = true)),
              ),
              if (!_fisKipi && gecen >= 5)
                _Bag(
                  metin: "POS'ta fiş çıktı ama pencere kapanmadı mı? Fiş no ile bitir",
                  onTap: _mesgul ? null : () => setState(() { _elle = true; _elleHata = null; _fisGiris.clear(); }),
                ),
              if (gecen >= _sureSn) _Bag(metin: 'Kapat — işlem arka planda sürsün', onTap: kapat),
            ])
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
        _Bag(metin: _mesgul ? 'İptal ediliyor…' : (_fisKipi ? 'Sonlandır' : 'İşlemi iptal et'), tehlike: true, onTap: _mesgul ? null : _sonlandir),
      ]);
    }

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Renk.yuzey,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.all(dar || kisa ? 12 : 16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: Renk.cizgi)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(height: 6, color: c),
            ust,
            Flexible(child: SingleChildScrollView(child: govde)),
            ?serit,
            if (alt != null)
              Container(
                padding: EdgeInsets.fromLTRB(dar ? 18 : 28, kisa ? 12 : 16, dar ? 18 : 28, kisa ? 14 : 20),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
                child: alt,
              )
            else
              const SizedBox(height: 18),
          ]),
        ),
      ),
    );
  }
}

/// Tam genişlik uyarı şeridi (web .mb3-serit).
class _Serit extends StatelessWidget {
  const _Serit({required this.zemin, required this.kenar, required this.kalin, required this.metin});
  final Color zemin, kenar;
  final String kalin, metin;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
        decoration: BoxDecoration(color: zemin, border: Border.symmetric(horizontal: BorderSide(color: kenar))),
        child: Text.rich(
          TextSpan(children: [TextSpan(text: kalin, style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: metin)]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5, height: 1.45, color: Renk.yazi),
        ),
      );
}

/// CANLI GÖRSEL (web .mb3-anim ile aynı, 120×120 tuval): kart → POS'a yaklaşır + temassız dalga;
/// nakit/fiş → yazarkasadan fiş çıkar + yanıp sönen ışık. Yalnız çizim (yerleşim değişmez).
class _Canli extends CustomPainter {
  _Canli({required this.kart, required this.t, required this.c});
  final bool kart;
  final double t; // 0..1 döngü
  final Color c;

  static double _e(double x) => Curves.easeInOutCubic.transform(x.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 120;
    canvas.scale(s);
    final govde = Paint()..color = Renk.yazi;
    final ekran = Paint()..color = c.withValues(alpha: .9);
    RRect rr(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));
    if (kart) {
      canvas.drawRRect(rr(40, 46, 42, 66, 8), govde);
      canvas.drawRRect(rr(46, 52, 30, 20, 3), ekran);
      final tus = Paint()..color = Renk.yuzey.withValues(alpha: .7);
      for (final y in [82.0, 91.0, 100.0]) {
        for (final x in [51.0, 61.0, 71.0]) {
          canvas.drawCircle(Offset(x, y), 2.6, tus);
        }
      }
      // Dalga: %40'a kadar görünmez, %55'te en parlak, %80'de söner.
      for (final (i, r) in [(0, 9.0), (1, 14.0)].indexed) {
        final tt = (t - r.$1 * .075).clamp(0.0, 1.0);
        final o = tt < .4 ? 0.0 : (tt < .55 ? (tt - .4) / .15 * .9 : (tt < .8 ? .9 * (1 - (tt - .55) / .25) : 0.0));
        if (o <= 0) continue;
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = c.withValues(alpha: o);
        canvas.drawArc(Rect.fromCircle(center: Offset(61, 30 + r.$2 * .9 - (i == 0 ? 0 : 0)), radius: r.$2), math.pi * 1.25, math.pi * .5, false, p);
      }
      // Kart: yukarıda eğik (−8°) → %45–60 POS'a değer → geri.
      final k = t < .45 ? _e(t / .45) : (t < .6 ? 1.0 : 1 - _e((t - .6) / .4));
      final dy = -10 + 26 * k;
      final aci = (-8 + 8 * k) * math.pi / 180;
      canvas.save();
      canvas.translate(61, 23 + dy);
      canvas.rotate(aci);
      canvas.translate(-61, -23);
      canvas.drawRRect(rr(34, 6, 54, 34, 5), Paint()..color = c);
      canvas.drawRect(const Rect.fromLTWH(34, 13, 54, 6), Paint()..color = Color.lerp(c, Colors.black, .35)!);
      canvas.drawRRect(rr(40, 26, 9, 7, 1.5), Paint()..color = const Color(0xFFF4C95D));
      canvas.restore();
    } else {
      // Fiş: %0–70 yukarı çıkar, sonra bekler.
      final dy = 62 * (1 - _e(t / .7));
      canvas.save();
      canvas.clipRect(const Rect.fromLTWH(0, 0, 120, 74));
      canvas.translate(0, dy);
      canvas.drawRect(const Rect.fromLTWH(38, 14, 44, 60), Paint()..color = Renk.yuzey);
      canvas.drawRect(const Rect.fromLTWH(38, 14, 44, 60), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Renk.cizgiKoyu);
      final satir = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Renk.soluk;
      for (final (y, w) in [(24.0, 30.0), (32.0, 22.0), (40.0, 30.0), (48.0, 16.0), (60.0, 30.0)]) {
        canvas.drawLine(Offset(45, y), Offset(45 + w, y), satir);
      }
      canvas.restore();
      canvas.drawRRect(rr(22, 70, 76, 34, 8), govde);
      canvas.drawRRect(rr(32, 72, 56, 4, 2), Paint()..color = Color.lerp(Renk.yazi, Colors.black, .6)!);
      canvas.drawRRect(rr(30, 86, 26, 10, 3), ekran);
      final led = (math.sin(t * math.pi * 2 * 1.33) + 1) / 2; // ~1,2 sn nabız
      canvas.drawCircle(const Offset(82, 91), 4, Paint()..color = Renk.basari.withValues(alpha: .35 + .65 * led));
    }
  }

  @override
  bool shouldRepaint(_Canli o) => o.t != t || o.kart != kart || o.c != c;
}

enum _DugmeTuru { ana, ikincil, tehlike, yesil }

/// Alt alan düğmesi: 58 px, 14 px köşe (web .mb3-b).
class _Dugme extends StatelessWidget {
  const _Dugme({required this.metin, required this.tur, required this.onTap});
  final String metin;
  final _DugmeTuru tur;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (zemin, yazi, kenar) = switch (tur) {
      _DugmeTuru.ana => (Renk.marka, Renk.durumUstu, Colors.transparent),
      _DugmeTuru.yesil => (Renk.basari, Renk.durumUstu, Colors.transparent),
      _DugmeTuru.tehlike => (Renk.hata, Renk.durumUstu, Colors.transparent),
      _DugmeTuru.ikincil => (Renk.yuzey, Renk.yazi, Renk.cizgiKoyu),
    };
    final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: kenar, width: 1.5));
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
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            alignment: Alignment.center,
            child: Text(metin, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: yazi, height: 1.25)),
          ),
        ),
      ),
    );
  }
}

/// Altı çizili bağlantı düğmesi (tam genişlik).
class _Bag extends StatelessWidget {
  const _Bag({required this.metin, required this.onTap, this.tehlike = false});
  final String metin;
  final VoidCallback? onTap;
  final bool tehlike;

  @override
  Widget build(BuildContext context) {
    final r = tehlike ? Renk.hata : Renk.ikinci;
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: Material(
        type: MaterialType.transparency,
        child: Dokun(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.only(top: 6),
            alignment: Alignment.center,
            child: Text(metin, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: r, decoration: TextDecoration.underline, decorationColor: r)),
          ),
        ),
      ),
    );
  }
}
