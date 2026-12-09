import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

/// MALİ CİHAZ (İnPOS m530 / GMP3) — yalnız Windows.
///
/// İnPOS'un sürücüsü 32 bit; 64 bit uygulamanın içine yüklenemez. Bu yüzden
/// kurulumla gelen küçük 32 bit yardımcı (BamBumPOS Connect,
/// `{uygulama}\connect\bambumpos-connect.exe`) cihazı sürer. Bu sınıf:
///   1. Sunucuya sorar: işletmede İnPOS açık mı? (GET /api/v1/fiscal/agent/paket)
///   2. Açıksa lisanslı İnPOS dosyalarını (dll'ler + eşleme aracı) sunucudan
///      indirir (sha256 denetimli) → %LOCALAPPDATA%\BamBumPOS\connect
///   3. Connect'i oraya kopyalar, arka planda başlatır, durmuşsa yeniden açar.
///   4. Connect'in yazdığı durum.json'u okuyup ekrana verir.
/// İnPOS kapalı işletmede hiçbir şey indirmez, hiçbir şey başlatmaz.
class MaliCihaz extends ChangeNotifier {
  MaliCihaz(this._api, this._jeton);

  final Api _api;
  final String _jeton;

  static bool get destekli => Platform.isWindows;

  bool aktif = false;
  String durum = 'Denetleniyor…';
  Map<String, dynamic> son = const {};
  String? hata;

  Timer? _saat;
  bool _kapandi = false;
  bool _hazirlaniyor = false;
  DateTime? _sonBaslatma;

  Map<String, String> get _baslik => {'X-Agent-Token': _jeton};

  Directory get _klasor {
    final yerel = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    return Directory('$yerel\\BamBumPOS\\connect');
  }

  File get _exe => File('${_klasor.path}\\bambumpos-connect.exe');
  File get _durumDosyasi => File('${_klasor.path}\\durum.json');

  /// YEREL KANAL (2026-12-09, Connect 1.1.2+): aynı bilgisayardaki Connect'in canlı durumu
  /// `http://127.0.0.1:PORT/durum` — SALT-OKUR (ödeme yine yalnız sunucudan). Eski Connect'te
  /// port yoktur → null (pencere sunucu yoklamasıyla çalışmaya devam eder).
  int? get yerelPort => aktif ? (son['yerel_port'] as num?)?.toInt() : null;
  HttpClient? _yerelIstemci;

  Future<Map<String, dynamic>?> yerelDurum() async {
    final p = yerelPort;
    if (p == null || _kapandi) return null;
    try {
      final c = _yerelIstemci ??= (HttpClient()..connectionTimeout = const Duration(milliseconds: 400));
      const sure = Duration(milliseconds: 700);
      final rq = await c.getUrl(Uri.parse('http://127.0.0.1:$p/durum')).timeout(sure);
      final rs = await rq.close().timeout(sure);
      final t = await rs.transform(utf8.decoder).join().timeout(sure);
      if (rs.statusCode != 200) return null;
      final j = jsonDecode(t);
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null; // kanal yok / meşgul → sunucu yoklaması yeter
    }
  }

  /// Cihaza bağlı ve fiş kesmeye hazır mı (Connect'in son bildirimine göre).
  bool get hazir => aktif && son['sdk'] == true && son['bagli'] == true && _taze;

  bool get _taze {
    final z = DateTime.tryParse('${son['zaman'] ?? ''}');
    return z != null && DateTime.now().toUtc().difference(z.toUtc()).inSeconds < 45;
  }

  Future<void> baslat() async {
    if (!destekli) return;
    await _hazirla();
    _saat ??= Timer.periodic(const Duration(seconds: 10), (_) => _bekci());
  }

  /// Paket listesi → eksik/değişmiş dosyaları indir → Connect'i kopyala.
  Future<void> _hazirla() async {
    if (_hazirlaniyor || _kapandi) return;
    _hazirlaniyor = true;
    try {
      final r = await _api.get('/api/v1/fiscal/agent/paket', basliklar: _baslik);
      final m = r is Map ? r : const {};
      aktif = m['aktif'] == true;
      if (!aktif) {
        durum = 'Bu işletmede mali cihaz (İnPOS) açık değil';
        notifyListeners();
        return;
      }
      await _klasor.create(recursive: true);
      for (final d in (m['dosyalar'] as List? ?? const [])) {
        if (d is! Map) continue;
        final yol = '${d['yol']}';
        // sdk/* → Connect'in yanına; esleme/* → esleme alt klasörüne.
        final hedef = yol.startsWith('sdk/')
            ? File('${_klasor.path}\\${yol.substring(4)}')
            : yol.startsWith('esleme/')
                ? File('${_klasor.path}\\esleme\\${yol.substring(7)}')
                : null;
        if (hedef == null) continue;
        if (await _ozet(hedef) == d['sha256']) continue;
        durum = 'İnPOS dosyaları indiriliyor…';
        notifyListeners();
        final b = await _api.indir('/api/v1/fiscal/agent/paket/dosya', sorgu: {'yol': yol}, basliklar: _baslik);
        if (b == null || sha256.convert(b).toString() != d['sha256']) {
          throw const FileSystemException('İndirilen dosya doğrulanamadı');
        }
        await hedef.parent.create(recursive: true);
        await _yaz(hedef, b);
      }
      await _connectKopyala();
      hata = null;
      durum = 'Hazırlanıyor…';
    } on ApiHata catch (e) {
      hata = e.mesaj;
      durum = 'Sunucuya ulaşılamadı';
    } catch (e) {
      hata = '$e';
      durum = 'İnPOS dosyaları hazırlanamadı';
    } finally {
      _hazirlaniyor = false;
      notifyListeners();
    }
  }

  /// Kurulumla gelen Connect'i (Program Files, salt-okur) yerel klasöre kopyalar;
  /// İnPOS dll'leri exe'nin YANINDA olmak zorunda.
  Future<void> _connectKopyala() async {
    final kaynak = Directory('${File(Platform.resolvedExecutable).parent.path}\\connect');
    if (!await kaynak.exists()) {
      throw const FileSystemException('Kurulumda BamBumPOS Connect yok — uygulamayı güncelleyin');
    }
    await for (final f in kaynak.list()) {
      if (f is! File) continue;
      final ad = f.uri.pathSegments.last;
      final hedef = File('${_klasor.path}\\$ad');
      if (await _ozet(hedef) == await _ozet(f)) continue;
      // Eski Connect çalışıyorsa exe kilitlidir → durdur, sonra kopyala.
      if (ad.toLowerCase().endsWith('.exe')) await _durdur();
      await _yaz(hedef, await f.readAsBytes());
    }
  }

  Future<void> _yaz(File hedef, List<int> b) async {
    final gecici = File('${hedef.path}.yeni');
    await gecici.writeAsBytes(b, flush: true);
    if (await hedef.exists()) await hedef.delete();
    await gecici.rename(hedef.path);
  }

  Future<String?> _ozet(File f) async {
    if (!await f.exists()) return null;
    return sha256.convert(await f.readAsBytes()).toString();
  }

  /// Her 10 sn: durum.json'u oku; Connect susmuşsa yeniden başlat.
  Future<void> _bekci() async {
    if (_kapandi) return;
    if (!aktif) {
      // İşletme İnPOS'u sonradan açarsa: 10 dakikada bir yeniden sor.
      if (DateTime.now().minute % 10 == 0 && DateTime.now().second < 10) await _hazirla();
      return;
    }
    try {
      if (await _durumDosyasi.exists()) {
        son = (jsonDecode(await _durumDosyasi.readAsString()) as Map).cast<String, dynamic>();
      }
    } catch (_) {/* Connect yazarken okunduysa sonraki turda */}
    if (!_taze && await _exe.exists()) {
      final once = _sonBaslatma;
      if (once == null || DateTime.now().difference(once).inSeconds > 40) await _calistir();
    }
    durum = _durumMetni();
    notifyListeners();
  }

  Future<void> _calistir() async {
    _sonBaslatma = DateTime.now();
    try {
      final taban = _api.tabanUrl.replaceAll(RegExp(r'/+$'), '');
      // Connect tek kopya çalışır (adlı mutex); ikinci başlatma kendiliğinden çıkar.
      await Process.start(
        _exe.path,
        ['--server', taban, '--token', _jeton, '--data-dir', _klasor.path],
        workingDirectory: _klasor.path,
        mode: ProcessStartMode.detached,
      );
      // Ayrık süreçte çıkış kodu okunamaz: 15 sn sonra durum.json hâlâ yoksa/eskiyse
      // Connect kapanmıştır → günlüğün son satırı ekranda görünsün.
      Timer(const Duration(seconds: 15), () async {
        if (_kapandi || _taze) return;
        hata = await _sonGunlukSatiri() ?? 'BamBumPOS Connect açılıp kapandı (.NET Framework 4.8 kurulu mu?)';
        notifyListeners();
      });
      hata = null;
    } catch (e) {
      hata = 'BamBumPOS Connect başlatılamadı: $e';
    }
  }

  Future<void> _durdur() async {
    try {
      await Process.run('taskkill', ['/IM', 'bambumpos-connect.exe', '/F']);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } catch (_) {}
  }

  String _durumMetni() {
    if (hata != null) return hata!;
    if (!_taze) return 'BamBumPOS Connect başlatılıyor…';
    if (son['sdk'] != true) return '${son['son_hata'] ?? 'İnPOS sürücüsü yüklenemedi'}';
    if ('${son['cihaz_seri'] ?? ''}'.length != 12) {
      return 'Cihaz sicil numarası girilmemiş — Entegrasyonlar › POS › İnPOS › ECR seri no';
    }
    if (son['bagli'] != true) return 'Cihaza bağlanılamadı — eşleştirme yapıldı mı, cihaz açık mı?';
    final ecr = son['ecr_state'];
    final ad = ecr is Map ? '${ecr['ad'] ?? ecr['name'] ?? ''}' : '';
    return ad.isEmpty ? 'Cihaz bağlı' : 'Cihaz bağlı · $ad';
  }

  /// İnPOS eşleme aracını (inposgmp3.exe) açar — kurulumda BİR KEZ yapılır.
  Future<String?> eslestir() async {
    final exe = File('${_klasor.path}\\esleme\\inposgmp3.exe');
    if (!await exe.exists()) {
      await _hazirla();
      if (!await exe.exists()) return _bildir('Eşleme aracı indirilemedi');
    }
    // Eşleme sırasında port Connect'te açık kalmasın.
    await _durdur();
    _sonBaslatma = DateTime.now().add(const Duration(seconds: 50));
    try {
      await Process.start(exe.path, const [], workingDirectory: exe.parent.path, mode: ProcessStartMode.detached);
      return null;
    } catch (e) {
      return _bildir('Eşleme aracı açılamadı: $e');
    }
  }

  Future<String?> _sonGunlukSatiri() async {
    try {
      final f = File('${_klasor.path}\\connect.log');
      if (!await f.exists()) return null;
      final satirlar = (await f.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
      return satirlar.isEmpty ? null : 'Connect: ${satirlar.last.trim()}';
    } catch (_) {
      return null;
    }
  }

  String _bildir(String m) {
    hata = m;
    durum = m;
    notifyListeners();
    return m;
  }

  /// Eşleme bitince Connect'i hemen yeniden başlatır.
  Future<void> yenidenBaslat() async {
    await _durdur();
    await _hazirla();
    await _calistir();
  }

  @override
  void dispose() {
    _kapandi = true;
    _saat?.cancel();
    super.dispose();
  }
}
