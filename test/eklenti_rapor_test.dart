import 'package:bambumpos_patron/core/raporlar.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-20: eklentiye bağlı raporlar (çapraz satış) yalnız overview
/// `isletme.eklentiler` içinde açıksa listelenir; alan yoksa gizli.
void main() {
  bool var_(String k) => gorunenRaporlar.any((t) => t.anahtar == k);

  test('çapraz satış raporları eklenti açıkken görünür', () {
    isletmeOgren({'isletme': <String, dynamic>{}});
    expect(var_('capraz-oneriler'), isFalse);
    isletmeOgren({
      'isletme': {
        'eklentiler': {'capraz_satis': true},
      },
    });
    expect(var_('capraz-oneriler'), isTrue);
    expect(var_('capraz-kampanyalar'), isTrue);
    isletmeOgren({
      'isletme': {
        'eklentiler': {'capraz_satis': false},
      },
    });
    expect(var_('capraz-kampanyalar'), isFalse);
  });

  test('yeni sütunlar toplanır ve dönüşüm yüzde yazılır', () {
    expect(sutunTuru('gosterildi'), SutunTur.sayi);
    expect(sutunTuru('eklendi'), SutunTur.sayi);
    expect(sutunTuru('rate'), SutunTur.yuzde);
    expect(toplanirMi('discount_minor'), isTrue);
  });
}
