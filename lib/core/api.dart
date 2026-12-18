import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sunucudan dönen hata. Mesaj DOĞRUDAN kullanıcıya gösterilir (Laravel
/// doğrulama mesajları zaten Türkçe).
class ApiHata implements Exception {
  ApiHata(this.kod, this.mesaj, [this.govde, this.bekle]);

  /// HTTP durum kodu; null = sunucuya hiç ulaşılamadı.
  final int? kod;
  final String mesaj;
  final Map<String, dynamic>? govde;

  /// 429'da sunucunun önerdiği bekleme (Retry-After ya da mesajdaki "N sn").
  final Duration? bekle;

  bool get baglantiYok => kod == null;
  bool get oturumYok => kod == 401;
  bool get yetkiYok => kod == 403;
  bool get cokIstek => kod == 429;

  /// Sahip konsoldan bu telefonun eşlemesini kaldırdı.
  bool get eslesmeKaldirildi => kod == 401 && govde?['eslesme'] == 'kaldirildi';

  @override
  String toString() => mesaj;
}

/// Sunucuya son ulaşma durumu.
final ValueNotifier<bool> sunucuBagli = ValueNotifier<bool>(true);

/// BamBumPOS Patron sunucu istemcisi (patron.bambumpos.com).
///
/// Personel uygulamasıyla AYNI desen: Laravel oturum çerezi + "beni hatırla"
/// çerezi diskte kalıcı tutulur; uygulama kapanıp açılınca eşleme düşmez.
/// Yazma isteklerinde Laravel'in XSRF-TOKEN çerezi X-XSRF-TOKEN başlığına
/// konur; 419 gelirse /eslestir sayfası çağrılıp çerez tazelenir ve istek
/// bir kez yeniden denenir.
class Api {
  Api._(this._dio, this._jar, this.taban);

  static const varsayilanTaban = 'https://patron.bambumpos.com';

  final Dio _dio;
  final CookieJar _jar;
  final Uri taban;

  /// SON YANIT ÖNBELLEĞİ (2026-10-27 hız): seçili GET uçlarının son başarılı
  /// yanıtı diskte tutulur; ekranlar açılırken önce bunu ÇİZER, sunucu yanıtı
  /// gelince günceller (boş ekran/bekleme yok). Eşleme kaldırılınca silinir.
  static SharedPreferences? depo;
  /// Önbellek ön eki (ÇOKLU İŞLETME, 2026-12-14): her işletme hesabının kendi
  /// önbelleği olur. İlk (eski) hesap 'onb:' kullanır → mevcut önbellek korunur.
  static String _onEk = 'onb:';

  static void hesapOnEki(String hesapId) {
    _onEk = onEkFor(hesapId);
    _bellek.clear();
  }

  /// Hesabın önbellek ön eki (ilk hesap 'onb:', diğerleri 'onb:ID:').
  static String onEkFor(String hesapId) => hesapId == 'h0' ? 'onb:' : 'onb:$hesapId:';
  static const _azamiBoyut = 400000; // ~400 KB üstü yanıt saklanmaz
  static final _bellek = <String, dynamic>{};

  static String _anahtar(String yol, Map<String, dynamic>? sorgu, [String? onEk]) {
    final o = onEk ?? _onEk;
    if (sorgu == null || sorgu.isEmpty) return '$o$yol';
    final k = sorgu.keys.toList()..sort();
    return '$o$yol?${k.map((e) => '$e=${sorgu[e]}').join('&')}';
  }

  /// BAŞKA bir işletme hesabının diskteki son yanıtı (salt okur; bellek
  /// önbelleğine yazılmaz → açık hesabın verisiyle karışmaz). İşletme seçme
  /// ekranındaki "son görülen ciro" için.
  static dynamic hesapSonYanit(String hesapId, String yol, {Map<String, dynamic>? sorgu}) {
    final h = depo?.getString(_anahtar(yol, sorgu, onEkFor(hesapId)));
    if (h == null) return null;
    try {
      return jsonDecode(h);
    } catch (_) {
      return null;
    }
  }

  /// Bu yol + sorgu için son bilinen yanıt (yoksa null). Senkron: initState'te çağrılır.
  static dynamic sonYanit(String yol, {Map<String, dynamic>? sorgu}) {
    final a = _anahtar(yol, sorgu);
    if (_bellek.containsKey(a)) return _bellek[a];
    final h = depo?.getString(a);
    if (h == null) return null;
    try {
      return _bellek[a] = jsonDecode(h);
    } catch (_) {
      return null;
    }
  }

  static void _sakla(String yol, Map<String, dynamic>? sorgu, dynamic veri) {
    if (veri is! Map && veri is! List) return;
    final a = _anahtar(yol, sorgu);
    _bellek[a] = veri;
    final d = depo;
    if (d == null) return;
    try {
      final h = jsonEncode(veri);
      if (h.length > _azamiBoyut) return;
      d.setString(a, h);
      // En çok 60 kayıt: en eski kullanılan silinir (rapor dönemleri birikmesin).
      final sira = (d.getStringList('onb_sira') ?? <String>[])..remove(a)..add(a);
      while (sira.length > 60) {
        d.remove(sira.removeAt(0));
      }
      d.setStringList('onb_sira', sira);
    } catch (_) {}
  }

  /// Eşleme kaldırılınca / başka kişiyle eşlenince eski işletmenin verisi kalmasın.
  static Future<void> onbellekSil() async {
    _bellek.clear();
    final d = depo;
    if (d == null) return;
    await onbellekSilOnEk(_onEk);
  }

  /// Bir hesabın önbelleğini siler (yollar '/' ile başlar → ön ekler karışmaz).
  static Future<void> onbellekSilOnEk(String onEk) async {
    final d = depo;
    if (d == null) return;
    final silinen = d.getKeys().where((k) => k.startsWith('$onEk/')).toList();
    for (final k in silinen) {
      await d.remove(k);
    }
    final sira = (d.getStringList('onb_sira') ?? <String>[])..removeWhere(silinen.contains);
    await d.setStringList('onb_sira', sira);
  }

  /// 401 gelince (oturum düştü / eşleme kaldırıldı) uygulama eşleme ekranına döner.
  void Function(ApiHata hata)? oturumDustu;

  /// [cerezDizini]: işletme hesabının çerez klasörü (ilk hesap 'cerezler' — eski yer).
  static Future<Api> kur({String tabanUrl = varsayilanTaban, required String kullaniciAjani, String cerezDizini = 'cerezler'}) async {
    final dizin = await getApplicationSupportDirectory();
    final jar = PersistCookieJar(
      storage: FileStorage('${dizin.path}${Platform.pathSeparator}$cerezDizini${Platform.pathSeparator}'),
    );
    return _kur(tabanUrl, kullaniciAjani, jar);
  }

  /// Test ve DEMO kipi: istekler gerçek ağa değil verilen bağdaştırıcıya gider.
  static Api bellekte(HttpClientAdapter bagdastirici, {String tabanUrl = varsayilanTaban}) =>
      _kur(tabanUrl, 'BamBumPOS-Patron-Test', CookieJar()).._dio.httpClientAdapter = bagdastirici;

  static Api _kur(String tabanUrl, String kullaniciAjani, CookieJar jar) {
    final dio = Dio(BaseOptions(
      baseUrl: tabanUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 40),
      sendTimeout: const Duration(seconds: 20),
      responseType: ResponseType.json,
      // Durum kodunu kendimiz yorumluyoruz (401, 419, 422, 429 … anlamlı).
      validateStatus: (_) => true,
      headers: {
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
        'User-Agent': kullaniciAjani,
      },
    ));

    final api = Api._(dio, jar, Uri.parse(tabanUrl));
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
      await _dio.get<dynamic>('/eslestir',
          options: Options(headers: {'Accept': 'text/html'}, responseType: ResponseType.plain, followRedirects: false));
    } on DioException {
      // Bağlantı yoksa asıl istek zaten anlamlı hatayı verecek.
    }
  }

  /// Eşleme kaldırıldığında eski oturum çerezlerini siler.
  Future<void> cerezleriSil() async {
    await onbellekSil();
    await _jar.deleteAll();
  }

  Future<dynamic> get(String yol, {Map<String, dynamic>? sorgu, Duration? zamanAsimi}) =>
      _istek('GET', yol, sorgu: sorgu, zamanAsimi: zamanAsimi);

  Future<dynamic> post(String yol, [Object? govde]) => _istek('POST', yol, govde: govde ?? const {});

  Future<dynamic> put(String yol, [Object? govde]) => _istek('PUT', yol, govde: govde ?? const {});

  Future<dynamic> sil(String yol, {Map<String, dynamic>? sorgu}) => _istek('DELETE', yol, sorgu: sorgu);

  /// Oturumla korunan dosyayı (görev fotoğrafı …) bayt olarak indirir.
  /// 2xx değilse ApiHata.
  Future<Uint8List> indir(String yol, {String kabul = 'image/*'}) async {
    try {
      final r = await _dio.get<List<int>>(yol, options: Options(responseType: ResponseType.bytes, headers: {'Accept': kabul}));
      final kod = r.statusCode ?? 0;
      if (kod < 200 || kod >= 300 || r.data == null) {
        if (kod == 401) oturumDustu?.call(ApiHata(kod, mesajCoz(kod, null)));
        throw ApiHata(kod, mesajCoz(kod, null));
      }
      return Uint8List.fromList(r.data!);
    } on DioException {
      throw ApiHata(null, 'Fotoğraf indirilemedi. Bağlantınızı kontrol edin.');
    }
  }

  /// ÇOK PARÇALI YÜKLEME (fatura belgesi …): [dosyaYolu] ya da [bayt] tek
  /// dosya olarak [alan] adıyla gönderilir. XSRF / 419-yeniden dene / hata
  /// eşlemesi `_istek` ile aynıdır. [ilerleme]: 0..1 gönderim oranı.
  Future<dynamic> yukle(
    String yol, {
    String? dosyaYolu,
    Uint8List? bayt,
    String alan = 'belge',
    String? dosyaAdi,
    Map<String, String> ekAlanlar = const {},
    void Function(double oran)? ilerleme,
    Duration zamanAsimi = const Duration(seconds: 90),
  }) async {
    assert(dosyaYolu != null || bayt != null);
    final ad = dosyaAdi ?? (dosyaYolu?.split(RegExp(r'[\\/]')).last ?? 'belge');
    // FormData bir kez gönderilince yeniden kullanılamaz → her denemede yeniden kurulur.
    Future<FormData> form() async => FormData.fromMap({
          ...ekAlanlar,
          alan: bayt != null ? MultipartFile.fromBytes(bayt, filename: ad) : await MultipartFile.fromFile(dosyaYolu!, filename: ad),
        });
    Future<Response<dynamic>> gonder() async {
      try {
        final r = await _dio.post<dynamic>(
          yol,
          data: await form(),
          options: Options(sendTimeout: zamanAsimi, receiveTimeout: zamanAsimi),
          onSendProgress: ilerleme == null ? null : (g, t) => ilerleme(t <= 0 ? 0 : (g / t).clamp(0.0, 1.0)),
        );
        sunucuBagli.value = true;
        return r;
      } on DioException catch (e) {
        sunucuBagli.value = false;
        final zaman = e.type == DioExceptionType.sendTimeout || e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionTimeout;
        throw ApiHata(null, zaman ? 'Yükleme zaman aşımına uğradı. Bağlantınızı kontrol edin.' : 'Sunucuya ulaşılamıyor. İnternet bağlantısını kontrol edin.');
      } on FileSystemException {
        throw ApiHata(0, 'Dosya okunamadı. Başka bir dosya seçin.');
      }
    }

    var r = await gonder();
    if (r.statusCode == 419) {
      await _xsrfTazele();
      r = await gonder();
    }
    _denetle(r);
    return r.data;
  }

  Future<dynamic> _istek(String yontem, String yol, {Map<String, dynamic>? sorgu, Object? govde, Duration? zamanAsimi}) async {
    var r = await _gonder(yontem, yol, sorgu: sorgu, govde: govde, zamanAsimi: zamanAsimi);

    // 419 = XSRF çerezi yok/bayat: bir kez tazeleyip yeniden dene.
    if (r.statusCode == 419) {
      await _xsrfTazele();
      r = await _gonder(yontem, yol, sorgu: sorgu, govde: govde, zamanAsimi: zamanAsimi);
    }

    _denetle(r);
    if (yontem == 'GET') _sakla(yol, sorgu, r.data);
    return r.data;
  }

  Future<Response<dynamic>> _gonder(String yontem, String yol,
      {Map<String, dynamic>? sorgu, Object? govde, Duration? zamanAsimi}) async {
    try {
      final r = await _dio.request<dynamic>(
        yol,
        data: govde,
        queryParameters: sorgu,
        options: Options(method: yontem, receiveTimeout: zamanAsimi),
      );
      sunucuBagli.value = true;
      return r;
    } on DioException catch (e) {
      sunucuBagli.value = false;
      final zaman = e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionTimeout;
      throw ApiHata(null, zaman ? 'Sunucu yanıt vermedi. Bağlantınızı kontrol edin.' : 'Sunucuya ulaşılamıyor. İnternet bağlantısını kontrol edin.');
    }
  }

  void _denetle(Response<dynamic> r) {
    final kod = r.statusCode ?? 0;
    if (kod >= 200 && kod < 300) return;

    final govde = r.data is Map ? Map<String, dynamic>.from(r.data as Map) : null;
    Duration? bekle;
    if (kod == 429) bekle = beklemeCoz(r.headers.value('retry-after'), govde?['message']?.toString());
    final hata = ApiHata(kod, mesajCoz(kod, govde), govde, bekle);
    if (kod == 401) oturumDustu?.call(hata);
    throw hata;
  }

  /// 429 yanıtından bekleme süresi: önce Retry-After, sonra mesajdaki "N sn".
  /// Hiçbiri yoksa 30 sn. En az 5 sn, en çok 10 dk.
  static Duration beklemeCoz(String? retryAfter, String? mesaj) {
    var sn = int.tryParse(retryAfter?.trim() ?? '');
    if (sn == null && mesaj != null) {
      final m = RegExp(r'(\d+)\s*sn').firstMatch(mesaj);
      if (m != null) sn = int.tryParse(m.group(1)!);
    }
    return Duration(seconds: (sn ?? 30).clamp(5, 600));
  }

  static String mesajCoz(int kod, Map<String, dynamic>? govde) {
    final hatalar = govde?['errors'];
    if (hatalar is Map && hatalar.isNotEmpty) {
      final ilk = hatalar.values.first;
      if (ilk is List && ilk.isNotEmpty) return ilk.first.toString();
    }
    final m = govde?['message']?.toString();
    if (m != null && m.isNotEmpty && m != 'Server Error' && m != 'Unauthenticated.') return m;
    return switch (kod) {
      401 => 'Oturum kapandı. Telefonu yeniden eşleyin.',
      403 => 'Bu bölüm için yetkiniz yok.',
      404 => 'Bu bölüm işletmenizde açık değil.',
      429 => 'Çok fazla istek. Biraz sonra tekrar deneyin.',
      >= 500 => 'Sunucuda geçici bir sorun var. Birazdan tekrar deneyin.',
      _ => 'İşlem tamamlanamadı ($kod).',
    };
  }
}
