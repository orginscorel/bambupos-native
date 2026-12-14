import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/demo_veri.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/ekranlar/ozet.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  for (final ad in ['Dün', 'Bu hafta', 'Bu ay']) {
    testWidgets('Özet: $ad seçilince iskelet kalmaz', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.runAsync(() async => Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(DemoSunucu())));
      await t.pumpWidget(const PatronUygulamasi(ana: OzetEkrani()));
      Future<void> bekle() async {
        for (var i = 0; i < 25; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await bekle();
      expect(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_OzetIskelet'), findsNothing, reason: 'Bugün');
      await t.tap(find.text(ad).first);
      await bekle();
      expect(t.takeException(), isNull);
      expect(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_OzetIskelet'), findsNothing, reason: ad);
    });
  }
}
