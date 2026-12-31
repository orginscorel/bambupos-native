// BAMBUM CUSTOMER DISPLAY — uygulamada müşteri ekranı (web composables/musteriEkran.ts karşılığı).
//
// Kasa/tezgâh açık sepeti aynı cihazın İKİNCİ ekranına yansıtır. Ağ/sunucu gerekmez.
//   • Windows: uygulamanın ikinci bir kopyası `--musteri-ekrani --port=N` ile açılır;
//     çalıştırıcı (windows/runner/main.cpp) onu ikinci monitörde kenarlıksız tam
//     ekran yerleştirir. Veri 127.0.0.1 üzerindeki WebSocket ile akar.
//   • macOS: ikinci monitörde kenarlıksız pencere, aynı süreçte ikinci motor (kanal Android ile aynı).
//   • Android (Sunmi D2 vb. çift ekranlı POS): Presentation API — MainActivity'deki
//     MusteriEkraniKopru ikinci ekranda `secondaryDisplayMain` girişini çalıştırır;
//     veri "bambumpos/musteri_ekrani" kanalıyla gider.
// İkinci ekran algılanırsa (ve cihaz tercihi kapatılmadıysa) otomatik açılır.
// Yayın her zaman zararsızdır: ekran kapalıysa hiçbir şey olmaz, kasa akışı etkilenmez.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'ekran_bilgisi.dart';
import 'kalici_dosya.dart';
import 'monitor_windows.dart';

/// Müşteri ekranına gönderilen anlık görüntü (web MusteriEkranDurum ile aynı alanlar).
class MusteriEkranKalem {
  const MusteriEkranKalem({required this.ad, this.varyant, required this.adet, required this.birim, required this.tutar, this.ikram = false, this.not, this.liste, this.etiket, this.alerjen = const [], this.kalori, this.gram, this.gramBirim});
  final String ad;
  final String? varyant;
  final int adet;
  final int birim;
  final int tutar;
  final bool ikram;
  final String? not;
  /// Happy hour: indirimsiz satır tutarı (üstü çizili) + rozet.
  final int? liste;
  final String? etiket;
  /// Alerjen (2026-12-30): ürün + seçilen seçenekler, katalog biçiminde [{code,name,kind,color}].
  final List<Map<String, dynamic>> alerjen;
  /// Ortalama kalori (birim; 2026-12-30).
  final int? kalori;
  final int? gram;
  final String? gramBirim;

  Map<String, dynamic> json() =>
      {'ad': ad, 'varyant': varyant, 'adet': adet, 'birim_fiyat_minor': birim, 'tutar_minor': tutar, 'ikram': ikram, 'not': not, 'liste_tutar_minor': liste, 'etiket': etiket, if (alerjen.isNotEmpty) 'allergens': alerjen, if (kalori != null) 'kalori': kalori, if (gram != null && gram! > 0) 'gram': gram, if (gram != null && gram! > 0) 'gram_birim': gramBirim ?? 'g'};
}

class MusteriEkrani {
  MusteriEkrani._();
  static final ornek = MusteriEkrani._();

  /// Cihaz tercihi anahtarı: '0' → ikinci ekran olsa da otomatik açma.
  static const otomatikTercih = 'musteri_ekrani_otomatik';

  /// Ekran açık mı (üst çubuk düğmesinin vurgusu için).
  final acik = ValueNotifier<bool>(false);

  String _marka = 'BamBumPOS';
  String? _logo;

  /// İşletme yönetimi ayarları (logo, birim, karsilama, tesekkur, tesekkur_sn).
  Map<String, dynamic> _ayar = const {};
  Map<String, dynamic> _son = {'durum': 'bos', 'kalemler': const []};

  // Windows
  HttpServer? _sunucu;
  final _soketler = <WebSocket>{};
  Process? _surec;
  bool _bagliOldu = false;
  DateTime? _acilis;

  // Android
  static const _kanal = MethodChannel('bambumpos/musteri_ekrani');
  bool _androidAcik = false;

  bool get _windows => !kIsWeb && Platform.isWindows;
  bool get _android => !kIsWeb && Platform.isAndroid;
  // macOS (2026-12-16): aynı süreçte ikinci Flutter motoru + ikinci monitörde pencere
  // (macos/Runner/MainFlutterWindow.swift → BbMusteriEkrani). Kanal sözleşmesi Android ile aynı.
  bool get _mac => !kIsWeb && Platform.isMacOS;
  bool get _kanalli => _android || _mac;

  /// Bu platformda müşteri ekranı kurulabilir mi (düğme yalnız burada görünür).
  bool get destekli => sahteDestekli ?? (_windows || _android || _mac);

  /// Testler: platformu destekli say.
  @visibleForTesting
  bool? sahteDestekli;

  /// Marka (işletme adı + logo adresi) — ekranın başlığı ve bekleme ekranı.
  /// Oturum her yenilendiğinde (≤40 sn) de çağrılır: İşletme yönetimi › Müşteri
  /// ekranı ayarı değişince açık ekran YENİDEN AÇILMADAN güncellenir.
  void marka(String ad, String? logo, [Map<String, dynamic> ayar = const {}]) {
    final once = jsonEncode([_marka, _logo, _ayar]);
    _marka = ad.isEmpty ? 'BamBumPOS' : ad;
    _ayar = ayar;
    _ayarGeldi = true;
    _logoHam = logo;
    _logo = ayar['logo'] == false ? null : logo;
    if (once != jsonEncode([_marka, _logo, _ayar])) {
      _gonder();
      unawaited(_onbellekYaz());
    }
  }

  /* ── AÇILIŞ ÖNBELLEĞİ (2026-12-22, 1.2.185; işletme: "müşteri ekranı önce eski tip açılıyor
     sonra güncelleniyor") ──
     Şablon (tema), reklam/görsel ekleri, marka/logo/ayar sunucudan ekran AÇILDIKTAN sonra
     geliyordu; arada ikinci süreç varsayılan (v4) düzenle çiziyordu. Son hal cihazda
     saklanır: ana süreç açılmadan önce okur (ilk paket şablonlu gider), Windows'ta ikinci
     süreç de `--onbellek=` ile aynı dosyayı runApp'ten önce okur (ilk kare doğru şablon). */
  static const onbellekAdi = 'musteri_ekrani_onbellek.json';
  String? _onbellekYolu;
  bool _onbellekOkundu = false;
  String _yazilan = '';

  Future<String?> _yol() async {
    if (_onbellekYolu != null) return _onbellekYolu;
    try {
      final d = await getApplicationSupportDirectory();
      return _onbellekYolu = '${d.path}${Platform.pathSeparator}$onbellekAdi';
    } catch (_) {
      return null;
    }
  }

  Future<void> _onbellekOku() async {
    if (_onbellekOkundu) return;
    _onbellekOkundu = true;
    try {
      final y = await _yol();
      if (y == null) return;
      final ham = await AtomikDosya.oku(y, gecerli: AtomikDosya.jsonMu);
      if (ham == null) return;
      final v = (jsonDecode(ham) as Map).cast<String, dynamic>();
      final ek = v['ek'];
      if (!_ek.containsKey('tema') && ek is Map) {
        // Oturumdan önce gelen özel gün teması önbellektekinden yenidir.
        _ek = {...ek.cast<String, dynamic>(), if (_ek.containsKey('ozel_gun')) 'ozel_gun': _ek['ozel_gun']};
        _ekHam = jsonEncode(_ek);
      }
      // Oturum henüz marka/ayar vermediyse son bilinen.
      if (!_ayarGeldi) {
        if (v['marka'] is String) _marka = v['marka'] as String;
        if (v['logo'] is String) _logo = v['logo'] as String;
        if (v['ayar'] is Map) _ayar = (v['ayar'] as Map).cast<String, dynamic>();
      }
    } catch (e) {
      debugPrint('müşteri ekranı önbelleği okunamadı: $e');
    }
  }

  Future<void> _onbellekYaz() async {
    if (!_onbellekOkundu && _ek.isEmpty) return; // okunmadan boş hal üstüne yazılmasın
    final ham = jsonEncode({'ek': _ek, 'marka': _marka, 'logo': _logo, 'ayar': _ayar, 'kunye': _kunye, 'ekran': {'oran': fizikselOran}});
    if (ham == _yazilan) return;
    _yazilan = ham;
    try {
      final y = await _yol();
      if (y != null) await AtomikDosya.yaz(y, ham);
    } catch (e) {
      debugPrint('müşteri ekranı önbelleği yazılamadı: $e');
    }
  }

  String? _logoHam;

  /* ── MONİTÖR + EN-BOY TELAFİSİ (2026-12-22, Cofil) ──
     Windows müşteri monitörünü yanlış (örn. 1024×768) çözünürlükte sürerse panel
     görüntüyü gerer. Ekran açılırken monitörün fiziksel boyutu/yerel çözünürlüğü
     okunur, fiziksel oran pakette ('ekran.oran') ekrana gider; görünüm bu oranda
     çizip pencereye yayar. Ayar (İşletme yönetimi › Müşteri ekranı › Ekran en-boy
     oranı) elle verildiyse o geçerlidir. Bilgi sunucuya da bildirilir (konsolda görünür). */
  final monitor = ValueNotifier<EkranBilgisi?>(null);
  Future<void> Function(Map<String, dynamic> govde)? monitorBildir;
  String _bildirilen = '';

  /// Testler / sahte: monitörü elle ver.
  @visibleForTesting
  EkranBilgisi? Function()? sahteMonitor;

  /// Monitörü yeniden oku (ekran açılırken, çözünürlük değişince). Değişirse ekrana + sunucuya gider.
  void monitorYenile() {
    final m = sahteMonitor != null ? sahteMonitor!() : (_windows ? MonitorWindows.oku() : null);
    if (m != null && m != monitor.value) monitor.value = m;
    if (m != null) {
      final g = m.sunucuJson();
      final ham = jsonEncode(g);
      if (ham != _bildirilen && monitorBildir != null) {
        _bildirilen = ham;
        unawaited(monitorBildir!(g).catchError((Object e) {
          _bildirilen = '';
          debugPrint('monitör bildirilemedi: $e');
        }));
      }
    }
    _gonder();
  }

  /// Çözünürlük değişince: monitörü yeniden oku; ekran açıksa yeni boyutta yeniden aç.
  Future<void> yenidenAc() async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final acikti = acik.value;
    if (acikti) await kapat();
    monitorYenile();
    if (acikti) await ac();
  }

  /// Ekrana giden fiziksel oran (ayar elle verildiyse o, yoksa algılanan).
  double? get fizikselOran => ayardanOran(_ayar, monitor.value);

  /// v5 künyesi (2026-12-22): sol panelde şube, kasa adı ve "Kasiyeriniz: …" satırı.
  Map<String, String> _kunye = const {};
  void kunye({String? sube, String? kasa, String? kasiyer}) {
    final k = {'sube': (sube ?? '').trim(), 'kasa': (kasa ?? '').trim(), 'kasiyer': (kasiyer ?? '').trim()};
    if (jsonEncode(k) == jsonEncode(_kunye)) return;
    _kunye = k;
    _gonder();
  }

  /// İşletme ayarı (otomatik aç kapalı mı?) oturumdan geldi mi — gelmeden kendiliğinden açılmaz.
  bool _ayarGeldi = false;

  /* ── Reklam + ürün görselleri (2026-12-14) ──
     Ekran açıkken /api/v1/uygulama/musteri-ekrani'den 5 dk'da bir tazelenir
     (yönetimde eklenen/kaldırılan reklam, yayın tarihleri, ayar). Büyük olduğu
     için her sepet değişiminde değil, yalnız değişince ekrana gider. */
  Future<Map<String, dynamic>?> Function()? ekKaynagi;
  Map<String, dynamic> _ek = const {};
  String _ekHam = '';
  Timer? _ekZamanlayici;

  Future<void> ekTazele() async {
    final f = ekKaynagi;
    if (f == null || !acik.value) return;
    try {
      final v = await f();
      if (v == null) return;
      final ayar = (v['ayar'] as Map?)?.cast<String, dynamic>();
      if (ayar != null) marka('${v['isletme'] ?? _marka}', (v['logo'] as String?) ?? _logoHam, ayar);
      // tema: sunucudaki şablon jetonları (renk/yazı/ölçek) — web ile aynı, sürümsüz güncellenir.
      // ozel_gun: özel gün teması (alanlar.musteri_ekrani); eski sunucu göndermezse oturumdaki son değer.
      final ek = {'reklam': v['reklam'], 'gorseller': v['gorseller'] ?? const {}, 'tema': v['tema'] ?? const {}, 'ozel_gun': v['ozel_gun'] ?? _ek['ozel_gun']};
      final ham = jsonEncode(ek);
      if (ham == _ekHam) return;
      _ekHam = ham;
      _ek = ek;
      _gonder(ekli: true);
      unawaited(_onbellekYaz());
    } catch (e) {
      debugPrint('müşteri ekranı verisi alınamadı: $e');
    }
  }

  /// Oturumdaki özel gün teması (`ozel_gun_temasi`) değişti: açık ekrana hemen gönder.
  void ozelGun(Object? v) {
    if (v == null && !_ek.containsKey('ozel_gun')) return;
    if (jsonEncode(v) == jsonEncode(_ek['ozel_gun'])) return;
    final tam = _ek.containsKey('tema'); // ek (şablon/reklam) henüz gelmediyse yalnız sakla, ilk ek ile gider
    _ek = {..._ek, 'ozel_gun': v};
    if (!tam) return;
    _ekHam = jsonEncode(_ek);
    if (acik.value) _gonder(ekli: true);
    if (_onbellekOkundu) unawaited(_onbellekYaz());
  }

  void _ekBaslat() {
    _ekZamanlayici?.cancel();
    unawaited(ekTazele());
    _ekZamanlayici = Timer.periodic(const Duration(minutes: 5), (_) => ekTazele());
  }

  /// İşletme yönetiminde "Çift ekranlı cihazda otomatik aç" kapatıldı mı.
  bool get _otomatikKapali => _ayar['otomatik'] == false;

  /// Cihaza bağlı ikinci ekran var mı?
  Future<bool> ikinciEkranVar() async {
    try {
      if (_windows) return _monitorSayisi() > 1;
      if (_kanalli) return ((await _kanal.invokeMethod<int>('ekranSayisi')) ?? 0) > 0;
    } catch (_) {}
    return false;
  }

  /// İkinci ekran varsa ve tercih kapalı değilse açar (tezgah/kasa açılışında).
  Future<void> otomatikAc(String? tercih) async {
    if (!otomatikIzinli(tercih)) return;
    if (await ikinciEkranVar()) await ac();
  }

  /// OTOMATİK AÇMA POLİTİKASI (2026-12-15):
  ///  • Cihazda elle açıldıysa ('1') işletme ayarı kapalı olsa da açılır.
  ///  • Cihazda elle kapatıldıysa ('0') ikinci ekran olsa da açılmaz (düğmeyle açılınca geri gelir).
  ///  • Tercih yoksa İşletme yönetimi › Müşteri ekranı › "otomatik aç" ayarı geçerlidir (varsayılan açık).
  bool otomatikIzinli(String? tercih) =>
      destekli && tercih != '0' && (tercih == '1' || (_ayarGeldi && !_otomatikKapali));

  /* ── İKİNCİ EKRAN İZLEME (2026-12-15) ──
     Eskiden ikinci ekran yalnız kasa/tezgâh ekranı açılırken BİR KEZ sorulurdu:
     müşteri monitörü bilgisayardan geç açılırsa / uykudan geç uyanırsa / kablo
     sonradan takılırsa ekran hiç açılmıyordu. Artık birkaç saniyede bir bakılır:
       • ikinci ekran belirince (politika izin veriyorsa) açılır;
       • ikinci ekran kaybolunca kapanır — Windows tam ekran pencereyi birincil
         monitöre taşıyıp kasayı örtmesin; ekran geri gelince yeniden açılır;
       • müşteri ekranı süreci kendiliğinden kapanır/çökerse yeniden açılır
         (dakikada en çok 3 deneme, kasa asla etkilenmez). */
  Timer? _izleyici;
  String? Function()? _tercihOku;
  bool _yoklaniyor = false;
  /// Açık ekran ikinci monitörde mi (elle, tek monitörde açılan deneme penceresi kapatılmaz).
  bool _ikinciEkranda = false;
  final _denemeler = <DateTime>[];
  static const izlemeAraligi = Duration(seconds: 4);

  /// Tezgâh / hızlı satış açılınca çağrılır; tekrar çağrılması zararsızdır.
  void izle(String? Function() tercihOku) {
    _tercihOku = tercihOku;
    if (!destekli) return;
    _izleyici ??= Timer.periodic(izlemeAraligi, (_) => yokla());
    unawaited(yokla());
  }

  void izlemeyiBirak() {
    _izleyici?.cancel();
    _izleyici = null;
  }

  /// Testler: platform yerine sahte ekran sayısı / açma işlemi.
  @visibleForTesting
  Future<bool> Function()? sahteEkranVar;
  @visibleForTesting
  Future<bool> Function()? sahteAc;
  @visibleForTesting
  Future<bool> Function()? sahteAcikMi;

  /// Testler: ekrana giden paketi yakala (Windows soketi / Android kanalı yerine).
  @visibleForTesting
  void Function(String paket)? sahteGonder;
  @visibleForTesting
  void testSifirla() {
    izlemeyiBirak();
    acik.value = false;
    _ikinciEkranda = false;
    _denemeler.clear();
    _ayar = const {};
    _ayarGeldi = false;
    sahteEkranVar = sahteAc = sahteAcikMi = null;
    sahteGonder = null;
    sahteDestekli = null;
  }

  Future<bool> _ekranVar() => sahteEkranVar != null ? sahteEkranVar!() : ikinciEkranVar();

  /// Bir izleme adımı (zamanlayıcı çağırır; testler doğrudan çağırabilir).
  Future<void> yokla() async {
    if (_yoklaniyor || !destekli) return;
    _yoklaniyor = true;
    try {
      final ekran = await _ekranVar();
      if (acik.value) {
        if (!await _halaAcik()) {
          // Süreç/sunum kendiliğinden kapandı: yerel durumu temizle, aşağıda yeniden açılır.
          await _sessizKapat();
        } else {
          if (!ekran && _ikinciEkranda) await _sessizKapat();
          return;
        }
      }
      if (!ekran || !otomatikIzinli(_tercihOku?.call())) return;
      final simdi = DateTime.now();
      _denemeler.removeWhere((t) => simdi.difference(t) > const Duration(minutes: 1));
      if (_denemeler.length >= 3) return;
      _denemeler.add(simdi);
      if (sahteAc != null) {
        if (await sahteAc!()) acik.value = true;
      } else {
        await ac();
      }
      if (acik.value) _ikinciEkranda = true;
    } catch (e) {
      debugPrint('müşteri ekranı izleme: $e');
    } finally {
      _yoklaniyor = false;
    }
  }

  /// Açık sanılan ekran gerçekten açık mı?
  Future<bool> _halaAcik() async {
    if (sahteAcikMi != null) return sahteAcikMi!();
    if (_windows) {
      if (_surec == null) return false;
      // Bağlandıktan sonra tüm bağlantılar koptuysa ya da 45 sn içinde hiç bağlanmadıysa (yavaş Win7 açılışı) süreç yok sayılır.
      if (_bagliOldu) return _soketler.isNotEmpty;
      return DateTime.now().difference(_acilis ?? DateTime.now()) < const Duration(seconds: 45);
    }
    if (_kanalli) {
      try {
        return (await _kanal.invokeMethod<bool>('acikMi')) ?? true;
      } on MissingPluginException {
        return true; // eski yerel köprü
      }
    }
    return true;
  }

  /// İzleyicinin kapatması: cihaz tercihine ('0') DOKUNMAZ, ekran geri gelince yeniden açılır.
  Future<void> _sessizKapat() async {
    if (sahteAc != null) {
      acik.value = false;
    } else {
      await kapat();
    }
    _ikinciEkranda = false;
  }

  Future<void> ac() async {
    if (!destekli || acik.value) return;
    await _onbellekOku();
    try {
      _ikinciEkranda = await ikinciEkranVar();
      if (_windows) {
        await _windowsAc();
      } else if (_kanalli) {
        await _androidAc();
      }
    } catch (e) {
      debugPrint('müşteri ekranı açılamadı: $e');
      acik.value = false;
    }
  }

  Future<void> kapat() async {
    acik.value = false;
    _ikinciEkranda = false;
    _ekZamanlayici?.cancel();
    _ekZamanlayici = null;
    // Her adım ayrı korunur: kopmuş bir soket sürecin/sunucunun kapanmasını engellemesin.
    for (final s in _soketler.toList()) {
      try {
        s.add(jsonEncode({'kapat': true}));
        await s.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    _soketler.clear();
    try {
      _surec?.kill();
    } catch (_) {}
    _surec = null;
    _bagliOldu = false;
    try {
      await _sunucu?.close(force: true);
    } catch (_) {}
    _sunucu = null;
    try {
      if (_androidAcik) await _kanal.invokeMethod('kapat');
    } catch (_) {}
    _androidAcik = false;
  }

  /// Açık siparişi yayınla (kalem yoksa bekleme ekranına döner).
  /// [sadakatQr] (2026-12-19): üye yokken müşteri ekranında gösterilecek bağlanma kodu
  /// ({url, bitis (ms), program}); [sadakat] üye bağlıysa kart özeti.
  void yayinla({String? baslik, required List<MusteriEkranKalem> kalemler, int indirim = 0, int odenen = 0, String durum = 'siparis', Map<String, dynamic>? sadakat, Map<String, dynamic>? sadakatQr, Map<String, dynamic>? oneri, Map<String, dynamic>? oneriPencere, int capraz = 0}) {
    final ara = kalemler.where((k) => !k.ikram).fold<int>(0, (t, k) => t + (k.liste ?? k.tutar));
    // [capraz] (2026-12-20): çapraz kampanya indirimi; kampanyalı satırlar liste (eski) tutarıyla gelir,
    // fark HH'den ayrılıp "Kampanya indirimi" satırında görünür (web capraz_minor).
    final satirInd = kalemler.where((k) => !k.ikram && k.liste != null).fold<int>(0, (t, k) => t + (k.liste! - k.tutar));
    final hh = math.max(0, satirInd - capraz);
    final toplam = ara - satirInd - indirim;
    _son = {
      'durum': kalemler.isEmpty && durum == 'siparis' ? 'bos' : durum,
      'baslik': baslik,
      'kalemler': [for (final k in kalemler) k.json()],
      'ara_toplam_minor': ara,
      'indirim_minor': indirim,
      'hh_minor': hh,
      'capraz_minor': capraz,
      'toplam_minor': toplam,
      'odenen_minor': odenen,
      'kalan_minor': toplam - odenen,
      'sadakat': sadakat,
      'sadakat_qr': sadakat == null ? sadakatQr : null,
      // Çapraz satış önerisi (2026-12-20): {ad, gorsel, fiyat_minor, urun_id}.
      'oneri': kalemler.isEmpty ? null : oneri,
      // Seçenek penceresi önerileri (sepet boşken de): {tetik:{ad,gorsel,fiyat_minor}, oneriler:[{urun_id,ad,gorsel,fiyat_minor,secili}]}.
      'oneri_pencere': oneriPencere,
    };
    _gonder();
  }

  /// Ödeme tamam: "Teşekkür ederiz" (birkaç saniye sonra bekleme ekranı).
  /// [sadakat] verilirse teşekkür sahnesinde güncel damga ızgarası çıkar (islendi: true).
  void odendi(int toplam, {Map<String, dynamic>? sadakat}) {
    _son = {'durum': 'odendi', 'kalemler': const [], 'toplam_minor': toplam, 'ara_toplam_minor': toplam, 'indirim_minor': 0, 'odenen_minor': toplam, 'kalan_minor': 0, 'sadakat': ?sadakat};
    _gonder();
  }

  void bosalt() {
    _son = {'durum': 'bos', 'kalemler': const []};
    _gonder();
  }

  String _paket({bool ekli = false}) =>
      jsonEncode({..._son, 'marka': _marka, 'logo': _logo, 'ayar': _ayar, 'kunye': _kunye, 'ekran': {'oran': fizikselOran}, if (ekli) 'ek': _ek, 'ts': DateTime.now().millisecondsSinceEpoch});

  /// TAKILMA ÖNLEMİ (2026-12-20, web 0.38.82): son hal 3 sn'de bir yeniden gönderilir; kaçan bir
  /// yayın (ekran yeniden bağlanırken vb.) eski sepeti ekranda kalıcı bırakmasın. Ekran aynı
  /// içeriği yok sayar (teşekkür süresi vb. sıfırlanmaz).
  Timer? _nabiz;

  /// Açık ekrana son hali (reklam/görsel ekleriyle) baştan gönderir — operatör değişimi vb.
  void yenidenGonder() => _gonder(ekli: true);

  void _gonder({bool ekli = false}) {
    _nabiz ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (acik.value) _gonder();
    });
    if (!acik.value) return;
    final p = _paket(ekli: ekli);
    sahteGonder?.call(p);
    for (final s in _soketler.toList()) {
      try {
        s.add(p);
      } catch (_) {
        _soketler.remove(s);
      }
    }
    if (_androidAcik) _kanal.invokeMethod('gonder', p).ignore();
  }

  /* ── Windows: ikinci süreç + yerel WebSocket ── */

  Future<void> _windowsAc() async {
    monitorYenile();
    _sunucu = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _sunucu!.listen((r) async {
      if (!WebSocketTransformer.isUpgradeRequest(r)) {
        r.response.statusCode = HttpStatus.notFound;
        await r.response.close();
        return;
      }
      final s = await WebSocketTransformer.upgrade(r);
      _soketler.add(s);
      _bagliOldu = true;
      s.add(_paket(ekli: true));
      s.listen((_) {}, onDone: () => _soketler.remove(s), onError: (_) => _soketler.remove(s));
    });
    // İkinci süreç açılışta bu dosyayı okur (son marka/künye/oran dahil); yazma bitmeden başlatılmaz.
    await _onbellekYaz().timeout(const Duration(seconds: 2), onTimeout: () {});
    final yol = await _yol();
    final surec = await Process.start(
      Platform.resolvedExecutable,
      ['--musteri-ekrani', '--port=${_sunucu!.port}', if (yol != null) '--onbellek=$yol'],
      mode: ProcessStartMode.detached,
    );
    _surec = surec;
    _bagliOldu = false;
    _acilis = DateTime.now();
    acik.value = true;
    // Müşteri ekranı süreci yalnız bağlantısı koptuğunda "kapandı" sayılır (ayrık süreçte
    // exitCode gelmez): ilk bağlantıdan sonra tüm soketler kapanırsa izleyici yeniden açar.
    _ekBaslat();
  }

  /// user32 GetSystemMetrics(SM_CMONITORS = 80): bağlı monitör sayısı (Windows 2000+).
  int _monitorSayisi() {
    try {
      final f = DynamicLibrary.open('user32.dll').lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
      return f(80);
    } catch (_) {
      return 1;
    }
  }

  /* ── Android: Presentation ── */

  Future<void> _androidAc() async {
    final ok = await _kanal.invokeMethod<bool>('ac');
    if (ok != true) return;
    _androidAcik = true;
    acik.value = true;
    // İkinci motor kanalını kurana dek ilk paket kaybolabilir: kısa aralıklarla tekrar gönder.
    for (final ms in const [400, 1200, 2500]) {
      Timer(Duration(milliseconds: ms), () => _gonder(ekli: true));
    }
    _ekBaslat();
  }
}
