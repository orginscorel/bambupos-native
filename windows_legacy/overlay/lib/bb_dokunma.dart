// BamBumPOS Windows Legacy — Windows 7 dokunmatik ekranlarda kaydırma.
//
// SORUN (2026-11-29, Lotus Posbank, Windows 7 Professional): eski POS
// kasalarının dokunmatik sürücüsü (fare öykünmesi) parmağı FARE olarak
// gönderir. Flutter masaüstünde fareyle sürüklemeyi kaydırma saymaz ve
// fare için sürükleme eşiği 1 px'tir; sonuç: ürün listesi parmakla kaymaz,
// yalnız ince kaydırma çubuğundan tutulur.
//
// ÇÖZÜM (yalnız windows_legacy derlemesinde):
//  1. Sol tuş basılıyken gelen fare olayları DOKUNMA olarak yeniden
//     etiketlenir. Böylece kaydırma, fırlatma ve dokunma eşiği (18 px)
//     telefondaki gibi çalışır; kısa dokunuş ürünü ekler, sürükleme kaydırır.
//     Sağ tuş, tekerlek ve üzerine gelme (hover) fare olarak kalır.
//     Cihaz GERÇEK dokunma olayı gönderiyorsa (WM_TOUCH) dönüştürme kendini
//     kalıcı olarak kapatır: sürücü zaten doğru çalışıyordur.
//  2. Kaydırma davranışı: her cihazla sürüklenebilir; dikey kaydırma çubuğu
//     12 px kalınlığında ve parmakla tutulabilir.
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'core/baslangic_log.dart';

class BbDokunma {
  BbDokunma._();

  static bool _kuruldu = false;
  static bool _gercekDokunmaVar = false;

  /// Dönüştürülmekte olan fare aygıtları (sol tuş basılı).
  static final Set<int> _basili = <int>{};

  /// WidgetsFlutterBinding.ensureInitialized() SONRASI çağrılır.
  static void kur() {
    if (_kuruldu) return;
    _kuruldu = true;
    final pd = ui.PlatformDispatcher.instance;
    final asil = pd.onPointerDataPacket;
    if (asil == null) {
      BaslangicLog.yaz('BbDokunma: işaretçi işleyicisi yok, dönüştürme kapalı');
      return;
    }
    pd.onPointerDataPacket = (paket) => asil(_donustur(paket));
    BaslangicLog.yaz('BbDokunma: fare→dokunma dönüştürme etkin');
  }

  static ui.PointerDataPacket _donustur(ui.PointerDataPacket paket) {
    if (_gercekDokunmaVar && _basili.isEmpty) return paket;
    var degisti = false;
    final yeni = <ui.PointerData>[];
    for (final d in paket.data) {
      if (d.kind == ui.PointerDeviceKind.touch && !_gercekDokunmaVar) {
        _gercekDokunmaVar = true;
        BaslangicLog.yaz('BbDokunma: gerçek dokunma olayı görüldü, dönüştürme kapanıyor');
      }
      final cevir = _cevrilsinMi(d);
      if (cevir) {
        degisti = true;
        yeni.add(_dokunmaYap(d));
      } else {
        yeni.add(d);
      }
    }
    return degisti ? ui.PointerDataPacket(data: yeni) : paket;
  }

  static bool _cevrilsinMi(ui.PointerData d) {
    if (d.kind != ui.PointerDeviceKind.mouse || d.signalKind != null && d.signalKind != ui.PointerSignalKind.none) {
      return false;
    }
    switch (d.change) {
      case ui.PointerChange.down:
        if (_gercekDokunmaVar || (d.buttons & kPrimaryMouseButton) == 0) return false;
        _basili.add(d.device);
        return true;
      case ui.PointerChange.move:
        return _basili.contains(d.device);
      case ui.PointerChange.up:
      case ui.PointerChange.cancel:
        return _basili.remove(d.device);
      default:
        return false;
    }
  }

  static ui.PointerData _dokunmaYap(ui.PointerData d) => ui.PointerData(
        viewId: d.viewId,
        embedderId: d.embedderId,
        timeStamp: d.timeStamp,
        change: d.change,
        kind: ui.PointerDeviceKind.touch,
        signalKind: d.signalKind,
        device: d.device,
        pointerIdentifier: d.pointerIdentifier,
        physicalX: d.physicalX,
        physicalY: d.physicalY,
        physicalDeltaX: d.physicalDeltaX,
        physicalDeltaY: d.physicalDeltaY,
        buttons: d.change == ui.PointerChange.up || d.change == ui.PointerChange.cancel ? 0 : kPrimaryButton,
        obscured: d.obscured,
        synthesized: d.synthesized,
        pressure: 1.0,
        pressureMin: 0.0,
        pressureMax: 1.0,
        distance: 0.0,
        distanceMax: 0.0,
        size: d.size,
        radiusMajor: d.radiusMajor,
        radiusMinor: d.radiusMinor,
        radiusMin: d.radiusMin,
        radiusMax: d.radiusMax,
        orientation: d.orientation,
        tilt: d.tilt,
        platformData: d.platformData,
      );
}

/// Legacy kaydırma davranışı: her cihazla sürükleme + kalın, tutulabilir çubuk.
class BbKaydirma extends MaterialScrollBehavior {
  const BbKaydirma();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    if (axisDirectionToAxis(details.direction) != Axis.vertical) {
      return super.buildScrollbar(context, child, details);
    }
    return Scrollbar(
      controller: details.controller,
      thickness: 12,
      radius: const Radius.circular(6),
      interactive: true,
      child: child,
    );
  }
}
