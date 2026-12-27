// KALICI GÖRSEL ÖNBELLEĞİ (2026-12-27, 1.2.208).
//
// "Ürünlere görsel yüklendiğinde bir kez indirsin, cihazda saklasın; görsel kalkınca
// kaldırsın; her seferinde webden indirmeye zaman harcamasın."
//
// Varsayılan önbellek (cached_network_image) geçici klasörde (işletim sistemi
// temizleyebilir), en fazla 200 dosya tutuyor ve 7 günde bir sunucuya yeniden
// soruyordu: 200+ ürünlü menüde görseller sürekli yeniden iniyordu.
//
// Burada:
//  • Dosyalar uygulama destek klasöründe (kalıcı) `bambum_gorsel/` altında.
//  • Sunucu her yüklemeye YENİ rastgele dosya adı verir (aynı adreste içerik değişmez),
//    bu yüzden indirilen görsel 1 yıl geçerli sayılır: bir daha sunucuya sorulmaz.
//  • 5000 dosyaya kadar tutulur.
//  • Menü geldiğinde [esitle]: menüden kalkan görseller cihazdan silinir, yeni gelenler
//    arka planda (aynı anda 3) bir kez indirilir — kasada ilk açılışta da beklenmez.
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:file/file.dart' as fs;
import 'package:file/local.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

class GorselOnbellek {
  GorselOnbellek._();

  static const _gecerlilik = Duration(days: 365);

  /// Müşteri ekranı ayrı süreçte/motorda çalışır (Windows ikinci süreç, Android sunum
  /// motoru): aynı önbellek kayıt dosyasını iki süreç birden yazmasın diye kendi klasörü.
  /// runApp'ten ÖNCE ayarlanır.
  static bool ikinciEkran = false;
  static String get _anahtar => ikinciEkran ? 'bambum_gorsel_me' : 'bambum_gorsel';

  /// Tüm ürün / kategori görselleri bu yöneticiden geçer (CachedNetworkImage.cacheManager).
  /// Müşteri ekranı (ikinci süreç/motor) 1.2.208 öncesindeki gibi varsayılan önbelleği kullanır:
  /// kalıcı yönetici orada görsel getiremiyordu (müşteri ekranında harf yer tutucu kalıyordu, 2026-12-27).
  static BaseCacheManager get yonetici => ikinciEkran ? DefaultCacheManager() : _kalici;

  static final CacheManager _kalici = CacheManager(Config(
    _anahtar,
    stalePeriod: _gecerlilik,
    maxNrOfCacheObjects: 5000,
    fileSystem: _KaliciDosyaSistemi(_anahtar),
    fileService: _DegismezHttp(),
  ));

  static bool _calisiyor = false;
  static final Map<String, Set<String>> _bekleyen = {};

  /// Menüdeki güncel görsel adresleri. Önceki listede olup artık olmayanlar cihazdan
  /// silinir, önbellekte olmayanlar arka planda indirilir. Hata olursa sessiz geçer
  /// (görsel yine ekranda istenince iner).
  /// [kume]: listenin kaynağı (ör. 'menu' adisyon kataloğu, 'hizli' hızlı satış). Bir görsel
  /// ancak HİÇBİR kümede kalmadıysa silinir.
  static Future<void> esitle(Iterable<String?> adresler, {String kume = 'menu'}) async {
    // Test ortamında (ağ/eklenti yok) eşitleme yapılmaz.
    if (kIsWeb || ikinciEkran || io.Platform.environment.containsKey('FLUTTER_TEST')) return;
    final yeni = <String>{
      for (final a in adresler)
        if (a != null && a.startsWith('http') && !_svg(a)) a,
    };
    if (_calisiyor) {
      _bekleyen[kume] = yeni; // sürmekte olan eşitleme bitince en son liste işlenir
      return;
    }
    _calisiyor = true;
    try {
      await _esitle(kume, yeni);
      while (_bekleyen.isNotEmpty) {
        final k = _bekleyen.keys.first;
        await _esitle(k, _bekleyen.remove(k)!);
      }
    } catch (e) {
      debugPrint('GorselOnbellek: $e');
    } finally {
      _calisiyor = false;
    }
  }

  static Future<void> _esitle(String kume, Set<String> yeni) async {
    final liste = await _listeDosyasi();
    final kumeler = <String, Set<String>>{};
    try {
      if (liste != null && await liste.exists()) {
        final v = jsonDecode(await liste.readAsString());
        if (v is Map) {
          v.forEach((k, l) => kumeler['$k'] = {...(l as List).whereType<String>()});
        }
      }
    } catch (_) {}
    final eski = kumeler[kume] ?? const <String>{};
    kumeler[kume] = yeni;
    final hepsi = <String>{for (final l in kumeler.values) ...l};

    // 1) Hiçbir listede kalmayan görseller: cihazdan sil.
    for (final a in eski.difference(hepsi)) {
      try {
        await _kalici.removeFile(a);
      } catch (_) {}
    }

    // Listeyi hemen yaz (indirme yarıda kalsa da silme bilgisi kaybolmasın).
    try {
      await liste?.writeAsString(jsonEncode({for (final e in kumeler.entries) e.key: e.value.toList()}), flush: true);
    } catch (_) {}

    // 2) Önbellekte olmayanları arka planda indir (aynı anda 3).
    final eksik = <String>[];
    for (final a in yeni) {
      try {
        if (await _kalici.getFileFromCache(a) == null) eksik.add(a);
      } catch (_) {
        eksik.add(a);
      }
    }
    var i = 0;
    Future<void> isci() async {
      while (i < eksik.length) {
        final a = eksik[i++];
        try {
          await _kalici.downloadFile(a);
        } catch (_) {}
      }
    }

    await Future.wait([for (var n = 0; n < 3; n++) isci()]);
  }

  static bool _svg(String a) => (Uri.tryParse(a)?.path ?? a).toLowerCase().endsWith('.svg');

  static Future<io.File?> _listeDosyasi() async {
    try {
      final d = await getApplicationSupportDirectory();
      return io.File('${d.path}${io.Platform.pathSeparator}${_anahtar}_liste.json');
    } catch (_) {
      return null;
    }
  }
}

/// Önbellek dosyaları geçici klasörde değil, uygulama destek klasöründe (kalıcı).
class _KaliciDosyaSistemi implements FileSystem {
  _KaliciDosyaSistemi(this._anahtar) : _klasor = _olustur(_anahtar);
  final String _anahtar;
  Future<fs.Directory> _klasor;

  static Future<fs.Directory> _olustur(String anahtar) async {
    String kok;
    try {
      kok = (await getApplicationSupportDirectory()).path;
    } catch (_) {
      kok = io.Directory.systemTemp.path; // eklenti yoksa (test) geçici klasör
    }
    final d = const LocalFileSystem().directory('$kok${io.Platform.pathSeparator}$anahtar');
    await d.create(recursive: true);
    return d;
  }

  @override
  Future<fs.File> createFile(String name) async {
    var d = await _klasor;
    if (!await d.exists()) {
      _klasor = _olustur(_anahtar);
      d = await _klasor;
    }
    return d.childFile(name);
  }
}

/// Sunucu görsel adresleri değişmezdir (her yükleme yeni ad): indirilen dosya 1 yıl geçerli.
class _DegismezHttp extends HttpFileService {
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async =>
      _UzunOmurlu(await super.get(url, headers: headers));
}

class _UzunOmurlu implements FileServiceResponse {
  _UzunOmurlu(this._y);
  final FileServiceResponse _y;

  @override
  Stream<List<int>> get content => _y.content;
  @override
  int? get contentLength => _y.contentLength;
  @override
  int get statusCode => _y.statusCode;
  @override
  DateTime get validTill => DateTime.now().add(GorselOnbellek._gecerlilik);
  @override
  String? get eTag => _y.eTag;
  @override
  String get fileExtension => _y.fileExtension;
}
