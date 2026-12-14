import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/ekranlar/asistan.dart';
import 'package:bambumpos_patron/ekranlar/ekip.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 2026-12-15 hata: Asistan kutusuna dokununca klavye kapatılamıyor, ekrandan
// çıkılamıyordu (iOS çok satırlı kutuda tuş yok, boş alana dokunma kapatmıyordu).
void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  Future<void> kur(WidgetTester t, Widget ana) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async => Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(DemoSunucu())));
    await t.pumpWidget(PatronUygulamasi(ana: ana));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  bool odakli(WidgetTester t) => t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  testWidgets('Asistan: klavyeyi kapat düğmesi, boş gönderim ve boş alana dokunma odağı bırakır', (t) async {
    await kur(t, const AsistanEkrani());
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(odakli(t), isTrue);
    await t.tap(find.byTooltip('Klavyeyi kapat'));
    await t.pump();
    expect(odakli(t), isFalse);
    expect(find.byTooltip('Klavyeyi kapat'), findsNothing);

    await t.tap(find.byType(TextField));
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    expect(odakli(t), isFalse, reason: 'boş gönderim');

    await t.tap(find.byType(TextField));
    await t.pump();
    await t.tapAt(const Offset(200, 20)); // başlık şeridi: boş alan
    await t.pump();
    expect(odakli(t), isFalse, reason: 'boş alana dokunma');
    expect(t.takeException(), isNull);
  });

  testWidgets('Ekip: Daha fazla\'dan açılınca geri düğmesi var', (t) async {
    await kur(t, Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const EkipEkrani())), child: const Text('aç'))))));
    await t.tap(find.text('aç'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byTooltip('Geri'), findsOneWidget);
    await t.tap(find.byTooltip('Geri'));
    await t.pumpAndSettle();
    expect(find.text('aç'), findsOneWidget);
  });
}
