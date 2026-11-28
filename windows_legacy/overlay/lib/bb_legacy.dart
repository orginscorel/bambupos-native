// BamBumPOS Windows Legacy — sürüm, güncelleme kanalı ve dosya doğrulama.
// Yalnız windows_legacy/ derlemesinde bulunur.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class BbLegacy {
  BbLegacy._();

  /// Yayın sürümü (temel.paket), hazirla.py yazar.
  static const surum = '@@YAYIN@@';

  /// Legacy güncelleme kanalı. Ana uygulamanın /indir/pos/surum.json'ı
  /// OKUNMAZ: Windows 7'ye Windows 10/11 paketi gelemez.
  static const surumAdresi = '/indir/pos-legacy/surum.json';

  /// surum.json'daki `indir` anahtarı.
  static const platform = 'windows_legacy';

  static List<int> _parca(String s) =>
      s.split(RegExp(r'[.+-]')).take(4).map((e) => int.tryParse(e) ?? 0).toList();

  /// Uzak sürüm bu kurulumdan yeni mi? (4 parça: 1.2.53.2 > 1.2.53.1)
  static bool dahaYeni(String uzak) {
    final x = _parca(uzak), y = _parca(surum);
    for (var i = 0; i < 4; i++) {
      final a = i < x.length ? x[i] : 0, b = i < y.length ? y[i] : 0;
      if (a != b) return a > b;
    }
    return false;
  }

  /// İndirilen kurulum dosyasını `<adres>.sha256` ile doğrular. Tutmazsa dosya
  /// silinir ve hata fırlatılır — bozuk/değişmiş dosya ASLA çalıştırılmaz.
  static Future<void> dogrula(File dosya, String adres) async {
    final istemci = HttpClient();
    try {
      final yanit = await (await istemci.getUrl(Uri.parse('$adres.sha256'))).close();
      if (yanit.statusCode != 200) {
        throw 'Doğrulama dosyası alınamadı (HTTP ${yanit.statusCode})';
      }
      final metin = await yanit.transform(utf8.decoder).join();
      final beklenen = metin.trim().split(RegExp(r'\s+')).first.toLowerCase();
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(beklenen)) throw 'Doğrulama dosyası geçersiz';
      final gercek = (await sha256.bind(dosya.openRead()).first).toString();
      if (gercek != beklenen) {
        try {
          await dosya.delete();
        } catch (_) {}
        throw 'İndirilen dosya doğrulanamadı (SHA-256 tutmuyor); kurulum yapılmadı';
      }
    } finally {
      istemci.close(force: true);
    }
  }
}
