// 2026-12-15 hata: tezgâh iptali olan dönemde Özet raporu çöküyordu (dynamic
// üzerinde uzantı çağrısı) → Dün/önceki dönemler gri kalıyordu.
import 'package:bambumpos_patron/core/api.dart';
import 'package:bambumpos_patron/core/durum.dart';
import 'package:bambumpos_patron/core/raporlar.dart' show isletmeTezgah;
import 'package:bambumpos_patron/ekranlar/raporlar.dart';
import 'package:bambumpos_patron/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sahte_api.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  testWidgets('Raporlar (self kafe): Dün seçilince veri ve iptal sebepleri gelir, ekran çökmez/soluk kalmaz', (t) async {
    SharedPreferences.setMockInitialValues({'is_gunu': '2026-12-15'});
    final s = SahteSunucu({
      '/api/v1/reports/finance-summary': (200, {'data': {'items_total_minor': 12345, 'collected_minor': 12345, 'collected_count': 3}}),
      '/api/v1/reports/finance-collected': (200, {'data': {'rows': [{'label': 'Nakit', 'count': 3, 'amount_minor': 12345}]}}),
      '/api/v1/reports/sales-categories': (200, {'data': {'rows': [{'name': 'Kahve', 'qty': 3, 'revenue_minor': 12345}]}}),
      '/api/v1/reports/sales-open-items': (200, {'data': {'amount_minor': 0}}),
      '/api/v1/reports/borca-yazilanlar': (404, {'message': 'Bulunamadı'}),
      '/api/v1/reports/ops-tezgah-iptal-sebep': (200, {'data': {
        'summary': {'items': 3, 'qty': 3, 'value_minor': 57500, 'carts': 0, 'staff': 1},
        'rows': [{'at': '2026-12-14 19:11:53', 'name': 'Iced Latte', 'detail': 'x', 'customer': '', 'qty': 1, 'amount_minor': 17000, 'by': 'x', 'reason': 'Yanlış ürün girildi', 'kind': 'satir'}],
        'by_reason': [{'label': 'Yanlış ürün girildi', 'qty': 3, 'value_minor': 57500, 'share': 100}],
        'by_product': [], 'by_staff': [], 'truncated': false,
      }}),
    });
    isletmeTezgah.value = true;
    await t.runAsync(() async => Uyg.kur(p: await SharedPreferences.getInstance(), hazirApi: Api.bellekte(s)));
    await t.pumpWidget(const PatronUygulamasi(ana: RaporlarEkrani()));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('123,45'), findsWidgets);
    await t.tap(find.byKey(const Key('donem-kutusu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Dün').last);
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    final op = t.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).map((e) => e.opacity).toList();
    expect(op.every((o) => o == 1), isTrue);
    expect(find.textContaining('123,45'), findsWidgets);
    expect(find.text('Yanlış ürün girildi'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
