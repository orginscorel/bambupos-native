import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bambumpos_pos/ekranlar/reklam_video.dart';

void main() {
  testWidgets('16:9 video 5:4 ekranı oran korunarak tam doldurur (cover)', (t) async {
    t.view.physicalSize = const Size(1280, 1024);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const k = Key('v');
    await t.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: ReklamVideoKaplama(boyut: Size(1280, 720), child: ColoredBox(key: k, color: Color(0xFF0000FF))),
    ));
    final r = t.getRect(find.byKey(k));
    expect(r.height, closeTo(1024, .5));
    expect(r.width, closeTo(1024 * 16 / 9, .5)); // oran korunur, basık değil
    expect(r.left, lessThan(0)); // kenarlar kırpılır, şerit yok
  });
}
