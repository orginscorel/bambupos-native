import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'kalici_dosya.dart';

/// Uygulama ekranda mı? Arka plandayken (simge durumunda / başka uygulama
/// önde) ekran yoklamaları atlanır: pil, işlemci ve veri harcanmaz. Masaüstünde
/// pencere yalnız odağı kaybedince ("inactive") yoklama SÜRER.
bool uygulamaOnde() {
  final s = WidgetsBinding.instance.lifecycleState;
  return s != AppLifecycleState.paused && s != AppLifecycleState.hidden && s != AppLifecycleState.detached;
}

/// Çerez deposu: yazma isteği ANINDA döner, diske sırayla ve birleştirilerek
/// yazılır. Laravel her yanıtta XSRF/oturum çerezini tazelediği için
/// PersistCookieJar her istekte dosya yazıyordu ve yanıt, yazma bitene kadar
/// ekrana ulaşmıyordu (PIN girişi dahil). Okuma bekleyen yazmayı görür.
/// Diske yazan iç depo ATOMİKTİR (bkz. DayanikliCerezDeposu, 2026-10-30).
class _ArkaPlanDepo implements Storage {
  _ArkaPlanDepo(this._ic);
  final Storage _ic;
  final Map<String, String> _bekleyen = {};
  Future<void> _zincir = Future.value();
  bool _planli = false;

  Future<void> _sirala(Future<void> Function() is_) => _zincir = _zincir.then((_) => is_()).catchError((_) {});

  /// Bekleyen bütün yazmalar diske inene kadar bekler (uygulama kapanırken).
  Future<void> bosalt() => _zincir;

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) => _ic.init(persistSession, ignoreExpires);

  @override
  Future<String?> read(String key) async => _bekleyen[key] ?? await _ic.read(key);

  @override
  Future<void> write(String key, String value) {
    _bekleyen[key] = value;
    if (!_planli) {
      _planli = true;
      _sirala(() async {
        _planli = false;
        final yaz = Map.of(_bekleyen);
        for (final e in yaz.entries) {
          await _ic.write(e.key, e.value);
          if (identical(_bekleyen[e.key], e.value)) _bekleyen.remove(e.key);
        }
      });
    }
    return Future.value();
  }

  @override
  Future<void> delete(String key) {
    _bekleyen.remove(key);
    return _sirala(() => _ic.delete(key));
  }

  @override
  Future<void> deleteAll(List<String> keys) {
    _bekleyen.clear();
    return _sirala(() => _ic.deleteAll(keys));
  }
}

/// Sunucudan dönen hata. Mesaj DOĞRUDAN kullanıcıya gösterilir (Laravel
/// doğrulama mesajları zaten Türkçe).
class ApiHata implements Exception {
  ApiHata(this.kod, this.mesaj, [this.govde]);

  /// HTTP durum kodu; null = sunucuya hiç ulaşılamadı.
  final int? kod;
  final String mesaj;
  final Map<String, dynamic>? govde;

  bool get baglantiYok => kod == null;
  bool get oturumYok => kod == 401;
  bool get yetkiYok => kod == 403;

  @override
  String toString() => mesaj;
}

/// Sunucuya son ulaşma durumu (alt şeritteki İnternet simgesi dinler).
/// Her istekte güncellenir; ekranlar birkaç saniyede bir sorduğu için canlıdır.
final ValueNotifier<bool> sunucuBagli = ValueNotifier<bool>(true);
DateTime? sunucuSonYanit;

/// BamBumPOS sunucusu istemcisi.
///
/// Web paneliyle AYNI oturumu kullanır: Laravel oturum çerezi + "beni
/// hatırla" çerezi + cihaz kilidi çerezi diskte kalıcı tutulur; uygulama
/// kapanıp açılınca cihaz eşleşmesi düşmez. Yazma isteklerinde Laravel'in
/// XSRF-TOKEN çerezi X-XSRF-TOKEN başlığına konur.
class Api {
  Api._(this._dio, this._jar, this.taban, [this._depo]);

  static const varsayilanTaban = 'https://bambumpos.com';

  final Dio _dio;
  final CookieJar _jar;
  final _ArkaPlanDepo? _depo;
  final Uri taban;
  final _uuid = const Uuid();

  /// 401 gelince (oturum düştü / cihaz kaldırıldı): önce kurtarma anahtarı
  /// denenir; reddedilirse kabuk aktivasyona döner.
  void Function()? oturumDustu;

  /// Başarılı her YAZMA isteğinden sonra (POST/PUT/PATCH/DELETE) çağrılır:
  /// durum, adisyon değiştiyse senkron merkezine haber verir ve pano
  /// önbelleğini geçersiz sayar (2026-10-30).
  void Function(String yontem, String yol)? yazmaBasarili;

  /// DEVAM EDEN ÖDEME (2026-12-09): adisyonda mali cihazda süren ödeme varken yeni ödeme
  /// denenirse sunucu 422 + aktif_odeme döner → uygulama o ödemenin canlı penceresini açar.
  void Function(Map<String, dynamic> aktifOdeme)? maliOdemeSuruyor;

  static Future<Api> kur({
    String tabanUrl = varsayilanTaban,
    required String kullaniciAjani,
    Map<String, String> ekBasliklar = const {},
    String? destekDizini,
  }) async {
    final dizin = destekDizini ?? (await getApplicationSupportDirectory()).path;
    final depo = _ArkaPlanDepo(DayanikliCerezDeposu('$dizin${Platform.pathSeparator}cerezler${Platform.pathSeparator}'));
    final jar = PersistCookieJar(
      storage: depo,
      // Okunamayan çerez dosyası SİLİNMEZ (yedekten okunur; bozuksa yok sayılır).
      deleteHostCookiesWhenLoadFailed: false,
    );

    return _kur(tabanUrl, kullaniciAjani, jar, ekBasliklar, depo);
  }

  /// Test: istekler gerçek ağa değil verilen bağdaştırıcıya gider.
  @visibleForTesting
  static Api bellekte(HttpClientAdapter bagdastirici, {String tabanUrl = varsayilanTaban}) =>
      _kur(tabanUrl, 'BamBumPOS-Test', CookieJar()).._dio.httpClientAdapter = bagdastirici;

  static Api _kur(String tabanUrl, String kullaniciAjani, CookieJar jar,
      [Map<String, String> ekBasliklar = const {}, _ArkaPlanDepo? depo]) {
    final dio = Dio(BaseOptions(
      baseUrl: tabanUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 20),
      responseType: ResponseType.json,
      // Durum kodunu kendimiz yorumluyoruz (304, 409, 422 ... anlamlı).
      validateStatus: (_) => true,
      headers: {
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
        'User-Agent': kullaniciAjani,
        ...ekBasliklar,
      },
    ));

    final api = Api._(dio, jar, Uri.parse(tabanUrl), depo);
    dio.interceptors.add(CookieManager(jar));
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) async {
      if (o.method != 'GET') {
        final xsrf = await api._xsrf();
        if (xsrf != null) o.headers['X-XSRF-TOKEN'] = xsrf;
      }
      h.next(o);
    }));
    return api;
  }

  Future<String?> _xsrf() async {
    final cerezler = await _jar.loadForRequest(taban);
    for (final c in cerezler) {
      if (c.name == 'XSRF-TOKEN') return Uri.decodeComponent(c.value);
    }
    return null;
  }

  /// İlk açılışta / çerez süresi dolunca XSRF çerezini tazeler.
  Future<void> _xsrfTazele() async {
    try {
      await _dio.get<dynamic>('/cihaz-aktivasyon',
          options: Options(headers: {'Accept': 'text/html'}, responseType: ResponseType.plain));
    } on DioException {
      // Bağlantı yoksa asıl istek zaten anlamlı hatayı verecek.
    }
  }

  /// Cihaz kaldırıldığında / yeniden eşlemede eski oturumu siler.
  Future<void> cerezleriSil() => _jar.deleteAll();

  /// Bekleyen çerez yazmalarını diske indirir (uygulama kapanırken / arka plana geçerken).
  Future<void> diskeYaz() => _depo?.bosalt() ?? Future<void>.value();

  /* ───────── Cihaz kurtarma (2026-10-30) ───────── */

  /// Oturumlu cihaz: sunucudan kurtarma anahtarı alır (sunucu yalnız özetini saklar).
  Future<KurtarmaAnahtari> kurtarmaAnahtariAl() async {
    final v = await post('/api/v1/uygulama/kurtarma-anahtari');
    final a = KurtarmaAnahtari.jsondan(v);
    if (a == null) throw ApiHata(500, 'Kurtarma anahtarı alınamadı.');
    return a;
  }

  /// Çerezleri kaybolmuş cihaz: anahtarla oturumunu geri alır. 401 gelse bile
  /// [oturumDustu] TETİKLENMEZ (kurtarma kendi sonucunu kendisi yorumlar).
  Future<void> kurtar(KurtarmaAnahtari a) async {
    final govde = {'terminal_id': a.terminalId, 'anahtar': a.anahtar};
    var r = await _gonder('POST', '/api/v1/uygulama/kurtar', govde: govde);
    if (r.statusCode == 419) {
      await _xsrfTazele();
      r = await _gonder('POST', '/api/v1/uygulama/kurtar', govde: govde);
    }
    _denetle(r, oturumKancasi: false);
  }

  String yeniIslemKimligi() => _uuid.v4();

  Future<dynamic> get(String yol, {Map<String, dynamic>? sorgu, Duration? zamanAsimi, Map<String, String>? basliklar}) =>
      _istek('GET', yol, sorgu: sorgu, zamanAsimi: zamanAsimi, basliklar: basliklar);

  Future<dynamic> post(String yol, [Object? govde, Map<String, String>? basliklar]) =>
      _istek('POST', yol, govde: govde ?? const {}, basliklar: basliklar);

  Future<dynamic> put(String yol, [Object? govde]) => _istek('PUT', yol, govde: govde ?? const {});

  Future<dynamic> patch(String yol, [Object? govde]) => _istek('PATCH', yol, govde: govde ?? const {});

  Future<dynamic> delete(String yol, [Object? govde]) => _istek('DELETE', yol, govde: govde);

  /// Sunucu kök adresi (ör. https://bambumpos.com).
  String get tabanUrl => _dio.options.baseUrl;

  /// İkili dosya (QR görseli, PDF …) indirir. Oturum çereziyle gider.
  Future<Uint8List?> indir(String yol, {Map<String, dynamic>? sorgu, Map<String, String>? basliklar}) async {
    try {
      final r = await _dio.get<List<int>>(yol,
          queryParameters: sorgu,
          options: Options(responseType: ResponseType.bytes, headers: {'Accept': '*/*', ...?basliklar}));
      if ((r.statusCode ?? 0) >= 200 && (r.statusCode ?? 0) < 300 && r.data != null) return Uint8List.fromList(r.data!);
      throw ApiHata(r.statusCode, _mesaj(r.statusCode ?? 0, null));
    } on DioException {
      throw ApiHata(null, 'Sunucuya ulaşılamıyor. İnternet bağlantısını kontrol edin.');
    }
  }

  /// ETag'li GET: değişmediyse (304) null döner, çağıran elindekini kullanır.
  Future<({dynamic veri, String? etag})?> getEtagli(String yol, String? etag,
      {Map<String, dynamic>? sorgu}) async {
    final r = await _gonder('GET', yol,
        sorgu: sorgu, basliklar: {'If-None-Match': ?etag});
    if (r.statusCode == 304) return null;
    _denetle(r);
    return (veri: r.data, etag: r.headers.value('etag'));
  }

  Future<dynamic> _istek(String yontem, String yol,
      {Map<String, dynamic>? sorgu, Object? govde, Map<String, String>? basliklar, Duration? zamanAsimi}) async {
    var r = await _gonder(yontem, yol, sorgu: sorgu, govde: govde, basliklar: basliklar, zamanAsimi: zamanAsimi);

    // 419 = XSRF çerezi yok/bayat: bir kez tazeleyip yeniden dene.
    if (r.statusCode == 419) {
      await _xsrfTazele();
      r = await _gonder(yontem, yol, sorgu: sorgu, govde: govde, basliklar: basliklar, zamanAsimi: zamanAsimi);
    }

    _denetle(r);
    if (yontem != 'GET') yazmaBasarili?.call(yontem, yol);
    return r.data;
  }

  Future<Response<dynamic>> _gonder(String yontem, String yol,
      {Map<String, dynamic>? sorgu, Object? govde, Map<String, String>? basliklar, Duration? zamanAsimi}) async {
    try {
      final r = await _dio.request<dynamic>(
        yol,
        data: govde,
        queryParameters: sorgu,
        options: Options(method: yontem, headers: basliklar, receiveTimeout: zamanAsimi),
      );
      sunucuSonYanit = DateTime.now();
      sunucuBagli.value = true;
      return r;
    } on DioException catch (e) {
      sunucuBagli.value = false;
      final zaman = e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionTimeout;
      throw ApiHata(null, zaman ? 'Sunucu yanıt vermedi. Bağlantınızı kontrol edin.' : 'Sunucuya ulaşılamıyor. İnternet bağlantısını kontrol edin.');
    }
  }

  void _denetle(Response<dynamic> r, {bool oturumKancasi = true}) {
    final kod = r.statusCode ?? 0;
    if (kod >= 200 && kod < 300) return;

    final govde = r.data is Map<String, dynamic> ? r.data as Map<String, dynamic> : null;
    if (kod == 401 && oturumKancasi) oturumDustu?.call();
    if (kod == 422 && govde?['kod'] == 'mali_odeme_suruyor' && govde?['aktif_odeme'] is Map) {
      try {
        maliOdemeSuruyor?.call((govde!['aktif_odeme'] as Map).cast<String, dynamic>());
      } catch (_) {}
    }
    throw ApiHata(kod, _mesaj(kod, govde), govde);
  }

  static String _mesaj(int kod, Map<String, dynamic>? govde) {
    final hatalar = govde?['errors'];
    if (hatalar is Map && hatalar.isNotEmpty) {
      final ilk = hatalar.values.first;
      if (ilk is List && ilk.isNotEmpty) return ilk.first.toString();
    }
    final m = govde?['message']?.toString();
    if (m != null && m.isNotEmpty && m != 'Server Error') return m;
    return switch (kod) {
      401 => 'Cihaz oturumu sona erdi.',
      403 => 'Bu işlem için yetkiniz yok.',
      404 => 'Kayıt bulunamadı.',
      409 => 'Kayıt başka bir cihazda değişti. Ekran yenilendi, tekrar deneyin.',
      423 => 'Bu cihaz kilitli. Yöneticinize başvurun.',
      429 => 'Çok fazla istek. Biraz sonra tekrar deneyin.',
      >= 500 => 'Sunucuda geçici bir sorun var. Birazdan tekrar deneyin.',
      _ => 'İşlem tamamlanamadı ($kod).',
    };
  }
}
