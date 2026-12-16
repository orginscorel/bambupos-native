// HAFİF ÇİZİM MODU (2026-12-16).
//
// İşletme: "Windows POS PC'lerde ve Cofil'in PC'sinde tıklarken gecikme, FPS
// kaybı, açılış animasyonunda bile kasma var; ekran kartsız, zayıf her
// bilgisayarda akıcı olmalı."
//
// Ekran kartı sürücüsü olmayan Windows'ta (Microsoft Basic Display/Render)
// çizim tamamen işlemcide yapılır: her animasyon karesi, saydamlık katmanı ve
// tam ekran geçiş işlemciyi doldurur, dokunuşlar sıraya girer.
//
// İşletme: "animasyonları kaldırmadan akıcılığı artır". Bu yüzden:
//   • ZAYIF CİHAZ (otomatik: Windows'ta ekran kartı sürücüsü yok, ≤2 çekirdek ya
//     da <4 GB bellek): animasyonlar AÇIK kalır; yalnız arka plan maliyeti düşer
//     (resim önbelleği küçülür, pahalı süsler — büyük gölge/bulanıklık — sadeleşir).
//   • HAFİF (yalnız cihaz ayarından elle): üstüne animasyonlar da kapanır
//     (MediaQuery disableAnimations — uygulamadaki her animasyon buna bakıyor).
// Görünüm ve işlevler AYNEN kalır. Android / macOS / iOS'ta otomatik açılmaz.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class CizimModu {
  /// Cihaz tercihi anahtarı: 'oto' (varsayılan) | 'hafif' | 'tam'.
  static const tercihAnahtari = 'cizim_modu';

  /// Animasyonlar kapalı mı (yalnız elle 'hafif' seçilince; uygulama kökü dinler).
  static final hafif = ValueNotifier<bool>(false);

  /// Zayıf cihaz ayarları etkin mi (otomatik algılama ya da 'hafif'; 'tam' kapatır).
  static bool zayif = false;

  /// Otomatik algılama sonucu (ayarlar ekranında gösterilir).
  static bool otomatikHafif = false;
  static String donanim = '';
  static String tercih = 'oto';

  /// Açılışta bir kez (runApp'ten önce, ~1 ms).
  static Future<void> kur() async {
    try {
      final b = _algila();
      otomatikHafif = b.hafif;
      donanim = b.ozet;
    } catch (e) {
      debugPrint('çizim modu algılanamadı: $e');
    }
    try {
      tercih = (await SharedPreferences.getInstance()).getString(tercihAnahtari) ?? 'oto';
    } catch (_) {}
    _uygula(acilis: true);
  }

  static Future<void> tercihDegistir(String t) async {
    tercih = t;
    try {
      final p = await SharedPreferences.getInstance();
      t == 'oto' ? await p.remove(tercihAnahtari) : await p.setString(tercihAnahtari, t);
    } catch (_) {}
    _uygula();
  }

  /// Animasyon aç/kapa yalnız açılışta uygulanır: çalışırken değişirse açık
  /// ekranların geçiş katmanları değişir ve ekran durumu (açık adisyon) kaybolabilir.
  static void _uygula({bool acilis = false}) {
    zayif = switch (tercih) { 'hafif' => true, 'tam' => false, _ => otomatikHafif };
    if (acilis) hafif.value = tercih == 'hafif';
    final c = PaintingBinding.instance.imageCache;
    // Varsayılan 100 MB / 1000 resim; zayıf cihazda 48 MB / 400 resim yeter (ürün kartları küçük çözülür).
    c.maximumSizeBytes = zayif ? 48 << 20 : 100 << 20;
    c.maximumSize = zayif ? 400 : 1000;
  }

  static ({bool hafif, String ozet}) _algila() {
    if (kIsWeb || !Platform.isWindows) return (hafif: false, ozet: '');
    final cekirdek = Platform.numberOfProcessors;
    final ramMb = _windowsRamMb();
    final ekran = _windowsEkranKarti();
    final yazilimCizim = ekran.isEmpty || RegExp('basic (display|render)|standard vga|microsoft remote display', caseSensitive: false).hasMatch(ekran);
    final hafif = yazilimCizim || cekirdek <= 2 || (ramMb > 0 && ramMb < 3800);
    final ozet = '${ekran.isEmpty ? 'ekran kartı bilinmiyor' : ekran} · $cekirdek çekirdek · ${ramMb > 0 ? '${(ramMb / 1024).toStringAsFixed(1)} GB' : '? GB'} bellek';
    return (hafif: hafif, ozet: ozet);
  }

  /// kernel32 GlobalMemoryStatusEx → toplam fiziksel bellek (MB).
  static int _windowsRamMb() {
    try {
      final f = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(Pointer<_MemDurum>), int Function(Pointer<_MemDurum>)>('GlobalMemoryStatusEx');
      final p = calloc<_MemDurum>();
      try {
        p.ref.dwLength = sizeOf<_MemDurum>();
        if (f(p) == 0) return 0;
        return p.ref.ullTotalPhys ~/ (1024 * 1024);
      } finally {
        calloc.free(p);
      }
    } catch (_) {
      return 0;
    }
  }

  /// user32 EnumDisplayDevicesW → birincil ekran bağdaştırıcısının adı.
  static String _windowsEkranKarti() {
    try {
      final f = DynamicLibrary.open('user32.dll')
          .lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Pointer<_EkranAygiti>, Uint32), int Function(Pointer<Utf16>, int, Pointer<_EkranAygiti>, int)>('EnumDisplayDevicesW');
      final p = calloc<_EkranAygiti>();
      try {
        String ilk = '';
        for (var i = 0; i < 8; i++) {
          p.ref.cb = sizeOf<_EkranAygiti>();
          if (f(nullptr, i, p, 0) == 0) break;
          final ad = _utf16(p.cast<Uint8>() + 68, 128);
          final birincil = (p.ref.stateFlags & 0x4) != 0; // DISPLAY_DEVICE_PRIMARY_DEVICE
          if (ilk.isEmpty) ilk = ad;
          if (birincil) return ad;
        }
        return ilk;
      } finally {
        calloc.free(p);
      }
    } catch (_) {
      return '';
    }
  }

  static String _utf16(Pointer<Uint8> p, int enCok) {
    final kodlar = <int>[];
    final u = p.cast<Uint16>();
    for (var i = 0; i < enCok; i++) {
      final c = u[i];
      if (c == 0) break;
      kodlar.add(c);
    }
    return String.fromCharCodes(kodlar).trim();
  }
}

/// MEMORYSTATUSEX (64 bayt).
final class _MemDurum extends Struct {
  @Uint32()
  external int dwLength;
  @Uint32()
  external int dwMemoryLoad;
  @Uint64()
  external int ullTotalPhys;
  @Uint64()
  external int ullAvailPhys;
  @Uint64()
  external int ullTotalPageFile;
  @Uint64()
  external int ullAvailPageFile;
  @Uint64()
  external int ullTotalVirtual;
  @Uint64()
  external int ullAvailVirtual;
  @Uint64()
  external int ullAvailExtendedVirtual;
}

/// DISPLAY_DEVICEW: cb(4) + DeviceName[32] (64) + DeviceString[128] (256) +
/// StateFlags(4) + DeviceID[128] (256) + DeviceKey[128] (256) = 840 bayt.
final class _EkranAygiti extends Struct {
  @Uint32()
  external int cb;
  @Array(32)
  external Array<Uint16> deviceName;
  @Array(128)
  external Array<Uint16> deviceString;
  @Uint32()
  external int stateFlags;
  @Array(128)
  external Array<Uint16> deviceId;
  @Array(128)
  external Array<Uint16> deviceKey;
}
