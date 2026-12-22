// WINDOWS: MÜŞTERİ EKRANI MONİTÖRÜ (2026-12-22) — user32/advapi32/gdi32 FFI.
//
//   • Hangi monitör: çalıştırıcıyla (windows/runner/main.cpp MusteriMonitorBul) AYNI
//     kural — EnumDisplayMonitors sırasındaki ilk birincil OLMAYAN monitör.
//   • Fiziksel boyut + yerel çözünürlük: EDID (HKLM\SYSTEM\CurrentControlSet\Enum\
//     DISPLAY\<model>\<örnek>\Device Parameters\EDID); okunamazsa GetDeviceCaps
//     HORZSIZE/VERTSIZE. Desteklenen modlar EnumDisplaySettingsW ile.
//   • Çözünürlük değişimi YALNIZ kullanıcı düğmeye basınca ve YALNIZ o monitör için
//     (ChangeDisplaySettingsExW, önce CDS_TEST). Kasa (birincil) monitörüne dokunulmaz.
// Hepsi Windows 7+ API'leri; GetDpiForMonitor (8.1+) yoksa GDI LOGPIXELSX kullanılır.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'ekran_bilgisi.dart';

class _Monitor {
  _Monitor(this.hmon, this.cihaz, this.birincil, this.w, this.h);
  final int hmon;
  final String cihaz;
  final bool birincil;
  final int w;
  final int h;
}

final _bulunan = <_Monitor>[];

// MONITORINFOEXW: cbSize(4) rcMonitor(16) rcWork(16) dwFlags(4) szDevice(64) = 104 bayt.
int _monitorGeri(int hmon, int hdc, Pointer<Void> rect, int veri) {
  final bilgi = calloc<Uint8>(104);
  try {
    _u32(bilgi, 0, 104);
    if (_getMonitorInfo(hmon, bilgi) != 0) {
      final sol = _i32(bilgi, 4), ust = _i32(bilgi, 8), sag = _i32(bilgi, 12), alt = _i32(bilgi, 16);
      final cihaz = Pointer<Utf16>.fromAddress(bilgi.address + 40).toDartString();
      _bulunan.add(_Monitor(hmon, cihaz, (_r32(bilgi, 36) & 1) != 0, sag - sol, alt - ust));
    }
  } finally {
    calloc.free(bilgi);
  }
  return 1;
}

final _user32 = DynamicLibrary.open('user32.dll');
final _getMonitorInfo = _user32.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('GetMonitorInfoW');

void _u32(Pointer<Uint8> p, int ofs, int v) => Pointer<Uint32>.fromAddress(p.address + ofs).value = v;
int _r32(Pointer<Uint8> p, int ofs) => Pointer<Uint32>.fromAddress(p.address + ofs).value;
int _i32(Pointer<Uint8> p, int ofs) => Pointer<Int32>.fromAddress(p.address + ofs).value;
void _u16(Pointer<Uint8> p, int ofs, int v) => Pointer<Uint16>.fromAddress(p.address + ofs).value = v;

/// Sonuç kodu → sade Türkçe.
String cdsMetni(int k) => switch (k) {
      0 => 'Uygulandı',
      1 => 'Bilgisayar yeniden başlatılınca uygulanır',
      -1 => 'Ekran kartı bu modu reddetti',
      -2 => 'Monitör bu çözünürlüğü desteklemiyor',
      -3 => 'Ayar kaydedilemedi (yetki)',
      -4 => 'Geçersiz bayrak',
      -5 => 'Geçersiz ayar',
      -6 => 'Bu sistemde çözünürlük değiştirilemiyor',
      _ => 'Bilinmeyen hata ($k)',
    };

class MonitorWindows {
  MonitorWindows._();

  /// DEVMODEW boyutu (x64 ve x86 aynı: 220 bayt).
  static const _dmBoy = 220;
  static const _ofsFields = 72, _ofsBits = 168, _ofsW = 172, _ofsH = 176, _ofsFrek = 184;

  static final _enumMon = _user32.lookupFunction<Int32 Function(IntPtr, Pointer<Void>, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>>, IntPtr),
      int Function(int, Pointer<Void>, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>>, int)>('EnumDisplayMonitors');
  static final _enumAyar = _user32.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Pointer<Uint8>), int Function(Pointer<Utf16>, int, Pointer<Uint8>)>('EnumDisplaySettingsW');
  static final _enumAygit = _user32.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Pointer<Uint8>, Uint32), int Function(Pointer<Utf16>, int, Pointer<Uint8>, int)>('EnumDisplayDevicesW');
  static final _degistir = _user32.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Uint8>, IntPtr, Uint32, Pointer<Void>), int Function(Pointer<Utf16>, Pointer<Uint8>, int, int, Pointer<Void>)>('ChangeDisplaySettingsExW');

  /// Müşteri ekranının açıldığı monitör (ilk birincil olmayan); yoksa null.
  static _Monitor? _musteriMonitoru() {
    _bulunan.clear();
    final geri = Pointer.fromFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>(_monitorGeri, 0);
    _enumMon(0, nullptr, geri, 0);
    for (final m in _bulunan) {
      if (!m.birincil) return m;
    }
    return null;
  }

  /// Monitör bilgisini okur (Windows dışında / ikinci monitör yoksa null). Hiçbir şeyi değiştirmez.
  static EkranBilgisi? oku() {
    if (!Platform.isWindows) return null;
    try {
      final m = _musteriMonitoru();
      if (m == null) return null;
      final ad = m.cihaz.toNativeUtf16();
      final dm = calloc<Uint8>(_dmBoy);
      try {
        _u16(dm, 68, _dmBoy);
        var pxW = m.w, pxH = m.h;
        if (_enumAyar(ad, 0xFFFFFFFF, dm) != 0) {
          pxW = _r32(dm, _ofsW);
          pxH = _r32(dm, _ofsH);
        }
        // Desteklenen modlar (24 bit ve üstü; tekrarlar elenir).
        final modlar = <(int, int)>{};
        for (var i = 0; i < 2000; i++) {
          for (var j = 0; j < _dmBoy; j++) {
            dm[j] = 0;
          }
          _u16(dm, 68, _dmBoy);
          if (_enumAyar(ad, i, dm) == 0) break;
          if (_r32(dm, _ofsBits) >= 24 || _r32(dm, _ofsBits) == 0) modlar.add((_r32(dm, _ofsW), _r32(dm, _ofsH)));
        }
        var edid = _edidOku(ad);
        var kaynak = edid == null ? '' : 'edid';
        var mmW = edid?.mmW ?? 0, mmH = edid?.mmH ?? 0;
        if (mmW <= 0 || mmH <= 0) {
          final g = _gdiBoyut(m.cihaz);
          if (g != null) {
            (mmW, mmH) = g;
            kaynak = 'gdi';
          }
        }
        final yerel = yerelSec(edid?.yerelW ?? 0, edid?.yerelH ?? 0, modlar.toList(), mmW > 0 && mmH > 0 ? mmW / mmH : null);
        return EkranBilgisi(
          pxW: pxW,
          pxH: pxH,
          mmW: mmW,
          mmH: mmH,
          yerelW: yerel?.$1 ?? 0,
          yerelH: yerel?.$2 ?? 0,
          dpiOlcek: _dpi(m),
          kaynak: kaynak,
          ad: edid?.ad ?? '',
          cihaz: m.cihaz,
          modlar: modlar.toList(),
        );
      } finally {
        calloc.free(ad);
        calloc.free(dm);
      }
    } catch (e) {
      debugPrint('müşteri ekranı monitörü okunamadı: $e');
      return null;
    }
  }

  /// Yerel çözünürlük adayı: EDID'nin tercih ettiği mod desteklenenler arasındaysa o;
  /// değilse fiziksel orana (±%3) uyan en büyük mod; o da yoksa EDID modu (liste boşsa).
  @visibleForTesting
  static (int, int)? yerelSec(int edidW, int edidH, List<(int, int)> modlar, double? oran) {
    if (edidW > 0 && edidH > 0 && (modlar.isEmpty || modlar.contains((edidW, edidH)))) return (edidW, edidH);
    if (oran == null) return null;
    (int, int)? en;
    for (final m in modlar) {
      if (m.$2 <= 0 || (m.$1 / m.$2 / oran - 1).abs() > enBoyEsigi) continue;
      if (en == null || m.$1 * m.$2 > en.$1 * en.$2) en = m;
    }
    return en;
  }

  /// Monitör aygıt arayüz yolundan EDID (\\?\DISPLAY#GSM5B7F#5&...&UID4352#{guid}).
  static EdidBilgisi? _edidOku(Pointer<Utf16> adapter) {
    final dd = calloc<Uint8>(840);
    try {
      _u32(dd, 0, 840);
      // EDD_GET_DEVICE_INTERFACE_NAME (1): DeviceID arayüz yolu olarak gelir.
      if (_enumAygit(adapter, 0, dd, 1) == 0) return null;
      final kimlik = Pointer<Utf16>.fromAddress(dd.address + 328).toDartString();
      final p = kimlik.split('#');
      if (p.length >= 3 && p[0].toUpperCase().endsWith('DISPLAY')) {
        final e = _kayittanEdid('SYSTEM\\CurrentControlSet\\Enum\\DISPLAY\\${p[1]}\\${p[2]}\\Device Parameters');
        if (e != null) return e;
      }
      // Yedek: "MONITOR\GSM5B7F\{guid}\0001" biçimi → modelin etkin (Control alt anahtarlı) örneği.
      final model = p.length >= 2 ? p[1] : (kimlik.split('\\').length >= 2 ? kimlik.split('\\')[1] : '');
      if (model.isEmpty) return null;
      final kok = 'SYSTEM\\CurrentControlSet\\Enum\\DISPLAY\\$model';
      final ornekler = _altAnahtarlar(kok);
      EdidBilgisi? ilk;
      for (final o in ornekler) {
        final e = _kayittanEdid('$kok\\$o\\Device Parameters');
        if (e == null) continue;
        if (_altAnahtarlar('$kok\\$o').contains('Control')) return e;
        ilk ??= e;
      }
      return ilk;
    } catch (e) {
      debugPrint('EDID okunamadı: $e');
      return null;
    } finally {
      calloc.free(dd);
    }
  }

  static final _advapi = DynamicLibrary.open('advapi32.dll');
  static final _regAc = _advapi.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>), int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)>('RegOpenKeyExW');
  static final _regOku = _advapi.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>),
      int Function(int, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>)>('RegQueryValueExW');
  static final _regSay = _advapi.lookupFunction<Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>),
      int Function(int, int, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>)>('RegEnumKeyExW');
  static final _regKapat = _advapi.lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');

  /// HKEY_LOCAL_MACHINE: (HKEY)(LONG)0x80000002 — 64 bitte işaret genişletilmiş.
  static const _hklm = -0x7FFFFFFE;

  /// KEY_READ | KEY_WOW64_64KEY (32 bit süreçte de gerçek kayıt dalı).
  static const _okuma = 0x20019 | 0x0100;

  static int _anahtarAc(String yol) {
    final y = yol.toNativeUtf16();
    final h = calloc<IntPtr>();
    try {
      return _regAc(_hklm, y, 0, _okuma, h) == 0 ? h.value : 0;
    } finally {
      calloc.free(y);
      calloc.free(h);
    }
  }

  static EdidBilgisi? _kayittanEdid(String yol) {
    final h = _anahtarAc(yol);
    if (h == 0) return null;
    final ad = 'EDID'.toNativeUtf16();
    final tur = calloc<Uint32>();
    final boy = calloc<Uint32>()..value = 1024;
    final veri = calloc<Uint8>(1024);
    try {
      if (_regOku(h, ad, nullptr, tur, veri, boy) != 0 || boy.value < 128) return null;
      return edidCoz(veri.asTypedList(boy.value).toList());
    } finally {
      _regKapat(h);
      calloc.free(ad);
      calloc.free(tur);
      calloc.free(boy);
      calloc.free(veri);
    }
  }

  static List<String> _altAnahtarlar(String yol) {
    final h = _anahtarAc(yol);
    if (h == 0) return const [];
    final ad = calloc<Uint16>(256).cast<Utf16>();
    final boy = calloc<Uint32>();
    final l = <String>[];
    try {
      for (var i = 0; i < 64; i++) {
        boy.value = 256;
        if (_regSay(h, i, ad, boy, nullptr, nullptr, nullptr, nullptr) != 0) break;
        l.add(ad.toDartString(length: boy.value));
      }
    } finally {
      _regKapat(h);
      calloc.free(ad);
      calloc.free(boy);
    }
    return l;
  }

  /// Yedek fiziksel boyut: GetDeviceCaps HORZSIZE (4) / VERTSIZE (6), mm.
  static (int, int)? _gdiBoyut(String cihaz) {
    try {
      final g = DynamicLibrary.open('gdi32.dll');
      final dcAc = g.lookupFunction<IntPtr Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>), int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)>('CreateDCW');
      final yetenek = g.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('GetDeviceCaps');
      final dcSil = g.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');
      final ad = cihaz.toNativeUtf16();
      try {
        final dc = dcAc(ad, nullptr, nullptr, nullptr);
        if (dc == 0) return null;
        final w = yetenek(dc, 4), h = yetenek(dc, 6);
        dcSil(dc);
        return w > 0 && h > 0 ? (w, h) : null;
      } finally {
        calloc.free(ad);
      }
    } catch (_) {
      return null;
    }
  }

  /// Ölçek: GetDpiForMonitor (Windows 8.1+, shcore); yoksa 1.
  static double _dpi(_Monitor m) {
    try {
      final s = DynamicLibrary.open('shcore.dll');
      final f = s.lookupFunction<Int32 Function(IntPtr, Int32, Pointer<Uint32>, Pointer<Uint32>), int Function(int, int, Pointer<Uint32>, Pointer<Uint32>)>('GetDpiForMonitor');
      final x = calloc<Uint32>(), y = calloc<Uint32>();
      try {
        if (f(m.hmon, 0, x, y) == 0 && x.value > 0) return x.value / 96;
      } finally {
        calloc.free(x);
        calloc.free(y);
      }
    } catch (_) {}
    return 1;
  }

  /// Müşteri ekranı monitörünü [w]×[h]'ye geçirir. Önce CDS_TEST; başarılıysa
  /// CDS_UPDATEREGISTRY ile uygular. Dönen kod 0 = tamam (cdsMetni).
  /// Yalnız [cihaz] (\\.\DISPLAYn) değişir; birincil monitöre asla uygulanmaz.
  static int coz(String cihaz, int w, int h) {
    if (!Platform.isWindows) return -6;
    final m = _musteriMonitoru();
    if (m == null || m.cihaz != cihaz || m.birincil) return -5;
    final ad = cihaz.toNativeUtf16();
    final dm = calloc<Uint8>(_dmBoy);
    final iz = calloc<Uint8>(_dmBoy);
    try {
      _u16(dm, 68, _dmBoy);
      if (_enumAyar(ad, 0xFFFFFFFF, dm) == 0) return -5;
      // Bu çözünürlükte en uygun tazeleme: 60 Hz varsa o, yoksa en yükseği (≤ 75).
      var frek = 0;
      for (var i = 0; i < 2000; i++) {
        for (var j = 0; j < _dmBoy; j++) {
          iz[j] = 0;
        }
        _u16(iz, 68, _dmBoy);
        if (_enumAyar(ad, i, iz) == 0) break;
        if (_r32(iz, _ofsW) != w || _r32(iz, _ofsH) != h) continue;
        final f = _r32(iz, _ofsFrek);
        if (f == 60 || (frek != 60 && f <= 75 && f > frek)) frek = f;
      }
      _u32(dm, _ofsW, w);
      _u32(dm, _ofsH, h);
      var alan = 0x80000 | 0x100000; // DM_PELSWIDTH | DM_PELSHEIGHT
      if (frek > 0) {
        _u32(dm, _ofsFrek, frek);
        alan |= 0x400000; // DM_DISPLAYFREQUENCY
      }
      _u32(dm, _ofsFields, alan);
      final t = _degistir(ad, dm, 0, 2 /* CDS_TEST */, nullptr);
      if (t != 0) return t;
      return _degistir(ad, dm, 0, 1 /* CDS_UPDATEREGISTRY */, nullptr);
    } finally {
      calloc.free(ad);
      calloc.free(dm);
      calloc.free(iz);
    }
  }
}
