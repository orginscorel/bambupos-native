import 'package:bambumpos_pos/ekranlar/guncelleme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sürüm karşılaştırma', () {
    expect(GuncellemeSeridi.dahaYeni('1.2.176', '1.2.175'), isTrue);
    expect(GuncellemeSeridi.dahaYeni('1.2.175', '1.2.175'), isFalse);
    expect(GuncellemeSeridi.dahaYeni('1.2.175', '1.2.176'), isFalse);
    expect(GuncellemeSeridi.dahaYeni('1.3.0', '1.2.999'), isTrue);
    expect(GuncellemeSeridi.dahaYeni('1.2.176', '1.2.175+178'), isTrue);
    expect(GuncellemeSeridi.dahaYeni('1.2.176.1', '1.2.176'), isFalse);
    expect(GuncellemeSeridi.dahaYeni('', '1.2.176'), isFalse);
  });

  testWidgets('pencere: Şimdi güncelle true, Sonra false döner', (t) async {
    bool? sonuc;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => sonuc = await showDialog<bool>(
            context: c,
            builder: (_) => const GuncellemePenceresi(yeni: '1.2.176', yerel: '1.2.175', notlar: 'Not', kaynak: 'App Store'),
          ),
          child: const Text('aç'),
        ),
      ),
    ));
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    expect(find.text('Yeni sürüm hazır'), findsOneWidget);
    expect(find.text('BamBumPOS v1.2.176'), findsOneWidget);
    await t.tap(find.text('Şimdi güncelle'));
    await t.pumpAndSettle();
    expect(sonuc, isTrue);
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sonra'));
    await t.pumpAndSettle();
    expect(sonuc, isFalse);
  });
}
