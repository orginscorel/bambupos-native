import 'package:bambumpos_personel/core/tedarik.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('Türkçe sayı okuma', () {
    expect(sayiOku('1.250,50'), 1250.5);
    expect(sayiOku('12,5'), 12.5);
    expect(sayiOku('1.250'), 1250);
    expect(sayiOku('3'), 3);
    expect(sayiOku('₺ 40,00'), 40);
    expect(sayiOku(''), isNull);
    expect(sayiOku('abc'), isNull);
  });

  test('sunucuya giden sayı metni', () {
    expect(sayiYaz(2.5), '2,5');
    expect(sayiYaz(40), '40');
    expect(sayiYaz(0.5), '0,5');
    expect(tlYaz(1250.5), '1.250,50');
  });

  test('birim çarpanı: 500 g → 0,5 kg; fiyat ana birime', () {
    const c = 0.001;
    expect(sayiYaz(500 * c), '0,5');
    expect(sayiYaz(0.12 / c), '120'); // gramı 0,12 ₺ → kilosu 120 ₺
    const koli = 12.0;
    expect(sayiYaz(2 * koli), '24');
    expect(sayiYaz(462 / koli), '38,5');
  });
}
