import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/katalog_deposu.dart';
import '../core/modeller.dart';
import '../core/musteri_ekrani.dart';
import '../core/sadakat_qr.dart';
import '../core/pos_cihaz.dart';
import '../core/senkron_merkezi.dart';
import 'adet_kartlari.dart';
import 'adisyon_ekrani.dart';
import 'adisyon_pencereleri.dart';
import 'kasa_pencereleri.dart';
import 'mali_bekleme.dart';
import 'nedenler.dart';
import 'ortak.dart';
import 'sadakat_penceresi.dart';
import 'urun_secimi.dart';
import 'ust_bildirim.dart';
import '../app/dokun.dart';

/// KASA — web /panel/kasa (Cashier.vue) birebiri. Şartname:
/// /root/work/spec/kasa.md (bölüm numaraları ona göre).
///
/// İki kip (§1.2): SEÇİM (Adisyonlar / Borçlar / Bugün ödenenler kart
/// ızgarası) ve TAHSİLAT (ödeme işlemleri + adisyon ya da borç dökümü).
/// Üst ve alt şerit kabukta; bu widget yalnız gövdeyi çizer.
class KasaEkrani extends StatefulWidget {
  const KasaEkrani({super.key});

  @override
  State<KasaEkrani> createState() => _KasaEkraniState();
}

/// Borçlar ekranından "Kasada tahsil et": şahıs id'si gelince Borçlar
/// sekmesi o şahısla açılır (değer okununca null yapılır).
final kasaBorcIstegi = ValueNotifier<int?>(null);

/// Son seçilen manuel kart POS cihazı (uygulama oturumu boyunca hatırlanır).
int? _secilenPosCihazi;

/// Ethernet'li kart POS'larına bağlantı denemeleri (uygulama boyunca ortak).
final _posErisim = PosErisimOnbellegi();

/// Aktif personelin işlem için yetkisi yok mu (sunucu: 403 ya da 422
/// `errors.operator` — TerminalPinGate::actorOrOperator)? Öyleyse yetkili
/// personelin PIN'iyle yeniden denenebilir.
bool personelYetkiReddi(ApiHata e) {
  if (e.kod == 403) return true;
  if (e.kod != 422) return false;
  final h = e.govde?['errors'];
  return h is Map && h.containsKey('operator');
}

/// Kart durumu (§1.3 kartDurum).
enum _KartDurum { acik, kismi, odendi, hesap }

class _KasaEkraniState extends State<KasaEkrani> with WidgetsBindingObserver {
  late final Api _api;
  Timer? _tur;

  /// CANLI ADİSYON (1.2.19): açık adisyonun kalemleri ve ödemeleri 3 sn'de bir
  /// ETag'le sorulur; değişmediyse (304 / aynı gövde) hiçbir şey çizilmez.
  Timer? _canli;
  bool _canliCalisiyor = false;
  String? _detayEtag;
  String? _detayImza;
  String? _odemeEtag;

  /// Canlı güncellemeyle yeni gelen satırlar kısa süre hafif vurgulanır.
  Set<int> _yeniKalemler = const {};
  Timer? _yeniSayaci;
  int _modal = 0;
  final _odak = FocusNode(debugLabel: 'kasa');

  /* seçim kipi */
  String _sekme = 'orders'; // orders | debts | paid
  /// TELEFON (<700 px, 2026-12-29): kasada "Adisyon | Ödeme al" sekmesi. Ödeme bölümü
  /// dökümün altında kalıyor, uzun kaydırma gerekiyordu. Tablet / masaüstü değişmez.
  bool _tlOdeme = true;
  List<AdisyonOzet> _adisyonlar = const [];
  bool _yukleniyor = true;
  List<Json> _borclular = const [];
  bool _borcYukleniyor = false;
  String _borcArama = '';

  /* tahsilat — adisyon */
  /// Sunucudan gelen seçili adisyon (ham). Ekran [_secili] ile okur: oyun işliyorsa
  /// Kalan/Toplam canlı oyun tutarına uyarlanmış kopya döner (web canliKalan/canliToplam).
  AdisyonOzet? _seciliHam;
  AdisyonOzet? get _secili {
    final h = _seciliHam;
    if (h == null) return null;
    final f = _oyunFark;
    if (f == 0) return h;
    return AdisyonOzet({
      ...h.ham,
      'total_minor': h.toplam + f,
      'remaining_minor': (h.kalan + f).clamp(0, 1 << 40),
      'items_total_minor': h.araToplam + f,
    });
  }

  set _secili(AdisyonOzet? v) => _seciliHam = v;

  /* ── OYUN (bilardo/internet/PS) — web Cashier.vue ile aynı ──
     Kasada canlı "Oyun Ücreti" satırı (süre, açılış + saatlik, canlı tutar,
     Durdur / Devam Et / Bitir); sol liste kartları da canlı. Ödeme oyunu
     KAPATIYORSA (tam ödeme ya da oyun satırı seçili) önce Bitir → nihai kalan. */
  bool get _sureUcretli => context.durum.oturum?.sureUcretli ?? false;
  Json? _oyun;
  DateTime _oyunAn = DateTime.now();
  DateTime _listeAn = DateTime.now();
  Timer? _oyunTik;

  bool get _oyunCalisiyor => _oyun?['basladi'] == true && _oyun?['durduruldu'] != true && _oyun?['bitti'] != true;

  int _canliSaniye(Json? o, DateTime an) {
    if (o == null || o['basladi'] != true) return 0;
    final sn = tamSayi(o['saniye']);
    if (o['durduruldu'] == true || o['bitti'] == true) return sn;
    final ek = DateTime.now().difference(an).inSeconds;
    return sn + (ek < 0 ? 0 : ek);
  }

  int _canliTutar(Json? o, int saniye) {
    if (o == null || o['basladi'] != true) return 0;
    final saatlik = tamSayi(o['saatlik_minor']);
    return tamSayi(o['acilis_minor']) + (saatlik > 0 ? ((saniye / 3600) * saatlik).round() : 0);
  }

  String _oyunSureMetni(int sn) {
    final sa = sn ~/ 3600, dk = (sn % 3600) ~/ 60, s = sn % 60;
    String iki(int n) => n.toString().padLeft(2, '0');
    return sa > 0 ? '$sa:${iki(dk)}:${iki(s)}' : '${iki(dk)}:${iki(s)}';
  }

  /// Seçili adisyonda canlı oyun gösterilir mi.
  bool get _oyunGoster {
    final o = _oyun;
    return _sureUcretli && (_seciliHam?.acik ?? false) && o != null && o['bitti'] != true &&
        (tamSayi(o['saatlik_minor']) > 0 || tamSayi(o['acilis_minor']) > 0);
  }

  int get _oyunSaniye => _canliSaniye(_oyun, _oyunAn);
  int get _oyunCanli => _canliTutar(_oyun, _oyunSaniye);
  Kalem? get _oyunSatiri => _detay?.aktifKalemler.where((k) => k.ad == 'Oyun Ücreti').firstOrNull;
  int get _oyunFark {
    if (!_oyunGoster) return 0;
    final satir = _oyun?['satir_minor'] != null ? tamSayi(_oyun!['satir_minor']) : (_oyunSatiri?.tutar ?? 0);
    return _oyunCanli - satir;
  }

  bool _oyunKalemiMi(Kalem k) => _sureUcretli && k.ad == 'Oyun Ücreti';

  /// Liste kartı: canlı kalan (oyun oturumu + liste çekiminden beri geçen saniye).
  int _kartKalan(AdisyonOzet a) {
    final o = a.oyun;
    if (o == null || o['basladi'] != true) return a.kalan;
    final canli = _canliTutar(o, _canliSaniye(o, _listeAn));
    return (a.kalan + (canli - tamSayi(o['satir_minor']))).clamp(0, 1 << 40);
  }

  Future<void> _oyunYukle(int id) async {
    if (!_sureUcretli) return;
    try {
      final r = await _api.get('/api/v1/orders/$id/oyun');
      if (!mounted || _seciliHam?.id != id) return;
      setState(() {
        _oyun = (r is Map && r['oyun'] is Map) ? (r['oyun'] as Map).cast<String, dynamic>() : null;
        _oyunAn = DateTime.now();
      });
    } catch (_) {
      if (mounted && _seciliHam?.id == id) setState(() => _oyun = null);
    }
  }

  Future<void> _oyunEylem(String eylem) async {
    final s = _seciliHam;
    if (s == null) return;
    try {
      final r = await _api.post('/api/v1/orders/${s.id}/oyun', {'eylem': eylem});
      if (!mounted) return;
      setState(() {
        if (r is Map && r['oyun'] is Map) _oyun = (r['oyun'] as Map).cast<String, dynamic>();
        _oyunAn = DateTime.now();
      });
      await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      if (eylem == 'bitir' && mounted) context.bildir2('Oyun bitirildi', 'Oyun ücreti adisyona sabitlendi; tahsilat alabilirsiniz.');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('İşlem yapılamadı', e.mesaj, hata: true);
    }
  }
  Adisyon? _detay;
  /// SADAKAT ÜYESİ (2026-12-01): adisyona bağlı üye künyede rozet olarak
  /// görünsün (web kasadaki gibi) — yalnız pencereyi açınca değil. null = bağlı üye yok.
  Json? _sadakatUye;
  bool _detayYasak = false;
  List<Json> _odemeler = const [];
  bool _duzelt = false;
  /// Kalem seçimi (adet adet): satırlar yalnız bunu dinler, bütün ekran
  /// yeniden çizilmez (zayıf tablet — Lenovo TB-X606F).
  final _secim = _KalemSecimi();

  /// Adedi birden fazla olan, açılmış (adet seçicisi görünen) satır.
  final _acikKalem = ValueNotifier<int?>(null);
  late final Listenable _satirDinle = Listenable.merge([_secim, _acikKalem]);

  /// Ödeme bölmesini (sol) seçimden gelen tutarla yeniden çizer.
  final _odemeTetik = _Tetik();
  String _tutar = '';
  String _verilen = '';
  final _bahsis = TextEditingController();
  String? _yontem;
  bool _yuvarla = false;
  String _hedef = 'amount'; // amount | tendered | debt | debtTendered | iskonto
  bool _taze = true;
  bool _odeniyor = false;
  bool _mesgul = false;
  Json? _pos;
  int? _kasaId;

  /* tahsilat — borç */
  Json? _borclu;
  List<Json> _hareketler = const [];
  Json? _dokum;
  bool _dokumYukleniyor = false;
  String _borcSag = 'dokum';
  String _borcTutar = '';
  String _borcVerilen = '';
  String _borcIskonto = '';
  String? _borcYontem;
  ({int tahsil, int onceki, int kalan, String yontem, Json dokum})? _sonBorcFisi;

  /* bugün ödenenler */
  String? _kilit;
  Timer? _kilitSayaci;
  int _odenenTur = 0;
  Json? _odenenler;
  String? _kilitHata;

  /* yazıcı */
  List<Json> _yazicilar = const [];
  int? _yazici;
  bool _ajanVar = false;

  Oturum get _o => context.durum.oturum!;
  bool _can(String k) => _o.yetki(k) || _o.yetkiler.contains('*');
  bool get _odemeYetkisi => _can('payments.take');
  bool get _iadeYetkisi => _can('payments.refund');
  bool get _indirimYetkisi => _can('orders.discount');
  bool get _borcIskontoAcik => _indirimYetkisi && _o.eklenti('borc_iskonto', varsayilan: false);
  bool get _kalemDuzenler => _can('orders.update');
  bool get _ikramEder => _can('orders.comp');
  bool get _bahsisAcik => _o.eklenti('tips', varsayilan: false);

  /* ───────── MÜŞTERİ EKRANI + SADAKAT QR (2026-12-19, web Cashier birebir) ─────────
     Seçili adisyon ikinci ekrana yansır. Kalan tutar ve bağlı üye yokken müşteri
     ekranında QR çıkar; sunucu bağı adisyona kendisi yazar (başka üye varsa
     üzerine yazmaz), burada yalnız üye rozeti tazelenir. */
  final _musteri = MusteriEkrani.ornek;
  late final SadakatQrDenetci _sqr;
  String? _meImza;
  bool _mePlanli = false;

  void _sqrBagli(SadakatQrBag b) {
    final s = _secili;
    if (!mounted || s == null || b.anahtar != 'adisyon:${s.id}') return;
    setState(() => _sadakatUye = b.uye);
    _sadakatUyeTazele();
    UstBildirim.goster(
      b.yeniUye ? 'Yeni sadakat üyesi bağlandı' : 'Sadakat üyesi bağlandı',
      metin: '${b.maske}${b.telSon.isEmpty ? '' : ' · ${b.telSon}'} · QR ile. Puan bu adisyona işlenecek.',
      sure: const Duration(seconds: 12),
      eylem: (
        ad: 'Kaldır',
        calis: () async {
          final id = s.id;
          try {
            await _api.delete('/api/v1/sadakat/adisyon/$id/uye');
            if (mounted && _secili?.id == id) setState(() => _sadakatUye = null);
          } on ApiHata {
            if (mounted) context.bildir2('Kaldırılamadı', 'Sadakat bağı silinemedi.', hata: true);
          }
        },
      ),
    );
  }

  /// Çizimden sonra (birleştirerek) müşteri ekranını tazeler; aynı içerik tekrar gönderilmez.
  void _musteriPlanla() {
    if (_mePlanli) return;
    _mePlanli = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mePlanli = false;
      _musteriKasa();
    });
  }

  void _musteriKasa() {
    if (!mounted) return;
    final s = _secili;
    final d = _detay;
    final hazir = s != null && d != null && d.id == s.id && _sekme != 'debts';
    final sadakatAcik = _o.eklenti('loyalty', varsayilan: false);
    _sqr.guncelle(
      kosul: hazir && sadakatAcik && _musteri.acik.value && s.kalan > 0 && _sadakatUye == null,
      anahtar: 'adisyon:${s?.id ?? 0}',
      orderId: s?.id,
    );
    if (!_musteri.acik.value) return;
    if (!hazir) {
      if (_meImza != 'bos') {
        _meImza = 'bos';
        _musteri.bosalt();
      }
      return;
    }
    final kalemler = [
      for (final k in d.aktifKalemler)
        if (!k.iade)
          MusteriEkranKalem(
            ad: k.ad,
            varyant: k.varyant,
            adet: k.adet,
            birim: k.adet > 0 ? (k.ikram ? 0 : k.tutar) ~/ k.adet : 0,
            tutar: k.ikram ? 0 : k.tutar,
            ikram: k.ikram,
            liste: !k.ikram && k.listeTutar > k.tutar ? k.listeTutar : null,
          ),
    ];
    final u = sadakatAcik ? _sadakatUye : null;
    final odendi = s.kalan <= 0 && s.odenen > 0;
    Map<String, dynamic>? sad;
    if (u != null) {
      final kartlar = ((u['kartlar'] as List?) ?? const []).whereType<Map>().toList();
      final damga = kartlar.fold<int>(0, (t, k) => t + (k['tur'] == 'damga' ? ((k['damga'] as num?)?.toInt() ?? 0) : 0));
      final puanMinor = (u['puan_minor'] as num?)?.toInt() ?? 0;
      final puanKarti = kartlar.where((k) => k['tur'] == 'puan').firstOrNull;
      sad = {
        'uye_adi': '${u['ad'] ?? ''}',
        'bakiye_metni': damga > 0 ? '$damga damga' : (puanMinor > 0 ? '${para(puanMinor)} puan' : null),
        'kazanim': const [],
        'kartlar': [
          for (final k in kartlar)
            if (k['tur'] != 'puan' && ((k['hedef'] as num?) ?? 0) > 0) {'ad': '${k['ad']}', 'damga': (k['damga'] as num?)?.toInt() ?? 0, 'hedef': (k['hedef'] as num).toInt(), 'artis': 0},
        ],
        'puan': puanKarti == null ? null : {'ad': '${puanKarti['ad']}', 'bakiye_minor': puanMinor, 'artis_minor': 0},
        'islendi': odendi,
      };
    }
    final qr = sad == null ? _sqr.kod.value?.yayin() : null;
    final imza = jsonEncode([s.id, [for (final k in kalemler) k.json()], s.toplam, s.odenen, s.kalan, s.indirim, sad, qr]);
    if (imza == _meImza) return;
    _meImza = imza;
    if (odendi) {
      _musteri.odendi(s.toplam, sadakat: sad);
      return;
    }
    _musteri.yayinla(kalemler: kalemler, indirim: s.indirim, odenen: s.odenen, sadakat: sad, sadakatQr: qr);
  }

  @override
  void initState() {
    super.initState();
    _api = context.api;
    _sqr = SadakatQrDenetci(_api, bagli: _sqrBagli);
    _sqr.kod.addListener(_musteriPlanla);
    _musteri.acik.addListener(_musteriPlanla);
    // Kasa ikinci ekranı kendiliğinden açmaz (izle yok); yalnız zaten açıksa yayın yapar.
    _yukle();
    _posDurumu();
    _kasalariYukle();
    _yazicilariYukle();
    _tur = Timer.periodic(const Duration(seconds: 5), (_) => _kasaTuru());
    _canli = Timer.periodic(const Duration(seconds: 3), (_) => _canliTazele());
    // OYUN: kart ve satır sayaçları saniye saniye (yalnız süre ücretli işletmede çizer).
    _oyunTik = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_sureUcretli || !context.yoklamaUygun) return;
      if (_oyunCalisiyor || _adisyonlar.any((a) => a.oyun?['basladi'] == true && a.oyun?['durduruldu'] != true && a.oyun?['bitti'] != true)) {
        setState(() {});
      }
    });
    _senkronAbone = context.durum.senkron.degisimler.listen(_senkronHaberi);
    WidgetsBinding.instance.addObserver(this);
    _secim.addListener(_secimDegisti);
    kasaBorcIstegi.addListener(_borcIstegi);
    _borcIstegi();
  }

  Future<void> _borcIstegi() async {
    final id = kasaBorcIstegi.value;
    if (id == null || !mounted) return;
    kasaBorcIstegi.value = null;
    setState(() => _sekme = 'debts');
    await _borclulariYukle();
    final d = _borclular.where((x) => tamSayi(x['id']) == id && tamSayi(x['balance_minor']) > 0).firstOrNull;
    if (d != null && mounted) _borcluSec(d);
  }

  @override
  void dispose() {
    _musteri.acik.removeListener(_musteriPlanla);
    _sqr.kapat();
    if (_meImza != null && _meImza != 'bos') _musteri.bosalt();
    _tur?.cancel();
    _canli?.cancel();
    _oyunTik?.cancel();
    _senkronAbone?.cancel();
    _yeniSayaci?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    kasaBorcIstegi.removeListener(_borcIstegi);
    _kilitSayaci?.cancel();
    _odak.dispose();
    _bahsis.dispose();
    _secim.dispose();
    _acikKalem.dispose();
    _odemeTetik.dispose();
    super.dispose();
  }

  /* ═════════════ Yükleme / yoklama (§6) ═════════════ */

  void _kasaTuru() {
    if (!mounted || _modal > 0 || _duzelt || !context.yoklamaUygun) return;
    _yukle(sessiz: true);
    _posDurumu(sessiz: true);
    // Borçlar listesi açıkken o da tazelenir (başka cihazdan borca yazılan
    // adisyon çıkıp girmeden görünür).
    if (_sekme == 'debts' && _borclu == null) _borclulariYukle(sessiz: true);
    // Bugün ödenenler açıkken 15 sn'de bir tazelenir (yeni ödemeler çıkıp
    // girmeden görünür; önce yalnız PIN ile açılınca yükleniyordu).
    if (_sekme == 'paid' && _kilit != null && ++_odenenTur % 3 == 0) _odenenleriYenile(sessiz: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Öne gelince beklemeden tazele (arka planda yoklama yapılmaz).
    if (s == AppLifecycleState.resumed) _canliTazele();
  }

  /// Açık adisyonu başka cihazlardaki değişikliklerle eşitler (garson 1 çay
  /// daha ekledi → kasada çıkıp girmeden görünür). Pencere açıkken, işlem
  /// sürerken ya da uygulama arka plandayken atlanır.
  Future<void> _canliTazele() async {
    if (!mounted || _secili == null || _canliCalisiyor || _modal > 0 || _mesgul || _odeniyor || !context.yoklamaUygun) return;
    _canliCalisiyor = true;
    try {
      final s = _seciliHam;
      await Future.wait([
        _seciliyiTazele(canli: true),
        _detayiTazele(canli: true),
        if (_sureUcretli && s != null && s.acik && _oyun != null && _oyun!['bitti'] != true) _oyunYukle(s.id),
      ]);
    } finally {
      _canliCalisiyor = false;
    }
  }

  /* ANINDA SENKRON (2026-10-30): başka cihazda birleştir/taşı/ödeme olunca
     açık adisyon listesi ve seçili adisyon 5 sn beklemeden tazelenir. */
  StreamSubscription<SenkronDegisimi>? _senkronAbone;
  int _listeNo = 0;
  bool _listeYolda = false;
  bool _listeBekleyen = false;

  Future<void> _senkronHaberi(SenkronDegisimi d) async {
    // Kasanın kendi işlemleri listeyi zaten bir kez tazeliyor (yanıt ekranda);
    // yalnız BAŞKA cihazın değişikliği / öne gelme dinlenir.
    if (!mounted || d.yerel || !context.yoklamaUygun) return;
    final s = _secili;
    final hedef = s == null ? null : d.birlesmeHedefi(s.id);
    await _yukle(sessiz: true);
    if (!mounted) return;
    if (s != null && hedef != null && _secili?.id == s.id && _modal == 0 && !_mesgul && !_odeniyor) {
      final h = _adisyonlar.where((x) => x.id == hedef).firstOrNull;
      context.bildir2('Adisyon birleştirildi',
          h == null ? 'Bu adisyon başka bir adisyona birleştirildi.' : 'Bu adisyon ${h.masaAdi ?? '#$hedef'} adisyonuna birleştirildi. Hedef seçildi.');
      if (h != null) unawaited(_sec(h));
      return;
    }
    if (s != null && d.ilgilendirir(s.id)) unawaited(_canliTazele());
  }

  String? _listeHam;
  String? _posHam;

  Future<void> _yukle({bool sessiz = false}) async {
    // Sürerken gelen istek düşmez: bitince bir kez daha çalışır; eski yanıt
    // yenisinin üstüne yazılmaz (sıra numarası).
    if (_listeYolda) {
      _listeBekleyen = true;
      return;
    }
    _listeYolda = true;
    final no = ++_listeNo;
    try {
      final r = await _api.get('/api/v1/payments/pending-orders', sorgu: {'q': ''});
      final l = (r is Map ? r['orders'] as List? : null) ?? const [];
      final yl = r is Map ? r['odeme_yontemleri'] : null;
      if (!mounted || no != _listeNo) return;
      // AKICILIK (2026-12-16): 5 sn'lik sessiz turların çoğunda liste aynıdır; o zaman
      // bütün kasa ekranı yeniden kurulmaz (süre yazıları için 20 sn'de bir yine çizilir).
      final ham = jsonEncode([l, yl]);
      if (sessiz && ham == _listeHam && !_yukleniyor && DateTime.now().difference(_listeAn) < const Duration(seconds: 20)) return;
      _listeHam = ham;
      setState(() {
        if (yl is List) {
          acikKasaYontemleri = yl.map((e) => '$e').toSet();
          // Seçili yöntem az önce kapatıldıysa seçim bırakılır.
          if (_yontem != null && !acikKasaYontemleri!.contains(_yontem)) _yontem = null;
        }
        _adisyonlar = l.whereType<Map>().map((e) => AdisyonOzet(e.cast<String, dynamic>())).toList();
        _listeAn = DateTime.now();
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() => _yukleniyor = false);
      if (!sessiz) context.bildir2('Adisyonlar yüklenemedi', e.mesaj, hata: true);
    } finally {
      _listeYolda = false;
      if (_listeBekleyen && mounted) {
        _listeBekleyen = false;
        await _yukle(sessiz: true);
      }
    }
  }

  Future<void> _posDurumu({bool sessiz = false}) async {
    try {
      final r = await _api.get('/api/v1/payments/terminal-status');
      if (!mounted || r is! Map) return;
      final ham = jsonEncode(r);
      if (ham == _posHam && _pos != null) return; // değişmediyse yeniden çizme
      _posHam = ham;
      setState(() => _pos = r.cast<String, dynamic>());
    } on ApiHata {
      if (!sessiz && mounted) setState(() => _pos = null);
    }
  }

  Future<void> _kasalariYukle() async {
    try {
      final r = await _api.get('/api/v1/cash/registers');
      final l = ((r is Map ? r['registers'] : null) as List? ?? const []).whereType<Map>().toList();
      final acik = l.where((k) => k['open_session'] != null).firstOrNull;
      if (mounted) setState(() => _kasaId = acik == null ? null : tamSayi(acik['id']));
    } on ApiHata {
      // Kasa yetkisi yoksa sessiz; sunucu oturumu otomatik açar (§4.19).
    }
  }

  Future<void> _yazicilariYukle() async {
    try {
      final r = await _api.get('/api/v1/print/targets');
      if (r is! Map || !mounted) return;
      final d = r['defaults'] is Map ? r['defaults'] as Map : const {};
      setState(() {
        _yazicilar = (r['printers'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _ajanVar = r['agent_online'] == true;
        _yazici = d['cashier'] == null ? null : tamSayi(d['cashier']);
      });
    } on ApiHata {
      // Yazıcı listesi yoksa fiş önizlemeyle kalır.
    }
  }

  /// [sessiz]: arka plan tazelemesi (1.2.35) — hata bildirimi göstermez.
  Future<void> _borclulariYukle({bool sessiz = false}) async {
    if (!mounted) return;
    setState(() => _borcYukleniyor = true);
    try {
      final r = await _api.get('/api/v1/receivables', sorgu: {'per_page': 200});
      final d = r is Map && r['receivables'] is Map ? (r['receivables'] as Map)['data'] : (r is Map ? r['receivables'] : null);
      if (!mounted) return;
      setState(() => _borclular = (d as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList());
    } on ApiHata catch (e) {
      if (mounted && !sessiz) context.bildir2('Şahıslar yüklenemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _borcYukleniyor = false);
    }
  }

  Future<T?> _penceredeyken<T>(Future<T?> Function() f) async {
    _modal++;
    try {
      return await f();
    } finally {
      _modal--;
    }
  }

  /* ═════════════ Adisyon seçimi (§4.1) ═════════════ */

  // KART SIRASI: kalanı kapatmayan kart parçaları (cihazda son ödemede okutulacak) kalandan düşülür.
  int get _siraToplam => _odemeler
      .where((p) => p['kind'] == 'payment' && p['status'] == 'pending' && (p['mali'] is Map) && (p['mali'] as Map)['durum'] == 'sirada')
      .fold<int>(0, (t, p) => t + tamSayi(p['amount_minor']));
  int get _kalan => ((_secili?.kalan ?? 0) - _siraToplam).clamp(0, 1 << 40);
  int get _tutarMinor => paraCoz(_tutar) ?? 0;
  int get _bahsisMinor => _bahsisAcik ? (paraCoz(_bahsis.text) ?? 0) : 0;
  int? get _paraUstu {
    if (_yontem != 'cash' || _verilen.trim().isEmpty) return null;
    final v = paraCoz(_verilen);
    if (v == null) return null;
    return (v - _tutarMinor - _bahsisMinor).clamp(0, 1 << 40);
  }

  bool get _duzenlenebilir => (_detay?.acik ?? false) && _kalan > 0;

  Future<void> _sec(AdisyonOzet a) async {
    setState(() {
      _secili = a;
      _detay = null;
      _detayYasak = false;
      _odemeler = const [];
      _detayEtag = _detayImza = _odemeEtag = null;
      _duzelt = false;
      _secim.temizle();
      _acikKalem.value = null;
      _borclu = null;
      _sadakatUye = null;
      _oyun = null;
    });
    _formuSifirla();
    // Oyun durumu formdan ÖNCE: tahsil tutarı CANLI kalanı göstersin (web ile aynı).
    if (_sureUcretli) await _oyunYukle(a.id);
    await Future.wait([_seciliyiTazele(hataGoster: true), _detayiTazele()]);
    _sadakatUyeTazele();
    _formuSifirla();
  }

  /// Adisyona bağlı sadakat üyesini çeker (künye rozeti için). Eklenti
  /// kapalıysa / üye yoksa sessizce boş kalır; satışı etkilemez.
  Future<void> _sadakatUyeTazele() async {
    final s = _secili;
    if (s == null || !_o.eklenti('loyalty', varsayilan: false)) {
      if (_sadakatUye != null && mounted) setState(() => _sadakatUye = null);
      return;
    }
    try {
      final r = await _api.get('/api/v1/sadakat/adisyon/${s.id}/uye');
      if (!mounted || _secili?.id != s.id) return;
      setState(() => _sadakatUye = (r is Map && r['uye'] is Map) ? (r['uye'] as Map).cast<String, dynamic>() : null);
    } catch (_) {
      if (mounted && _secili?.id == s.id) setState(() => _sadakatUye = null);
    }
  }

  /// Künyedeki SADAKAT şeridi: bağlı üye açıkça görünür (ikon + "SADAKAT
  /// ÜYESİ" etiketi + ad/telefon + damga/puan hapı). Web kasadaki rozetin eşi.
  Widget _sadakatRozeti() {
    final u = _sadakatUye!;
    final ad = (u['ad'] ?? 'Üye').toString();
    final tel = (u['telefon'] ?? '').toString();
    final kartlar = (u['kartlar'] is List) ? (u['kartlar'] as List).whereType<Map>() : const <Map>[];
    final damga = kartlar.isNotEmpty
        ? kartlar.fold<int>(0, (t, k) => t + tamSayi(k['damga']))
        : tamSayi(u['damga']);
    final puan = tamSayi(u['puan_minor']);
    final sag = damga > 0
        ? '$damga damga'
        : puan > 0
            ? '${para(puan)} puan'
            : 'Üye';
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Renk.markaAcik.carp(.55),
        borderRadius: koseYuvarlak,
        border: Border.all(color: Renk.marka.withValues(alpha: .35)),
      ),
      child: Row(children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: Renk.marka, borderRadius: koseYuvarlak),
          child: const Icon(Icons.loyalty_rounded, size: 17, color: Colors.white),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('SADAKAT ÜYESİ', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.marka)),
            Text(tel.isEmpty ? ad : '$ad · $tel',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(999)),
          child: Text(sag, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
      ]),
    );
  }

  Future<void> _seciliyiTazele({bool hataGoster = false, bool canli = false}) async {
    final s = _secili;
    if (s == null) return;
    try {
      final y = await _api.getEtagli('/api/v1/orders/${s.id}/payments', _odemeEtag);
      if (y == null) return; // 304: değişmedi
      final r = y.veri;
      if (!mounted || _secili?.id != s.id || r is! Map) return;
      final oncekiKalan = _kalan;
      setState(() {
        _odemeEtag = y.etag;
        if (r['order'] is Map) _secili = AdisyonOzet((r['order'] as Map).cast<String, dynamic>());
        _odemeler = (r['payments'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      });
      // Kalan değişti ve kasiyer tutara dokunmadıysa tutar kendiliğinden güncellenir.
      if (canli && _kalan != oncekiKalan) _tutariEsitle();
    } on ApiHata catch (e) {
      if (hataGoster && mounted) context.bildir2('Adisyon yüklenemedi', e.mesaj, hata: true);
    }
  }

  /// Canlı güncelleme sonrası: kasiyer tutarı elle yazmadıysa (taze) tutar
  /// kalan/seçime göre yeniden kurulur.
  void _tutariEsitle() {
    if (!mounted || _secili == null || !_taze || _hedef != 'amount') return;
    _tutar = _kalan > 0 ? paraGirdisi(_secim.bos ? _kalan : _seciliTahsil) : '';
    _odemeTetik.tetikle();
  }

  Future<void> _detayiTazele({bool canli = false}) async {
    final s = _secili;
    if (s == null) return;
    if (!(_kalemDuzenler || _ikramEder || _can('orders.view'))) {
      if (!_detayYasak) setState(() => _detayYasak = true);
      return;
    }
    try {
      final y = await _api.getEtagli('/api/v1/orders/${s.id}', _detay == null ? null : _detayEtag);
      if (y == null) return; // 304: değişmedi
      final r = y.veri;
      if (!mounted || _secili?.id != s.id || r is! Map || r['order'] is! Map) return;
      final ham = (r['order'] as Map).cast<String, dynamic>();
      _detayEtag = y.etag;
      // ETag'siz eski sunucu: gövde aynıysa hiçbir şey yeniden çizilmez.
      final imza = jsonEncode(ham);
      if (_detay != null && imza == _detayImza) return;
      _detayImza = imza;
      final yeni = Adisyon(ham);
      final eskiIdler = _detay?.kalemler.map((k) => k.id).toSet();
      setState(() {
        if (canli && eskiIdler != null) {
          final gelen = {for (final k in yeni.aktifKalemler) if (!eskiIdler.contains(k.id)) k.id};
          if (gelen.isNotEmpty) {
            _yeniKalemler = gelen;
            _yeniSayaci?.cancel();
            _yeniSayaci = Timer(const Duration(milliseconds: 2500), () {
              if (mounted) setState(() => _yeniKalemler = const {});
            });
          }
        }
        _detay = yeni;
      });
      // Ödenmiş / çıkarılmış / adedi düşmüş satırların seçimi düşer
      // (kalan seçim satırın ödenmemiş adedine kırpılır).
      final secimDegisti = _secim.ayikla(yeni.aktifKalemler.where(_secilebilir));
      if (_acikKalem.value != null && !yeni.aktifKalemler.any((k) => k.id == _acikKalem.value && _secilebilir(k) && k.adet > 1)) {
        _acikKalem.value = null;
      }
      if (canli) {
        _tutariEsitle();
        if (secimDegisti && mounted) context.bildir2('Adisyon güncellendi', 'Başka bir cihazdaki değişiklik nedeniyle seçiminiz güncellendi.');
      }
    } on ApiHata catch (e) {
      if (mounted && (e.kod == 401 || e.kod == 403)) setState(() => _detayYasak = true);
    }
  }

  void _formuSifirla() {
    if (!mounted) return;
    setState(() {
      _tutar = _kalan > 0 ? paraGirdisi(_kalan) : '';
      _verilen = '';
      _bahsis.clear();
      _yontem = null;
      _digerKip = false;
      _yuvarla = false;
      _hedef = 'amount';
      _taze = true;
    });
  }

  void _secimeDon() => setState(() {
        _secili = null;
        _detay = null;
        _detayEtag = _detayImza = _odemeEtag = null;
        _borclu = null;
        _duzelt = false;
        _secim.temizle();
        _acikKalem.value = null;
        _sonBorcFisi = null;
      });

  /// Kalem/indirim/iskonto değişikliği sonrası (§4.9 afterItemChange).
  /// [yanit]: işlemin döndürdüğü güncel adisyon (`{order}` — kalemleriyle);
  /// varsa ekran ondan kurulur, ödemeler + detay GET'i atılmaz.
  Future<void> _degisimSonrasi({bool liste = true, dynamic yanit}) async {
    if (!_yanittanGuncelle(yanit)) await Future.wait([_seciliyiTazele(), _detayiTazele()]);
    _sadakatUyeTazele();
    if (liste) _yukle(sessiz: true);
    if (mounted) {
      setState(() {
        _tutar = _kalan > 0 ? paraGirdisi(_secim.bos ? _kalan : _seciliTahsil) : '';
        _taze = true;
      });
    }
  }

  /// İşlem yanıtındaki güncel adisyonu (detay biçimi: özet + `items`)
  /// ekrana basar. Kalemsiz / başka adisyona ait / boş yanıtta false döner
  /// (çağıran GET ile tazeler).
  bool _yanittanGuncelle(dynamic r) {
    final s = _seciliHam;
    if (!mounted || s == null || r is! Map || r['order'] is! Map) return false;
    final ham = (r['order'] as Map).cast<String, dynamic>();
    if (tamSayi(ham['id']) != s.id || ham['items'] is! List) return false;
    final yeni = Adisyon(ham);
    final ozet = Map<String, dynamic>.from(ham)
      ..remove('items')
      ..remove('events');
    setState(() {
      _secili = AdisyonOzet({...s.ham, ...ozet});
      _detay = yeni;
      _detayImza = jsonEncode(ham);
    });
    _secim.ayikla(yeni.aktifKalemler.where(_secilebilir));
    if (_acikKalem.value != null && !yeni.aktifKalemler.any((k) => k.id == _acikKalem.value && _secilebilir(k) && k.adet > 1)) {
      _acikKalem.value = null;
    }
    return true;
  }

  /* ═════════════ Numpad (§3) ═════════════ */

  String _hedefMetni(String h) => switch (h) {
        'iskonto' => _borcIskonto,
        'debtTendered' => _borcVerilen,
        'debt' => _borcTutar,
        'tendered' => _verilen,
        _ => _tutar,
      };

  void _hedefYaz(String h, String v) {
    switch (h) {
      case 'iskonto':
        _borcIskonto = v;
      case 'debtTendered':
        _borcVerilen = v;
      case 'debt':
        _borcTutar = v;
      case 'tendered':
        _verilen = v;
      default:
        _tutar = v;
    }
  }

  void _tus(String k) {
    final borc = _hedef == 'debt' || _hedef == 'iskonto' || _hedef == 'debtTendered';
    if (borc ? _borclu == null : _secili == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      final tazeOlur = _hedef == 'amount' || _hedef == 'debt' || _hedef == 'iskonto';
      var m = _hedefMetni(_hedef);
      if (k == 'del') {
        if (tazeOlur && _taze) {
          m = '';
          _taze = false;
        } else if (m.isNotEmpty) {
          m = m.substring(0, m.length - 1);
        }
        _hedefYaz(_hedef, m);
        return;
      }
      if (tazeOlur && _taze) {
        m = '';
        _taze = false;
      }
      if (k == ',') {
        if (!m.contains(',')) m = '${m.isEmpty ? '0' : m},';
      } else {
        final i = m.indexOf(',');
        if (i >= 0 && m.length - i - 1 >= 2) return;
        m = m + k;
      }
      final aday = paraCoz(m) ?? 0;
      if (_hedef == 'amount' && aday > _kalan) m = paraGirdisi(_kalan);
      final bakiye = tamSayi(_borclu?['balance_minor']);
      if ((_hedef == 'debt' || _hedef == 'iskonto') && aday > bakiye) m = paraGirdisi(bakiye);
      _hedefYaz(_hedef, m);
    });
  }

  void _hizliTutar(double oran) => setState(() {
        _tutar = paraGirdisi(oran >= 1 ? _kalan : (_kalan * oran).ceil());
        _hedef = 'amount';
        _taze = true;
      });

  void _tutarYaz(int minor) => setState(() {
        _tutar = paraGirdisi(minor.clamp(0, _kalan));
        _hedef = 'amount';
        _taze = true;
      });

  Future<void> _bolPenceresi() async {
    final pay = await _penceredeyken(() => hesabiBolPenceresi(context, kalan: _kalan, misafir: _detay?.kisi ?? _secili?.kisi));
    if (pay != null) _tutarYaz(pay);
  }

  KeyEventResult _klavye(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    if (_secili == null || _kalan <= 0 || _modal > 0) return KeyEventResult.ignored;
    final birincil = FocusManager.instance.primaryFocus?.context;
    if (birincil != null && birincil.findAncestorWidgetOfExactType<EditableText>() != null) return KeyEventResult.ignored;
    final c = e.character;
    if (c != null && RegExp(r'^[0-9]$').hasMatch(c)) {
      _tus(c);
      return KeyEventResult.handled;
    }
    if (c == ',' || c == '.') {
      _tus(',');
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _tus('del');
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_odemeYetkisi && !_odeniyor) _ode();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /* ═════════════ Tahsilat (§4.2) ═════════════ */

  /* ── Masaüstü sıkı düzen (1.2.20): kasa bilgisayarında (1366×768 …) her şey
     kaydırmadan sığsın. Tablet / telefon düzeni DEĞİŞMEZ. ── */
  static bool get _masaustu =>
      defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux;

  /// Sağ döküm: masaüstünde ekran yüksekliği 1000 px'ten azsa sık satırlar.
  bool get _sikSag {
    final b = MediaQuery.sizeOf(context);
    return _masaustu && b.width >= 1024 && b.height < 1000;
  }

  /// Sol ödeme bölmesinin o anki ölçüsü (_odemeBolmesiIc ayarlar).
  bool _sikSol = false;
  bool _masaustuSol = false;
  double _tusYuksekligi = 54;

  bool get _terminalYontemi => !_digerKip && kasaYontemleri.any((y) => y.$1 == _yontem && y.$4);

  /* "DİĞER" ÖDEME (2026-12-09 işletme kararı, web Cashier.vue ile aynı): mali cihaz/POS sorunu
     varken kasiyer Kart ya da Nakit seçer; ödeme MALİ CİHAZA GÖNDERİLMEDEN anında kaydedilir
     (sunucu `mali_yok`). Raporda normal kart/nakit görünür. Yalnız mali cihaz kurulu işletmede. */
  bool _digerKip = false;
  bool get _digerGoster => context.durum.oturum?.eklenti('muhasebelestirme', varsayilan: false) ?? false;
  List<(String, String, String, bool)> get _yontemler => [
        ...kasadaGorunenYontemler,
        if (_digerGoster) ('diger', _digerKip ? 'Diğer · ${_yontem == 'cash' ? 'Nakit' : 'Kart'}' : 'Diğer', 'diger', false),
      ];
  bool _seciliYontem(String kod) => kod == 'diger' ? _digerKip : (_yontem == kod && !_digerKip);

  Future<void> _yontemBas(String kod) async {
    if (kod != 'diger') {
      setState(() {
        _digerKip = false;
        _yontem = kod;
      });
      return;
    }
    final kart = kasadaGorunenYontemler.any((y) => y.$1 == 'credit_card')
        ? 'credit_card'
        : (kasadaGorunenYontemler.any((y) => y.$1 == 'debit_card') ? 'debit_card' : 'credit_card');
    final secim = await pencereAc<String>(context: context, builder: (_) => const _DigerPenceresi());
    if (!mounted || secim == null) return;
    setState(() {
      _digerKip = true;
      _yontem = secim == 'cash' ? 'cash' : kart;
    });
  }
  bool get _posManuel => (_pos?['simulated'] ?? true) == true || (_pos?['online'] ?? false) != true;

  /// Konsolda tanımlı, etkin manuel kart POS cihazları (sunucu
  /// `terminal-status.manuel_cihazlar`). Alan yoksa / boşsa eski davranış.
  List<Json> get _manuelCihazlar => ((_pos?['manuel_cihazlar'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .where((e) => e['id'] != null)
      .toList();

  /// Kart okutulacak manuel cihaz (yalnız entegre terminal yokken).
  Json? get _posCihazi {
    if (!_posManuel) return null;
    final l = _manuelCihazlar;
    if (l.isEmpty) return null;
    return l.where((c) => tamSayi(c['id']) == _secilenPosCihazi).firstOrNull ?? l.first;
  }

  String get _odemeDugmeMetni {
    if (_digerKip) return 'Diğer · ${_yontem == 'cash' ? 'Nakit' : 'Kart'} ödemesini al';
    if (_terminalYontemi && _posCihazi != null) return 'Kartla ödendi — onayla';
    if (_terminalYontemi) return _posManuel ? 'Manuel onayla (POS bağlı değil)' : 'Terminale gönder';
    return '${yontemAdi(_yontem)} ödemesini al';
  }

  Future<void> _ode() async {
    final s = _secili;
    if (s == null || _odeniyor) return;
    _odeniyor = true; // senkron kilit (§7.3)
    setState(() {});
    try {
      // OYUN: bu ödeme oyunu KAPATIYORSA önce Bitir → taze (nihai) kalan tutara yazılır;
      // tam ödemede süre eksik tahsil edilmez. Seçili büfe kalemi / kısmi tutarda oyun sürer.
      if (_oyunGoster) {
        final secimVar = _seciliKalemler.isNotEmpty;
        final oyunSecili = _oyunSatiri != null && _seciliKalemler.any((x) => x.kalem.id == _oyunSatiri!.id);
        final tamOdeme = !secimVar && _tutarMinor >= (_secili?.kalan ?? 0);
        if (oyunSecili || tamOdeme) {
          await _oyunEylem('bitir');
          if (!mounted) return;
          if (!secimVar) {
            _tutarYaz(_secili?.kalan ?? 0);
          } else {
            _secimDegisti(); // oyun sabitlendi → seçili tutar nihai değerle yazılır
          }
        }
      }
      if (_tutarMinor <= 0 && _serbesttenKapanir) {
        _odeniyor = false;
        await _serbesttenKapat();
        return;
      }
      if (_tutarMinor <= 0) {
        context.bildir2('Tutar geçersiz', 'Pozitif bir tutar girin.', hata: true);
        return;
      }
      if (_yontem == null) {
        context.bildir2('Ödeme yöntemi seçin', 'Nakit, kart veya diğer yöntemlerden birini seçin.', hata: true);
        return;
      }
      final nakit = _yontem == 'cash';
      final govde = <String, dynamic>{
        'method': _yontem,
        'amount_minor': _tutarMinor,
        'tip_minor': _bahsisMinor,
        'tendered_minor': nakit && _verilen.trim().isNotEmpty ? paraCoz(_verilen) : null,
        'note': null,
        'round': _yuvarla,
        'cash_register_id': _kasaId,
        'expected_version': _seciliHam?.surum ?? s.surum,
        // "Diğer": mali cihaza gönderilmez, anında kart/nakit olarak kaydedilir.
        if (_digerKip) 'mali_yok': true,
      };
      // KISMİ ADET (2026-10-27): seçilen her satır {id, qty}; sunucu satırı
      // böler (4× çaydan 2'si ödendi → 2 ödenmiş + 2 açık satır).
      final cihaz = _terminalYontemi ? _posCihazi : null;
      if (cihaz != null) govde['pos_cihaz_id'] = tamSayi(cihaz['id']);
      final secilenler = _seciliKalemler;
      if (secilenler.isNotEmpty) govde['items'] = [for (final x in secilenler) {'id': x.kalem.id, 'qty': x.adet}];
      dynamic r;
      try {
        r = await _api.post('/api/v1/orders/${s.id}/payments', govde, {'Idempotency-Key': _api.yeniIslemKimligi()});
      } on ApiHata catch (e) {
        if (secilenler.isEmpty || !_itemsReddi(e)) rethrow;
        // Eski sunucu `items` alanını tanımıyor: yalnız bütün satırlar
        // seçiliyse eski `item_ids` ile denenir; kısmi adet gönderilemez.
        if (secilenler.any((x) => x.adet < x.kalem.adet)) {
          throw ApiHata(422, 'Sunucu kısmi ödemeyi henüz desteklemiyor. Satırın tamamını seçin ya da tutarı elle girin.');
        }
        govde
          ..remove('items')
          ..['item_ids'] = [for (final x in secilenler) x.kalem.id];
        r = await _api.post('/api/v1/orders/${s.id}/payments', govde, {'Idempotency-Key': _api.yeniIslemKimligi()});
      }
      if (!mounted) return;
      final p = r is Map && r['payment'] is Map ? r['payment'] as Map : const {};
      final durum = '${p['status'] ?? ''}';
      if (durum == 'succeeded') {
        final ust = tamSayi(p['change_minor']);
        context.bildir2('Ödeme alındı', '${p['method_label'] ?? yontemAdi(_yontem)} — ${para(tamSayi(p['amount_minor']))}${ust > 0 ? ' · Para üstü ${para(ust)}' : ''}');
      } else if (durum == 'pending' && (p['mali'] is Map) && (p['mali'] as Map)['durum'] == 'sirada') {
        context.bildir2('Kart sıraya alındı',
            '${para(tamSayi(p['amount_minor']))} — kalan ödenince TEK mali fiş kesilir; her kart cihazda sırayla okutulur.');
      } else if (durum == 'pending' && p['provider'] == 'inpos_gmp3') {
        // MALİ CİHAZ: gelişmiş bekleme penceresi (web kasa ile aynı); sonuç gelince pencere kapanır.
        final sonuc = await maliBeklemeAc(context,
            odemeIdleri: [tamSayi(p['id'])],
            tutarMinor: tamSayi(p['amount_minor']),
            yontem: p['method_label']?.toString(),
            aciklama: _yontem == 'cash' ? 'Mali fiş cihazda basılıyor.' : 'Kartı POS cihazına okutun; gerekirse cihazda onaylayın.');
        if (!mounted) return;
        if (sonuc.sonuc == MaliSonuc.basarili) {
          context.bildir2('Ödeme alındı', 'Mali fiş kesildi — ${para(tamSayi(p['amount_minor']))}');
        }
      } else if (durum == 'pending') {
        context.bildir2('Terminale gönderildi', 'Terminal onayı bekleniyor — gönderim tahsilat DEĞİLDİR; sonucu sorgulayın.');
      } else {
        final pr = r is Map && r['provider_result'] is Map ? r['provider_result'] as Map : const {};
        context.bildir2('Ödeme başarısız', '${pr['message'] ?? 'Sağlayıcı reddetti.'}', hata: true);
      }
      // Sunucu satırları böldü: seçim temizlenir, güncel hali yüklenir.
      _secim.temizle();
      _acikKalem.value = null;
      await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      _yukle(sessiz: true);
      _formuSifirla();
    } on ApiHata catch (e) {
      if (mounted) {
        if (e.kod == 409 || (e.kod == 422 && _cakisma(e))) {
          // Başka bir kasa/garson aynı anda ödeme aldı ya da adisyon değişti.
          context.bildir2('Adisyon değişti',
              '${e.mesaj.isNotEmpty ? '${e.mesaj} ' : ''}Başka bir cihazda işlem yapılmış olabilir; güncel hali yüklendi — seçimi kontrol edip tekrar deneyin.',
              hata: true);
          _secim.temizle();
          _acikKalem.value = null;
          await Future.wait([_seciliyiTazele(), _detayiTazele()]);
          _formuSifirla();
        } else {
          context.bildir2('Ödeme alınamadı', e.mesaj, hata: true);
          _seciliyiTazele();
        }
      }
    } finally {
      _odeniyor = false;
      if (mounted) setState(() {});
    }
  }

  /// 0 ₺ ADİSYONU KAPAT: tüm kalemleri ikram edilmiş (alınacak para
  /// kalmamış) açık adisyon. Ödeme ucu 0 ₺ kabul etmez; sunucu
  /// `sifir-kapat` adisyonu "Ödendi" kapatır, masayı boşaltır. Ödeme gibi
  /// aktif personele atfedilir (PIN gönderilmez); kilit `_odeniyor`.
  Future<void> _sifirKapat() async {
    final s = _secili;
    if (s == null || _odeniyor) return;
    final surum = _surum;
    _odeniyor = true; // senkron kilit: çift dokunuş ikinci istek atmaz
    setState(() {});
    try {
      final r = await _api.post('/api/v1/orders/${s.id}/sifir-kapat', {'expected_version': surum}, {'Idempotency-Key': _api.yeniIslemKimligi()});
      if (!mounted) return;
      context.bildir2('Adisyon kapatıldı', 'Tahsil edilecek tutar yoktu; masa boşaltıldı.');
      _secim.temizle();
      _acikKalem.value = null;
      // Yanıt güncel özeti taşır: ödemeler yeniden sorulmaz, yalnız kalemler.
      final o = r is Map && r['order'] is Map ? (r['order'] as Map).cast<String, dynamic>() : null;
      final simdiki = _seciliHam;
      if (o != null && simdiki != null && simdiki.id == s.id && tamSayi(o['id']) == s.id) {
        setState(() => _secili = AdisyonOzet({...simdiki.ham, ...o}..remove('items')..remove('events')));
        await _detayiTazele();
      } else {
        await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      }
      _yukle(sessiz: true);
      _formuSifirla();
    } on ApiHata catch (e) {
      if (mounted) {
        context.bildir2('Adisyon kapatılamadı', e.mesaj, hata: true);
        await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      }
    } finally {
      _odeniyor = false;
      if (mounted) setState(() {});
    }
  }

  /// OYUN ÜCRETİ satırı (web Cashier ile aynı): süre, açılış + saatlik, canlı tutar,
  /// Durdur / Devam Et / Bitir. Ürün gibi SEÇİLİP ayrı tahsil edilir (seçiliyken ödemede
  /// süre önce bitirilir); tutar canlı ya da kalemde sabit.
  Widget _oyunKalemi(Kalem k) {
    final secilebilir = _secilebilir(k) && !_duzelt;
    final secili = secilebilir && _secim.adet(k.id) > 0;
    final o = _oyun;
    final canli = _oyunGoster;
    final bitti = o?['bitti'] == true || !canli;
    final durdu = o?['durduruldu'] == true;
    final acilis = tamSayi(o?['acilis_minor']);
    final saatlik = tamSayi(o?['saatlik_minor']);
    final (etiket, renk) = bitti
        ? ('BİTTİ', Renk.soluk)
        : durdu
            ? ('DURAKLATILDI', Renk.uyari)
            : ('İŞLİYOR', Renk.marka);
    Widget dugme(String ad, Color yazi, Color zemin, Color? kenar, String eylem) => Expanded(
          child: Material(
            color: zemin,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: kenar == null ? BorderSide.none : BorderSide(color: kenar)),
            child: Dokun(
              borderRadius: BorderRadius.circular(10),
              onTap: _odeniyor || _mesgul ? null : () => _oyunEylem(eylem),
              child: SizedBox(height: 38, child: Center(child: Text(ad, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: yazi)))),
            ),
          ),
        );
    final Widget kutu = k.odendi
        ? Tooltip(message: 'Ödendi', child: SizedBox(width: 32, child: Icon(Icons.check_circle_rounded, size: 22, color: Renk.basari)))
        : secilebilir
            ? SizedBox(
                width: 32,
                height: 40,
                child: Center(
                  child: Container(
                    key: ValueKey('kasa-kutu-${k.id}'),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: secili ? Renk.marka : Renk.yuzey,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: secili ? Renk.marka : Renk.cizgiKoyu, width: 1.5),
                    ),
                    child: secili ? Icon(Icons.check_rounded, size: 16, color: Renk.durumUstu) : null,
                  ),
                ),
              )
            : const SizedBox(width: 4);
    return Material(
      color: secili ? Renk.markaAcik : Renk.markaAcik.withValues(alpha: .45),
      child: Dokun(
        onTap: secilebilir ? () => _kalemKutusu(k) : null,
        child: Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: Renk.markaKenar)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          kutu,
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                Text('1× Oyun Ücreti',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: k.odendi ? Renk.soluk : null,
                        decoration: k.odendi ? TextDecoration.lineThrough : null)),
                if (k.odendi)
                  Text('ÖDENDİ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.basari))
                else
                  Text(etiket, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: renk)),
              ]),
              if (o != null)
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: _oyunSureMetni(_oyunSaniye), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                    TextSpan(text: ' · ${acilis > 0 ? 'açılış ${para(acilis)} + ' : ''}${para(saatlik)}/sa', style: TextStyle(color: Renk.soluk)),
                  ]),
                  style: TextStyle(fontSize: 12.5, color: Renk.ikinci),
                ),
            ]),
          ),
          Text(para(canli ? _oyunCanli : k.tutar),
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: Renk.basari, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
        if (!bitti && !k.odendi && _odemeYetkisi) ...[
          const SizedBox(height: 8),
          Row(children: [
            if (!durdu)
              dugme('Durdur', Renk.uyari, Renk.uyariZemin, Renk.uyariKenar, 'durdur')
            else
              dugme('Devam Et', Renk.basari, Renk.basariZemin, Renk.basariKenar, 'devam'),
            const SizedBox(width: 6),
            dugme('Bitir', Colors.white, Renk.hata, null, 'bitir'),
          ]),
        ],
      ]),
        ),
      ),
    );
  }

  /* ═════════════ Kalem seçimi (§4.4) — adet adet ═════════════ */

  List<Kalem> get _gorunenKalemler => _detay?.aktifKalemler ?? const [];

  /// Parası alınabilecek satır: ikram değil, ödenmemiş, adedi var.
  bool _secilebilir(Kalem k) => !k.ikram && !k.odendi && k.odenmemisAdet > 0;

  /// Seçili satırlar ve seçilen adetleri (adet ≤ satırın ödenmemiş adedi).
  List<({Kalem kalem, int adet})> get _seciliKalemler => [
    for (final k in _gorunenKalemler)
      if (_secilebilir(k) && _secim.adet(k.id) > 0) (kalem: k, adet: _secim.adet(k.id).clamp(1, k.odenmemisAdet)),
  ];

  /// Satırın n adedinin tutarı (satır toplamından orantılı; tamamı = satır toplamı).
  static int _payTutari(Kalem k, int n) => k.payTutari(n);

  // Oyun Ücreti seçiliyse tutarı CANLI değerdir (Bitir'de sabitlenir).
  int get _seciliToplam => _seciliKalemler.fold(
      0, (t, x) => t + (_oyunKalemiMi(x.kalem) && _oyunGoster ? _oyunCanli : _payTutari(x.kalem, x.adet)));
  int get _seciliAdet => _seciliKalemler.fold(0, (t, x) => t + x.adet);

  /* SERBEST ÖDEME (2026-12-29, "Taşımada kısmi ödemeyi aktar"): tutarla alınmış, kaleme
     bağlanmamış para. Ürün seçerek ödemede önce bu düşülür — fazla tahsil olmaz (web eşi). */
  int get _serbest => _secim.bos ? 0 : tamSayi(_secili?.ham['serbest_odeme_minor']);
  int get _serbestDusulen => _serbest < _seciliToplam ? _serbest : _seciliToplam;
  int get _seciliTahsil => (_seciliToplam - _serbestDusulen).clamp(0, _kalan);
  bool get _serbesttenKapanir => _seciliKalemler.isNotEmpty && _seciliToplam > 0 && _serbest >= _seciliToplam;

  Future<void> _serbesttenKapat() async {
    final s = _secili;
    if (s == null || _odeniyor || !_serbesttenKapanir) return;
    final secilenler = _seciliKalemler;
    final tutar = _seciliToplam;
    _odeniyor = true;
    setState(() {});
    try {
      await _api.post('/api/v1/orders/${s.id}/serbest-kapat', {
        'items': [for (final x in secilenler) {'id': x.kalem.id, 'qty': x.adet}],
      }, {'Idempotency-Key': _api.yeniIslemKimligi()});
      if (!mounted) return;
      context.bildir2('Ürünler ödendi işaretlendi', '${para(tutar)} önceden alınan ödemeden karşılandı; yeni tahsilat yapılmadı.');
      _secim.temizle();
      _acikKalem.value = null;
      await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      _yukle(sessiz: true);
      _formuSifirla();
    } on ApiHata catch (e) {
      if (mounted) {
        context.bildir2('İşaretlenemedi', e.mesaj, hata: true);
        await Future.wait([_seciliyiTazele(), _detayiTazele()]);
      }
    } finally {
      _odeniyor = false;
      if (mounted) setState(() {});
    }
  }

  /// Seçim değişince tahsil tutarı canlı güncellenir — yalnız ödeme
  /// bölmesi yeniden çizilir (setState YOK).
  void _secimDegisti() {
    if (_secili == null) return;
    _tutar = paraGirdisi(_secim.bos ? _kalan : _seciliTahsil);
    _hedef = 'amount';
    _taze = true;
    _odemeTetik.tetikle();
  }

  /// Satıra dokunma: tek adetli satır seçilir/bırakılır; çok adetli satır açılır.
  void _kalemDokun(Kalem k) {
    if (_duzelt || !_secilebilir(k)) return;
    HapticFeedback.selectionClick();
    if (k.adet > 1) {
      _acikKalem.value = _acikKalem.value == k.id ? null : k.id;
    } else {
      _secim.satirDegistir(k);
    }
  }

  /// Başlık kutusu: satırın ödenmemiş adetlerinin TAMAMINI seç / bırak
  /// (kısmi seçiliyken tamamlar — web sipariş detayındaki ana kutu gibi).
  void _kalemKutusu(Kalem k) {
    if (_duzelt || !_secilebilir(k)) return;
    HapticFeedback.selectionClick();
    _secim.satirDegistir(k);
  }

  /// "Tutara yaz": elle değiştirilmiş tutarı seçime geri döndürür.
  void _seciminiYaz() => _secimDegisti();

  /// Sunucu `items` alanını tanımadı mı (eski sürüm doğrulaması)?
  bool _itemsReddi(ApiHata e) {
    if (e.kod != 422) return false;
    final hatalar = e.govde?['errors'];
    if (hatalar is Map && hatalar.keys.any((k) => '$k' == 'items' || '$k'.startsWith('items.'))) return true;
    final m = e.mesaj.toLowerCase();
    return m.contains('items') && !m.contains('item_ids');
  }

  /// 422 ama asıl sebep eşzamanlılık mı (satır zaten ödenmiş / sürüm eski)?
  bool _cakisma(ApiHata e) {
    final m = aramaAnahtari(e.mesaj);
    return m.contains('odenmis') || m.contains('zaten') || m.contains('degisti') || m.contains('version') || m.contains('surum');
  }

  /* ═════════════ Adisyon üzerinde işlemler ═════════════ */

  /// [yanittan]: uç güncel adisyonu `{order}` olarak döndürüyor (ikram /
  /// ikram kaldırma); ekran yanıttan güncellenir, ayrıca GET atılmaz.
  Future<bool> _islem(Future<dynamic> Function() f,
      {String? ok, String okMetin = '', String hataBaslik = 'İşlem tamamlanamadı', bool liste = true, bool yanittan = false}) async {
    if (_mesgul) return false;
    setState(() => _mesgul = true);
    try {
      final r = await f();
      if (ok != null && mounted) context.bildir2(ok, okMetin);
      await _degisimSonrasi(liste: liste, yanit: yanittan ? r : null);
      return true;
    } on ApiHata catch (e) {
      if (mounted) context.bildir2(hataBaslik, e.mesaj, hata: true);
      _detayiTazele();
      return false;
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  String get _oyol => '/api/v1/orders/${_secili!.id}';
  /// Bilinen adisyon sürümü; bilinmiyorsa null (sahte 0 gönderilmez).
  int? get _surum => _versiyon(_detay?.ham) ?? _versiyon(_secili?.ham);
  static int? _versiyon(Json? h) => h == null || h['version'] == null ? null : tamSayi(h['version']);

  /// Restoran (kafe dahil) ve self kafe: Düzelt'te adet kutusu (−/+) hiç yok (2026-12-26 kararı).
  bool get _azaltmaYok {
    final tur = _o.isletmeTuru['tur']?.toString() ?? 'restoran';
    return tur == 'restoran' || tur == 'kafe_self';
  }

  /// Hazırlığa gitmiş adedi olan satır (hazırlıksız-serbest olanlar hariç) → silinmez, nedenli iptal.
  bool _iptalGerekir(Kalem k) => k.durum != 'placed' ? !(k.hazirliksiz && k.durum == 'served' && !k.odendi && !k.ikram && !k.iade && tamSayi(k.ham['discount_minor']) == 0) : k.bekleyenAdet < k.adet;

  /// Satır açılıp adet kartları seçildiyse o kadar, yoksa satırın ödenmemiş tamamı.
  int _iptalAdedi(Kalem k) {
    final n = _secim.birimler(k.id).length;
    return (n > 0 ? n : k.adet).clamp(1, k.adet);
  }

  Future<void> _kalemIptal(Kalem k) async {
    final n = _iptalAdedi(k);
    final neden = await _penceredeyken(() => nedenSor(context, tur: 'item_cancel', ust: '$n × ${k.ad}${n < k.adet ? ' · ${k.adet - n} adet adisyonda kalır' : ''}'));
    if (neden == null || !mounted) return;
    await _islem(
      () => _api.post('$_oyol/items/${k.id}/cancel', {'reason': neden, 'expected_version': _surum, if (n < k.adet) 'qty': n}),
      ok: 'Kalem iptal edildi', okMetin: '$n × ${k.ad}', hataBaslik: 'İptal edilemedi',
    );
  }

  /// Adet azaltma yalnız gönderilmemiş adette (ya da ödenmemiş hazırlıksız üründe) — Çamlık/Roka 2026-12-26.
  bool _azaltilabilir(Kalem k) {
    if (k.durum == 'placed') return true;
    if (k.hazirliksiz && k.durum == 'served' && !k.odendi && !k.ikram && !k.iade && tamSayi(k.ham['discount_minor']) == 0) return true;
    return k.bekleyenAdet > 0;
  }

  Future<void> _adet(Kalem k, int yeni) => _islem(
        () => _api.put('$_oyol/items/${k.id}', {'qty': yeni, 'expected_version': _surum}),
        ok: 'Adet güncellendi',
        okMetin: '${k.ad} — $yeni adet',
        hataBaslik: 'Güncellenemedi',
      );

  Future<void> _cikar(Kalem k) async {
    final evet = await _penceredeyken(() => onayla(context, 'Kalemi çıkar', '${k.ad} adisyondan çıkarılacak. Tutar buna göre güncellenir.', onay: 'Kalemi çıkar', tehlikeli: true));
    if (evet != true || !mounted) return;
    await _islem(() => _api.delete('$_oyol/items/${k.id}', {'expected_version': _surum}), ok: 'Kalem çıkarıldı', okMetin: k.ad, hataBaslik: 'Çıkarılamadı');
  }

  /// Düzelt kipindeki "İkram yap": satırın TAMAMI (adet pencerede görünür,
  /// `qty` her zaman açıkça gider). Sürüm pencere açılmadan alınır.
  Future<void> _ikram(Kalem k) async {
    if (k.odendi || k.ikram) return;
    await _ikramOnayi([(kalem: k, adet: k.adet)]);
  }

  /// İKRAM ONAYI (2026-10-30): seçim / adetler pencere açılmadan dondurulur;
  /// "Onaylıyorum" denince [_ikramlariIsle] pencere açıkken çalışır (yükleniyor),
  /// hiçbiri işlenmediyse hata pencerede gösterilir ve güncel sürümle
  /// yeniden denenebilir. "Onaylamıyorum" hiçbir şey göndermez, seçim kalır.
  Future<void> _ikramOnayi(List<({Kalem kalem, int adet})> secim, {bool iade = false}) async {
    if (secim.isEmpty || _mesgul) return;
    var surum = _surum;
    final satirlar = <IkramSatiri>[
      for (final x in secim)
        (
          ad: x.kalem.ad,
          detay: [if (x.kalem.varyant != null) x.kalem.varyant!, ...x.kalem.secenekler].join(' · '),
          adet: x.adet,
          satirAdedi: x.kalem.adet,
          tutar: _payTutari(x.kalem, x.adet),
        ),
    ];
    await _penceredeyken(() => ikramOnayPenceresi(context, satirlar, iade: iade, gonder: (neden) async {
          final h = await _ikramlariIsle(secim, neden, surum, iade: iade);
          // Hata sonrası adisyon yeniden okundu → yeniden denemede güncel sürüm.
          if (h != null) surum = _surum;
          return h;
        }));
  }

  /// web canOrPin('orders.comp'): uygulama her zaman terminal oturumudur;
  /// yetkiyi sunucu işlemi yapan personelde denetler (adisyon ekranı gibi).
  /// Aktif personelin yetkisi yoksa yetkili personelin PIN'i sorulur
  /// (_yetkiliIstek).
  bool get _ikramGorunur => true;

  /// Seçim şeridindeki "İkram et": bir ya da birden çok satır. Tek neden
  /// sorulur; her satır SIRAYLA, seçilen adet kadar (`qty` her zaman açık)
  /// ikram edilir. Seçim, adetler ve sürüm pencere açılmadan alınır —
  /// pencere açıkken gelen bir yenileme seçilenden fazlasını ikram ettiremez.
  Future<void> _seciliIkram({bool iade = false}) async {
    if (_mesgul || !(_detay?.acik ?? false)) return;
    // _seciliKalemler yalnız ücretli satırları verir (ödenmiş / ikram hariç).
    final secim = [
      for (final x in _seciliKalemler)
        if (!x.kalem.odendi && !x.kalem.ikram) (kalem: x.kalem, adet: x.adet.clamp(1, x.kalem.adet)),
    ];
    if (secim.isEmpty) return;
    await _ikramOnayi(secim, iade: iade);
  }

  /// Satırları sırayla ikram eder; her çağrı bir öncekinin döndürdüğü
  /// sürümle gider. Hata olursa durur: kaç satırın işlendiği söylenir,
  /// adisyon yeniden yüklenir, seçim temizlenir. Liste bir kez tazelenir.
  /// Dönüş: null = pencere kapanabilir (işlendi ya da kısmen işlendi, bildirim
  /// verildi); metin = HİÇBİRİ işlenmedi, hata pencerede gösterilir, seçim kalır.
  Future<String?> _ikramlariIsle(List<({Kalem kalem, int adet})> secim, String neden, int? surum, {bool iade = false}) async {
    // İPTAL / İADE (2026-10-30): aynı akış, uç /iade; sunucu ayrı raporlar.
    final uc = iade ? 'iade' : 'comp';
    final ad = iade ? 'İptal / iade' : 'İkram';
    final s = _secili;
    if (s == null || secim.isEmpty) return null;
    if (_mesgul) return 'Başka bir işlem sürüyor; birazdan tekrar deneyin.';
    setState(() => _mesgul = true);
    final yol = '/api/v1/orders/${s.id}';
    final pin = <String, dynamic>{};
    var guncelSurum = surum;
    var islenen = 0;
    dynamic son;
    try {
      for (final x in secim) {
        final k = x.kalem;
        final v = guncelSurum;
        son = await _yetkiliIstek((p) => _api.post('$yol/items/${k.id}/$uc', {'reason': neden, 'expected_version': v, 'qty': x.adet, ...p}), pin);
        islenen++;
        final o = son is Map && son['order'] is Map ? son['order'] as Map : null;
        guncelSurum = o == null ? null : _versiyon(o.cast<String, dynamic>());
      }
      if (!mounted) return null;
      _secim.temizle();
      _acikKalem.value = null;
      context.bildir2('$ad işlendi',
          secim.length == 1
              ? '${secim.single.adet} × ${secim.single.kalem.ad} ${iade ? 'adisyondan düşüldü' : 'ücretsiz'}'
              : '${secim.length} kalem ${iade ? 'adisyondan düşüldü' : 'ücretsiz'}');
      // Seçim temizlenince tahsil tutarı kalan tutara döner.
      await _degisimSonrasi(yanit: son);
      return null;
    } on ApiHata catch (e) {
      if (!mounted) return null;
      if (islenen == 0) {
        // Hiçbiri işlenmedi: pencere açık kalır, seçim korunur, adisyon
        // yeniden okunur (yeniden denemede güncel sürüm gider).
        await _degisimSonrasi();
        return e.kod == 409 ? 'Adisyon başka bir cihazda değişti; güncel hali yüklendi. Kontrol edip tekrar onaylayın.' : e.mesaj;
      }
      _secim.temizle();
      _acikKalem.value = null;
      context.bildir2(
          iade ? 'İptal / iade işlenemedi' : 'İkram edilemedi',
          islenen > 0 ? '${e.mesaj} ($islenen / ${secim.length} kalem ${iade ? 'iade' : 'ikram'} edildi; kalanlar işlenmedi.)' : e.mesaj,
          hata: true);
      await _degisimSonrasi();
      return null;
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _ikramKaldir(Kalem k) {
    final surum = _surum;
    return _islem(() => _yetkiliIstek((p) => _api.delete('$_oyol/items/${k.id}/comp', {'expected_version': surum, ...p}), <String, dynamic>{}),
        ok: k.iade ? 'İade geri alındı' : 'İkram kaldırıldı', okMetin: '${k.ad} yeniden ücretli', hataBaslik: 'İşlenemedi', yanittan: true);
  }

  /// İstek yetki reddiyle dönerse yetkili personelin PIN'i sorulur ve istek
  /// PIN'le BİR KEZ yinelenir (ödeme kaldırma / iade ile aynı personelPinSor).
  /// [pin] çağrılar arasında paylaşılır: toplu ikramda PIN bir kez sorulur.
  Future<dynamic> _yetkiliIstek(Future<dynamic> Function(Map<String, dynamic> pin) f, Map<String, dynamic> pin) async {
    try {
      return await f(pin);
    } on ApiHata catch (e) {
      if (pin.isNotEmpty || !personelYetkiReddi(e) || !mounted) rethrow;
      final p = await _penceredeyken(() => personelPinSor(context));
      if (p == null || !mounted) rethrow;
      pin.addAll(p);
      return await f(pin);
    }
  }

  Future<void> _kalemDegistir(Kalem k) async {
    final kd = context.durum;
    final katalog = KatalogDeposu.ornek.katalog ?? await KatalogDeposu.ornek.yerel(kd) ?? await KatalogDeposu.ornek.yukle(kd);
    final u = k.urunId == null ? null : katalog?.urun(k.urunId!);
    if (!mounted) return;
    if (u == null) {
      // Ürün katalogda yoksa yalnız adet/not değişir.
      final not = await _penceredeyken(() => metinSor(context, baslik: 'Kalemi değiştir — ${k.ad}', ilkDeger: k.not, ipucu: 'Not'));
      if (not == null || !mounted) return;
      await _islem(() => _api.put('$_oyol/items/${k.id}', {'qty': k.adet, 'note': not.isEmpty ? null : not, 'expected_version': _surum}),
          ok: 'Kalem güncellendi', okMetin: k.ad, hataBaslik: 'Güncellenemedi');
      return;
    }
    final s = await _penceredeyken(() => urunSecimiAc(context, u, ilkNot: k.not));
    if (s == null || !mounted) return;
    await _islem(
      () => _api.put('$_oyol/items/${k.id}', {'qty': s.adet, 'note': s.not, 'option_ids': s.secenekler, 'expected_version': _surum}),
      ok: 'Kalem güncellendi',
      okMetin: '${k.ad} — ${s.adet} adet · ${para(s.birimFiyat * s.adet)}',
      hataBaslik: 'Güncellenemedi',
    );
  }

  Future<void> _urunEkle() async {
    final kd = context.durum;
    final katalog = KatalogDeposu.ornek.katalog ?? await KatalogDeposu.ornek.yerel(kd) ?? await KatalogDeposu.ornek.yukle(kd);
    if (!mounted) return;
    if (katalog == null) {
      context.bildir2('Katalog getirilemedi', 'Bağlantıyı kontrol edip tekrar deneyin.', hata: true);
      return;
    }
    final u = await _penceredeyken(() => urunSecPenceresi(context, katalog, kanal: _secili?.kanal ?? 'table'));
    if (u == null || !mounted) return;
    UrunSecimi? s;
    if (u.secimGerekir) {
      s = await _penceredeyken(() => urunSecimiAc(context, u, kanal: _secili?.kanal ?? 'table'));
      if (s == null || !mounted) return;
    }
    final varyant = s?.varyantId ?? (u.varyantlar.isEmpty ? null : u.varyantlar.firstWhere((v) => v.varsayilan, orElse: () => u.varyantlar.first).id);
    final adet = s?.adet ?? u.minAdet;
    await _islem(
      () => _api.post(
        '$_oyol/items',
        {'product_id': u.id, 'variant_id': varyant, 'qty': adet, 'option_ids': s?.secenekler ?? const <int>[], 'note': s?.not, 'expected_version': _surum},
        {'Idempotency-Key': _api.yeniIslemKimligi()},
      ),
      ok: '${u.ad} eklendi',
      okMetin: '$adet adet · ${para((s?.birimFiyat ?? u.gorunenFiyat) * adet)}',
      hataBaslik: 'Eklenemedi',
    );
  }

  Future<void> _indirimDiyalogu() async {
    final s = _secili;
    if (s == null || !_indirimYetkisi) return;
    final d = _detay ?? Adisyon(s.ham);
    final degisti = await _penceredeyken(() => indirimPenceresi(context, d, manuel: _o.manuelIskonto));
    if (degisti == true && mounted) await _degisimSonrasi();
  }

  Future<void> _sadakat() async {
    final s = _secili;
    if (s == null) return;
    final d = _detay ?? Adisyon(s.ham);
    final degisti = await _penceredeyken(() => sadakatPenceresi(context, d));
    if (!mounted) return;
    // Üye bağlama/çözme pencereyi "değişti" döndürmeyebilir; rozet yine de
    // anında güncellensin (adisyondan çıkıp girmeye gerek kalmasın).
    if (degisti == true) {
      await _degisimSonrasi();
    } else {
      _sadakatUyeTazele();
    }
  }

  Future<void> _servisBedeli() async {
    final varMi = tamSayi(_detay?.ham['service_charge_minor'] ?? _secili?.ham['service_charge_minor']) > 0;
    final r = await _penceredeyken(() => servisBedeliPenceresi(context, varMi: varMi));
    if (r == null || !mounted) return;
    if (r.$1 == 'kaldir') {
      await _islem(() => _api.delete('$_oyol/service-charge', {'expected_version': _surum}), ok: 'Servis bedeli kaldırıldı', hataBaslik: 'Uygulanamadı', liste: false);
    } else {
      await _islem(() => _api.post('$_oyol/service-charge', {'type': r.$2, 'value': r.$3, 'reason': 'Servis bedeli'}),
          ok: 'Servis bedeli eklendi', hataBaslik: 'Uygulanamadı', liste: false);
    }
  }

  Future<void> _sipariseGeriGonder() async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    try {
      await _api.post('$_oyol/send-to-service', {'expected_version': _surum});
      if (!mounted) return;
      context.bildir2('Siparişe geri gönderildi', 'Adisyon yeniden serviste; garson devam edebilir.');
      _secimeDon();
      _yukle(sessiz: true);
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Gönderilemedi', e.mesaj.isEmpty ? 'Lütfen tekrar deneyin.' : e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _borcaYaz() async {
    final s = _secili;
    if (s == null) return;
    final ucretli = _gorunenKalemler.where(_secilebilir).toList();
    final secim = _seciliKalemler;
    if (secim.any((x) => x.adet < x.kalem.adet)) {
      context.bildir2('Kısmi adet borca yazılamaz', 'Borca yazmak için satırların tamamını seçin (ya da önce seçili adetlerin ödemesini alın).', hata: true);
      return;
    }
    final seciliUcretli = secim.map((x) => x.kalem).toList();
    final kismi = seciliUcretli.isNotEmpty && seciliUcretli.length < ucretli.length;
    final tutar = seciliUcretli.fold<int>(0, (t, k) => t + k.tutar);
    final r = await _penceredeyken(() => borcaYazPenceresi(
          context,
          baslik: _baslik(s),
          kalan: _kalan,
          kismi: kismi,
          seciliAdet: seciliUcretli.length,
          seciliTutar: tutar,
          mevcutCari: s.ham['receivable_id'] == null ? null : tamSayi(s.ham['receivable_id']),
        ));
    if (r == null || !mounted) return;
    setState(() => _mesgul = true);
    try {
      var cari = r.cariId;
      if (cari == null) {
        final y = await _api.post('/api/v1/receivables', {'name': r.yeniAd, 'phone': r.yeniTelefon});
        cari = y is Map && y['receivable'] is Map ? tamSayi((y['receivable'] as Map)['id']) : null;
      }
      if (cari == null) throw ApiHata(422, 'Şahıs oluşturulamadı.');
      if (kismi) {
        await _api.post('$_oyol/kalemleri-borca-yaz', {'item_ids': seciliUcretli.map((k) => k.id).toList(), 'receivable_id': cari, 'reason': r.neden});
        if (!mounted) return;
        context.bildir2('Seçili kalemler borca yazıldı', '${seciliUcretli.length} kalem · ${para(tutar)} şahsın borcuna aktarıldı; adisyonun kalanı açık.');
        _secim.temizle();
        _borclulariYukle(sessiz: true);
        await _degisimSonrasi();
      } else {
        await _api.post('$_oyol/transfer-to-debt', {'receivable_id': cari, 'reason': r.neden});
        if (!mounted) return;
        context.bildir2('Borca taşındı', '${_baslik(s)} borç hesabına aktarıldı.');
        _secimeDon();
        _yukle(sessiz: true);
        // Borçlar sekmesi anında güncel olsun (1.2.35).
        _borclulariYukle(sessiz: true);
      }
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Borca taşınamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  /* ── indirim / iskonto (§4.6) — tek pencere, HAZIR varsayılan ── */

  Future<void> _indirimKaldir() => _islem(() => _api.delete('$_oyol/discount', {'expected_version': _surum}),
      ok: 'İndirim kaldırıldı', okMetin: 'Tutar yeniden hesaplandı.', hataBaslik: 'İndirim kaldırılamadı');

  Future<void> _iskontoKaldir() => _islem(() => _api.delete('$_oyol/iskonto'), ok: 'İskonto kaldırıldı', okMetin: 'Adisyon eski tutarına döndü.', hataBaslik: 'İskonto kaldırılamadı');

  /* ── ödemeler: sorgula / void / iade / yöntem (§4.11, §4.12) ── */

  Future<void> _sorgula(Json p) async {
    try {
      final r = await _api.post('/api/v1/payments/${p['id']}/query');
      final pr = r is Map && r['provider_result'] is Map ? r['provider_result'] as Map : const {};
      final d = r is Map && r['payment'] is Map ? '${(r['payment'] as Map)['status']}' : '';
      if (!mounted) return;
      if (d == 'succeeded') {
        context.bildir2('Ödeme doğrulandı', 'Sağlayıcı işlemi onayladı.');
      } else if (d == 'failed') {
        context.bildir2('Ödeme reddedilmiş', '${pr['message'] ?? ''}', hata: true);
      } else {
        context.bildir2('Hâlâ bekliyor', '${pr['message'] ?? 'Sağlayıcı işliyor; tekrar deneyin.'}');
      }
      await _degisimSonrasi();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Sorgulanamadı', e.mesaj, hata: true);
    }
  }

  /// MALİ ÖDEMEYİ SONLANDIR (2026-12-08): cihaz yanıt vermedi / sonuç belirsiz / POS'ta iptal edildi
  /// ama ödeme "bekliyor"da kaldı → alınmadı sayılır; adisyon ve raporlar etkilenmez.
  /// 2026-12-09: takılı mali ödeme doğrudan "alınmadı" yapılmaz (cihazda kart çekilmiş olabilir —
  /// Roka masa 14). Ortak bekleme penceresi açılır: sonuç gelirse anında yansır, "İşlemi iptal et"
  /// iptal ister; cihaz sonucu veremiyorsa "Fiş çıktı / Fiş çıkmadı" kararı orada verilir.
  Future<void> _maliSonlandir(Json p) async {
    final id = tamSayi(p['id']);
    final r = await _penceredeyken(() => maliBeklemeAc(context,
        odemeIdleri: [id],
        tutarMinor: tamSayi(p['amount_minor']),
        aciklama: 'Mali cihazdaki işlemin sonucu bekleniyor.'));
    if (!mounted) return;
    if (r?.sonuc == MaliSonuc.basarili) context.bildir2('Ödeme alındı', r!.mesaj != null ? 'Mali fiş: ${r.mesaj}' : 'Mali fiş kesildi.');
    await _degisimSonrasi();
  }

  Future<void> _void(Json p) async {
    final neden = await _penceredeyken(() => odemeyiKaldirPenceresi(context));
    if (neden == null || !mounted) return;
    final pin = await _penceredeyken(() => personelPinSor(context));
    if (pin == null || !mounted) return;
    final ok = await _islem(() => _api.post('/api/v1/payments/${p['id']}/void', {'reason': neden, ...pin}),
        ok: 'Ödeme iptal edildi', okMetin: 'Tahsilat geri alındı; adisyon yeniden açıldı.', hataBaslik: 'İptal edilemedi');
    if (ok) _odenenleriYenile();
  }

  // 1.2.34: kasada iade düğmesi yok (sağ Ödemeler sekmesi kalktı); yeri
  // işletme kararıyla belirlenecek, işlev hazır dursun.
  // ignore: unused_element
  Future<void> _iade(Json p) async {
    final r = await _penceredeyken(() => iadePenceresi(context, p));
    if (r == null || !mounted) return;
    final pin = await _penceredeyken(() => personelPinSor(context));
    if (pin == null || !mounted) return;
    await _islem(() => _api.post('/api/v1/payments/${p['id']}/refund', {'amount_minor': r.tutar, 'reason': r.neden, ...pin}),
        ok: 'İade yapıldı', okMetin: '${para(r.tutar)} iade edildi.', hataBaslik: 'İade edilemedi');
  }

  Future<void> _yontemDegistir(Json p) async {
    final r = await _penceredeyken(() => yontemDegistirPenceresi(context, p));
    if (r == null || !mounted) return;
    final pin = await _penceredeyken(() => personelPinSor(context));
    if (pin == null || !mounted) return;
    final ok = await _islem(() => _api.post('/api/v1/payments/${p['id']}/yontem', {'method': r.yontem, 'reason': r.neden, ...pin}),
        ok: 'Ödeme yöntemi düzeltildi',
        okMetin: '${para(tamSayi(p['amount_minor']))} artık ${yontemAdi(r.yontem)} olarak kayıtlı; raporlar ve kasa güncellendi.',
        hataBaslik: 'Yöntem değiştirilemedi');
    if (ok) _odenenleriYenile();
  }

  /* ═════════════ Fiş (§4.18) ═════════════ */

  String? get _yaziciAdi => _yazici == null ? null : _yazicilar.where((y) => tamSayi(y['id']) == _yazici).map((y) => '${y['name']}').firstOrNull ?? 'seçili';

  String _zaman(DateTime t) =>
      '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year} · ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _oran(Object? v) {
    final d = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return d == d.roundToDouble() ? '%${d.toInt()}' : '%${d.toStringAsFixed(1)}';
  }

  /// Adisyon fişi verisi (hesap / ödeme).
  Json _fisVerisi(String tur) {
    final s = _secili!;
    final d = _detay;
    final h = d?.ham ?? s.ham;
    final hedef = s.masaAdi ?? s.cariAdi ?? s.musteri ?? s.kanalEtiket;
    final etiket = tur == 'bill' ? 'HESAP FİŞİ' : 'ADİSYON FİŞİ';
    final satirlar = <Json>[];
    var cesit = 0;
    var adet = 0;
    // KISMİ TAHSİLAT (1.2.36, web ile aynı): ödenecek kalemler önce,
    // tahsil edilenler ayrı başlık altında "✓ Tahsil edildi" notuyla.
    final aktif = d?.aktifKalemler ?? const <Kalem>[];
    final sirali = [...aktif.where((k) => !k.odendi), ...aktif.where((k) => k.odendi)];
    var tahsilBasligi = false;
    for (final k in sirali) {
      if (k.odendi && !tahsilBasligi) {
        satirlar.add({'name': '— TAHSİL EDİLENLER —', 'amount': ''});
        tahsilBasligi = true;
      }
      cesit++;
      adet += k.adet;
      // Satır LİSTE tutarıyla; adisyon indirimi altta "İndirim" satırında düşülür.
      satirlar.add({'name': '${k.adet}x ${k.ad}${k.varyant != null ? ' (${k.varyant})' : ''}', 'amount': k.iade ? 'İADE' : (k.ikram ? 'İKRAM' : tl(k.listeTutar))});
      if (k.adet > 1 && !k.ikram) satirlar.add({'name': '    ${k.adet} × ${tl(k.birimFiyat)}', 'amount': ''});
      if (k.secenekler.isNotEmpty) satirlar.add({'name': '    ${k.secenekler.join(' · ')}', 'amount': ''});
      if (k.not != null && k.not!.isNotEmpty) satirlar.add({'name': '    » ${k.not}', 'amount': ''});
      if (k.odendi) satirlar.add({'name': '    ✓ Tahsil edildi', 'amount': ''});
    }
    if (cesit > 0) satirlar.add({'name': '$cesit çeşit · $adet adet ürün', 'amount': ''});

    final toplamlar = <Json>[
      {'label': 'Ara toplam', 'value': tl(tamSayi(h['items_total_minor']))},
      if (tamSayi(h['comp_total_minor']) > 0) {'label': 'İkram', 'value': '-${tl(tamSayi(h['comp_total_minor']))}'},
      if (tamSayi(h['iade_total_minor']) > 0) {'label': 'İptal / iade', 'value': '-${tl(tamSayi(h['iade_total_minor']))}'},
      if (tamSayi(h['discount_minor']) > 0) {'label': 'İndirim', 'value': '-${tl(tamSayi(h['discount_minor']))}'},
      if (tamSayi(h['iskonto_minor']) > 0)
        {'label': 'İskonto${h['iskonto_reason'] != null ? ' (${h['iskonto_reason']})' : ''}', 'value': '-${tl(tamSayi(h['iskonto_minor']))}'},
      if (tamSayi(h['service_charge_minor']) > 0) {'label': 'Servis', 'value': tl(tamSayi(h['service_charge_minor']))},
      if (tamSayi(h['rounding_minor']) != 0) {'label': 'Yuvarlama', 'value': tl(tamSayi(h['rounding_minor']))},
      // KISMİ TAHSİLATLI HESAP FİŞİ: tahsil edilen düşülür, büyük satır KALAN.
      if (tur == 'bill' && s.odenen > 0) ...[
        {'label': 'Toplam', 'value': tl(s.toplam)},
        {'label': 'Tahsil edilen', 'value': '-${tl(s.odenen)}'},
        {'label': 'KALAN', 'value': tl(s.kalan), 'big': true},
      ] else
        {'label': 'TOPLAM', 'value': tl(s.toplam), 'big': true},
    ];
    final kdv = (h['vat_by_rate'] as List? ?? const []).whereType<Map>().toList();
    if (kdv.length == 1) {
      toplamlar.add({'label': 'KDV ${_oran(kdv.first['rate'])} (dahil)', 'value': tl(tamSayi(kdv.first['vat_minor']))});
    } else {
      toplamlar.add({'label': 'Toplam KDV (dahil)', 'value': tl(tamSayi(h['vat_total_minor']))});
      for (final v in kdv) {
        toplamlar.add({'label': '  KDV ${_oran(v['rate'])} (dahil)', 'value': tl(tamSayi(v['vat_minor']))});
      }
    }
    if (tur == 'payment') {
      toplamlar.add({'label': 'Ödenen', 'value': tl(s.odenen)});
      if (s.kalan > 0) toplamlar.add({'label': 'Kalan', 'value': tl(s.kalan)});
    }

    // Ödemeler yönteme göre birleşik (§7.13).
    final basarili = _odemeler.where((p) => p['kind'] == 'payment' && p['status'] == 'succeeded').toList();
    final yontemler = <String, ({int tutar, int ust})>{};
    for (final p in basarili) {
      final k = '${p['method_label'] ?? p['method']}';
      final e = yontemler[k];
      yontemler[k] = (tutar: (e?.tutar ?? 0) + tamSayi(p['amount_minor']), ust: (e?.ust ?? 0) + tamSayi(p['change_minor']));
    }
    final odemeler = <Json>[
      for (final e in yontemler.entries) {'label': '${e.key}${e.value.ust > 0 ? ' (para üstü ${tl(e.value.ust)})' : ''}', 'value': tl(e.value.tutar)},
      if (tur == 'payment' && basarili.isNotEmpty) {'label': basarili.length == 1 ? 'Tek işlemde ödendi' : '${basarili.length} işlemde (parçada) ödendi', 'value': ''},
    ];
    final sube = _o.sube ?? '';
    final kisi = d?.kisi ?? s.kisi;
    return {
      'business': _o.isletme,
      'branch': [sube, s.kanalEtiket, if (kisi != null) '$kisi kişi'].where((x) => x.isNotEmpty).join(' · '),
      'kindLabel': etiket,
      'destination': hedef,
      'orderNo': '${s.id}',
      'title': '$hedef · $etiket #${s.id}',
      'time': _zaman(DateTime.now()),
      'lines': satirlar,
      'totals': toplamlar,
      'payments': odemeler,
      // Fişi önizleyen / bastıran kişi (1.2.50): sunucu da basarken ekler, çift yazmaz.
      'footer': [
        if (_o.operatorAd.isNotEmpty) 'Kasiyer: ${_o.operatorAd}',
        ...(tur == 'bill'
          ? ['Bu fiş ön-hesaptır — ödeme kasada alınır.', 'Bu belge bilgi amaçlıdır, mali değeri yoktur.', 'Ön-hesap · #${s.id}']
          : ['Bizi tercih ettiğiniz için teşekkürler', 'Bu belge bilgi amaçlıdır, mali değeri yoktur.', 'Adisyon kapanışı · #${s.id}']),
      ],
    };
  }

  Future<void> _fisGonder(Json fis, {int? siparis, required String baslik}) async {
    if (_yazici == null) {
      await _yaziciSec(uyari: true);
      return;
    }
    try {
      await _api.post('/api/v1/print/receipt', {'printer_id': _yazici, 'order_id': ?siparis, 'title': baslik, 'receipt': fis});
      if (mounted) context.bildir2('Fiş yazıcıya gönderildi', _yaziciAdi ?? '');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Yazıcıya gönderilemedi', e.mesaj, hata: true);
    }
  }

  Future<void> _fisYazdir(String tur) async {
    final s = _secili;
    if (s == null) return;
    await _fisGonder(_fisVerisi(tur), siparis: s.id, baslik: '${tur == 'bill' ? 'Hesap' : 'Ödeme'} fişi #${s.id}');
  }

  Future<void> _fisOnizle(String tur) async {
    final s = _secili;
    if (s == null) return;
    final fis = _fisVerisi(tur);
    final yaz = await _penceredeyken(() => fisOnizle(context, baslik: tur == 'bill' ? 'Hesap fişi önizleme' : 'Ödeme fişi önizleme', fis: fis, yaziciAdi: _yaziciAdi));
    if (yaz == true && mounted) await _fisGonder(fis, siparis: s.id, baslik: '${tur == 'bill' ? 'Hesap' : 'Ödeme'} fişi #${s.id}');
  }

  /// HESAP (1.2.36, web ile aynı): dokununca iki seçenek — önizle / bas.
  Future<void> _hesapMenusu(BuildContext c) async {
    if (_secili == null) return;
    final kutu = c.findRenderObject() as RenderBox;
    final p = kutu.localToGlobal(Offset.zero);
    PopupMenuItem<String> oge(String d, IconData i, String ad) => PopupMenuItem<String>(
          value: d,
          height: 44,
          child: Row(children: [Icon(i, size: 17, color: Renk.yazi), const SizedBox(width: 10), Text(ad, style: const TextStyle(fontSize: 13.5))]),
        );
    final secim = await _penceredeyken(() => showMenu<String>(
          context: context,
          position: RelativeRect.fromLTRB(p.dx, p.dy + kutu.size.height + 4, p.dx + kutu.size.width, 0),
          shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: Renk.cizgi)),
          items: [
            oge('onizle', Icons.preview_outlined, 'Hesap fişini önizle'),
            oge('bas', Icons.print_outlined, 'Hesap fişini bas'),
          ],
        ));
    if (!mounted) return;
    if (secim == 'onizle') _fisOnizle('bill');
    if (secim == 'bas') _fisYazdir('bill');
  }

  Future<void> _yaziciSec({bool uyari = false}) async {
    if (uyari) context.bildir2('Yazıcı seçilmedi', 'Fişin çıkacağı kasa yazıcısını seçin.');
    await _yazicilariYukle();
    if (!mounted) return;
    final r = await _penceredeyken(() => yaziciPenceresi(context, yazicilar: _yazicilar, secili: _yazici, ajanVar: _ajanVar, adisyonVar: _secili != null));
    if (r == null || !mounted) return;
    final yeni = r.yazici == 0 ? null : r.yazici;
    if (yeni != _yazici) {
      try {
        await _api.post('/api/v1/print/targets/default', {'printer_id': yeni, 'station': 'cashier'});
        if (!mounted) return;
        setState(() => _yazici = yeni);
        context.bildir2(yeni == null ? 'Yazıcı seçimi kaldırıldı' : 'Kasa yazıcısı seçildi',
            yeni == null ? 'Fişler için yeniden yazıcı seçmeniz gerekir.' : 'Tüm cihazlarda fişler “$_yaziciAdi” yazıcısına gidecek.');
      } on ApiHata {
        if (mounted) context.bildir2('Kaydedilemedi', 'Seçim sunucuya yazılamadı.', hata: true);
      }
    }
    if (r.deneme) _fisYazdir('bill');
  }

  /* ═════════════ Borç tahsilatı (§4.17) ═════════════ */

  int get _bakiye => tamSayi(_borclu?['balance_minor']);
  int get _borcTutarMinor => paraCoz(_borcTutar) ?? 0;

  Future<void> _borcluSec(Json d) async {
    setState(() {
      _borclu = d;
      _secili = null;
      _detay = null;
      _borcTutar = paraGirdisi(tamSayi(d['balance_minor']));
      _borcYontem = null;
      _borcIskonto = '';
      _borcVerilen = '';
      _sonBorcFisi = null;
      _hedef = 'debt';
      _taze = true;
      _borcSag = 'dokum';
    });
    await _borcluTazele();
  }

  Future<void> _borcluTazele() async {
    final b = _borclu;
    if (b == null) return;
    setState(() => _dokumYukleniyor = true);
    try {
      final r = await Future.wait([
        _api.get('/api/v1/receivables/${b['id']}'),
        _api.get('/api/v1/receivables/${b['id']}/borc-dokumu'),
      ]);
      if (!mounted || _borclu?['id'] != b['id']) return;
      setState(() {
        final a = r[0];
        if (a is Map) {
          if (a['receivable'] is Map) _borclu = (a['receivable'] as Map).cast<String, dynamic>();
          _hareketler = (a['transactions'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        }
        if (r[1] is Map) _dokum = (r[1] as Map).cast<String, dynamic>();
      });
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Şahıs yüklenemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _dokumYukleniyor = false);
    }
  }

  Future<void> _borcTahsil() async {
    final b = _borclu;
    if (b == null || _mesgul) return;
    if (_borcYontem == null) {
      context.bildir2('Ödeme yöntemi seçin', 'Nakit, kart, havale veya diğer yöntemlerden birini seçin.', hata: true);
      return;
    }
    final t = _borcTutarMinor;
    if (t <= 0) {
      context.bildir2('Tutar geçersiz', 'Pozitif bir tutar girin.', hata: true);
      return;
    }
    if (t > _bakiye) {
      context.bildir2('Tutar borcu aşıyor', 'Güncel borç ${para(_bakiye)}.', hata: true);
      return;
    }
    setState(() => _mesgul = true);
    final onceki = _bakiye;
    final dokum = _dokum ?? const <String, dynamic>{};
    final yontem = _borcYontem!;
    try {
      final r = await _api.post('/api/v1/receivables/${b['id']}/collect', {'amount_minor': t, 'method': yontem, 'note': null});
      if (!mounted) return;
      final yeni = r is Map && r['receivable'] is Map ? (r['receivable'] as Map).cast<String, dynamic>() : null;
      final kalan = yeni == null ? onceki - t : tamSayi(yeni['balance_minor']);
      context.bildir2('Borç tahsil edildi', '${b['name']} — ${para(t)} · kalan borç ${para(kalan)}');
      setState(() {
        _sonBorcFisi = (tahsil: t, onceki: onceki, kalan: kalan, yontem: yontem, dokum: dokum);
        if (yeni != null) _borclu = yeni;
        _borcTutar = paraGirdisi(kalan);
        _borcVerilen = '';
        _taze = true;
      });
      _borclulariYukle();
      await _borcluTazele();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Tahsil edilemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _borcIskontoYap() async {
    final b = _borclu;
    final x = paraCoz(_borcIskonto) ?? 0;
    if (b == null || _mesgul) return;
    if (x <= 0 || x > _bakiye) {
      context.bildir2('Tutar geçersiz', 'İskonto 0 ile güncel borç (${para(_bakiye)}) arasında olmalı.', hata: true);
      return;
    }
    setState(() => _mesgul = true);
    try {
      final r = await _api.post('/api/v1/receivables/${b['id']}/iskonto', {'amount_minor': x});
      final yeni = r is Map && r['receivable'] is Map ? (r['receivable'] as Map).cast<String, dynamic>() : null;
      if (!mounted) return;
      context.bildir2('İskonto uygulandı', '${b['name']} — ${para(x)} borçtan düşüldü · kalan borç ${para(yeni == null ? _bakiye - x : tamSayi(yeni['balance_minor']))}');
      setState(() {
        if (yeni != null) _borclu = yeni;
        _borcIskonto = '';
        _borcTutar = paraGirdisi(_bakiye);
        _hedef = 'debt';
        _taze = true;
      });
      _borclulariYukle();
      await _borcluTazele();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('İskonto uygulanamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _borcIskontoGeriAl(int tid, int tutar, {required bool degistir}) async {
    final b = _borclu;
    if (b == null) return;
    final evet = await _penceredeyken(() => onayla(
          context,
          degistir ? 'İskontoyu değiştir' : 'İskontoyu kaldır',
          '${para(tutar)} iskonto kaldırılacak; ${b['name']} borcu ${para(_bakiye + tutar)} olacak.${degistir ? ' Ardından yeni tutarı iskonto kutusuna yazıp "İndir"e basın.' : ''}',
          onay: degistir ? 'Kaldır ve değiştir' : 'Kaldır',
          tehlikeli: !degistir,
        ));
    if (evet != true || !mounted) return;
    try {
      final r = await _api.post('/api/v1/receivables/${b['id']}/iskonto/$tid/geri-al');
      final yeni = r is Map && r['receivable'] is Map ? (r['receivable'] as Map).cast<String, dynamic>() : null;
      if (!mounted) return;
      context.bildir2('İskonto kaldırıldı', '${b['name']} — ${para(tutar)} borca eklendi · borç ${para(yeni == null ? _bakiye + tutar : tamSayi(yeni['balance_minor']))}');
      setState(() {
        if (yeni != null) _borclu = yeni;
        if (degistir) {
          _borcIskonto = paraGirdisi(tutar);
          _hedef = 'iskonto';
        }
      });
      _borclulariYukle();
      await _borcluTazele();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('İskonto kaldırılamadı', e.mesaj, hata: true);
    }
  }

  Json _borcFisVerisi() {
    final f = _sonBorcFisi!;
    final b = _borclu!;
    final ad = '${b['name']}';
    final siparisler = (f.dokum['orders'] as List? ?? const []).whereType<Map>().toList();
    final yAd = switch (f.yontem) { 'cash' => 'Nakit', 'card' => 'Kart', 'transfer' => 'Havale/EFT', _ => 'Diğer' };
    final kdv = tamSayi(f.dokum['vat_total_minor']);
    return {
      'business': _o.isletme,
      'branch': [_o.sube ?? '', 'Şahıs borç tahsilatı'].where((x) => x.isNotEmpty).join(' · '),
      'kindLabel': 'BORÇ TAHSİLAT FİŞİ',
      'destination': ad,
      'orderNo': 'Şahıs #${b['id']}',
      'title': '$ad · BORÇ TAHSİLAT FİŞİ',
      'time': _zaman(DateTime.now()),
      'lines': [
        for (final o in siparisler)
          {
            'name': [
              'Adisyon #${o['order_id']}',
              if (o['table'] != null) '${o['table']}',
              if (tamSayi(o['iskonto_minor']) > 0) 'iskonto −${tl(tamSayi(o['iskonto_minor']))}',
              if (tamSayi(o['discount_minor']) > 0) 'indirim −${tl(tamSayi(o['discount_minor']))}',
              if (tamSayi(o['borc_iskonto_minor']) > 0) 'borç iskontosu −${tl(tamSayi(o['borc_iskonto_minor']))}',
            ].join(' · '),
            'amount': tl(tamSayi(o['remaining_minor'])),
          },
      ],
      'totals': [
        {'label': 'Önceki borç', 'value': tl(f.onceki)},
        {'label': 'TAHSİL EDİLEN', 'value': tl(f.tahsil), 'big': true},
        {'label': 'Kalan borç', 'value': tl(f.kalan)},
        if (kdv > 0) {'label': 'Toplam KDV (dahil)', 'value': tl(kdv)},
      ],
      'payments': [
        {'label': yAd, 'value': tl(f.tahsil)},
      ],
      'footer': ['Bizi tercih ettiğiniz için teşekkürler', 'Bu belge bilgi amaçlıdır, mali değeri yoktur.', 'Borç tahsilatı · Şahıs #${b['id']}'],
    };
  }

  Future<void> _borcFisi({bool onizle = false}) async {
    if (_sonBorcFisi == null || _borclu == null) return;
    final fis = _borcFisVerisi();
    final baslik = 'Borç tahsilat fişi · ${_borclu!['name']}';
    if (onizle) {
      final yaz = await _penceredeyken(() => fisOnizle(context, baslik: 'Tahsilat fişi önizleme', fis: fis, yaziciAdi: _yaziciAdi));
      if (yaz != true) return;
    }
    if (mounted) await _fisGonder(fis, baslik: baslik);
  }

  /* ═════════════ Bugün ödenenler (§4.14) ═════════════ */

  Future<void> _kilidiAc() async {
    final pin = await _penceredeyken(() => personelPinSor(context));
    if (pin == null || !mounted) return;
    try {
      final r = await _api.post('/api/v1/kasa/bugun-odenenler/kilit', pin);
      if (r is! Map || !mounted) return;
      final bitis = DateTime.tryParse('${r['bitis']}');
      setState(() {
        _kilit = '${r['anahtar']}';
        _kilitHata = null;
      });
      _kilitSayaci?.cancel();
      _kilitSayaci = Timer(bitis == null ? const Duration(minutes: 15) : bitis.difference(DateTime.now()), () {
        if (mounted) setState(() => _kilitle('Süre doldu; güvenlik için yeniden şifre isteniyor.'));
      });
      _odenenleriYenile();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _kilitHata = e.kod == 403 ? 'Bu bölüm kasa yönetimine açıktır.' : e.mesaj);
    }
  }

  void _kilitle([String? hata]) {
    _kilit = null;
    _odenenler = null;
    _kilitHata = hata;
    _kilitSayaci?.cancel();
  }

  Future<void> _odenenleriYenile({bool sessiz = false}) async {
    final k = _kilit;
    if (k == null) return;
    try {
      final r = await _api.get('/api/v1/kasa/bugun-odenenler', sorgu: {'kilit': k});
      if (mounted && r is Map) setState(() => _odenenler = r.cast<String, dynamic>());
    } on ApiHata catch (e) {
      if (!mounted) return;
      if (e.kod == 423) {
        setState(() => _kilitle('Süre doldu; yeniden şifre girin.'));
      } else {
        if (!sessiz) context.bildir2('Liste yüklenemedi', e.mesaj, hata: true);
      }
    } catch (_) {
      if (!sessiz) rethrow;
    }
  }

  /* ═════════════ Görünüm ═════════════ */

  String _baslik(AdisyonOzet a) {
    final t = a.masaAdi ?? a.cariAdi ?? a.musteri ?? a.kanalEtiket;
    return a.bagliMasalar.isEmpty ? t : [t, ...a.bagliMasalar].join(' + ');
  }

  String _sure(String? iso) {
    if (iso == null) return '—';
    final dk = gecenDakika(iso, saatFarki: _o.saatFarki);
    return dk >= 1440 ? sureMetni(dk) : (dk < 60 ? '$dk dk' : '${dk ~/ 60} sa ${dk % 60} dk');
  }

  _KartDurum _kartDurum(AdisyonOzet a) {
    if (a.odenen > 0 && a.kalan <= 0) return _KartDurum.odendi;
    if (a.odenen > 0) return _KartDurum.kismi;
    if (a.durum == 'bill_requested') return _KartDurum.hesap;
    return _KartDurum.acik;
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final genis = g >= 1024;
    final tahsilat = _sekme == 'debts' ? _borclu != null : _secili != null;
    _musteriPlanla();

    Widget govde;
    if (!tahsilat) {
      govde = _secimKipi(g);
    } else {
      final dokum = _borclu != null ? _borcDokumu() : _adisyonDokumu(genis);
      // Ödeme bölmesi seçimden gelen tutarla kendi başına yenilenir.
      final odeme = _borclu != null
          ? _borcOdemeBolmesi(g)
          : RepaintBoundary(child: ListenableBuilder(listenable: _odemeTetik, builder: (_, _) => _odemeBolmesi(g)));
      if (genis) {
        // Masaüstü (1.2.34): sağ döküm genişliğin ~%34'ü (440–560 px; önce
        // %40 / 640) — tahsilat bölmesine daha çok yer. Tablet eski sabit genişlikte.
        final sag = _masaustu ? (g * .34).clamp(440.0, 560.0) : (g >= 1536 ? 440.0 : 380.0);
        govde = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: odeme),
          Container(width: 1, color: Renk.cizgi),
          SizedBox(width: sag, child: dokum),
        ]);
      } else if (g < 700) {
        govde = Column(children: [
          ListenableBuilder(listenable: Listenable.merge([_odemeTetik, _secim]), builder: (_, _) => _telefonKasaSekme()),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(10), children: [
              _kart(_tlOdeme ? odeme : dokum),
            ]),
          ),
          if (_borclu == null && _secili != null && _kalan > 0) ListenableBuilder(listenable: _odemeTetik, builder: (_, _) => _mobilOdemeCubugu()),
        ]);
      } else {
        govde = Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(12), children: [
              _kart(dokum),
              const SizedBox(height: 12),
              _kart(odeme),
            ]),
          ),
          if (_borclu == null && _secili != null && _kalan > 0) ListenableBuilder(listenable: _odemeTetik, builder: (_, _) => _mobilOdemeCubugu()),
        ]);
      }
    }

    return Focus(
      focusNode: _odak,
      autofocus: true,
      onKeyEvent: _klavye,
      child: ColoredBox(
        color: Renk.yuzey,
        // 2026-12-09: köşedeki "Mali fişi kesilmemiş satış" kartı kaldırıldı → Tümü › Muhasebeleştirme.
        child: govde,
      ),
    );
  }

  Widget _kart(Widget c) => Container(
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
        clipBehavior: Clip.antiAlias,
        child: c,
      );

  /// Telefon kasa sekmesi: Adisyon (seçim) | Ödeme al (kalan ya da seçilen tutar).
  Widget _telefonKasaSekme() {
    final secimVar = _borclu == null && !_secim.bos;
    Widget dugme(bool on, VoidCallback bas, IconData ikon, String yazi, String? ek) {
      final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
      final renk = on ? Colors.white : Renk.ikinci;
      return Material(
        color: on ? Renk.marka : Renk.yuzey,
        shape: sekil,
        child: Dokun(
          customBorder: sekil,
          onTap: bas,
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(ikon, size: 17, color: renk),
              const SizedBox(width: 6),
              Text(yazi, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: renk)),
              if (ek != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(ek, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: renk)),
                ),
              ],
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Renk.zemin, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Expanded(
          flex: 10,
          child: dugme(!_tlOdeme, () => setState(() => _tlOdeme = false), Icons.receipt_long_outlined, 'Adisyon',
              secimVar ? '${_seciliKalemler.length} seçili' : null),
        ),
        const SizedBox(width: 6),
        Expanded(
          flex: 13,
          child: dugme(_tlOdeme, () => setState(() => _tlOdeme = true), Icons.payments_outlined, 'Ödeme al',
              _borclu != null ? null : (secimVar && _serbesttenKapanir ? 'önceden ödendi' : para(secimVar ? _seciliTahsil : _kalan))),
        ),
      ]),
    );
  }

  /* ── §1.3 seçim kipi ── */

  Widget _secimKipi(double g) {
    final borcluListe = _gorunenBorclular;
    Widget sekme(String k, IconData ikon, String ad, {int? sayi, bool kilit = false}) => Expanded(
          child: Dokun(
            onTap: () {
              setState(() => _sekme = k);
              // Sekmeye her girişte taze liste (önce yalnız boşken yükleniyordu).
              if (k == 'debts') _borclulariYukle(sessiz: _borclular.isNotEmpty);
              if (k == 'paid' && _kilit != null) _odenenleriYenile(sessiz: true);
            },
            child: Container(
              height: 48,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _sekme == k ? Renk.yazi : Renk.cizgi, width: _sekme == k ? 2 : 1))),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 18, color: _sekme == k ? Renk.marka : Renk.ikinci),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(ad,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _sekme == k ? Renk.marka : Renk.yazi)),
                ),
                if (sayi != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: Renk.ic, borderRadius: koseYuvarlak),
                    child: Text('$sayi', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Renk.yazi)),
                  ),
                ],
                if (kilit) Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.lock_outline_rounded, size: 13, color: Renk.soluk)),
              ]),
            ),
          ),
        );

    final Widget icerik = switch (_sekme) {
      'debts' => _borclarSekmesi(g, borcluListe),
      'paid' => _odenenlerSekmesi(g),
      _ => _adisyonlarSekmesi(g),
    };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        sekme('orders', Icons.content_paste_rounded, 'Adisyonlar', sayi: _adisyonlar.length),
        sekme('debts', Icons.inbox_outlined, 'Borçlar', sayi: _borclular.isEmpty ? null : borcluListe.length),
        sekme('paid', Icons.check_circle_outline_rounded, 'Bugün ödenenler', kilit: true),
      ]),
      Expanded(child: icerik),
    ]);
  }

  int _sutun(double g) => g >= 1536 ? 7 : (g >= 1280 ? 6 : (g >= 1024 ? 5 : (g >= 768 ? 4 : (g >= 640 ? 3 : 2))));

  Widget _izgara(double g, List<Widget> kartlar, {double ek = 0}) => GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _sutun(g),
          mainAxisSpacing: g >= 640 ? 10 : 8,
          crossAxisSpacing: g >= 640 ? 10 : 8,
          mainAxisExtent: (g >= 480 ? 216 : 286) + ek,
        ),
        itemCount: kartlar.length,
        itemBuilder: (_, i) => kartlar[i],
      );

  Widget _bos(IconData ikon, String baslik, String aciklama) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(ikon, size: 36, color: Renk.soluk),
            const SizedBox(height: 8),
            Text(baslik, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(aciklama, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.ikinci)),
          ]),
        ),
      );

  Widget _adisyonlarSekmesi(double g) {
    if (_yukleniyor) return Center(child: Text('Yükleniyor…', style: TextStyle(color: Renk.ikinci)));
    if (_adisyonlar.isEmpty) return _bos(Icons.check_circle_outline_rounded, 'Bekleyen adisyon yok', 'Açık ve ödenmemiş adisyonlar burada listelenir.');
    final toplam = _adisyonlar.fold<int>(0, (t, a) => t + _kartKalan(a));
    final kismi = _adisyonlar.where((a) => a.odenen > 0 && a.kalan > 0).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '${_adisyonlar.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' adisyon · bekleyen '),
            TextSpan(text: para(toplam), style: TextStyle(fontWeight: FontWeight.w700, color: Renk.hata)),
            if (kismi > 0) TextSpan(text: ' · $kismi kısmi ödendi', style: TextStyle(color: Renk.uyari)),
          ]),
          style: TextStyle(fontSize: 13, color: Renk.ikinci),
        ),
      ),
      Expanded(child: _izgara(g, [for (final a in _adisyonlar) _adisyonKarti(a, g)])),
    ]);
  }

  Widget _adisyonKarti(AdisyonOzet a, double g) {
    final d = _kartDurum(a);
    final (govde, kenar, hap, vurgu, etiket) = switch (d) {
      _KartDurum.acik => (Renk.hataZemin, Renk.hataKenar, Renk.hata, Renk.hata, 'Açık adisyon'),
      _KartDurum.kismi => (Renk.uyariZemin, Renk.uyariKenar, Renk.uyari, Renk.uyari, 'Kısmi ödendi'),
      _KartDurum.odendi => (Renk.basariZemin, Renk.basari.withValues(alpha: .55), Renk.basari, Renk.basari, 'Ödendi'),
      _KartDurum.hesap => (Renk.markaAcik.carp(.4), Renk.marka.withValues(alpha: .55), Renk.marka, Renk.marka, 'Hesap istendi'),
    };
    final baslik = _baslik(a);
    final borc = a.ham['receivable_id'] != null ? tamSayi(a.ham['receivable_balance_minor']) : 0;
    final ciz = Container(height: 1, color: kenar.withValues(alpha: .6));
    final tutar = Column(children: [
      Text('Adisyon', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(TextSpan(children: [
          TextSpan(text: '₺', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: vurgu)),
          TextSpan(text: para(_kartKalan(a), simge: false), style: TextStyle(fontSize: g >= 1280 ? 17 : 16, fontWeight: FontWeight.w800, color: vurgu)),
        ])),
      ),
    ]);
    // OYUN: kartta gerçek oyun sayacı (durdurma/mola dahil); yoksa masa süresi.
    final oyunKart = a.oyun?['basladi'] == true ? a.oyun : null;
    final oyunDurdu = oyunKart?['durduruldu'] == true;
    final sure = Column(children: [
      Text(oyunKart != null ? (oyunDurdu ? 'Duraklatıldı' : 'Oyun süre') : 'Masa Süre',
          style: TextStyle(fontSize: 12, color: oyunDurdu ? Renk.uyari : Renk.ikinci)),
      Text(oyunKart != null ? _oyunSureMetni(_canliSaniye(oyunKart, _listeAn)) : _sure(a.ham['created_at']?.toString()),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: oyunDurdu ? Renk.uyari : null, fontFeatures: const [FontFeature.tabularFigures()])),
    ]);
    // SON SİPARİŞ (1.2.51): son ürün eklenmesinden beri geçen süre (sunucu son_siparis_at).
    final sonIso = a.ham['son_siparis_at']?.toString();
    final sonSiparis = sonIso == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(TextSpan(children: [
                const TextSpan(text: 'Son sipariş · '),
                TextSpan(text: _sure(sonIso), style: const TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: ' önce'),
              ]), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.uyari)),
            ),
          );
    return Semantics(
      label: '$baslik — ${para(_kartKalan(a), simge: false)} lira · $etiket',
      button: true,
      child: Material(
        color: govde,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: kenar)),
        elevation: 1,
        shadowColor: const Color(0x140F172A),
        child: Dokun(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _sec(a),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: Column(children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: hap, shape: BoxShape.circle),
                  child: Icon(kasaSimge(a.ham['channel_icon']?.toString()), size: 16, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: g >= 640 ? 13 : 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(etiket.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: vurgu, letterSpacing: .3)),
              ]),
            ),
            ciz,
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (g >= 480)
                  Row(children: [Expanded(child: tutar), Expanded(child: sure)])
                else ...[
                  tutar,
                  const SizedBox(height: 4),
                  sure,
                ],
                ?sonSiparis,
                if (borc > 0)
                  Tooltip(
                    message: '${a.cariAdi ?? 'Şahıs'} — defterdeki açık borcu',
                    child: Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.uyariKenar)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.account_balance_wallet_outlined, size: 11, color: Renk.uyari),
                        const SizedBox(width: 3),
                        Text('Borç ${para(borc)}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Renk.uyari)),
                      ]),
                    ),
                  ),
              ]),
            ),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: ciz),
            SizedBox(
              height: 30,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (a.kalemSayisi > 0) ...[
                  Icon(Icons.restaurant_rounded, size: 12, color: Renk.soluk),
                  const SizedBox(width: 3),
                  Text('${a.kalemSayisi}', style: TextStyle(fontSize: 11, color: Renk.ikinci)),
                ],
                if (d == _KartDurum.kismi) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.account_balance_wallet_outlined, size: 12, color: Renk.uyari),
                  const SizedBox(width: 3),
                  Text('${para(a.odenen)} alındı', style: TextStyle(fontSize: 11, color: Renk.uyari)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  List<Json> get _gorunenBorclular {
    final n = _borcArama.toLowerCase();
    return _borclular.where((d) {
      if (tamSayi(d['balance_minor']) <= 0) return false;
      if (n.isEmpty) return true;
      return '${d['name'] ?? ''} ${d['phone'] ?? ''}'.toLowerCase().contains(n);
    }).toList();
  }

  Widget _borclarSekmesi(double g, List<Json> liste) {
    final enYuksek = liste.fold<int>(0, (m, d) => tamSayi(d['balance_minor']) > m ? tamSayi(d['balance_minor']) : m);
    final toplam = liste.fold<int>(0, (t, d) => t + tamSayi(d['balance_minor']));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          decoration: const InputDecoration(hintText: 'Şahıs adı veya telefon…', prefixIcon: Icon(Icons.search_rounded, size: 18)),
          onChanged: (v) => setState(() => _borcArama = v.trim()),
        ),
      ),
      // Web kasayla aynı (1.2.34): gri kutuda toplam borç.
      if (liste.isNotEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: koseYuvarlak),
          child: Row(children: [
            Text('Toplam borç', style: TextStyle(fontSize: 13.5, color: Renk.ikinci)),
            const Spacer(),
            Text(para(toplam), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.hata, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
      Expanded(
        child: _borcYukleniyor && _borclular.isEmpty
            ? Center(child: Text('Şahıslar yükleniyor…', style: TextStyle(color: Renk.ikinci)))
            : liste.isEmpty
                ? _bos(Icons.check_circle_outline_rounded, 'Borçlu şahıs yok', 'Adisyon borca taşındığında ya da elle şahıs eklendiğinde burada listelenir.')
                : _izgara(g, [for (final d in liste) _borcluKarti(d, enYuksek)], ek: 24),
      ),
    ]);
  }

  Widget _borcluKarti(Json d, int enYuksek) {
    final bakiye = tamSayi(d['balance_minor']);
    final ad = '${d['name'] ?? ''}';
    final harf = ad.isEmpty ? '?' : ad.characters.first.replaceAll('i', 'İ').toUpperCase();
    final Widget? rozet = bakiye == enYuksek && bakiye > 0
        ? Tooltip(message: 'Listedeki en yüksek borç', child: Rozet('En yüksek borç', renk: Renk.hata, dolu: true, ikon: Icons.warning_amber_rounded))
        : bakiye >= 1000000
            ? Tooltip(message: 'Borcu ₺10.000,00 üzerinde', child: Rozet('Yüksek borç', renk: Renk.uyari, ikon: Icons.error_outline_rounded))
            : null;
    final son = d['last_payment_at']?.toString();
    final adisyon = tamSayi(d['open_debt_orders_count']);
    // Web kasadaki şahıs kartının birebir düzeni (1.2.34): ortalı madalyon + ad
    // + rozet + "BORÇLU" · ortada turuncu borç etiketi · altta son ödeme ve telefon.
    return Material(
      color: Renk.markaAcik.carp(.3),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: Renk.marka.withValues(alpha: .45))),
      child: Dokun(
        key: ValueKey('borclu-${d['id']}'),
        onTap: () => _borcluSec(d),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
            child: Column(children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Renk.marka, shape: BoxShape.circle),
                child: Text(harf, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 4),
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              if (rozet != null) Padding(padding: const EdgeInsets.only(top: 3), child: rozet),
              const SizedBox(height: 2),
              Text('BORÇLU', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Renk.ikinci, letterSpacing: .4)),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Rozet('Borç ${para(bakiye)}', renk: Renk.uyari, ikon: Icons.account_balance_wallet_outlined),
                ),
                if (adisyon > 0) ...[
                  const SizedBox(height: 5),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.receipt_long_outlined, size: 12, color: Renk.soluk),
                    const SizedBox(width: 3),
                    Text('$adisyon adisyon', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Renk.ikinci)),
                  ]),
                ],
              ]),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 3, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.schedule_rounded, size: 12, color: Renk.soluk),
                const SizedBox(width: 3),
                Text(son == null ? 'ödeme yok' : '${_gunAy(son)} ${saatMetni(son)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Renk.ikinci)),
              ]),
              if (d['phone'] != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.phone_outlined, size: 12, color: Renk.soluk),
                  const SizedBox(width: 3),
                  Text('${d['phone']}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Renk.ikinci)),
                ]),
            ]),
          ),
        ]),
      ),
    );
  }

  static const _aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];

  String _gunAy(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    return t == null ? '' : '${t.day} ${_aylar[t.month - 1]}';
  }

  String _tarihSaat(String? iso) {
    final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    return t == null ? '' : '${t.day} ${_aylar[t.month - 1]} ${t.year} · ${saatMetni(iso)}';
  }

  Widget _odenenlerSekmesi(double g) {
    // Web: yetkisiz ve terminal değilse kapalı; uygulama her zaman terminal
    // olduğundan PIN formu gösterilir (yetkiyi PIN sahibinde sunucu denetler).
    final o = _odenenler;
    if (_kilit == null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: Renk.uyariZemin, shape: BoxShape.circle),
                child: Icon(Icons.lock_outline_rounded, color: Renk.uyari, size: 26),
              ),
              const SizedBox(height: 10),
              const Text('Bugün ödenenler', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text("Kasa yönetimi yetkisi olan personelin PIN'i gerekir.", textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.ikinci)),
              if (_kilitHata != null) ...[
                const SizedBox(height: 8),
                Text(_kilitHata!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.hata)),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(onPressed: _kilidiAc, icon: const Icon(Icons.lock_open_rounded, size: 16), label: const Text('PIN ile aç')),
            ]),
          ),
        ),
      );
    }
    if (o == null) return Center(child: Text('Yükleniyor…', style: TextStyle(color: Renk.ikinci)));
    final satirlar = (o['rows'] as List? ?? const []).whereType<Map>().toList();
    final yontemler = (o['yontemler'] as List? ?? const []).whereType<Map>().toList();
    final aralik = o['range'] is Map ? (o['range'] as Map).cast<String, dynamic>() : <String, dynamic>{};
    final basAn = aralik['baslangic_at']?.toString();
    final toplam = tamSayi(o['toplam_minor']);
    final odemeAdet = tamSayi(o['odeme_adet']);
    // 1.2.48: web "Bugün ödenenler" v3 tasarımı — renkli özet kutuları +
    // ayrıntılı kartlar; özet de kartlarla birlikte kayar (telefonda yer açılır).
    final sutun = g >= 1280 ? 4 : (g >= 900 ? 3 : (g >= 560 ? 2 : 1));
    final aralikP = g >= 640 ? 10.0 : 8.0;
    final ozetSutun = g >= 900 ? 4 : (g >= 420 ? 2 : 1);
    final kutular = <Widget>[
      _odenenOzetKutusu(Icons.payments_outlined, 'Toplam tahsilat', para(toplam),
          '${o['adisyon_adet'] ?? satirlar.length} adisyon · $odemeAdet ödeme', Renk.marka, Renk.markaAcik, Renk.markaKenar, null),
      for (final y in yontemler)
        () {
          final r = _yontemRenk('${y['label']}');
          final tutar = tamSayi(y['amount_minor']);
          return _odenenOzetKutusu(_yontemIkonu('${y['label']}'), '${y['label']}', para(tutar),
              '${tamSayi(y['count'])} ödeme · %${toplam > 0 ? (tutar * 100 / toplam).round() : 0}', r.$1, r.$2, r.$3, toplam > 0 ? tutar / toplam : 0);
        }(),
    ];
    List<Widget> satirla(List<Widget> ogeler, int n) => [
          for (var k = 0; k < ogeler.length; k += n)
            Padding(
              padding: EdgeInsets.only(bottom: aralikP),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var m = k; m < k + n; m++) ...[
                    if (m > k) SizedBox(width: aralikP),
                    Expanded(child: m < ogeler.length ? ogeler[m] : const SizedBox.shrink()),
                  ],
                ]),
              ),
            ),
        ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Tarih başlığı: hangi günün ödemeleri olduğu açıkça görünsün.
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: koseYuvarlak, border: Border.all(color: Renk.markaKenar)),
            child: Icon(Icons.calendar_today_rounded, size: 18, color: Renk.marka),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(gunBasligi(aralik['acik_gun']?.toString()), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              if (basAn != null)
                Text("${kisaTarih(basAn)} ${saatMetni(basAn)}'ten beri", maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
            ]),
          ),
          IconButton(tooltip: 'Yenile', onPressed: () => _odenenleriYenile(), icon: Icon(Icons.refresh_rounded, size: 20, color: Renk.ikinci)),
          TextButton.icon(onPressed: () => setState(_kilitle), icon: const Icon(Icons.lock_outline_rounded, size: 15), label: const Text('Kilitle')),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), children: [
          ...satirla(kutular, ozetSutun),
          if (satirlar.isEmpty)
            SizedBox(height: 260, child: _bos(Icons.account_balance_wallet_outlined, 'Bugün ödeme alınmış adisyon yok', 'Gün sonu alınmamış açık gündeki ödemeler burada listelenir.'))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
              child: Text('ÖDENEN ADİSYONLAR · ${satirlar.length}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: .5, color: Renk.soluk)),
            ),
            ...satirla([for (final r in satirlar) _odenenKarti(r.cast<String, dynamic>())], sutun),
          ],
        ]),
      ),
    ]);
  }

  /// Yöntem rengi (web RENK ile aynı aile): nakit = yeşil, kart = mavi, diğer = turuncu.
  (Color, Color, Color) _yontemRenk(String ad) {
    final k = ad.toLowerCase();
    if (k.contains('nakit')) return (Renk.basari, Renk.basariZemin, Renk.basariKenar);
    if (k.contains('kart') && !k.contains('yemek') && !k.contains('hediye')) return (Renk.bilgi, Renk.bilgiZemin, Renk.bilgiKenar);
    return (Renk.uyari, Renk.uyariZemin, Renk.uyariKenar);
  }

  IconData _yontemIkonu(String ad) {
    final k = ad.toLowerCase();
    if (k.contains('nakit')) return Icons.payments_outlined;
    if (k.contains('kart')) return Icons.credit_card_rounded;
    if (k.contains('havale') || k.contains('eft')) return Icons.account_balance_outlined;
    return Icons.account_balance_wallet_outlined;
  }

  Widget _odenenOzetKutusu(IconData ikon, String baslik, String tutar, String alt, Color renk, Color zemin, Color kenar, double? oran) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: zemin, borderRadius: koseYuvarlak, border: Border.all(color: kenar)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(8)),
              child: Icon(ikon, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: renk))),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(tutar, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          const SizedBox(height: 2),
          Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          if (oran != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: oran.clamp(0, 1).toDouble(), minHeight: 5, color: renk, backgroundColor: kenar),
            ),
          ],
        ]),
      );

  /// Açılıştan kapanışa (yoksa son ödemeye) geçen süre: "1 sa 25 dk".
  String _odenenSure(String? bas, String? son) {
    final a = bas == null ? null : DateTime.tryParse(bas);
    final b = son == null ? null : DateTime.tryParse(son);
    if (a == null || b == null) return '—';
    final dk = b.difference(a).inMinutes;
    if (dk < 0) return '—';
    return dk < 60 ? '$dk dk' : '${dk ~/ 60} sa ${dk % 60} dk';
  }

  Widget _odenenKarti(Json r) {
    final o = r['order'] is Map ? (r['order'] as Map).cast<String, dynamic>() : <String, dynamic>{};
    final a = AdisyonOzet(o);
    final odenen = tamSayi(r['odenen_minor']);
    final sonOdeme = r['son_odeme_at']?.toString();
    final acilisAn = o['created_at']?.toString();
    final kalanVar = a.kalan > 0;
    final renk = kalanVar ? Renk.uyari : Renk.basari;
    final zemin = kalanVar ? Renk.uyariZemin : Renk.basariZemin;
    final kenar = kalanVar ? Renk.uyariKenar : Renk.basariKenar;
    final odemeler = (r['odemeler'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

    Widget bilgi(String baslik, String deger, {bool son = false}) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(border: son ? null : Border(right: BorderSide(color: Renk.cizgi))),
            child: Column(children: [
              Text(baslik.toUpperCase(), maxLines: 1, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Renk.soluk, letterSpacing: .3)),
              const SizedBox(height: 1),
              FittedBox(fit: BoxFit.scaleDown, child: Text(deger, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            ]),
          ),
        );

    Widget odemeSatiri(Json p) {
      final iptal = p['status'] == 'cancelled' || p['status'] == 'voided';
      final ad = '${p['method_label'] ?? p['method'] ?? ''}';
      final yr = _yontemRenk(ad);
      final an = p['created_at']?.toString();
      final ust = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, decoration: iptal ? TextDecoration.lineThrough : null, color: iptal ? Renk.soluk : Renk.yazi);
      return Opacity(
        opacity: iptal ? .6 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: yr.$2, borderRadius: BorderRadius.circular(7), border: Border.all(color: yr.$3)),
              child: Icon(_yontemIkonu(ad), size: 14, color: yr.$1),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(iptal ? '$ad · kaldırıldı' : ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: ust),
                Text([saatMetni(an), if (p['cashier'] != null) '${p['cashier']}'].where((x) => x.isNotEmpty).join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: Renk.ikinci)),
              ]),
            ),
            const SizedBox(width: 6),
            Text(para(tamSayi(p['amount_minor'])), style: ust),
          ]),
        ),
      );
    }

    return Material(
      color: zemin,
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: kenar)),
      clipBehavior: Clip.antiAlias,
      child: Dokun(
        onTap: () {
          setState(() => _sekme = 'orders');
          _sec(a);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Başlık: masa adı + #id + kanal | ödenen tutar + durum
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            color: Renk.yuzey,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.masaAdi ?? a.cariAdi ?? a.musteri ?? 'Adisyon', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(['#${a.id}', if (a.kanalEtiket.isNotEmpty) a.kanalEtiket].join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.soluk, fontWeight: FontWeight.w600)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(para(odenen), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: renk, fontFeatures: const [FontFeature.tabularFigures()])),
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(6)),
                  child: Text(kalanVar ? 'Kısmi ödendi' : 'Ödendi', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ]),
            ]),
          ),
          // Bilgi şeridi: Ürün · Açılış · Son ödeme · Süre
          Container(
            decoration: BoxDecoration(color: Renk.yuzey, border: Border(top: BorderSide(color: Renk.cizgi), bottom: BorderSide(color: kenar))),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                bilgi('Ürün', '${a.kalemSayisi}'),
                bilgi('Açılış', saatMetni(acilisAn).isEmpty ? '—' : saatMetni(acilisAn)),
                bilgi('Son ödeme', saatMetni(sonOdeme).isEmpty ? '—' : saatMetni(sonOdeme)),
                bilgi('Süre', _odenenSure(acilisAn, o['closed_at']?.toString() ?? sonOdeme), son: true),
              ]),
            ),
          ),
          // Ödeme hareketleri
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Column(children: [
              if (odemeler.isEmpty)
                for (final m in (r['yontemler'] as List? ?? const []).whereType<Map>())
                  odemeSatiri({'method_label': m['label'], 'amount_minor': m['amount_minor'], 'created_at': sonOdeme})
              else
                for (final p in odemeler) odemeSatiri(p),
            ]),
          ),
          const Spacer(),
          // Alt satır: Hesap · Kalan · İndirim · açan
          Container(
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: kenar))),
            child: Wrap(spacing: 10, runSpacing: 2, children: [
              Text('Hesap ${para(a.toplam)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
              if (kalanVar) Text('Kalan ${para(a.kalan)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.uyari)),
              if (a.indirim > 0) Text('İndirim ${para(a.indirim)}', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
              if (tamSayi(r['iptal_adet']) > 0) Text('${r['iptal_adet']} ödeme kaldırıldı', style: TextStyle(fontSize: 11.5, color: Renk.hata)),
              if (a.acan != null) Text('Açan: ${a.acan}', style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
            ]),
          ),
        ]),
      ),
    );
  }

  /* ── §1.4 adisyon dökümü (sağ panel) ── */

  /* ── adisyon dökümü (sağ panel) — adisyon ekranı gibi hafif renkli ── */

  Widget _adisyonDokumu(bool genis) {
    final s = _secili!;
    final d = _detay;
    final h = d?.ham ?? s.ham;
    final bagli = s.bagliMasalar.length;
    final servisVar = tamSayi(h['service_charge_minor']) > 0;
    final urunAdedi = d?.aktifKalemler.fold<int>(0, (t, k) => t + k.adet);

    final sik = genis && _sikSag;
    Widget hucre(String baslik, String deger, {Color? renk, Color? zemin, bool son = false}) => Expanded(
          child: Container(
            padding: EdgeInsets.symmetric(vertical: sik ? 3 : 6),
            decoration: BoxDecoration(color: zemin, border: son ? null : Border(right: BorderSide(color: Renk.cizgi))),
            child: Column(children: [
              Text(baslik.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Renk.soluk, letterSpacing: .4)),
              const SizedBox(height: 1),
              FittedBox(fit: BoxFit.scaleDown, child: Text(deger, style: TextStyle(fontSize: sik ? 14 : 15, fontWeight: FontWeight.w700, color: renk ?? Renk.yazi))),
            ]),
          ),
        );

    final kunye = Container(
      padding: EdgeInsets.fromLTRB(12, sik ? 6 : 10, 12, sik ? 6 : 10),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: _baslik(s), style: TextStyle(fontSize: sik ? 16 : 19, fontWeight: FontWeight.w800)),
                TextSpan(text: '  #${s.id}', style: TextStyle(fontSize: 13, color: Renk.soluk, fontWeight: FontWeight.w700)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (bagli > 0) ...[_Etiket('${bagli + 1} masa', renk: Renk.marka, ikon: Icons.merge_rounded), const SizedBox(width: 6)],
          if (s.odenen > 0 && s.kalan > 0)
            _Etiket('Kısmi ödendi', renk: Renk.uyari, ikon: Icons.timelapse_rounded)
          else if (s.kalan == 0 && s.acik)
            _Etiket('Kapatılmadı', renk: Renk.uyari, ikon: Icons.info_outline_rounded)
          else if (s.kalan == 0)
            _Etiket('Ödendi', renk: Renk.basari, ikon: Icons.check_rounded)
          else if (s.hesapIstendi)
            _Etiket('Hesap istendi', renk: Renk.marka, ikon: Icons.receipt_long_outlined),
        ]),
        if (s.acan != null || s.servisTuruEtiket.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text([if (s.servisTuruEtiket.isNotEmpty) s.servisTuruEtiket, if (s.acan != null) s.acan!].join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
          ),
        // SADAKAT ÜYE ŞERİDİ (2026-12-01): bağlı üye künyede açıkça görünür — web kasadaki gibi.
        if (_sadakatUye != null) _sadakatRozeti(),
        SizedBox(height: sik ? 5 : 8),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              hucre('Açılış', saatMetni(s.ham['created_at']?.toString()).isEmpty ? '—' : saatMetni(s.ham['created_at']?.toString())),
              hucre('Süre', _sure(s.ham['created_at']?.toString()), renk: Renk.bilgi),
              hucre('Kişi', '${d?.kisi ?? s.kisi ?? '—'}'),
              hucre('Ürün', '${urunAdedi ?? s.kalemSayisi}', renk: Renk.marka, zemin: Renk.markaAcik.carp(.7), son: true),
            ]),
          ),
        ),
      ]),
    );

    // Araç çubuğu: adisyon ekranındaki gibi renkli kare düğmeler (8px köşe).
    final indirimToplam = tamSayi(h['discount_minor']) + tamSayi(h['iskonto_minor']);
    final indirimEtkin = _indirimYetkisi && _duzenlenebilir && !_mesgul;
    // Araç çubuğu (1.2.19): tek satır, eşit genişlikte kare düğmeler (simge
    // üstte, ad altta; 8px köşe). Hesap · İndirim · Ürün ekle yan yana; dar
    // ekranda ad küçülür, satır asla taşmaz.
    final araclarListesi = <_AracDugmesi>[
      // 1.2.204 (web 0.40.18): restoran/kafe ve self kafede kasada Düzelt yok — ikram ve
      // iptal/iade seçim şeridinden, ekleme ürün ekranından, gönderilmiş iptal adisyon ekranından.
      if (d != null && (_kalemDuzenler || _ikramEder) && _duzenlenebilir && !_azaltmaYok)
        _AracDugmesi(
          sik: sik,
          key: const ValueKey('kasa-duzelt'),
          ikon: _duzelt ? Icons.check_rounded : Icons.edit_outlined,
          ad: _duzelt ? 'Bitir' : 'Düzelt',
          ipucu: _duzelt ? 'Düzenlemeyi bitir' : 'Ürünleri düzelt (adet, ikram, çıkar, iptal)',
          renk: _duzelt ? Renk.durumUstu : Renk.ikinci,
          zemin: _duzelt ? Renk.marka : Renk.ic,
          kenar: _duzelt ? Renk.marka : Renk.cizgi,
          bas: () {
            _secim.temizle();
            _acikKalem.value = null;
            setState(() => _duzelt = !_duzelt);
          },
        ),
      _AracDugmesi(
        sik: sik,
        key: const ValueKey('kasa-hesap'),
        ikon: Icons.print_outlined,
        ad: 'Hesap',
        ipucu: 'Hesap fişi',
        renk: Renk.bilgi,
        zemin: Renk.bilgiZemin,
        kenar: Renk.bilgiKenar,
        bas: () {},
        basBaglam: _hesapMenusu,
      ),
      // İNDİRİM: Hesap'ın hemen yanında; hazır indirim / manuel iskonto
      // penceresini açar. Uygulanmışsa düğme turuncu, tutar altta satırda.
      if (_indirimYetkisi || indirimToplam > 0)
        _AracDugmesi(
          sik: sik,
          key: const ValueKey('kasa-iskonto'),
          ikon: Icons.local_offer_outlined,
          ad: 'İndirim',
          ipucu: indirimToplam > 0
              ? 'Uygulanan: −${para(indirimToplam)}'
              : (_o.manuelIskonto ? 'Hazır indirim ya da manuel iskonto' : 'Hazır indirim uygula'),
          // Dolu yeşil + beyaz yazı/simge (2026-10-30 işletme: "okunabilsin").
          // durumUstu: açık temada beyaz; koyu temada yeşil açık tonda
          // olduğundan koyu yazı (tema eşlemesi, okunur kalsın).
          renk: Renk.durumUstu,
          zemin: Renk.basari,
          kenar: Renk.basari,
          bas: indirimEtkin ? _indirimDiyalogu : null,
        ),
      // Adisyona ürün ekle: İndirim'in yanında (eskiden kalem listesinin altındaydı).
      if (d != null && _kalemDuzenler && _duzenlenebilir)
        _AracDugmesi(
          sik: sik,
          key: const ValueKey('kasa-urun-ekle'),
          ikon: Icons.add_shopping_cart_outlined,
          ad: 'Ürün ekle',
          ipucu: 'Adisyona ürün ekle',
          renk: Renk.marka,
          zemin: Renk.markaAcik,
          kenar: Renk.markaKenar,
          bas: _mesgul ? null : _urunEkle,
        ),
      if (s.odenen > 0)
        _AracDugmesi(
          sik: sik,
          key: const ValueKey('kasa-fis'),
          ikon: Icons.receipt_long_outlined,
          ad: 'Fiş',
          ipucu: 'Ödeme fişi yazdır',
          renk: Renk.basari,
          zemin: Renk.basariZemin,
          kenar: Renk.basariKenar,
          bas: () => _fisYazdir('payment'),
        ),
    ];
    // Masaüstü (1.2.22): eşit genişlikte, aynı boyda düğmeler (simge üstte,
    // kısa ad altta); dar panelde (<460 px) Fiş ⋮ menüsüne geçer, yazı kırpılmaz.
    final masaustuArac = genis && _masaustu;
    final araclar = masaustuArac
        ? LayoutBuilder(builder: (c0, k) {
            final fisMenude = k.maxWidth < 460 && araclarListesi.any((w) => w.key == const ValueKey('kasa-fis'));
            final l = [
              for (final w in araclarListesi)
                if (!(fisMenude && w.key == const ValueKey('kasa-fis'))) w.dikey(sik ? 46 : 54),
            ];
            return Container(
              key: const ValueKey('kasa-araclar'),
              padding: EdgeInsets.fromLTRB(12, sik ? 6 : 8, 12, sik ? 6 : 8),
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
              child: Row(children: [
                for (final (i, w) in l.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: w),
                ],
                const SizedBox(width: 6),
                SizedBox(
                  width: 44,
                  child: Builder(
                    builder: (c) => _AracDugmesi(
                      key: const ValueKey('kasa-diger'),
                      yukseklik: sik ? 46 : 54,
                      ikon: Icons.more_vert_rounded,
                      ipucu: 'Diğer işlemler',
                      renk: Renk.ikinci,
                      zemin: Renk.ic,
                      kenar: Renk.cizgi,
                      bas: () => _digerMenu(c, servisVar: servisVar, fis: fisMenude),
                    ),
                  ),
                ),
              ]),
            );
          })
        : Container(
      key: const ValueKey('kasa-araclar'),
      padding: EdgeInsets.fromLTRB(12, sik ? 5 : 8, 12, sik ? 5 : 8),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        for (final (i, w) in araclarListesi.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          // Uzun adlı düğme ("Ürün ekle") biraz geniş: yazı küçülmeden sığar.
          Expanded(flex: (w.ad?.length ?? 0) >= 8 ? 5 : 4, child: w),
        ],
        const SizedBox(width: 6),
        SizedBox(
          width: 40,
          child: Builder(
            builder: (c) => _AracDugmesi(
              key: const ValueKey('kasa-diger'),
              sik: sik,
              ikon: Icons.more_vert_rounded,
              ipucu: 'Diğer işlemler',
              renk: Renk.ikinci,
              zemin: Renk.ic,
              kenar: Renk.cizgi,
              bas: () => _digerMenu(c, servisVar: servisVar),
            ),
          ),
        ),
      ]),
    );

    // 1.2.34: "Ödemeler" sekmesi kaldırıldı — ödeme geçmişi sol bölümde.
    final sekmeler = Container(
      height: sik ? 36 : 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        Icon(Icons.receipt_long_outlined, size: 18, color: Renk.ikinci),
        const SizedBox(width: 6),
        const Text('Ürünler', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(6)),
          child: Text('${_gorunenKalemler.length}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
        ),
      ]),
    );

    final icerik = _kalemlerSekmesi();

    final alt = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (s.kalan == 0)
        Container(
          color: Renk.basariZemin,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(children: [
            Icon(Icons.check_circle_outline_rounded, color: Renk.basari, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  s.acik
                      ? 'Tahsil edilecek tutar yok — adisyonu ödeme bölmesinden kapatın.'
                      : (s.toplam == 0 && s.odenen == 0 ? 'Adisyon kapatıldı — tüm kalemler ikram / iade.' : 'Adisyon tamamen ödendi — fiş verip kapatabilirsiniz.'),
                  style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ]),
        ),
      RepaintBoundary(
        child: ListenableBuilder(
          listenable: _odemeTetik,
          builder: (_, _) => _toplamSeridi(s),
        ),
      ),
    ]);

    return ColoredBox(
      color: Renk.ic,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: genis ? MainAxisSize.max : MainAxisSize.min, children: [
        kunye,
        araclar,
        _indirimSeridi(h),
        sekmeler,
        if (genis)
          Expanded(child: RepaintBoundary(child: icerik))
        else
          ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5), child: RepaintBoundary(child: icerik)),
        alt,
      ]),
    );
  }

  /// Uygulanmış indirim / iskonto: yalnız varsa, araç çubuğunun altında
  /// ince satır(lar) — ad, tutar ve tek dokunuşla kaldır.
  Widget _indirimSeridi(Json h) {
    final indirim = tamSayi(h['discount_minor']);
    final iskonto = tamSayi(h['iskonto_minor']);
    if (indirim <= 0 && iskonto <= 0) return const SizedBox.shrink();
    final yuzde = h['discount_percent'];
    final etkin = _indirimYetkisi && _duzenlenebilir && !_mesgul;

    Widget kalem(Key key, IconData ikon, String ad, int tutar, VoidCallback kaldir) => SizedBox(
          key: key,
          height: 34,
          child: Row(children: [
            Icon(ikon, size: 15, color: Renk.uyari),
            const SizedBox(width: 8),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
            Text('−${para(tutar)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.uyari)),
            if (etkin)
              Tooltip(
                message: 'Kaldır',
                child: Dokun(
                  borderRadius: koseYuvarlak,
                  onTap: kaldir,
                  child: SizedBox(width: 34, height: 34, child: Icon(Icons.close_rounded, size: 16, color: Renk.ikinci)),
                ),
              )
            else
              const SizedBox(width: 4),
          ]),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (indirim > 0)
          kalem(const ValueKey('kasa-indirim-satiri'), Icons.local_offer_outlined,
              '${h['discount_reason'] ?? 'İndirim'}${yuzde != null ? ' (%${_oran(yuzde).substring(1)})' : ''}', indirim, _indirimKaldir),
        if (iskonto > 0)
          kalem(const ValueKey('kasa-iskonto-satiri'), Icons.percent_rounded, h['iskonto_reason']?.toString() ?? 'İskonto', iskonto, _iskontoKaldir),
      ]),
    );
  }

  /// Alt şerit: Seçilen · Ödenen · Kalan · Toplam (adisyon ekranındaki renkli hücreler).
  Widget _toplamSeridi(AdisyonOzet s) {
    final secimVar = !_secim.bos;
    final genis = MediaQuery.sizeOf(context).width >= 640;
    Widget hucre(IconData ikon, String baslik, String deger, Color renk, Color zemin, {bool son = false}) => Expanded(
          child: Container(
            padding: EdgeInsets.symmetric(vertical: _sikSag ? 5 : 8),
            decoration: BoxDecoration(color: zemin.carp(.55), border: son ? null : Border(right: BorderSide(color: Renk.cizgi))),
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 12, color: Renk.soluk),
                const SizedBox(width: 3),
                Text(baslik.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Renk.soluk, letterSpacing: .4)),
              ]),
              const SizedBox(height: 2),
              FittedBox(fit: BoxFit.scaleDown, child: Text(deger, style: TextStyle(fontSize: genis ? 15 : 14, fontWeight: FontWeight.w700, color: renk))),
            ]),
          ),
        );
    final kalanVar = s.kalan > 0;
    return Container(
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(top: BorderSide(color: Renk.cizgi))),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (kalanVar)
            hucre(secimVar ? Icons.check_box_outlined : Icons.edit_outlined, secimVar ? 'Seçilen' : 'Tahsil', para(secimVar ? _seciliToplam : _tutarMinor), Renk.marka,
                Renk.markaAcik),
          hucre(Icons.check_circle_outline_rounded, 'Ödenen', para(s.odenen), Renk.basari, Renk.basariZemin),
          hucre(Icons.account_balance_wallet_outlined, 'Kalan', para(s.kalan), kalanVar ? Renk.uyari : Renk.basari, kalanVar ? Renk.uyariZemin : Renk.basariZemin),
          hucre(Icons.receipt_outlined, 'Toplam', para(s.toplam), Renk.yazi, Renk.ic, son: true),
        ]),
      ),
    );
  }

  Future<void> _digerMenu(BuildContext c, {required bool servisVar, bool fis = false}) async {
    final s = _secili!;
    final ikramAdet = _seciliKalemler.where((x) => !x.kalem.odendi && !x.kalem.ikram).fold<int>(0, (t, x) => t + x.adet.clamp(1, x.kalem.adet));
    final kutu = c.findRenderObject() as RenderBox;
    final p = kutu.localToGlobal(Offset.zero);
    PopupMenuItem<String> oge(String d, IconData i, String ad, {bool etkin = true, Key? key, Color? renk}) => PopupMenuItem<String>(
          key: key,
          value: d,
          enabled: etkin,
          height: 40,
          child: Row(children: [
            Icon(i, size: 17, color: etkin ? (renk ?? Renk.yazi) : Renk.soluk),
            const SizedBox(width: 10),
            Text(ad, style: TextStyle(fontSize: 13.5, color: etkin ? renk : null, fontWeight: renk != null ? FontWeight.w600 : null)),
          ]),
        );
    final secim = await _penceredeyken(() => showMenu<String>(
          context: context,
          position: RelativeRect.fromLTRB(p.dx - 240, p.dy + kutu.size.height, 16, 0),
          shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: Renk.cizgi)),
          items: [
            // İKRAM ET (2026-10-30 işletme): "Ürün ekle" yanındaki ⋮ menüde; seçili
            // ürün(ler) için (tekli/çoklu/kısmi adet). Onay penceresi açılır.
            if (_ikramGorunur && (_detay?.acik ?? false) && !_duzelt)
              oge('ikram', Icons.card_giftcard_rounded, ikramAdet > 0 ? 'İkram et ($ikramAdet)' : 'İkram et — önce ürün seçin',
                  etkin: ikramAdet > 0 && !_mesgul, key: const ValueKey('kasa-secim-ikram')),
            // İPTAL / İADE (2026-10-30 işletme): müşteri iade etti / ödemeden
            // gitti. İkramdan ayrı raporlanır; kırmızı.
            if (_ikramGorunur && (_detay?.acik ?? false) && !_duzelt)
              oge('iade', Icons.undo_rounded, ikramAdet > 0 ? 'İptal / İade ($ikramAdet)' : 'İptal / İade — önce ürün seçin',
                  etkin: ikramAdet > 0 && !_mesgul, key: const ValueKey('kasa-secim-iade'), renk: Renk.hata),
            // BORCA YAZ: web kasa ⋮ ile aynı sıra — İptal/İade'nin HEMEN ALTINDA (en altta değil).
            if (s.kalan > 0) oge('borc', Icons.person_add_alt_outlined, 'Borca yaz (şahıs)'),
            // TAŞI / BİRLEŞTİR (1.2.48, web kasa ⋮ ile aynı): İptal/İade'nin hemen
            // altında; adisyon ekranının kendi taşı/birleştir akışını açar.
            if ((_detay?.acik ?? s.acik) && !s.selfMi && !_duzelt && _kalemDuzenler)
              oge('tasi', Icons.arrow_forward_rounded, 'Adisyonu başka masaya taşı', etkin: !_mesgul, key: const ValueKey('kasa-tasi')),
            if ((_detay?.acik ?? s.acik) && !s.selfMi && !_duzelt && _can('orders.merge_tables'))
              oge('birlestir', Icons.merge_rounded, 'Masayı birleştir', etkin: !_mesgul, key: const ValueKey('kasa-birlestir')),
            // SADAKAT (2026-12-01): yalnız `loyalty` eklentisi açıkken; üye bağla /
            // ödül kullan / puanla öde penceresi açılır.
            if (sadakatGorunur(_o, _detay ?? Adisyon(s.ham)) && !_duzelt)
              oge('sadakat', Icons.loyalty_outlined, 'Sadakat · üye / ödül', etkin: !_mesgul, key: const ValueKey('kasa-sadakat')),
            if (fis && s.odenen > 0) oge('fis', Icons.receipt_long_outlined, 'Ödeme fişi yazdır'),
            oge('yazici', Icons.print_outlined, 'Fiş yazıcısı · ${_yaziciAdi ?? 'seçilmedi'}'),
            // "Hesap fişini önizle" ve "İndirim / iskonto" buradan kaldırıldı
            // (2026-10-30 işletme): ikisi de kendi düğmesinde (Hesap / İndirim).
            if (s.odenen > 0) oge('onPay', Icons.preview_outlined, 'Ödeme fişini önizle'),
            if (_kalemDuzenler) oge('servis', Icons.room_service_outlined, servisVar ? 'Servis bedeli kaldır' : 'Servis bedeli ekle'),
            if (s.kalan > 0 && s.durum == 'bill_requested' && _odemeYetkisi) oge('geri', Icons.arrow_back_rounded, 'Tekrar siparişe gönder', etkin: !_mesgul),
          ],
        ));
    switch (secim) {
      case 'ikram':
        _seciliIkram();
      case 'iade':
        _seciliIkram(iade: true);
      case 'tasi':
        _adisyonEkranindaAc('tasi');
      case 'birlestir':
        _adisyonEkranindaAc('birlestir');
      case 'sadakat':
        _sadakat();
      case 'fis':
        _fisYazdir('payment');
      case 'yazici':
        _yaziciSec();
      case 'onPay':
        _fisOnizle('payment');
      case 'servis':
        _servisBedeli();
      case 'geri':
        _sipariseGeriGonder();
      case 'borc':
        _borcaYaz();
    }
  }

  /// Seçili adisyonu adisyon ekranında açıp taşı / birleştir akışını başlatır
  /// (siparişlerdeki ile aynı sistem). Dönüşte liste tazelenir; adisyon hâlâ
  /// açıksa yeniden seçilir (taşındıysa yeni masa adıyla), kapandıysa seçim bırakılır.
  Future<void> _adisyonEkranindaAc(String islem) async {
    final s = _secili;
    if (s == null) return;
    await _penceredeyken(() => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => AdisyonEkrani(adisyonId: s.id, kasaKipi: true, islem: islem)),
        ));
    if (!mounted) return;
    await _yukle(sessiz: true);
    if (!mounted) return;
    final ayni = _adisyonlar.where((x) => x.id == s.id && x.acik).firstOrNull;
    if (ayni != null) {
      await _sec(ayni);
    } else {
      _secimeDon();
    }
  }

  Widget _kalemlerSekmesi() {
    final s = _secili!;
    final d = _detay;
    if (_detayYasak) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Kalem dökümünü görme yetkiniz yok; alttaki tutar özeti üzerinden tahsilat yapabilirsiniz.', style: TextStyle(color: Renk.ikinci)),
      );
    }
    if (d == null) return Center(child: Text('Ürünler yükleniyor…', style: TextStyle(color: Renk.ikinci)));
    final kalemler = _gorunenKalemler;
    final h = d.ham;

    // Satırlar ListView.builder ile — yalnız görünenler kurulur.
    final ogeler = <Widget Function()>[];
    if (!_duzelt && kalemler.isNotEmpty && s.kalan > 0) {
      ogeler.add(() => RepaintBoundary(child: ListenableBuilder(listenable: _secim, builder: (_, _) => _secimSeridi())));
    }
    Widget satir(Kalem k) => ListenableBuilder(listenable: _satirDinle, builder: (_, _) => _kalemSatiri(k));
    if (kalemler.isEmpty) {
      ogeler.add(() => _bos(Icons.receipt_long_outlined, 'Kalem yok', ''));
    } else if (h['aktif_parti'] != null) {
      final aktif = tamSayi(h['aktif_parti'], 1);
      final adlar = h['parti_adlari'] is Map ? h['parti_adlari'] as Map : const {};
      final gruplar = <int, List<Kalem>>{};
      for (final k in kalemler) {
        (gruplar[k.ham['parti_no'] == null ? aktif : tamSayi(k.ham['parti_no'])] ??= []).add(k);
      }
      for (final no in gruplar.keys.toList()..sort()) {
        ogeler.add(() => _partiBasligi(no, gruplar[no]!, no == aktif, adlar['$no']?.toString()));
        for (final k in gruplar[no]!) {
          ogeler.add(() => satir(k));
        }
      }
    } else {
      for (final k in kalemler) {
        ogeler.add(() => satir(k));
      }
    }

    if (_duzelt) {
      ogeler.add(() => Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Text('Değişiklikler anında adisyona ve kalan tutara işler. Bittiğinde “Bitir”e basın.', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ));
    }
    ogeler.add(() => _tutarDokumu(h, kalemler));
    return ListView.builder(padding: EdgeInsets.zero, itemCount: ogeler.length, itemBuilder: (_, i) => ogeler[i]());
  }

  /// Seçim özeti: "3 adet seçili · 2 üründen · 75,00 ₺" + Temizle / Tutara yaz.
  Widget _secimSeridi() {
    // Seçim yokken ipucu satırı gösterilmez (2026-10-30 işletme).
    if (_secim.bos) return const SizedBox.shrink();
    final secim = _seciliKalemler;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(color: Renk.markaAcik, border: Border(bottom: BorderSide(color: Renk.markaKenar))),
      child: Row(children: [
        Icon(Icons.check_box_rounded, size: 18, color: Renk.marka),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$_seciliAdet adet', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (secim.length > 1) TextSpan(text: ' · ${secim.length} üründen'),
              const TextSpan(text: ' · '),
              TextSpan(text: para(_seciliToplam), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, color: Renk.marka),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10)),
          onPressed: () {
            _secim.temizle();
            _acikKalem.value = null;
          },
          child: const Text('Temizle'),
        ),
        const SizedBox(width: 2),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: _seciminiYaz,
          child: const Text('Tutara yaz'),
        ),
      ]),
    );
  }

  Widget _partiBasligi(int no, List<Kalem> ks, bool acik, String? ad) {
    final odenmemis = ks.where(_secilebilir).toList();
    final tamOdendi = odenmemis.isEmpty;
    final kalan = odenmemis.fold<int>(0, (t, k) => t + k.tutar);
    return Tooltip(
      message: tamOdendi ? 'Bu parti ödendi' : '$no. parti${ad != null ? ' · $ad' : ''} — tahsil için seç',
      child: Dokun(
        onTap: tamOdendi || _duzelt ? null : () => _secim.hepsiniSec(odenmemis),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: tamOdendi ? Renk.basariZemin.carp(.6) : (acik ? Renk.markaAcik.carp(.7) : Renk.yuzey),
            border: Border(bottom: BorderSide(color: Renk.cizgi)),
          ),
          child: Row(children: [
            Icon(Icons.layers_outlined, size: 16, color: acik ? Renk.marka : Renk.ikinci),
            const SizedBox(width: 6),
            Text('$no. parti', style: TextStyle(fontWeight: FontWeight.w700, color: acik ? Renk.marka : Renk.yazi)),
            if (ad != null) ...[
              const SizedBox(width: 6),
              Flexible(child: _Etiket(ad, renk: Renk.marka)),
            ],
            const SizedBox(width: 6),
            if (acik)
              _Etiket('Sürüyor', renk: Renk.marka)
            else if (tamOdendi)
              _Etiket('Ödendi', renk: Renk.basari, ikon: Icons.check_rounded),
            const Spacer(),
            if (!tamOdendi && !_duzelt) Padding(padding: const EdgeInsets.only(right: 6), child: Text('tümünü seç', style: TextStyle(fontSize: 11.5, color: Renk.ikinci))),
            Text(para(kalan), style: TextStyle(fontWeight: FontWeight.w700, color: tamOdendi ? Renk.basari : null)),
          ]),
        ),
      ),
    );
  }

  Widget _kalemSatiri(Kalem k) {
    if (_oyunKalemiMi(k)) return _oyunKalemi(k);
    final sikSatir = _sikSag;
    final secilebilir = _secilebilir(k) && !_duzelt;
    final secAdet = secilebilir ? _secim.adet(k.id).clamp(0, k.odenmemisAdet) : 0;
    final tam = secAdet > 0 && secAdet >= k.odenmemisAdet;
    final kismi = secAdet > 0 && !tam;
    final cokAdet = k.adet > 1 && secilebilir;
    final acik = cokAdet && _acikKalem.value == k.id;
    final soluk = k.odendi;
    final meta = [
      if (k.varyant != null) k.varyant!,
      ...k.secenekler,
    ];
    // Ödenmiş satır düzeltilemez (adet / değiştir / çıkar / ikram yok).
    final duzenle = _duzelt && _duzenlenebilir && !k.odendi;

    // Sol kutu: ödendi ✓ · ikram 🎁 · seçim (boş / kısmi − / tam ✓).
    final Widget kutu;
    if (k.odendi) {
      kutu = Tooltip(message: 'Ödendi', child: SizedBox(width: 32, child: Icon(Icons.check_circle_rounded, size: 22, color: Renk.basari)));
    } else if (k.iade) {
      kutu = Tooltip(message: 'İptal / iade', child: SizedBox(width: 32, child: Icon(Icons.undo_rounded, size: 20, color: Renk.hata)));
    } else if (k.ikram) {
      kutu = Tooltip(message: 'İkram', child: SizedBox(width: 32, child: Icon(Icons.card_giftcard_rounded, size: 20, color: Renk.bilgi)));
    } else if (secilebilir) {
      kutu = Tooltip(
        message: tam ? 'Seçimi kaldır' : 'Tamamını seç (${k.odenmemisAdet} adet)',
        child: Dokun(
          key: ValueKey('kasa-kutu-${k.id}'),
          borderRadius: koseYuvarlak,
          onTap: () => _kalemKutusu(k),
          child: SizedBox(
            width: 32,
            height: 40,
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: secAdet > 0 ? Renk.marka : Renk.yuzey,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: secAdet > 0 ? Renk.marka : Renk.cizgiKoyu, width: 1.5),
                ),
                child: secAdet > 0 ? Icon(kismi ? Icons.remove_rounded : Icons.check_rounded, size: 16, color: Renk.durumUstu) : null,
              ),
            ),
          ),
        ),
      );
    } else {
      kutu = const SizedBox(width: 32);
    }

    // Adet rozeti: seçim kısmiyse "2/4".

    final ust = Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      kutu,
      const SizedBox(width: 6),
      const SizedBox(width: 4),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Adet adın önünde düz kalın yazı (adisyon ekranıyla aynı; kutu yok).
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${k.adet}× ',
                style: TextStyle(
                  fontSize: sikSatir ? 14 : 15,
                  fontWeight: FontWeight.w800,
                  color: secAdet > 0 ? Renk.marka : (soluk ? Renk.soluk : Renk.yazi),
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
            Flexible(
              child: UrunAdi(k.ad,
                  maxLines: sikSatir ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: sikSatir ? 14 : 15,
                    fontWeight: FontWeight.w600,
                    decoration: soluk ? TextDecoration.lineThrough : null,
                    decorationColor: Renk.soluk,
                    color: soluk ? Renk.soluk : Renk.yazi,
                  )),
            ),
          ]),
          if (meta.isNotEmpty) Text(meta.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          // Kim, kaçta: tek adette satırda (adisyon ekranıyla aynı).
          if (k.adet == 1) ...tekAdetEkleyen(k),
          if (k.not != null && k.not!.trim().isNotEmpty) KalemNotu(k.not!),
          if (secilebilir && k.odenmemisAdet < k.adet)
            Text('${k.adet - k.odenmemisAdet} adet ödendi${secAdet > 0 ? ' · $secAdet seçili' : ''}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: secAdet > 0 ? Renk.marka : Renk.basari))
          else if (kismi)
            Text('$secAdet / ${k.adet} adet seçili', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.marka))
          else if (k.odendi)
            Text('Ödendi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.basari))
          else if (k.ikram)
            Row(children: [
              Flexible(
                child: Text('${k.iade ? 'İade' : 'İkram'}${k.ikramNedeni != null && k.ikramNedeni!.isNotEmpty ? ' · ${k.ikramNedeni}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: k.iade ? Renk.hata : Renk.bilgi)),
              ),
              // Düzelt kipinde alt çubukta zaten var; burada sade küçük düğme.
              if (!_duzelt && _ikramGorunur && (_detay?.acik ?? false)) ...[
                const SizedBox(width: 6),
                TextButton(
                  key: ValueKey('kasa-ikram-kaldir-${k.id}'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  onPressed: _mesgul ? null : () => _ikramKaldir(k),
                  child: Text(k.iade ? 'İadeyi geri al' : 'İkramı kaldır'),
                ),
              ],
            ]),
        ]),
      ),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(para(k.ikram ? k.birimFiyat * k.adet : k.tutar),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              decoration: k.ikram || soluk ? TextDecoration.lineThrough : null,
              decorationColor: Renk.soluk,
              color: k.ikram || soluk ? Renk.soluk : Renk.yazi,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
        if (k.adet > 1 || k.ikram)
          Text('${para(k.birimFiyat)} / adet', style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
        if (k.adisyonIndirim > 0 && !k.ikram) IndirimEtiketi(kalem: k),
      ]),
      if (cokAdet)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: AnimatedRotation(
            turns: acik ? .5 : 0,
            duration: Hareket.sure(const Duration(milliseconds: 150)),
            child: Icon(Icons.expand_more_rounded, size: 20, color: acik ? Renk.marka : Renk.soluk),
          ),
        ),
    ]);

    return Material(
      color: secAdet > 0 ? Renk.markaAcik.carp(.55) : (_yeniKalemler.contains(k.id) ? Renk.markaAcik.carp(.35) : Renk.ic) /* gri zemin: adisyonla aynı */,
      child: Dokun(
        onTap: secilebilir ? () => _kalemDokun(k) : null,
        child: Container(
          padding: EdgeInsets.fromLTRB(8, sikSatir ? 2 : 6, 12, sikSatir ? 2 : 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: secAdet > 0 ? Renk.marka : Colors.transparent, width: 3),
              bottom: BorderSide(color: Renk.cizgi),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ConstrainedBox(constraints: BoxConstraints(minHeight: sikSatir ? 36 : 44), child: ust),
            if (acik) _birimKartlari(k),
            if (duzenle) _duzeltCubugu(k),
          ]),
        ),
      ),
    );
  }

  /// Çok adetli satır açılınca: her adet ayrı kart — kutu · saat · ürün ·
  /// siparişi giren · birim fiyat (web sipariş detayındaki parça dökümü).
  /// Ödenmiş adetler "Ödendi" görünür, seçilemez.
  Widget _birimKartlari(Kalem k) => AdetKartlari(
        kalem: k,
        secili: _secim.birimler(k.id),
        odenmis: k.adet - k.odenmemisAdet,
        degistir: (i) => _secim.birimDegistir(k, i),
        sik: _sikSag,
        anahtar: 'kasa-birim',
      );

  Widget _duzeltCubugu(Kalem k) => Container(
        margin: const EdgeInsets.only(top: 6, left: 38),
        padding: const EdgeInsets.only(top: 6),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // 1.2.203: restoran/kafe ve self kafede Düzelt'te adet kutusu (−/+) hiç yok — ürün ekranından
          // eklenir, düşürme yalnız nedenli İptal.
          if (_kalemDuzenler && !k.ikram) ...[
            if (!_azaltmaYok) Container(
              decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgiKoyu)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: k.adet <= 1 || _mesgul || !_azaltilabilir(k) ? null : () => _adet(k, k.adet - 1),
                  icon: const Icon(Icons.remove_rounded, size: 16),
                ),
                Text('${k.adet}', style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: k.adet >= 100 || _mesgul ? null : () => _adet(k, k.adet + 1),
                  icon: const Icon(Icons.add_rounded, size: 16),
                ),
              ]),
            ),
            TextButton.icon(onPressed: _mesgul ? null : () => _kalemDegistir(k), icon: const Icon(Icons.edit_outlined, size: 15), label: const Text('Değiştir')),
          ],
          if (_ikramEder && !k.ikram && !k.odendi)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Renk.bilgi),
              onPressed: _mesgul ? null : () => _ikram(k),
              icon: const Icon(Icons.card_giftcard_rounded, size: 15),
              label: const Text('İkram yap'),
            ),
          // Gönderilmemiş satır "Çıkar" ile silinir; hazırlığa gitmiş (kısmen dahil) satır yalnız
          // nedenli İptal — seçili adet kadar (satır açılıp adet seçildiyse), yoksa tamamı.
          if (_kalemDuzenler && !k.ikram && !_iptalGerekir(k))
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Renk.hata),
              onPressed: _mesgul ? null : () => _cikar(k),
              icon: const Icon(Icons.delete_outline_rounded, size: 15),
              label: const Text('Çıkar'),
            ),
          if (!k.ikram && !k.odendi && _iptalGerekir(k))
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Renk.hata),
              onPressed: _mesgul ? null : () => _kalemIptal(k),
              icon: const Icon(Icons.block_rounded, size: 15),
              label: Text(_iptalAdedi(k) < k.adet ? 'İptal et (${_iptalAdedi(k)} adet)' : 'İptal et'),
            ),
          if (k.ikram && _ikramEder)
            TextButton.icon(
                onPressed: _mesgul ? null : () => _ikramKaldir(k),
                icon: const Icon(Icons.undo_rounded, size: 15),
                label: Text(k.iade ? 'İadeyi geri al' : 'İkramı kaldır')),
        ]),
      );

  Widget _tutarDokumu(Json h, List<Kalem> kalemler) {
    Widget satir(String e, String t, {Color? renk, double boy = 13.5}) => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(children: [
            Text(e, style: TextStyle(fontSize: boy, color: (renk ?? Renk.yazi) == Renk.yazi ? Renk.ikinci : (renk ?? Renk.yazi))),
            const Spacer(),
            Text(t, style: TextStyle(fontSize: boy, color: (renk ?? Renk.yazi), fontWeight: FontWeight.w500)),
          ]),
        );
    final ikram = tamSayi(h['comp_total_minor']);
    final indirim = tamSayi(h['discount_minor']);
    final iskonto = tamSayi(h['iskonto_minor']);
    final servis = tamSayi(h['service_charge_minor']);
    final yuvarlama = tamSayi(h['rounding_minor']);
    final kdv = tamSayi(h['vat_total_minor']);
    final iade = tamSayi(h['refunded_minor']);

    // Kırılım: aktif + ikramsız + oranı olan kalemler; ±2 kuruş güvenilirlik.
    final kirilim = <double, ({int net, int kdv})>{};
    for (final k in kalemler.where((k) => !k.ikram)) {
      final o = (k.ham['tax_rate'] is num) ? (k.ham['tax_rate'] as num).toDouble() : double.tryParse('${k.ham['tax_rate']}') ?? 0;
      if (o <= 0) continue;
      final net = (k.tutar / (1 + o / 100)).round();
      final e = kirilim[o];
      kirilim[o] = (net: (e?.net ?? 0) + net, kdv: (e?.kdv ?? 0) + k.tutar - net);
    }
    final kirilimToplam = kirilim.values.fold<int>(0, (t, x) => t + x.kdv);
    final guvenilir = kirilim.isNotEmpty && (kirilimToplam - kdv).abs() <= 2;
    final oranlar = kirilim.keys.toList()..sort((a, b) => b.compareTo(a));

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        satir('Kalem toplamı', para(tamSayi(h['items_total_minor']))),
        if (ikram > 0) satir('İkram', '−${para(ikram)}', renk: Renk.bilgi),
        if (tamSayi(h['iade_total_minor']) > 0) satir('İptal / iade', '−${para(tamSayi(h['iade_total_minor']))}', renk: Renk.hata),
        if (indirim > 0) satir('İndirim', '−${para(indirim)}', renk: Renk.hata),
        if (iskonto > 0) satir('İskonto', '−${para(iskonto)}', renk: Renk.uyari),
        if (servis > 0) satir('Servis bedeli', para(servis)),
        if (yuvarlama != 0) satir('Yuvarlama', '${yuvarlama > 0 ? '+' : '−'}${para(yuvarlama.abs())}'),
        if (kdv > 0) satir('KDV (dahil)', para(kdv), renk: Renk.ikinci, boy: 12),
        if (guvenilir)
          for (final o in oranlar) satir('KDV ${_oran(o)} (matrah ${para(kirilim[o]!.net)})', para(kirilim[o]!.kdv), renk: Renk.soluk, boy: 11.5),
        if (iade > 0) satir('İade edilen', para(iade), renk: Renk.hata),
      ]),
    );
  }

  /* ── §1.5 ödeme bölmesi (adisyon) ── */

  Widget _odemeBolmesi(double g) {
    if (g >= 1024 && _masaustu) {
      return LayoutBuilder(builder: (_, k) => _odemeBolmesiIc(g, k.maxHeight.isFinite ? k.maxHeight : null));
    }
    return _odemeBolmesiIc(g, null);
  }

  /// [h]: masaüstünde bölmenin yüksekliği (null = tablet / telefon, eski düzen).
  Widget _odemeBolmesiIc(double g, double? h) {
    final s = _secili!;
    final genis = g >= 1024;
    // Masaüstü (1.2.22): tuş takımı ile ödeme yöntemleri yan yana, boyları
    // pencereye göre; tahsil düğmesi altta sabit. Kısa pencerede sık.
    final sik = h != null && h < 700;
    _sikSol = sik;
    _masaustuSol = h != null;
    _tusYuksekligi = 54;
    final ara = sik ? 6.0 : 10.0;
    if (s.kalan == 0) {
      // Kalan 0 ama adisyon AÇIK (ör. tüm kalemler ikram): kapatılmadıkça
      // masa dolu kalır — "Adisyonu kapat (0 ₺)" sunucuda kapatır.
      final acikKaldi = s.acik;
      final hepsiIkram = s.toplam == 0 && s.odenen == 0;
      final (String baslikMetni, String aciklama) = acikKaldi
          ? (
              'Tahsil edilecek tutar yok',
              s.odenen > 0
                  ? 'Toplam ${para(s.toplam)} tahsil edildi; adisyon henüz kapanmadı. Kapatınca masa boşalır.'
                  : 'Tüm kalemler ikram / iade edildi; adisyon henüz kapanmadı. Kapatınca masa boşalır.',
            )
          : hepsiIkram
              ? ('Adisyon kapatıldı', 'Tüm kalemler ikram / iade — tahsilat yapılmadı.')
              : ('Adisyon tamamen ödendi', 'Toplam ${para(s.toplam)} tahsil edildi.');
      final odendi = !acikKaldi && !hepsiIkram;
      final dugmeler = <Widget>[
        if (s.odenen > 0)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: () => _fisYazdir('payment'),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: Text(_maliFisNo != null ? 'Bilgi fişi yazdır' : 'Ödeme fişi yazdır'),
          ),
        if (acikKaldi && _odemeYetkisi) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: _secimeDon,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Masalara dön'),
          ),
          FilledButton.icon(
            key: const ValueKey('kasa-sifir-kapat'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: _odeniyor ? null : _sifirKapat,
            icon: _odeniyor
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check_rounded, size: 18),
            label: const Text('Adisyonu kapat (0 ₺)'),
          ),
        ] else
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: _secimeDon,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Masalara dön'),
          ),
      ];
      // ÖDENDİ KARTI (2026-12-06): özet + mali fiş + ödemeler + eylemler tek kartta (web ile aynı).
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 512),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Renk.yuzey,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Renk.cizgi),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  color: (acikKaldi ? Renk.markaAcik : Renk.basariZemin).withValues(alpha: .55),
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
                  child: Column(children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(color: acikKaldi ? Renk.markaAcik : Renk.basariZemin, shape: BoxShape.circle),
                      child: Icon(acikKaldi ? Icons.info_outline_rounded : Icons.check_circle_rounded, size: 38, color: acikKaldi ? Renk.marka : Renk.basari),
                    ),
                    const SizedBox(height: 12),
                    if (odendi) ...[
                      Text('ADİSYON TAMAMEN ÖDENDİ',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.basari)),
                      const SizedBox(height: 4),
                      Text(para(s.toplam), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
                    ] else ...[
                      Text(baslikMetni, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(aciklama, textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci)),
                    ],
                    if (_maliFisNo case final no?) ...[
                      const SizedBox(height: 10),
                      _maliRozet(Icons.receipt_long_rounded, 'Mali fiş kesildi · $no', Renk.basari, Renk.basariZemin, buyuk: true),
                    ],
                  ]),
                ),
                _yapilanOdemeler(gomulu: true),
                Container(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
                  padding: const EdgeInsets.all(14),
                  child: LayoutBuilder(builder: (_, k) {
                    if (k.maxWidth < 380 || dugmeler.length > 2) {
                      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final (i, d) in dugmeler.indexed) ...[if (i > 0) const SizedBox(height: 8), d],
                      ]);
                    }
                    return Row(children: [
                      for (final (i, d) in dugmeler.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: d)],
                    ]);
                  }),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final nakit = _yontem == 'cash';
    final ust = _paraUstu;
    final kismi = _tutarMinor > 0 && _tutarMinor < s.kalan;

    final baslik = Row(children: [
      if (g >= 640)
        TextButton.icon(onPressed: _secimeDon, icon: const Icon(Icons.arrow_back_rounded, size: 18), label: const Text('Masalar'))
      else
        IconButton(tooltip: 'Masalar', onPressed: _secimeDon, icon: const Icon(Icons.arrow_back_rounded, size: 20)),
      const SizedBox(width: 4),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Ödeme İşlemleri', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          Text('${_baslik(s)} · #${s.id}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (kismi)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.info_outline_rounded, size: 13, color: Renk.uyari),
            const SizedBox(width: 3),
            Text('Sonrası kalan ${para(s.kalan - _tutarMinor)}', style: TextStyle(fontSize: 12, color: Renk.uyari)),
          ]),
        Text('KALAN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Renk.soluk, letterSpacing: .4)),
        Text(para(s.kalan), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      ]),
    ]);

    final tutarGirdi = _girdiKutusu(
      etiket: 'Tahsil edilecek (₺)',
      hedef: 'amount',
      metin: _tutar,
      buyuk: true,
    );
    final dusulen = _serbestDusulen;
    final tutarKutusu = dusulen <= 0
        ? tutarGirdi
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            tutarGirdi,
            const SizedBox(height: 4),
            Text('Seçilen ${para(_seciliToplam)} · önceden alınan ${para(dusulen)} düşüldü',
                key: const ValueKey('kasa-serbest'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.basari)),
          ]);
    final verilenKutusu = _girdiKutusu(
      etiket: 'Verilen para (₺)',
      hedef: 'tendered',
      metin: _verilen,
      sag: Text('Para üstü: ${ust == null ? '—' : para(ust, simge: false)} ₺',
          style: TextStyle(fontSize: 12, color: (ust ?? 0) > 0 ? Renk.basari : Renk.ikinci, fontWeight: (ust ?? 0) > 0 ? FontWeight.w700 : null)),
    );

    final presetler = _nakitPresetleri(s.kalan);
    if (genis && h != null) return _masaustuSolBolme(baslik: baslik, tutarKutusu: tutarKutusu, verilenKutusu: verilenKutusu, presetler: presetler, nakit: nakit);

    final ogeler = <Widget>[
      baslik,
      SizedBox(height: ara),
      if (nakit && g >= 640)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: tutarKutusu), const SizedBox(width: 10), Expanded(child: verilenKutusu)])
      else ...[
        tutarKutusu,
        if (nakit) ...[const SizedBox(height: 8), verilenKutusu],
      ],
      if (nakit) ...[
        SizedBox(height: sik ? 4 : 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final p in presetler)
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: Size(0, sik ? 30 : 34)),
              onPressed: () => setState(() {
                _verilen = paraGirdisi(p);
                _hedef = 'tendered';
              }),
              child: Text(para(p)),
            ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Checkbox(value: _yuvarla, onChanged: (v) => setState(() => _yuvarla = v ?? false)),
            Text('Kalanı ${tamSayi(25)} kuruşa yuvarla', style: const TextStyle(fontSize: 12.5)),
          ]),
        ]),
      ],
      SizedBox(height: ara),
      // Telefonda (<700) de tuş takımı: elle tutar girişi (2026-12-29). 700–767 eski düzen.
      if (g >= 768 || g < 700) ...[
        _numpad(borc: false),
        if (!sik && g >= 700) const SizedBox(height: 6),
        if (!sik && g >= 700)
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Klavye de çalışır: rakamlar '),
            TextSpan(text: _hedef == 'tendered' ? 'verilen paraya' : 'tahsil tutarına', style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' yazar · Backspace siler · Enter tahsil eder.'),
          ]),
          style: TextStyle(fontSize: 12, color: Renk.ikinci),
        ),
      ] else
        Wrap(spacing: 6, runSpacing: 6, children: [
          OutlinedButton(onPressed: () => _hizliTutar(1), child: const Text('Tamamı')),
          OutlinedButton(onPressed: () => _hizliTutar(1 / 2), child: const Text('1/2')),
          OutlinedButton(onPressed: () => _hizliTutar(1 / 3), child: const Text('1/3')),
          if ((_detay?.kisi ?? s.kisi ?? 0) > 1)
            OutlinedButton(
              onPressed: () => _tutarYaz((s.kalan / (_detay?.kisi ?? s.kisi)!).ceil()),
              child: Text('Kişi başı (${_detay?.kisi ?? s.kisi})'),
            ),
        ]),
      if (_bahsisAcik) ...[
        const SizedBox(height: 10),
        FormAlani(
          etiket: 'Bahşiş (₺)',
          ipucu: 'Adisyona işlemez; Z raporunda ayrı izlenir',
          child: TextField(
            controller: _bahsis,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '0,00'),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ],
      // Tablet / telefon: ödeme geçmişi (1.2.34; sağ "Ödemeler" sekmesi kalktı).
      if (_odemeler.isNotEmpty) ...[
        SizedBox(height: sik ? 6 : 12),
        SizedBox(height: (70.0 + _odemeler.length * 62).clamp(132.0, 260.0), child: _odemeGecmisi()),
      ],
      SizedBox(height: sik ? 8 : 14),
      _bolumBasligi(Icons.wallet_outlined, 'Ödeme yöntemi', sag: _yontem == null ? Text('seçilmedi', style: TextStyle(fontSize: 12, color: Renk.uyari, fontWeight: FontWeight.w600)) : null),
      SizedBox(height: sik ? 6 : 8),
      _yontemIzgarasi(),
      if (_terminalYontemi) ...[SizedBox(height: sik ? 6 : 8), _posKutusu()],
      // Masaüstünde ödeme düğmesi aşağıda SABİT (aşağıda); tablette akışta.
      if (genis && h == null) ...[const SizedBox(height: 10), _odemeDugmesi(yukseklik: 56, buyuk: true)],
    ];

    final icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: ogeler);
    return genis ? SingleChildScrollView(padding: const EdgeInsets.all(16), child: icerik) : Padding(padding: const EdgeInsets.all(12), child: icerik);
  }

  /// Masaüstü sol bölme: üstte başlık + tutar kutuları; ortada tuş takımı
  /// (≈%55) ile ödeme yöntemleri (≈%45) yan yana, pencere boyuna göre
  /// büyür / küçülür; en altta tahsil düğmesi HER ZAMAN görünür.
  Widget _masaustuSolBolme({
    required Widget baslik,
    required Widget tutarKutusu,
    required Widget verilenKutusu,
    required List<int> presetler,
    required bool nakit,
  }) {
    final sik = _sikSol;
    final ara = sik ? 8.0 : 12.0;
    // 1.2.32: tuş takımının yanında ödeme geçmişi (parçalı ödemeler bir
    // bakışta); ödeme yöntemleri aşağıda yan yana (web kasayla aynı düzen).
    final orta = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(flex: 55, child: _numpad(borc: false, doldur: true)),
      const SizedBox(width: 14),
      Expanded(flex: 45, child: _odemeGecmisi()),
    ]);
    return Padding(
      key: const ValueKey('kasa-masaustu-sol'),
      padding: EdgeInsets.fromLTRB(16, sik ? 8 : 14, 16, sik ? 10 : 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        baslik,
        SizedBox(height: sik ? 6 : 10),
        if (nakit)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: tutarKutusu), const SizedBox(width: 10), Expanded(child: verilenKutusu)])
        else
          tutarKutusu,
        if (nakit) ...[
          SizedBox(height: sik ? 4 : 8),
          SizedBox(
            height: sik ? 30 : 34,
            child: Row(children: [
              for (final p in presetler) ...[
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: Size(0, sik ? 30 : 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: () => setState(() {
                    _verilen = paraGirdisi(p);
                    _hedef = 'tendered';
                  }),
                  child: Text(para(p)),
                ),
                const SizedBox(width: 6),
              ],
              const Spacer(),
              Checkbox(value: _yuvarla, visualDensity: VisualDensity.compact, onChanged: (v) => setState(() => _yuvarla = v ?? false)),
              Text('Kalanı ${tamSayi(25)} kuruşa yuvarla', style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
        ],
        SizedBox(height: ara),
        // Orta bölüm boşluğu doldurur; çok uzun pencerede tuşlar dev olmasın
        // diye en çok 520 px (kalan boşluk üst-alt eşit dağılır).
        Expanded(
          child: LayoutBuilder(
            builder: (_, k) => Center(child: SizedBox(height: k.maxHeight.clamp(0.0, 520.0), child: orta)),
          ),
        ),
        SizedBox(height: ara),
        _yontemSirasi(),
        if (_terminalYontemi) ...[SizedBox(height: ara), _posKutusu()],
        if (_bahsisAcik) ...[
          SizedBox(height: ara),
          FormAlani(
            etiket: 'Bahşiş (₺)',
            ipucu: 'Adisyona işlemez; Z raporunda ayrı izlenir',
            child: TextField(
              controller: _bahsis,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: '0,00'),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ],
        SizedBox(height: ara),
        _odemeDugmesi(yukseklik: sik ? 50 : 58, buyuk: true),
      ]),
    );
  }

  /// Tek ödeme yöntemi düğmesi: çerçeveli, renkli simge kutusu + ad;
  /// seçili olan yöntem renginde. Boyu bulunduğu kutuya göre ayarlanır.
  Widget _yontemDugmesi((String, String, String, bool) y) {
    final secili = _seciliYontem(y.$1);
    final t = yontemTonu(y.$1);
    return Material(
      color: secili ? t.zemin : Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? t.kenar : Renk.cizgiKoyu, width: secili ? 2 : 1)),
      child: Dokun(
        key: ValueKey('kasa-yontem-${y.$1}'),
        customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
        onTap: () => _yontemBas(y.$1),
        child: LayoutBuilder(builder: (_, k) {
          // Uzun pencerede düğme büyür: simge ve yazı da büyür.
          final iri = k.maxHeight >= 84;
          // Çok kısa pencerede (ör. %125 ölçekli 1366×768): ince, tek satır.
          final ince = k.maxHeight < 46;
          final ad = Text(y.$2,
              maxLines: ince ? 1 : 2,
              overflow: ince ? TextOverflow.visible : TextOverflow.ellipsis,
              style: TextStyle(fontSize: iri ? 16 : (ince ? 13 : 14), height: 1.15, fontWeight: FontWeight.w600, color: secili ? t.yazi : Renk.yazi));
          final kutu = iri ? 44.0 : (ince ? 26.0 : 34.0);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: iri ? 14 : (ince ? 6 : 10)),
            child: Row(children: [
              Container(
                width: kutu,
                height: kutu,
                decoration: BoxDecoration(color: secili ? Renk.yuzey : t.zemin, borderRadius: koseYuvarlak),
                child: Icon(yontemSimgesi(y.$1, y.$3), size: iri ? 24 : (ince ? 16 : 20), color: t.ikon),
              ),
              SizedBox(width: iri ? 12 : (ince ? 6 : 10)),
              Expanded(child: ince ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: ad) : ad),
              if (secili) Icon(Icons.check_circle_rounded, size: iri ? 20 : (ince ? 16 : 18), color: t.yazi),
            ]),
          );
        }),
      ),
    );
  }

  /// Kısa pencere için dar yöntem düğmesi: simge üstte, ad altta.
  Widget _yontemDugmesiDikey((String, String, String, bool) y) {
    final secili = _seciliYontem(y.$1);
    final t = yontemTonu(y.$1);
    return Material(
      color: secili ? t.zemin : Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? t.kenar : Renk.cizgiKoyu, width: secili ? 2 : 1)),
      child: Dokun(
        key: ValueKey('kasa-yontem-${y.$1}'),
        customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
        onTap: () => _yontemBas(y.$1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(yontemSimgesi(y.$1, y.$3), size: 18, color: t.ikon),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(y.$2, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: secili ? t.yazi : Renk.yazi)),
            ),
          ]),
        ),
      ),
    );
  }

  /// Masaüstü ödeme yöntemleri (1.2.32): tuş takımının ALTINDA yan yana;
  /// yalnız işletmede açık olanlar. 4'e kadar tek sıra, fazlası iki sıra.
  Widget _yontemSirasi() {
    final l = _yontemler;
    if (l.isEmpty) return const SizedBox.shrink();
    // Kısa pencerede (sık düzen) tek sıra: simge üstte, ad altta — tuş
    // takımına yer kalsın.
    final tekSira = _sikSol;
    final sutun = tekSira || l.length <= 4 ? l.length : (l.length / 2).ceil();
    final satir = (l.length / sutun).ceil();
    final boy = tekSira ? 50.0 : 54.0;
    return Column(key: const ValueKey('kasa-yontemler'), children: [
      for (var r = 0; r < satir; r++)
        SizedBox(
          height: boy,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var c = 0; c < sutun; c++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: r * sutun + c >= l.length
                      ? const SizedBox.shrink()
                      : (tekSira ? _yontemDugmesiDikey(l[r * sutun + c]) : _yontemDugmesi(l[r * sutun + c])),
                ),
              ),
          ]),
        ),
    ]);
  }

  /// ÖDEME GEÇMİŞİ (1.2.32): tuş takımının yanında, sağdaki "Ödemeler"
  /// sekmesinin içeriği. Boşsa "Ödeme yok". İşlemler (1.2.33) satırın 3 nokta
  /// menüsünde: sorgula, yöntem değiştir, iptal. İade burada YOK (Ödemeler sekmesi).
  Widget _odemeGecmisi() {
    final basarili = _odemeler.where((p) => p['kind'] == 'payment' && p['status'] == 'succeeded').toList();
    final toplam = basarili.fold<int>(0, (t, p) => t + tamSayi(p['amount_minor']));
    PopupMenuItem<VoidCallback> oge(IconData ikon, String ad, VoidCallback bas, {bool tehlike = false}) => PopupMenuItem<VoidCallback>(
          value: bas,
          height: 40,
          child: Row(children: [
            Icon(ikon, size: 18, color: tehlike ? Renk.hata : Renk.ikinci),
            const SizedBox(width: 10),
            Text(ad, style: TextStyle(fontSize: 14, color: tehlike ? Renk.hata : Renk.yazi)),
          ]),
        );
    return Container(
      key: const ValueKey('kasa-odeme-gecmisi'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
          child: Row(children: [
            Icon(Icons.receipt_long_outlined, size: 16, color: Renk.ikinci),
            const SizedBox(width: 6),
            const Text('Ödeme geçmişi', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (basarili.isNotEmpty) Text('${basarili.length} ödeme · ${para(toplam)}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ]),
        ),
        Expanded(
          child: _odemeler.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.account_balance_wallet_outlined, size: 24, color: Renk.soluk),
                    const SizedBox(height: 6),
                    Text('Ödeme yok', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.soluk)),
                  ]),
                )
              : ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: _odemeler.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _odemeler[i];
                    final iadeMi = p['kind'] == 'refund';
                    final durum = '${p['status'] ?? ''}';
                    final tutar = tamSayi(p['amount_minor']);
                    final iadeToplam = tamSayi(p['refunded_total_minor']);
                    final renk = switch ('${p['status_variant']}') {
                      'success' => Renk.basari,
                      'warning' => Renk.uyari,
                      'danger' => Renk.hata,
                      'info' => Renk.bilgi,
                      _ => Renk.ikinci,
                    };
                    final kilitli = _entegre || p['mali'] != null; // mali cihaz / POS entegrasyonu
                    final yontemDegisir = !kilitli && !iadeMi && durum == 'succeeded' && iadeToplam == 0 &&
                        const ['cash', 'card_present', 'mock', 'demo', null].contains(p['provider']);
                    final menu = <PopupMenuItem<VoidCallback>>[
                      if (durum == 'pending' && _odemeYetkisi) oge(Icons.sync_rounded, 'Durumu sorgula', () => _sorgula(p)),
                      // 2026-12-08: takılı mali ödeme → "alınmadı" olarak kapatılır, yeniden alınabilir.
                      if (durum == 'pending' && _odemeYetkisi && p['provider'] == 'inpos_gmp3')
                        oge(Icons.cancel_outlined, 'İşlemi sonlandır (alınmadı)', () => _maliSonlandir(p), tehlike: true),
                      if (_iadeYetkisi && !iadeMi && yontemDegisir) oge(Icons.swap_horiz_rounded, 'Yöntemi değiştir', () => _yontemDegistir(p)),
                      if (_iadeYetkisi && !kilitli && !iadeMi && durum == 'succeeded' && iadeToplam == 0)
                        oge(Icons.delete_outline_rounded, 'Ödemeyi iptal et', () => _void(p), tehlike: true),
                    ];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Icon(yontemSimgesi(p['method']?.toString(), p['method_icon']?.toString()), size: 16, color: Renk.ikinci),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text('${iadeMi ? 'İade — ' : ''}${p['method_label'] ?? ''}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          ),
                          const SizedBox(width: 6),
                          Text('${iadeMi ? '−' : ''}${para(tutar)}',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                          if (menu.isEmpty)
                            const SizedBox(width: 30)
                          else
                            SizedBox(
                              width: 30,
                              height: 26,
                              child: PopupMenuButton<VoidCallback>(
                                key: ValueKey('odeme-menu-${p['id']}'),
                                tooltip: 'Ödeme işlemleri',
                                padding: EdgeInsets.zero,
                                enabled: !_mesgul,
                                icon: Icon(Icons.more_vert_rounded, size: 18, color: Renk.ikinci),
                                shape: RoundedRectangleBorder(borderRadius: koseYuvarlak),
                                onSelected: (f) => f(),
                                itemBuilder: (_) => menu,
                              ),
                            ),
                        ]),
                        const SizedBox(height: 3),
                        Row(children: [
                          const SizedBox(width: 23),
                          Icon(Icons.schedule_rounded, size: 12, color: Renk.soluk),
                          const SizedBox(width: 2),
                          Text(saatMetni(p['created_at']?.toString()), style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                          const SizedBox(width: 6),
                          Rozet('${p['status_label'] ?? durum}', renk: renk),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              [
                                if (p['cashier'] != null) '${p['cashier']}',
                                if (tamSayi(p['tip_minor']) > 0) '+${para(tamSayi(p['tip_minor']))} bahşiş',
                                if (p['reason'] != null) '${p['reason']}',
                                if (p['suspect'] == true) '⚠ ${p['suspect_reason'] ?? ''}',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: p['suspect'] == true ? Renk.hata : Renk.ikinci),
                            ),
                          ),
                        ]),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Widget _bolumBasligi(IconData ikon, String ad, {Widget? sag}) => Row(children: [
        Icon(ikon, size: 16, color: Renk.ikinci),
        const SizedBox(width: 6),
        Text(ad.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.ikinci, letterSpacing: .5)),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 1, color: Renk.cizgi)),
        if (sag != null) ...[const SizedBox(width: 8), sag],
      ]);

  List<int> _nakitPresetleri(int taban) {
    final l = <int>[taban];
    for (final adim in const [5000, 10000, 20000, 50000]) {
      final y = (taban / adim).ceil() * adim;
      if (y > taban && !l.contains(y)) l.add(y);
    }
    return l.take(4).toList();
  }

  Widget _girdiKutusu({required String etiket, required String hedef, required String metin, bool buyuk = false, Widget? sag, Color? vurgu}) {
    final aktif = _hedef == hedef;
    final renk = vurgu ?? Renk.marka;
    return Dokun(
      borderRadius: koseYuvarlak,
      onTap: () => setState(() {
        _hedef = hedef;
      }),
      child: Container(
        padding: EdgeInsets.fromLTRB(12, _sikSol ? 5 : 8, 12, _sikSol ? 5 : 8),
        decoration: BoxDecoration(
          color: aktif ? (vurgu == null ? Renk.markaAcik : Renk.uyariZemin) : Renk.yuzey,
          borderRadius: koseYuvarlak,
          border: Border.all(color: aktif ? renk : Renk.cizgiKoyu, width: aktif ? 2 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(etiket, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.ikinci))),
            ?sag,
          ]),
          SizedBox(
            height: _sikSol ? 32 : 40,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(metin.isEmpty ? '0,00' : metin,
                  style: TextStyle(fontSize: buyuk ? 24 : 20, fontWeight: FontWeight.w800, color: metin.isEmpty ? Renk.soluk : Renk.yazi)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _numpad({required bool borc, bool doldur = false}) {
    // Masaüstü: tuşlar bölmenin boyunu doldurur, yazı sığmazsa küçülür.
    Widget dolanTus(String etiket, VoidCallback bas, {bool hizli = false, bool sil = false, String? ipucu}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Tooltip(
              message: ipucu ?? '',
              child: Material(
                color: hizli ? Renk.markaAcik : Renk.ic,
                shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: hizli ? Renk.markaKenar : Renk.cizgi)),
                child: Dokun(
                  borderRadius: koseYuvarlak,
                  onTap: bas,
                  child: LayoutBuilder(
                    // Uzun pencerede tuş büyür, yazı da (orantılı) büyür.
                    builder: (_, k) => Padding(
                      padding: const EdgeInsets.all(4),
                      child: Center(child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(etiket,
                            style: TextStyle(
                              fontSize: (hizli || sil ? .66 : 1) * (k.maxHeight * .30).clamp(20.0, 30.0),
                              fontWeight: FontWeight.w600,
                              color: sil ? Renk.hata : (hizli ? Renk.marka : Renk.yazi),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            )),
                      )),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    Widget tus(String etiket, VoidCallback bas, {bool hizli = false, bool sil = false, String? ipucu}) => doldur
        ? dolanTus(etiket, bas, hizli: hizli, sil: sil, ipucu: ipucu)
        : Expanded(
          child: Padding(
            padding: EdgeInsets.all(_sikSol ? 2 : 3),
            child: Tooltip(
              message: ipucu ?? '',
              child: Material(
                color: hizli ? Renk.markaAcik : Renk.ic,
                shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: hizli ? Renk.markaKenar : Renk.cizgi)),
                child: Dokun(
                  borderRadius: koseYuvarlak,
                  onTap: bas,
                  child: SizedBox(
                    height: _tusYuksekligi,
                    child: Center(
                      child: Text(etiket,
                          style: TextStyle(
                            fontSize: (hizli ? 17 : (sil ? 18 : 24)) * (_tusYuksekligi < 48 ? .88 : 1),
                            fontWeight: FontWeight.w600,
                            color: sil ? Renk.hata : (hizli ? Renk.marka : Renk.yazi),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    void rakam(String k) => borc ? _borcTus(k) : _tus(k);
    final hizli1 = borc ? () => _borcHizli(1) : () => _hizliTutar(1);
    final hizli2 = borc ? () => _borcHizli(1 / 2) : () => _hizliTutar(1 / 2);
    final hizli3 = borc ? () => _borcHizli(1 / 3) : () => _hizliTutar(1 / 3);
    final satirlar = [
      Row(children: [tus('1', () => rakam('1')), tus('2', () => rakam('2')), tus('3', () => rakam('3')), tus('Tamamı', hizli1, hizli: true)]),
      Row(children: [tus('4', () => rakam('4')), tus('5', () => rakam('5')), tus('6', () => rakam('6')), tus('1/2', hizli2, hizli: true)]),
      Row(children: [tus('7', () => rakam('7')), tus('8', () => rakam('8')), tus('9', () => rakam('9')), tus('1/3', hizli3, hizli: true)]),
      Row(children: [
        tus('Sil', () => rakam('del'), sil: true),
        tus('0', () => rakam('0')),
        tus(',', () => rakam(',')),
        borc ? tus('Temizle', _borcTemizle, hizli: true, ipucu: 'Seçili kutuyu temizle') : tus('1/n', _bolPenceresi, hizli: true, ipucu: 'Kalanı n kişiye böl'),
      ]),
    ];
    if (doldur) {
      return Column(children: [
        for (final r in satirlar) Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: r.children)),
      ]);
    }
    return Column(children: satirlar);
  }

  Widget _yontemIzgarasi() {
    final g = MediaQuery.sizeOf(context).width;
    final sutun = g >= 768 ? 4 : 2;
    if (_sikSol) {
      // Kısa masaüstü ekranı: 4 sütun, simge + ad tek satır.
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 6, crossAxisSpacing: 6, mainAxisExtent: 40),
        itemCount: _yontemler.length,
        itemBuilder: (_, i) {
          final y = _yontemler[i];
          return _yontemKutusu(y.$1, y.$2, yontemSimgesi(y.$1, y.$3), _seciliYontem(y.$1), () => _yontemBas(y.$1), tekSatir: true);
        },
      );
    }
    if (_masaustuSol) {
      // Geniş masaüstü ekranı: kutular enine uzasa da boyu sabit (yer kaplamasın).
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: 64),
        itemCount: _yontemler.length,
        itemBuilder: (_, i) {
          final y = _yontemler[i];
          return _yontemKutusu(y.$1, y.$2, yontemSimgesi(y.$1, y.$3), _seciliYontem(y.$1), () => _yontemBas(y.$1));
        },
      );
    }
    return GridView.count(
      crossAxisCount: sutun,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: g >= 1024 ? 2.1 : 2.3,
      children: [
        for (final y in _yontemler) _yontemKutusu(y.$1, y.$2, yontemSimgesi(y.$1, y.$3), _seciliYontem(y.$1), () => _yontemBas(y.$1)),
      ],
    );
  }

  Widget _yontemKutusu(String kod, String ad, IconData ikon, bool secili, VoidCallback bas, {String? ton, bool tekSatir = false}) {
    final t = yontemTonu(ton ?? kod);
    if (tekSatir) {
      return Material(
        color: secili ? t.zemin : Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? t.kenar : Renk.cizgi, width: secili ? 2 : 1)),
        child: Dokun(
          key: ValueKey('kasa-yontem-$kod'),
          borderRadius: koseYuvarlak,
          onTap: bas,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Icon(secili ? Icons.check_circle_rounded : ikon, size: 18, color: secili ? t.yazi : t.ikon),
              const SizedBox(width: 6),
              Expanded(
                child: Text(ad,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secili ? t.yazi : Renk.yazi)),
              ),
            ]),
          ),
        ),
      );
    }
    return Material(
      color: secili ? t.zemin : Renk.yuzey,
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? t.kenar : Renk.cizgi, width: secili ? 2 : 1)),
      child: Dokun(
        borderRadius: koseYuvarlak,
        onTap: bas,
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: secili ? Renk.yuzey : t.zemin, borderRadius: koseYuvarlak),
                  child: Icon(ikon, size: 20, color: t.ikon),
                ),
                const SizedBox(height: 5),
                Text(ad,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: secili ? t.yazi : Renk.yazi)),
              ]),
            ),
          ),
          if (secili) Positioned(top: 6, right: 6, child: Icon(Icons.check_circle_rounded, size: 18, color: t.yazi)),
        ]),
      ),
    );
  }

  Widget _posKutusu() {
    final cihaz = _posCihazi;
    if (cihaz != null) return _manuelPosKutusu(cihaz);
    final manuel = _posManuel;
    final p = _pos;
    final String metin;
    if ((p?['simulated'] ?? true) == true) {
      metin = 'Fiziksel kart okuyucu bağlı değil — bu sağlayıcı test/simülasyon amaçlıdır, GERÇEK tahsilat yapmaz. Kartı harici POS cihazınızdan siz okutup tutarı burada manuel onaylayın.';
    } else if (p?['online'] != true) {
      metin = 'Terminal şu an çevrimdışı görünüyor${p?['message'] != null ? ' (${p!['message']})' : ''} — gönderim beklemede kalabilir, tutarı manuel doğrulayın.';
    } else {
      metin = 'Tutar POS terminaline gönderilir; tahsilat yalnız doğrulanmış terminal onayıyla tamamlanır${p?['terminal_id'] != null ? ' (terminal ${p!['terminal_id']})' : ''}.';
    }
    final renk = manuel ? Renk.uyari : Renk.basari;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: manuel ? Renk.uyariZemin : Renk.basariZemin,
        borderRadius: koseYuvarlak,
        border: Border.all(color: manuel ? Renk.uyariKenar : Renk.basariKenar),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(manuel ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded, size: 18, color: renk),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Kart POS: ${p?['provider_label'] ?? 'Durum okunuyor…'}', style: TextStyle(fontWeight: FontWeight.w700, color: renk, fontSize: 13)),
            Text(metin, style: TextStyle(fontSize: 12, color: renk)),
          ]),
        ),
      ]),
    );
  }

  /// Konsolda tanımlı manuel kart POS'u: simülasyon uyarısı yerine sade bilgi
  /// kutusu; birden çok cihaz varsa küçük seçici (oturum boyunca hatırlanır).
  /// Ethernet POS'u seçilince arka planda TCP denemesi (ödemeyi bekletmez).
  void _posErisimDenetle(Json c) {
    final a = posAdres(c);
    if (a == null || _posErisim.tazeMi(a.ip, a.port)) return;
    _posErisim.denetle(a.ip, a.port, posDenetimSuresi(c['zaman_asimi_ms'])).then((ok) {
      if (!mounted) return;
      setState(() {});
      // IP değişmiş olabilir: ağ taraması sunucuya yeni adresi bildirir (10 dk'da en çok bir).
      if (!ok) context.durum.ajan?.posUlasilamadi();
    });
  }

  /// "POS bağlı" / "ulaşılamıyor" / USB durumu satırı (yoksa null).
  (String, Color)? _posBaglantiDurumu(Json c) {
    switch (posBaglanti(c)) {
      case 'ethernet':
        final a = posAdres(c);
        if (a == null) return null;
        return switch (_posErisim.durum(a.ip, a.port)) {
          true => ('POS bağlı', Renk.basari),
          false => ('POS\'a ulaşılamıyor — IP değişmiş olabilir', Renk.uyari),
          null => ('POS bağlantısı denetleniyor…', Renk.ikinci),
        };
      case 'usb':
        final ajan = context.durum.ajan;
        if (ajan == null || !ajan.usbDestekli) return ('USB', Renk.ikinci);
        final seri = c['seri_no']?.toString().trim() ?? '';
        final poslar = ajan.usbCihazlar.where((u) => u.tur == 'pos');
        final bagli = seri.isNotEmpty && ajan.usbCihazlar.any((u) => u.seri == seri) || poslar.isNotEmpty;
        return bagli ? ('USB · POS bağlı', Renk.basari) : ('USB · POS bu cihaza takılı görünmüyor', Renk.uyari);
    }
    return null;
  }

  Widget _manuelPosKutusu(Json cihaz) {
    final l = _manuelCihazlar;
    _posErisimDenetle(cihaz);
    String ad(Json c) => posCihazAdi(c);
    String alt(Json c) => [
          if (posAdres(c) case final a?) a.ip,
          if (posBaglanti(c) == 'usb') 'USB',
          if (c['banka'] != null && '${c['banka']}' != ad(c)) '${c['banka']}',
          if (c['terminal_no'] != null && '${c['terminal_no']}'.isNotEmpty) 'T: ${c['terminal_no']}',
        ].join(' · ');
    final baglanti = _posBaglantiDurumu(cihaz);
    final adres = posAdres(cihaz);
    return Container(
      key: const ValueKey('kasa-manuel-pos'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgiKoyu)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.point_of_sale_outlined, size: 18, color: Renk.bilgi),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Kartı '),
                TextSpan(text: ad(cihaz), style: const TextStyle(fontWeight: FontWeight.w700)),
                if (adres != null) TextSpan(text: ' · ${adres.ip}', style: TextStyle(color: Renk.ikinci)),
                const TextSpan(text: ' cihazında okutun; onaylandıktan sonra tutarı burada onaylayın.'),
              ]),
              style: TextStyle(fontSize: 12.5, color: Renk.yazi),
            ),
          ),
        ]),
        if (baglanti != null)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 4),
            child: Text(baglanti.$1,
                key: const ValueKey('kasa-pos-baglanti'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: baglanti.$2)),
          ),
        if (l.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in l)
              Builder(builder: (_) {
                final secili = tamSayi(c['id']) == tamSayi(cihaz['id']);
                final a = alt(c);
                return Material(
                  color: secili ? Renk.markaAcik : Renk.ic,
                  shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? Renk.marka : Renk.cizgi)),
                  child: Dokun(
                    key: ValueKey('kasa-pos-cihaz-${c['id']}'),
                    customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
                    onTap: () => setState(() => _secilenPosCihazi = tamSayi(c['id'])),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(ad(c), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: secili ? Renk.marka : Renk.yazi)),
                        if (a.isNotEmpty) Text(a, style: TextStyle(fontSize: 11, color: Renk.ikinci)),
                      ]),
                    ),
                  ),
                );
              }),
          ]),
        ],
      ]),
    );
  }

  Widget _odemeDugmesi({double yukseklik = 48, bool buyuk = false}) {
    if (!_odemeYetkisi) return const SizedBox.shrink();
    if (_serbesttenKapanir) {
      return FilledButton(
        style: FilledButton.styleFrom(minimumSize: Size.fromHeight(yukseklik), backgroundColor: Renk.basari, textStyle: TextStyle(fontSize: buyuk ? 18 : 16, fontWeight: FontWeight.w800)),
        onPressed: _odeniyor ? null : _serbesttenKapat,
        child: _odeniyor
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : FittedBox(fit: BoxFit.scaleDown, child: Text('Önceki ödemeden kapat — ${para(_seciliToplam)}')),
      );
    }
    if (_yontem == null) {
      return Container(
        height: yukseklik,
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgiKoyu)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          RotatedBox(quarterTurns: 3, child: Icon(Icons.arrow_forward_rounded, size: 16, color: Renk.ikinci)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(buyuk ? 'Tahsilat için önce yukarıdan ödeme yöntemini seçin' : 'Önce ödeme yöntemini seçin',
                textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
    }
    return FilledButton(
      style: FilledButton.styleFrom(minimumSize: Size.fromHeight(yukseklik), textStyle: TextStyle(fontSize: buyuk ? 18 : 16, fontWeight: FontWeight.w800)),
      onPressed: _odeniyor ? null : _ode,
      child: _odeniyor
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : FittedBox(fit: BoxFit.scaleDown, child: Text('$_odemeDugmeMetni — ${para(_tutarMinor)}')),
    );
  }

  Widget _mobilOdemeCubugu() {
    final y = kasaYontemleri.where((e) => e.$1 == _yontem).firstOrNull;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        border: Border(top: BorderSide(color: Renk.cizgi)),
        boxShadow: [BoxShadow(color: Color(0x1A0F172A), blurRadius: 12, offset: Offset(0, -2))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'Kalan '),
            TextSpan(text: para(_kalan), style: const TextStyle(fontWeight: FontWeight.w800)),
          ])),
          const Spacer(),
          if (y != null) ...[
            Icon(yontemSimgesi(y.$1, y.$3), size: 16, color: Renk.ikinci),
            const SizedBox(width: 4),
            Text(y.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
          ] else
            Text('Yöntem seçilmedi', style: TextStyle(color: Renk.uyari, fontWeight: FontWeight.w600)),
        ]),
        // TELEFON (<700): yöntem seçimi alt çubukta — kaydırmadan tek dokunuşla ödeme.
        if (MediaQuery.sizeOf(context).width < 700 && _yontemler.isNotEmpty && !_serbesttenKapanir) ...[
          const SizedBox(height: 6),
          _telefonYontemSatiri(),
        ],
        const SizedBox(height: 6),
        _odemeDugmesi(),
      ]),
    );
  }

  Widget _telefonYontemSatiri() {
    Widget kutu((String, String, String, bool) y) {
      final on = _seciliYontem(y.$1);
      final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: on ? Renk.marka : Renk.cizgi, width: on ? 2 : 1));
      return Material(
        color: on ? Renk.markaAcik : Renk.yuzey,
        shape: sekil,
        child: Dokun(
          customBorder: sekil,
          onTap: () => _yontemBas(y.$1),
          child: SizedBox(
            height: 42,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(yontemSimgesi(y.$1, y.$3), size: 17, color: on ? Renk.marka : Renk.yazi),
              const SizedBox(width: 5),
              Flexible(
                child: Text(y.$2, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Renk.marka : Renk.yazi)),
              ),
            ]),
          ),
        ),
      );
    }

    final l = _yontemler;
    if (l.length <= 4) {
      return Row(children: [
        for (var i = 0; i < l.length; i++) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: kutu(l[i]))],
      ]);
    }
    // Çok yöntem: ilk 3 + "Diğer" (kalanlar alttan açılan listede); seçili yöntem öndeyse görünür kalır.
    final ilk = l.take(3).toList();
    final kalan = l.skip(3).toList();
    final kalanSecili = kalan.where((y) => _seciliYontem(y.$1)).firstOrNull;
    final digerSekil = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10), side: BorderSide(color: kalanSecili != null ? Renk.marka : Renk.cizgi, width: kalanSecili != null ? 2 : 1));
    final diger = Material(
      color: kalanSecili != null ? Renk.markaAcik : Renk.yuzey,
      shape: digerSekil,
      child: Dokun(
        customBorder: digerSekil,
        onTap: () async {
          final kod = await showModalBottomSheet<String>(
            context: context,
            backgroundColor: Renk.yuzey,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Ödeme yöntemi', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  for (final y in kalan)
                    ListTile(
                      leading: Icon(yontemSimgesi(y.$1, y.$3)),
                      title: Text(y.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                      selected: _seciliYontem(y.$1),
                      onTap: () => Navigator.of(ctx).pop(y.$1),
                    ),
                ]),
              ),
            ),
          );
          if (kod != null && mounted) await _yontemBas(kod);
        },
        child: SizedBox(
          height: 42,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(kalanSecili?.$2 ?? 'Diğer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kalanSecili != null ? Renk.marka : Renk.yazi)),
            ),
            Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: Renk.yazi),
          ]),
        ),
      ),
    );
    return Row(children: [
      for (final y in ilk) ...[Expanded(child: kutu(y)), const SizedBox(width: 6)],
      Expanded(child: diger),
    ]);
  }

  /// Mali cihaz / POS entegrasyonu açık mı (terminal-status.fiscal.active).
  bool get _entegre =>
      ((_pos?['fiscal'] as Map?)?['active']) == true || (_pos?['online'] == true && _pos?['simulated'] == false);

  /// Ödenmiş adisyonun mali fiş numarası (ör. Z3-F4).
  String? get _maliFisNo {
    for (final p in _odemeler) {
      final m = p['mali'];
      if (m is Map && m['durum'] == 'kesildi' && p['status'] == 'succeeded') return '${m['fis']}';
    }
    return null;
  }

  Widget _maliRozet(IconData ikon, String metin, Color renk, Color zemin, {bool buyuk = false}) => Container(
        padding: EdgeInsets.symmetric(horizontal: buyuk ? 12 : 8, vertical: buyuk ? 5 : 2),
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ikon, size: buyuk ? 15 : 12, color: renk),
          const SizedBox(width: 4),
          Text(metin, style: TextStyle(fontSize: buyuk ? 13.5 : 11.5, fontWeight: FontWeight.w700, color: renk)),
        ]),
      );

  /// YAPILAN ÖDEMELER: yöntem simgesi + ad + tutar; mali fiş rozeti; düzelt/kaldır simge düğmeleri.
  Widget _yapilanOdemeler({bool gomulu = false}) {
    bool sirada(Json p) => p['status'] == 'pending' && (p['mali'] is Map) && (p['mali'] as Map)['durum'] == 'sirada';
    final basarili = _odemeler.where((p) => p['kind'] == 'payment' && (p['status'] == 'succeeded' || sirada(p))).toList();
    final iptal = _odemeler.where((p) => p['kind'] == 'payment' && p['status'] == 'cancelled').length;
    if (basarili.isEmpty) return const SizedBox.shrink();
    final toplam = basarili.where((p) => p['status'] == 'succeeded').fold<int>(0, (t, p) => t + tamSayi(p['amount_minor']));
    Widget kutuDugme(IconData ikon, String ipucu, Color renk, VoidCallback? f) => Tooltip(
          message: ipucu,
          child: Dokun(
            borderRadius: BorderRadius.circular(10),
            onTap: f,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.cizgi)),
              child: Icon(ikon, size: 17, color: renk),
            ),
          ),
        );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: gomulu
          ? BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi)))
          : BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Renk.cizgi), color: Renk.yuzey),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: gomulu ? null : Renk.ic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            Icon(Icons.account_balance_wallet_outlined, size: 15, color: Renk.ikinci),
            const SizedBox(width: 6),
            Text('YAPILAN ÖDEMELER', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.ikinci, letterSpacing: .4)),
            const Spacer(),
            Text('${basarili.length} ödeme · ${para(toplam)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ),
        for (final (i, p) in basarili.indexed) ...[
          if (i > 0) Divider(height: 1, color: Renk.cizgi),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: Renk.ic, shape: BoxShape.circle),
                child: Icon(yontemSimgesi(p['method']?.toString(), p['method_icon']?.toString()), size: 19, color: Renk.ikinci),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('${p['method_label'] ?? ''}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ),
                    Text(para(tamSayi(p['amount_minor'])), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    if (tamSayi(p['tip_minor']) > 0)
                      Text(' +${para(tamSayi(p['tip_minor']))}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                  ]),
                  const SizedBox(height: 3),
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${saatMetni(p['created_at']?.toString())}${p['cashier'] != null ? ' · ${p['cashier']}' : ''}',
                        style: TextStyle(fontSize: 12, color: Renk.soluk)),
                    ...switch (p['mali']) {
                      {'durum': 'kesildi', 'fis': final f} => [_maliRozet(Icons.receipt_long_rounded, 'Mali fiş $f', Renk.basari, Renk.basariZemin)],
                      {'durum': 'fiste'} => [_maliRozet(Icons.receipt_long_rounded, 'Mali fişe dahil', Renk.basari, Renk.basariZemin)],
                      {'durum': 'bekliyor'} => [_maliRozet(Icons.schedule_rounded, 'Fiş son ödemede kesilecek', Renk.uyari, Renk.uyariZemin)],
                      {'durum': 'sirada'} => [_maliRozet(Icons.credit_card_rounded, 'Sırada · fişte okutulacak', Renk.marka, Renk.markaAcik)],
                      _ => [
                          if (!_entegre && !_yontemDegisebilir(p))
                            _maliRozet(Icons.credit_card_rounded, 'Terminal onaylı', Renk.ikinci, Renk.ic),
                        ],
                    },
                  ]),
                ]),
              ),
              if (sirada(p)) ...[
                const SizedBox(width: 8),
                kutuDugme(Icons.close_rounded, 'Sıradan çıkar (kart henüz çekilmedi)', Renk.hata, _mesgul ? null : () => _void(p)),
              ] else if (_iadeYetkisi) ...[
                if (_yontemDegisebilir(p)) ...[
                  const SizedBox(width: 8),
                  kutuDugme(Icons.sync_rounded, 'Ödeme yöntemini değiştir', Renk.ikinci, _mesgul ? null : () => _yontemDegistir(p)),
                ],
                if (tamSayi(p['refunded_total_minor']) == 0 && !_entegre && p['mali'] == null) ...[
                  const SizedBox(width: 6),
                  kutuDugme(Icons.delete_outline_rounded, 'Ödemeyi kaldır', Renk.hata, _mesgul ? null : () => _void(p)),
                ],
              ],
            ]),
          ),
        ],
        if (iptal > 0)
          Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Text('$iptal ödeme kaldırıldı — ayrıntısı "Ödemeler" sekmesinde.', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
          ),
      ]),
    );
  }

  /// Mali cihaz / POS entegrasyonu açıkken ya da ödeme mali fişe girdiyse yöntem değişmez.
  bool _yontemDegisebilir(Json p) =>
      !_entegre &&
      p['mali'] == null &&
      const ['cash', 'card_present', 'mock', 'demo', null].contains(p['provider']) &&
      tamSayi(p['refunded_total_minor']) == 0;

  /* ── §1.6 borç: döküm + ödeme bölmesi ── */

  Widget _borcDokumu() {
    final b = _borclu!;
    Widget segment(String k, String ad) => Expanded(
          child: Dokun(
            borderRadius: koseYuvarlak,
            onTap: () => setState(() => _borcSag = k),
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _borcSag == k ? Renk.marka : Renk.ic, borderRadius: koseYuvarlak),
              child: Text(ad, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _borcSag == k ? Colors.white : Renk.yazi)),
            ),
          ),
        );
    final icerik = _borcSag == 'hareket' ? _hareketListesi() : _borcAdisyonlari();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          segment('dokum', 'Adisyon dökümü'),
          const SizedBox(width: 6),
          segment('hareket', 'Hareketler(${_hareketler.length})'),
          const SizedBox(width: 10),
          Flexible(child: Text('${b['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      ),
      const Divider(height: 1),
      if (MediaQuery.sizeOf(context).width >= 1024)
        Expanded(child: icerik)
      else
        ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .45), child: icerik),
    ]);
  }

  Widget _hareketListesi() {
    if (_dokumYukleniyor && _hareketler.isEmpty) return Center(child: Text('Yükleniyor…', style: TextStyle(color: Renk.ikinci)));
    if (_hareketler.isEmpty) return Center(child: Text('Hareket yok.', style: TextStyle(color: Renk.ikinci)));
    String yAd(Object? m) => switch ('$m') { 'cash' => 'Nakit', 'card' => 'Kart', 'transfer' => 'Havale/EFT', 'other' => 'Diğer', _ => '' };
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _hareketler.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final t = _hareketler[i];
        final tur = '${t['type']}';
        final geriAlma = t['reverses_id'] != null;
        final etiket = geriAlma
            ? 'İskonto geri alındı'
            : switch (tur) { 'payment' => 'Tahsilat', 'discount' => 'Borç iskontosu', 'debt_transfer' => 'Adisyon borcu', 'opening' => 'Devir borcu', _ => 'Düzeltme' };
        final tutar = tamSayi(t['amount_minor']);
        final yontem = yAd(t['method']);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('$etiket${t['order_id'] != null ? ' · #${t['order_id']}' : ''}${yontem.isNotEmpty ? ' · $yontem' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  if (t['reversed'] == true) const Rozet('geri alındı'),
                ]),
                Text('${_tarihSaat(t['created_at']?.toString())}${t['performed_by'] != null ? ' · ${t['performed_by']}' : ''}',
                    style: TextStyle(fontSize: 12, color: Renk.soluk)),
                if (!geriAlma && t['note'] != null) Text('${t['note']}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                if (_borcIskontoAcik && tur == 'discount' && !geriAlma && t['reversed'] != true)
                  t['locked'] == true
                      ? Text('Sonrasında ödeme alındı · değiştirilemez', style: TextStyle(fontSize: 11.5, color: Renk.soluk))
                      : Wrap(spacing: 6, children: [
                          OutlinedButton(onPressed: () => _borcIskontoGeriAl(tamSayi(t['id']), tutar.abs(), degistir: true), child: const Text('Değiştir')),
                          OutlinedButton(onPressed: () => _borcIskontoGeriAl(tamSayi(t['id']), tutar.abs(), degistir: false), child: const Text('Kaldır')),
                        ]),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${tutar > 0 ? '+' : ''}${para(tutar)}', style: TextStyle(fontWeight: FontWeight.w700, color: tutar > 0 ? Renk.hata : Renk.basari)),
              Text('kalan ${para(tamSayi(t['balance_after_minor']))}', style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
            ]),
          ]),
        );
      },
    );
  }

  Widget _borcAdisyonlari() {
    final d = _dokum;
    if (d == null) return Center(child: Text('Yükleniyor…', style: TextStyle(color: Renk.ikinci)));
    final siparisler = (d['orders'] as List? ?? const []).whereType<Map>().toList();
    if (siparisler.isEmpty) {
      return _bos(Icons.receipt_outlined, 'Açık adisyon borcu yok',
          'Ödenmemiş adisyon borcu görünmüyor: borç elle girilmiş, adisyonu silinmiş ya da tamamı tahsil edilmiş olabilir. Hareket geçmişi Hareketler sekmesinde.');
    }
    Widget satir(String a, String b, {Color? renk, bool kalin = false, bool cizik = false}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: 12.5, color: (renk ?? Renk.yazi) == Renk.yazi ? Renk.ikinci : (renk ?? Renk.yazi)))),
            Text(b,
                style: TextStyle(fontSize: 13, color: (renk ?? Renk.yazi), fontWeight: kalin ? FontWeight.w700 : FontWeight.w500, decoration: cizik ? TextDecoration.lineThrough : null)),
          ]),
        );
    return ListView(padding: const EdgeInsets.all(10), children: [
      for (final o in siparisler)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Adisyon #${o['order_id']}${o['table'] != null ? ' · ${o['table']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(_tarihSaat(o['at']?.toString()), style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
            ]),
            const SizedBox(height: 6),
            if ((o['items'] as List? ?? const []).isEmpty) Text('Kalem bilgisi yok (adisyon silinmiş olabilir).', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            for (final k in (o['items'] as List? ?? const []).whereType<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, children: [
                        Text('${k['qty']}× ${k['name']}', style: const TextStyle(fontSize: 13)),
                        if (k['is_iade'] == true)
                          Rozet('İade', renk: Renk.hata)
                        else if (k['is_comp'] == true)
                          Rozet('İkram', renk: Renk.bilgi),
                      ]),
                      Text('${para(tamSayi(k['unit_minor']))} / adet · KDV ${_oran(k['tax_rate'])} dahil', style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                    ]),
                  ),
                  Text(para(tamSayi(k['line_total_minor'])),
                      style: TextStyle(fontWeight: FontWeight.w600, decoration: k['is_comp'] == true ? TextDecoration.lineThrough : null)),
                ]),
              ),
            if (tamSayi(o['discount_minor']) > 0) satir('İndirim', '−${para(tamSayi(o['discount_minor']))}', renk: Renk.hata),
            if (tamSayi(o['iskonto_minor']) > 0) satir('Adisyon iskontosu', '−${para(tamSayi(o['iskonto_minor']))}', renk: Renk.uyari),
            const Divider(height: 14),
            satir('Borca yazılan', para(tamSayi(o['amount_minor'])), renk: o['partial'] == true ? Renk.soluk : Renk.hata, kalin: true, cizik: o['partial'] == true),
            for (final i in (o['borc_iskontolari'] as List? ?? const []).whereType<Map>())
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: koseYuvarlak),
                child: Row(children: [
                  Expanded(
                    child: Text(
                        'Borç iskontosu${tamSayi(i['applied_minor']) != tamSayi(i['amount_minor']) ? ' (toplam ${para(tamSayi(i['amount_minor']))} iskontonun payı)' : ''}',
                        style: TextStyle(fontSize: 12, color: Renk.uyari)),
                  ),
                  Text('−${para(tamSayi(i['applied_minor']))}', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.uyari)),
                  if (_borcIskontoAcik)
                    i['locked'] == true
                        ? Padding(padding: EdgeInsets.only(left: 6), child: Text('ödeme sonrası · kilitli', style: TextStyle(fontSize: 11, color: Renk.soluk)))
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            TextButton(onPressed: () => _borcIskontoGeriAl(tamSayi(i['id']), tamSayi(i['amount_minor']), degistir: true), child: const Text('Değiştir')),
                            TextButton(onPressed: () => _borcIskontoGeriAl(tamSayi(i['id']), tamSayi(i['amount_minor']), degistir: false), child: const Text('Kaldır')),
                          ]),
                ]),
              ),
            if (tamSayi(o['tahsil_minor']) > 0) satir('Tahsil edilen', '−${para(tamSayi(o['tahsil_minor']))}', renk: Renk.basari),
            if (o['partial'] == true) satir('Kalan borç', para(tamSayi(o['remaining_minor'])), renk: Renk.hata, kalin: true),
          ]),
        ),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Renk.ic, borderRadius: koseYuvarlak),
        child: Column(children: [
          satir('Toplam KDV (fiyatlara dahil)', para(tamSayi(d['vat_total_minor']))),
          satir('Güncel borç', para(tamSayi(d['balance_minor'] ?? _bakiye)), renk: Renk.hata, kalin: true),
        ]),
      ),
    ]);
  }

  void _borcTus(String k) {
    if (_hedef != 'iskonto' && _hedef != 'debtTendered') _hedef = 'debt';
    _tus(k);
  }

  void _borcHizli(double oran) => setState(() {
        _borcTutar = paraGirdisi(oran >= 1 ? _bakiye : (_bakiye * oran).ceil());
        _hedef = 'debt';
        _taze = true;
      });

  void _borcTemizle() => setState(() {
        if (_hedef == 'iskonto') {
          _borcIskonto = '';
        } else if (_hedef == 'debtTendered') {
          _borcVerilen = '';
        } else {
          _borcTutar = '';
        }
      });

  Widget _borcOdemeBolmesi(double g) {
    _sikSol = false;
    _masaustuSol = false;
    _tusYuksekligi = 54;
    final b = _borclu!;
    final ad = '${b['name'] ?? ''}';
    final f = _sonBorcFisi;
    final genis = g >= 1024;

    if (f != null && _bakiye == 0) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const SizedBox(height: 24),
          Icon(Icons.check_circle_outline_rounded, size: 56, color: Renk.basari),
          const SizedBox(height: 10),
          const Text('Borç tamamen kapandı', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('$ad — ${para(f.tahsil)} tahsil edildi.', style: TextStyle(color: Renk.ikinci)),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            OutlinedButton.icon(onPressed: _borcFisi, icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Tahsilat fişi yazdır')),
            OutlinedButton.icon(onPressed: () => _borcFisi(onizle: true), icon: const Icon(Icons.receipt_outlined, size: 18), label: const Text('Önizle')),
            FilledButton.icon(onPressed: _secimeDon, icon: const Icon(Icons.arrow_back_rounded, size: 18), label: const Text('Şahıslara dön')),
          ]),
        ]),
      );
    }

    final nakit = _borcYontem == 'cash';
    final verilen = paraCoz(_borcVerilen);
    final ust = nakit && verilen != null ? (verilen - _borcTutarMinor).clamp(0, 1 << 40) : null;
    final kismi = _borcTutarMinor > 0 && _borcTutarMinor < _bakiye;
    final iskonto = paraCoz(_borcIskonto) ?? 0;
    final iskontoGecerli = iskonto > 0 && iskonto <= _bakiye;

    final ogeler = <Widget>[
      Row(children: [
        TextButton.icon(onPressed: _secimeDon, icon: const Icon(Icons.arrow_back_rounded, size: 18), label: Text(g >= 640 ? 'Şahıslar' : '')),
        const SizedBox(width: 4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Borç Tahsilatı', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text([ad, if (b['phone'] != null) '${b['phone']}'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (kismi) Text('Sonrası kalan ${para(_bakiye - _borcTutarMinor)}', style: TextStyle(fontSize: 12, color: Renk.uyari)),
          Text('KALAN BORÇ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Renk.soluk, letterSpacing: .4)),
          Text(para(_bakiye), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.hata)),
        ]),
      ]),
      if (f != null) ...[
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Renk.basariZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.basariKenar)),
          child: Row(children: [
            Expanded(child: Text('${para(f.tahsil)} tahsil edildi · kalan ${para(f.kalan)}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w600))),
            TextButton(onPressed: _borcFisi, child: const Text('Fiş yazdır')),
            TextButton(onPressed: () => _borcFisi(onizle: true), child: const Text('Önizle')),
          ]),
        ),
      ],
      const SizedBox(height: 10),
      _girdiKutusu(etiket: 'Tahsil edilecek (₺)', hedef: 'debt', metin: _borcTutar, buyuk: true),
      if (nakit) ...[
        const SizedBox(height: 8),
        _girdiKutusu(
          etiket: 'Verilen para (₺)',
          hedef: 'debtTendered',
          metin: _borcVerilen,
          sag: Text('Para üstü: ${ust == null ? '—' : para(ust, simge: false)} ₺',
              style: TextStyle(fontSize: 12, color: (ust ?? 0) > 0 ? Renk.basari : Renk.ikinci, fontWeight: (ust ?? 0) > 0 ? FontWeight.w700 : null)),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final p in _nakitPresetleri(_borcTutarMinor > 0 ? _borcTutarMinor : _bakiye))
            OutlinedButton(
              onPressed: () => setState(() {
                _borcVerilen = paraGirdisi(p);
                _hedef = 'debtTendered';
              }),
              child: Text(para(p)),
            ),
        ]),
      ],
      const SizedBox(height: 10),
      // Telefonda (<700) borç tahsilatında da tuş takımı (elle tutar).
      if (g >= 768 || g < 700) ...[
        _numpad(borc: true),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Numpad '),
            TextSpan(
                text: _hedef == 'iskonto' ? 'iskonto tutarına' : (_hedef == 'debtTendered' ? 'verilen paraya' : 'tahsil tutarına'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' yazar · yazmak istediğiniz kutuya dokunun.'),
          ]),
          style: TextStyle(fontSize: 12, color: Renk.ikinci),
        ),
      ] else
        Wrap(spacing: 6, children: [
          OutlinedButton(onPressed: () => _borcHizli(1), child: const Text('Tamamı')),
          OutlinedButton(onPressed: () => _borcHizli(1 / 2), child: const Text('½')),
          OutlinedButton(onPressed: () => _borcHizli(1 / 3), child: const Text('⅓')),
        ]),
      if (_borcIskontoAcik) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _hedef == 'iskonto' ? Renk.uyariZemin : null,
            borderRadius: koseYuvarlak,
            border: Border.all(color: _hedef == 'iskonto' ? Renk.uyari : Renk.cizgiKoyu),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: _girdiKutusu(etiket: 'İskonto (₺)', hedef: 'iskonto', metin: _borcIskonto, vurgu: Renk.uyari)),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Renk.uyari, minimumSize: const Size(0, 48)),
                onPressed: iskontoGecerli && !_mesgul ? _borcIskontoYap : null,
                child: const Text('İndir'),
              ),
            ]),
            const SizedBox(height: 4),
            if (_borcIskonto.isNotEmpty)
              iskontoGecerli
                  ? Row(children: [
                      Text('−${para(iskonto)} düşülür', style: TextStyle(fontSize: 12, color: Renk.uyari)),
                      const Spacer(),
                      Text('kalan borç ${para(_bakiye - iskonto)}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                    ])
                  : Text("Tutar 0'dan büyük olmalı, borcu (${para(_bakiye)}) aşamaz.", style: TextStyle(fontSize: 12, color: Renk.hata)),
          ]),
        ),
      ],
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Renk.bilgiZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.bilgiKenar)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Bu tahsilat bir adisyona bağlı değildir. '),
            TextSpan(text: 'Nakit', style: TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: ' seçilirse kasa çekmecesine ve Z raporuna düşer; kart/havale POS akışına girmez.'),
          ]),
          style: TextStyle(fontSize: 12.5, color: Renk.bilgi),
        ),
      ),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: g >= 1024 ? 1.8 : 1.3,
        children: [
          for (final (k, a, i) in const [
            ('cash', 'Nakit', Icons.payments_outlined),
            ('card', 'Kart', Icons.credit_card_rounded),
            ('transfer', 'Havale', Icons.swap_horiz_rounded),
            ('other', 'Diğer', Icons.more_horiz_rounded),
          ])
            _yontemKutusu(k, a, i, _borcYontem == k, () => setState(() => _borcYontem = k), ton: k == 'card' ? 'diger' : k),
        ],
      ),
      const SizedBox(height: 10),
      if (_borcYontem == null)
        Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgiKoyu)),
          child: Text('Tahsilat için önce yukarıdan ödeme yöntemini seçin', style: TextStyle(color: Renk.ikinci, fontWeight: FontWeight.w600)),
        )
      else
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          onPressed: _borcTutarMinor <= 0 || _mesgul ? null : _borcTahsil,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
                '${switch (_borcYontem) { 'cash' => 'Nakit', 'card' => 'Kart', 'transfer' => 'Havale', _ => 'Diğer' }} tahsilatı al — ${para(_borcTutarMinor)}'),
          ),
        ),
    ];

    final icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: ogeler);
    return genis ? SingleChildScrollView(padding: const EdgeInsets.all(16), child: icerik) : Padding(padding: const EdgeInsets.all(12), child: icerik);
  }
}


/* ───────── Kasa yardımcıları ───────── */

/// Kalem seçimi: satır → seçili ADET sıraları (0..adet-1, satırın kendi
/// dökümündeki sırayla; ilk `adet - ödenmemiş` adet ödenmiş sayılır).
/// Sunucuya yalnız adet gider; sıralar ekranda hangi adet kartının
/// işaretli olduğunu göstermek için tutulur.
class _KalemSecimi extends ChangeNotifier {
  final Map<int, Set<int>> _birimler = {};

  bool get bos => _birimler.isEmpty;
  int adet(int id) => _birimler[id]?.length ?? 0;
  Set<int> birimler(int id) => _birimler[id] ?? const {};

  /// Satırın seçilebilir (ödenmemiş) adet sıraları.
  static Iterable<int> odenmemisSiralar(Kalem k) sync* {
    for (var i = k.adet - k.odenmemisAdet; i < k.adet; i++) {
      yield i;
    }
  }

  /// Tek adedi seç / bırak (ödenmiş adet seçilemez).
  void birimDegistir(Kalem k, int i) {
    if (i < k.adet - k.odenmemisAdet || i >= k.adet) return;
    final s = _birimler.putIfAbsent(k.id, () => <int>{});
    if (!s.remove(i)) s.add(i);
    if (s.isEmpty) _birimler.remove(k.id);
    notifyListeners();
  }

  /// Satırın ödenmemiş adetlerinin tamamı seçili mi?
  bool tamami(Kalem k) => k.odenmemisAdet > 0 && adet(k.id) >= k.odenmemisAdet;

  /// Başlık kutusu: tamamı seçiliyse bırak, değilse (hiç / kısmi) tamamını seç.
  void satirDegistir(Kalem k) {
    if (tamami(k)) {
      _birimler.remove(k.id);
    } else {
      _birimler[k.id] = odenmemisSiralar(k).toSet();
    }
    notifyListeners();
  }

  /// Seçimi baştan kurar (parti başlığı: partinin tamamı).
  void hepsiniSec(Iterable<Kalem> ks) {
    _birimler.clear();
    for (final k in ks) {
      final s = odenmemisSiralar(k).toSet();
      if (s.isNotEmpty) _birimler[k.id] = s;
    }
    notifyListeners();
  }

  void temizle() {
    if (_birimler.isEmpty) return;
    _birimler.clear();
    notifyListeners();
  }

  /// Güncel satırlara göre ayıklar: ödenmiş/çıkmış satır düşer; artık
  /// ödenmiş görünen ya da satırdan çıkmış adetler bırakılır, seçili adet
  /// sayısı korunur ama ödenmemiş adede kırpılır.
  bool ayikla(Iterable<Kalem> secilebilir) {
    if (_birimler.isEmpty) return false;
    final satirlar = {for (final k in secilebilir) k.id: k};
    var degisti = false;
    for (final id in _birimler.keys.toList()) {
      final k = satirlar[id];
      if (k == null || k.odenmemisAdet <= 0) {
        _birimler.remove(id);
        degisti = true;
        continue;
      }
      final eski = _birimler[id]!;
      final ilk = k.adet - k.odenmemisAdet;
      final n = eski.length.clamp(0, k.odenmemisAdet);
      final yeni = eski.where((i) => i >= ilk && i < k.adet).toSet();
      for (final i in odenmemisSiralar(k)) {
        if (yeni.length >= n) break;
        yeni.add(i);
      }
      while (yeni.length > n) {
        yeni.remove(yeni.reduce((a, b) => a > b ? a : b));
      }
      if (yeni.length != eski.length || !yeni.containsAll(eski)) {
        degisti = true;
        if (yeni.isEmpty) {
          _birimler.remove(id);
        } else {
          _birimler[id] = yeni;
        }
      }
    }
    if (degisti) notifyListeners();
    return degisti;
  }
}

/// Elle tetiklenen dinlenebilir (ödeme bölmesini setState'siz yeniler).
class _Tetik extends ChangeNotifier {
  void tetikle() => notifyListeners();
}

/// Küçük durum etiketi (8px kuralı: hap değil, köşeli).
class _Etiket extends StatelessWidget {
  const _Etiket(this.metin, {required this.renk, this.ikon});
  final String metin;
  final Color renk;
  final IconData? ikon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: renk.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: renk.withValues(alpha: .28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ikon != null) ...[Icon(ikon, size: 13, color: renk), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              metin,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: renk, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Araç çubuğu düğmesi: renkli zemin + simge (+ isteğe bağlı yazı), 36 px.
class _AracDugmesi extends StatelessWidget {
  const _AracDugmesi(
      {super.key,
      required this.ikon,
      this.ad,
      required this.ipucu,
      required this.renk,
      required this.zemin,
      required this.kenar,
      required this.bas,
      this.basBaglam,
      this.sik = false,
      this.yukseklik = 52});
  final IconData ikon;

  /// Simge üstte, ad altta düzende düğme boyu.
  final double yukseklik;

  /// Aynı düğme, simge üstte / ad altta, verilen boyda (masaüstü satırı).
  _AracDugmesi dikey(double h) =>
      _AracDugmesi(key: key, ikon: ikon, ad: ad, ipucu: ipucu, renk: renk, zemin: zemin, kenar: kenar, bas: bas, basBaglam: basBaglam, yukseklik: h);

  /// Kısa masaüstü ekranı: simge + ad yan yana, ince düğme.
  final bool sik;
  final String? ad;
  final String ipucu;
  final Color renk;
  final Color zemin;
  final Color kenar;
  final VoidCallback? bas;

  /// Dokununca düğmenin konumu gereken eylemler (açılır menü) için.
  final void Function(BuildContext c)? basBaglam;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: ipucu,
      child: Opacity(
        opacity: bas == null ? .5 : 1,
        child: Material(
          color: zemin,
          shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: kenar)),
          child: Dokun(
            customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
            onTap: bas == null ? null : (basBaglam != null ? () => basBaglam!(context) : bas),
            child: sik
                ? SizedBox(
                    height: 36,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(ikon, size: 17, color: renk),
                      if (ad != null) ...[
                        const SizedBox(width: 5),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(ad!, maxLines: 1, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: renk)),
                          ),
                        ),
                      ],
                    ]),
                  )
                : SizedBox(
              height: yukseklik,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: yukseklik >= 54 ? 21 : 20, color: renk),
                if (ad != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(3, 3, 3, 0),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(ad!, maxLines: 1, style: TextStyle(fontSize: yukseklik >= 54 ? 12.5 : 12, fontWeight: FontWeight.w600, color: renk, height: 1.1)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}


/// "Diğer" ödeme seçimi: Nakit / Kart — mali cihaza GÖNDERİLMEZ (2026-12-09).
class _DigerPenceresi extends StatelessWidget {
  const _DigerPenceresi();

  @override
  Widget build(BuildContext context) {
    Widget secenek(String kod, String ad, IconData ikon) {
      final t = yontemTonu(kod);
      return Expanded(
        child: Material(
          color: t.zemin,
          shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: t.kenar, width: 2)),
          child: Dokun(
            key: ValueKey('diger-$kod'),
            customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
            onTap: () => Navigator.of(context).pop(kod),
            child: SizedBox(
              height: 96,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 32, color: t.ikon),
                const SizedBox(height: 6),
                Text(ad, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: t.yazi)),
              ]),
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Renk.yuzey,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: koseYuvarlak),
                child: Icon(Icons.more_horiz_rounded, color: Renk.uyari),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('Diğer ödeme', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close_rounded, color: Renk.ikinci)),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.uyariKenar)),
              child: Text.rich(
                TextSpan(style: TextStyle(fontSize: 13, height: 1.45, color: Renk.yazi), children: const [
                  TextSpan(text: 'Ödeme '),
                  TextSpan(text: 'mali cihaza gönderilmez', style: TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: '; seçtiğiniz yöntemle anında kaydedilir ve raporda normal kart / nakit görünür. '
                      'Mali cihaz ya da POS sorunluyken adisyonu kapatmak için kullanın.'),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            Row(children: [
              secenek('cash', 'Nakit', Icons.payments_outlined),
              const SizedBox(width: 10),
              secenek('credit_card', 'Kart', Icons.credit_card_rounded),
            ]),
          ]),
        ),
      ),
    );
  }
}
