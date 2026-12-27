import 'package:bambumpos_patron/ekranlar/bildirimler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bildirim → ekran: sipariş, taşıma, fatura, stok açılır; bilinmeyen ayrıntıya düşer', () {
    expect(bildirimEkranVar({'type': 'order_placed', 'ref': {'order_id': 5}, 'url': '/panel/siparisler'}), isTrue);
    expect(bildirimEkranVar({'type': 'item_moved', 'ref': {}, 'url': '/panel/siparisler/42'}), isTrue);
    expect(bildirimEkranVar({'type': 'purchase_invoice', 'ref': {'purchase_order_id': 273}}), isTrue);
    expect(bildirimEkranVar({'type': 'supplier_due', 'url': '/tedarik/faturalar?durum=gecikti'}), isTrue);
    expect(bildirimEkranVar({'type': 'low_stock', 'ref': {'item_id': 1}}), isTrue);
    expect(bildirimEkranVar({'type': 'personel_duyurusu', 'url': '/panel'}), isFalse);
    expect(goreliZaman(DateTime.now()), 'Az önce');
  });
}
