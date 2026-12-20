import 'package:bambumpos_pos/core/modeller.dart';
import 'package:bambumpos_pos/ekranlar/hazir_not_cipleri.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hazır not çipleri (2026-12-20) + katalog is_combo.
void main() {
  test('çip ekler, ikinci dokunuşta çıkarır, sınırı aşmaz', () {
    expect(notCipUygula('', 'Soğansız'), 'Soğansız');
    expect(notCipUygula('Az pişmiş', 'Soğansız'), 'Az pişmiş, Soğansız');
    expect(notCipUygula('Az pişmiş, Soğansız', 'Soğansız'), 'Az pişmiş');
    expect(notCipUygula('Az pişmiş, soğansız', 'Soğansız'), 'Az pişmiş');
    expect(notCipUygula('1234567890', 'Acele', enCok: 12), '1234567890');
    expect(notIceriyor('Acele, Doğum günü', 'doğum günü'), isTrue);
    expect(notIceriyor('Acelesi yok', 'Acele'), isFalse);
  });

  test('kapsam süzgeci: genel her yerde çıkar', () {
    HazirNotlar.liste.value = const [HazirNot('Soğansız', 'urun'), HazirNot('Acele', 'adisyon'), HazirNot('Paket', 'genel')];
    expect(HazirNotlar.icin('urun').map((n) => n.metin), ['Soğansız', 'Paket']);
    expect(HazirNotlar.icin('adisyon').map((n) => n.metin), ['Acele', 'Paket']);
  });

  testWidgets('not yoksa hiçbir şey çizilmez; varsa çipe dokununca metne eklenir', (t) async {
    final c = TextEditingController();
    HazirNotlar.liste.value = const [];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: HazirNotCipleri(controller: c, kapsam: 'urun'))));
    expect(find.byType(InkWell), findsNothing);

    HazirNotlar.liste.value = const [HazirNot('Soğansız', 'urun')];
    await t.pump();
    await t.tap(find.text('Soğansız'));
    await t.pump();
    expect(c.text, 'Soğansız');
    await t.tap(find.text('Soğansız'));
    await t.pump();
    expect(c.text, '');
  });

  test('is_combo yoksa false (eski sunucu)', () {
    expect(Urun({'id': 1, 'name': 'Tost'}).kombo, isFalse);
    expect(Urun({'id': 2, 'name': 'Menü', 'is_combo': true}).kombo, isTrue);
  });
}
