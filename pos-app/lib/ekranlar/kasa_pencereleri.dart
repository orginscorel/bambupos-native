import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'nedenler.dart';
import 'ekran_klavyesi.dart';
import 'urun_gorseli.dart';
import 'ortak.dart';
import '../app/dokun.dart';
import '../core/gorsel_onbellek.dart';

/// Kasa ekranının pencereleri (web Cashier.vue §5). Şartname:
/// /root/work/spec/kasa.md.

/* ───────── Para metni (TR) ───────── */

/// parseMoney: "1.234" → 123400, "12,50" → 1250, "12.5" → 1250; geçersiz → null.
int? paraCoz(String metin) {
  var s = metin.trim().replaceAll(' ', '').replaceAll('₺', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (s.contains('.')) {
    final p = s.split('.');
    if (p.length > 1 && p.skip(1).every((x) => x.length == 3)) s = p.join();
  }
  final d = double.tryParse(s);
  if (d == null || d < 0) return null;
  return (d * 100).round();
}

/// formatMoneyInput: binliksiz "12,50".
String paraGirdisi(int minor) => '${minor ~/ 100},${(minor % 100).toString().padLeft(2, '0')}';

/// Fişte "1.234,56 TL".
String tl(int minor) => '${para(minor, simge: false)} TL';

/* ───────── Web simge adları ───────── */

IconData kasaSimge(String? ad) => switch (ad) {
      'cart' => Icons.shopping_cart_outlined,
      'dashboard' => Icons.credit_card_rounded,
      'card' => Icons.credit_card_rounded,
      'utensils' => Icons.restaurant_rounded,
      'arrow-right' => Icons.arrow_forward_rounded,
      'qr-code' => Icons.qr_code_2_rounded,
      'orders' => Icons.content_paste_rounded,
      'user' => Icons.person_outline_rounded,
      'users' => Icons.people_outline_rounded,
      'inbox' => Icons.inbox_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'dots-vertical' => Icons.more_vert_rounded,
      'truck' => Icons.local_shipping_outlined,
      'globe' => Icons.public_rounded,
      'monitor' => Icons.desktop_windows_outlined,
      'phone' => Icons.phone_outlined,
      'bag' || 'shopping-bag' => Icons.shopping_bag_outlined,
      'table' => Icons.table_restaurant_outlined,
      'check-circle' => Icons.check_circle_outline_rounded,
      'x-circle' => Icons.cancel_outlined,
      'alert-circle' => Icons.error_outline_rounded,
      'arrow-left' => Icons.arrow_back_rounded,
      'bell' => Icons.notifications_none_rounded,
      'kiosk' => Icons.touch_app_outlined,
      _ => Icons.receipt_long_outlined,
    };

/// Yöntem renk tonu: (boşta ikon rengi, seçili kenar, seçili zemin, seçili metin).
({Color ikon, Color kenar, Color zemin, Color yazi}) yontemTonu(String y) => switch (y) {
      'cash' => (ikon: Renk.basari, kenar: Renk.basariKenar, zemin: Renk.basariZemin, yazi: Renk.basari),
      'credit_card' || 'debit_card' => (ikon: Renk.marka, kenar: Renk.marka, zemin: Renk.markaAcik, yazi: Renk.marka),
      'meal_card' || 'gift_card' => (ikon: Renk.uyari, kenar: Renk.uyariKenar, zemin: Renk.uyariZemin, yazi: Renk.uyari),
      'transfer' || 'qr' || 'online' => (ikon: Renk.bilgi, kenar: Renk.bilgiKenar, zemin: Renk.bilgiZemin, yazi: Renk.bilgi),
      'diger' => (ikon: Renk.uyari, kenar: Renk.uyariKenar, zemin: Renk.uyariZemin, yazi: Renk.uyari),
      _ => (ikon: Renk.ikinci, kenar: Renk.marka, zemin: Renk.markaAcik, yazi: Renk.marka),
    };

/// PaymentMethod::options() (on_account kasada gizli).
const kasaYontemleri = <(String, String, String, bool)>[
  ('cash', 'Nakit', 'cart', false),
  ('credit_card', 'Kredi kartı', 'dashboard', true),
  ('debit_card', 'Banka kartı', 'dashboard', true),
  ('meal_card', 'Yemek kartı', 'utensils', false),
  ('transfer', 'Havale/EFT', 'arrow-right', false),
  ('qr', 'QR ödeme', 'qr-code', false),
  ('online', 'Online ödeme', 'orders', false),
  ('gift_card', 'Hediye kartı', 'inbox', false),
];

/// KASADA AÇIK YÖNTEMLER (2026-10-28): İşletme Yönetimi › Ödeme yöntemleri'nde
/// kapatılan yöntem kasada listelenmez. Sunucu açık listeyi kasa listesi
/// ucunda (`odeme_yontemleri`) verir; kasa her yoklamada tazeler.
/// null = bilgi yok (eski sunucu) → hepsi açık.
Set<String>? acikKasaYontemleri;

/// Kasada seçilebilen yöntemler (kapatılanlar hariç).
List<(String, String, String, bool)> get kasadaGorunenYontemler {
  final acik = acikKasaYontemleri;
  if (acik == null) return kasaYontemleri;
  return kasaYontemleri.where((y) => acik.contains(y.$1)).toList();
}

/// Ödeme yönteminin simgesi (yöntem koduna göre; sunucu simgesi yalnız yedek).
IconData yontemSimgesi(String? kod, [String? sunucuSimgesi]) => switch (kod) {
      'cash' => Icons.payments_outlined,
      'credit_card' => Icons.credit_card_rounded,
      'debit_card' => Icons.account_balance_outlined,
      'meal_card' => Icons.restaurant_rounded,
      'transfer' => Icons.swap_horiz_rounded,
      'qr' => Icons.qr_code_2_rounded,
      'online' => Icons.language_rounded,
      'gift_card' => Icons.card_giftcard_rounded,
      'on_account' => Icons.person_outline_rounded,
      'diger' => Icons.more_horiz_rounded,
      _ => kasaSimge(sunucuSimgesi),
    };

String yontemAdi(String? y) => kasaYontemleri.where((e) => e.$1 == y).map((e) => e.$2).firstOrNull ?? (y == 'on_account' ? 'Açık hesap' : (y ?? ''));

/* ───────── Ortak pencere iskeleti ───────── */

Future<T?> kasaPenceresi<T>(BuildContext context,
    {required String baslik, required Widget Function(BuildContext, StateSetter) icerik, required List<Widget> Function(BuildContext, StateSetter) dugmeler, double genislik = 384}) {
  return pencereAc<T>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) => AlertDialog(
        title: Row(children: [
          Expanded(child: Text(baslik)),
          IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
        content: SizedBox(width: genislik, child: SingleChildScrollView(child: icerik(ctx, yenile))),
        actions: dugmeler(ctx, yenile),
      ),
    ),
  );
}

/* ───────── Personel PIN (§5) ───────── */

/// Terminalde PIN isteyen işlemler (void / yöntem / iade / bugün ödenenler):
/// sunucu terminal oturumunda PIN'i ZORUNLU tutar (şartname §7.16).
Future<Map<String, dynamic>?> personelPinSor(BuildContext context) {
  final c = TextEditingController();
  return kasaPenceresi<Map<String, dynamic>>(
    context,
    baslik: 'Personel PIN',
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: Renk.markaAcik, shape: BoxShape.circle),
          child: Icon(Icons.person_outline_rounded, color: Renk.marka, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text("Bu işlem için personel PIN'i gerekli. İşlem, PIN'i giren personele kaydedilir.", style: TextStyle(fontSize: 13, color: Renk.ikinci)),
        ),
      ]),
      const SizedBox(height: 12),
      FormAlani(
        etiket: 'PIN',
        child: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(hintText: '••••••'),
          onChanged: (_) => yenile(() {}),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(ctx, {'pin': v.trim(), 'staff_code': null});
          },
        ),
      ),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        onPressed: c.text.trim().isEmpty ? null : () => Navigator.pop(ctx, {'pin': c.text.trim(), 'staff_code': null}),
        child: const Text('Onayla'),
      ),
    ],
  );
}

/* ───────── Neden alanı (debt listesi web'deki ReasonSelect) ───────── */

const borcNedenleri = ['Müşteri sonra ödeyecek', 'Kurumsal şahıs hesabı', 'Personel hesabı', 'Nakit yetmedi', 'Kart çalışmadı'];

class _BorcNedeni extends StatefulWidget {
  const _BorcNedeni({required this.ilk, required this.degisti});
  final String ilk;
  final ValueChanged<String> degisti;

  @override
  State<_BorcNedeni> createState() => _BorcNedeniState();
}

class _BorcNedeniState extends State<_BorcNedeni> {
  static const _diger = '__diger__';
  late String? _secili = widget.ilk.isEmpty ? null : (borcNedenleri.contains(widget.ilk) ? widget.ilk : _diger);
  late final _metin = TextEditingController(text: borcNedenleri.contains(widget.ilk) ? '' : widget.ilk);

  @override
  void dispose() {
    _metin.dispose();
    super.dispose();
  }

  void _sec(String? v) {
    setState(() => _secili = v);
    widget.degisti(v == _diger ? _metin.text.trim() : (v ?? ''));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in borcNedenleri)
            Dokun(
              borderRadius: koseYuvarlak,
              onTap: () => _sec(n),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: _secili == n ? Renk.markaAcik : Renk.yuzey,
                  borderRadius: koseYuvarlak,
                  border: Border.all(color: _secili == n ? Renk.marka : Renk.cizgiKoyu),
                ),
                child: Text(n, style: TextStyle(fontSize: 12.5, color: _secili == n ? Renk.marka : Renk.yazi)),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _secili,
          isExpanded: true,
          hint: const Text('Sebep seçin'),
          items: [
            for (final n in borcNedenleri) DropdownMenuItem(value: n, child: Text(n)),
            const DropdownMenuItem(value: _diger, child: Text('Diğer… (yazarak)')),
          ],
          onChanged: _sec,
        ),
        if (_secili == _diger) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _metin,
            maxLength: 255,
            decoration: const InputDecoration(hintText: 'Sebebi kısaca yazın…'),
            onChanged: (v) => widget.degisti(v.trim()),
          ),
        ],
      ]);
}

/* ───────── Borca yaz (§4.10) ───────── */

class BorcaYazSonucu {
  BorcaYazSonucu({this.cariId, this.yeniAd, this.yeniTelefon, required this.neden});
  final int? cariId;
  final String? yeniAd;
  final String? yeniTelefon;
  final String neden;
}

Future<BorcaYazSonucu?> borcaYazPenceresi(
  BuildContext context, {
  required String baslik,
  required int kalan,
  required bool kismi,
  required int seciliAdet,
  required int seciliTutar,
  required int? mevcutCari,
}) async {
  List<Json> cariler = const [];
  try {
    final r = await context.api.get('/api/v1/receivables', sorgu: {'per_page': 200});
    final d = r is Map && r['receivables'] is Map ? (r['receivables'] as Map)['data'] : (r is Map ? r['receivables'] : null);
    cariler = (d as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  } on ApiHata {
    // Liste gelmezse yeni şahıs açılabilir.
  }
  if (!context.mounted) return null;
  var yeni = false;
  int? secili = mevcutCari;
  var neden = mevcutCari != null ? 'Şahıs adisyonu' : '';
  final ad = TextEditingController();
  final tel = TextEditingController();

  return kasaPenceresi<BorcaYazSonucu>(
    context,
    baslik: 'Borca yaz',
    genislik: 440,
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: kismi ? Renk.uyariZemin : Renk.bilgiZemin,
          borderRadius: koseYuvarlak,
          border: Border.all(color: kismi ? Renk.uyariKenar : Renk.bilgiKenar),
        ),
        child: Text.rich(
          kismi
              ? TextSpan(children: [
                  TextSpan(text: baslik, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' — yalnız '),
                  TextSpan(text: 'seçili $seciliAdet kalem', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' ('),
                  TextSpan(text: para(seciliTutar), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ') borca yazılacak. Adisyonun kalanı ('),
                  TextSpan(text: para(kalan - seciliTutar), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ') masada '),
                  const TextSpan(text: 'açık kalır', style: TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: '.'),
                ])
              : TextSpan(children: [
                  TextSpan(text: baslik, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' — kalan '),
                  TextSpan(text: para(kalan), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' bir şahsa borç olarak yazılacak. Adisyon kapanır, tahsilat borç hesabından yapılır.'),
                ]),
          style: TextStyle(fontSize: 13, color: kismi ? Renk.uyari : Renk.bilgi),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: yeni
              ? TextButton(onPressed: () => yenile(() => yeni = false), child: const Text('Kayıtlı şahıs'))
              : FilledButton(onPressed: () {}, child: const Text('Kayıtlı şahıs')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: yeni
              ? FilledButton(onPressed: () {}, child: const Text('Yeni şahıs'))
              : TextButton(onPressed: () => yenile(() => yeni = true), child: const Text('Yeni şahıs')),
        ),
      ]),
      const SizedBox(height: 10),
      if (!yeni)
        cariler.isEmpty
            ? Text('Kayıtlı şahıs yok — "Yeni şahıs" ile oluşturabilirsiniz.', style: TextStyle(fontSize: 13, color: Renk.ikinci))
            : FormAlani(
                etiket: 'Şahıs (müşteri)',
                child: DropdownButtonFormField<int>(
                  initialValue: cariler.any((c) => tamSayi(c['id']) == secili) ? secili : null,
                  isExpanded: true,
                  hint: const Text('Seçin…'),
                  items: [
                    for (final c in cariler)
                      DropdownMenuItem(
                        value: tamSayi(c['id']),
                        child: Text('${c['name']}${c['phone'] != null ? ' · ${c['phone']}' : ''} — bakiye ${para(tamSayi(c['balance_minor']))}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => yenile(() => secili = v),
                ),
              )
      else ...[
        FormAlani(etiket: 'Şahıs adı', child: TextField(controller: ad, decoration: const InputDecoration(hintText: 'Örn. Ahmet Yılmaz'))),
        const SizedBox(height: 8),
        FormAlani(
          etiket: 'Telefon',
          ipucu: 'İsteğe bağlı',
          child: TextField(controller: tel, keyboardType: TextInputType.phone, decoration: const InputDecoration(hintText: '05xx…')),
        ),
      ],
      const SizedBox(height: 10),
      FormAlani(
        etiket: 'Gerekçe',
        ipucu: 'Zorunlu — listeden seçin; farklıysa “Diğer…”.',
        child: _BorcNedeni(ilk: neden, degisti: (v) => yenile(() => neden = v)),
      ),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        onPressed: neden.trim().isEmpty
            ? null
            : () {
                if (yeni) {
                  if (ad.text.trim().isEmpty) {
                    ctx.bildir2('Şahıs adı gerekli', 'Borcun kime yazılacağını girin.', hata: true);
                    return;
                  }
                  Navigator.pop(ctx, BorcaYazSonucu(yeniAd: ad.text.trim(), yeniTelefon: tel.text.trim().isEmpty ? null : tel.text.trim(), neden: neden.trim()));
                } else {
                  if (secili == null) {
                    ctx.bildir2('Şahıs seçilmedi', 'Var olan bir şahıs seçin ya da yeni şahıs oluşturun.', hata: true);
                    return;
                  }
                  Navigator.pop(ctx, BorcaYazSonucu(cariId: secili, neden: neden.trim()));
                }
              },
        child: const Text('Borca yaz'),
      ),
    ],
  );
}

/* ───────── Servis bedeli (§4.8) ───────── */

/// Döner: ('uygula', tür, değer) | ('kaldir', '', 0) | null.
Future<(String, String, num)?> servisBedeliPenceresi(BuildContext context, {required bool varMi}) {
  var tur = 'percent';
  final deger = TextEditingController();
  return kasaPenceresi<(String, String, num)>(
    context,
    baslik: 'Servis bedeli',
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormAlani(
        etiket: 'Tür',
        child: DropdownButtonFormField<String>(
          initialValue: tur,
          items: const [
            DropdownMenuItem(value: 'percent', child: Text('Yüzde (%)')),
            DropdownMenuItem(value: 'amount', child: Text('Sabit tutar (₺)')),
          ],
          onChanged: (v) => yenile(() => tur = v ?? 'percent'),
        ),
      ),
      const SizedBox(height: 10),
      FormAlani(
        etiket: tur == 'percent' ? 'Yüzde' : 'Tutar (₺)',
        child: TextField(
          controller: deger,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(hintText: tur == 'percent' ? 'ör. 10' : 'ör. 25,00'),
          onChanged: (_) => yenile(() {}),
        ),
      ),
    ]),
    dugmeler: (ctx, yenile) => [
      if (varMi) TextButton(onPressed: () => Navigator.pop(ctx, ('kaldir', '', 0)), child: const Text('Bedeli kaldır')),
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        onPressed: deger.text.trim().isEmpty
            ? null
            : () {
                final num? v = tur == 'percent' ? num.tryParse(deger.text.trim().replaceAll(',', '.')) : paraCoz(deger.text);
                if (v == null || v <= 0) return;
                Navigator.pop(ctx, ('uygula', tur, v));
              },
        child: const Text('Uygula'),
      ),
    ],
  );
}

/* ───────── İkram / Ödemeyi kaldır / İade ───────── */

/// İkram onay penceresindeki bir satır: [adet] × [ad] ([detay] = varyant /
/// seçenekler), [satirAdedi] satırın toplam adedi, [tutar] ikram edilen
/// adetlerin tutarı (kuruş).
typedef IkramSatiri = ({String ad, String detay, int adet, int satirAdedi, int tutar});

/// Hazır ikram açıklamaları (2026-10-30 işletme talebi). "Diğer" ayrıca
/// gösterilir: alanı boşaltır, serbest metin yazılır.
const ikramHazirAciklamalar = [
  'Müşteri ürünü tüketmedi',
  'Müşteri ürünü iade etti',
  'Müşteri memnuniyeti',
  'Ürün geç geldi',
  'Yanlış sipariş',
  'İşletme ikramı',
  'Personel / sahip ikramı',
];

/// Hazır iptal / iade açıklamaları (web IkramOnayDialog HAZIR_IADE ile aynı).
const iadeHazirAciklamalar = [
  'Müşteri ürünü tüketmedi',
  'Müşteri ürünü iade etti',
  'Müşteri ödemeden gitti',
  'Ürün bozuk / hatalı çıktı',
  'Yanlış ürün servis edildi',
  'Ürün geç geldi, istenmedi',
  'Döküldü / kırıldı',
];

/// İKRAM ONAYI (2026-10-30 işletme talebi; web IkramOnayDialog.vue ile
/// aynı): "Bu ürünleri ikram etmek istediğinizden emin misiniz?" — ürünler
/// (adet × ad, seçenekler, tutar) ve toplam listelenir; AÇIKLAMA zorunlu
/// (hazır açıklamalar + serbest metin + ekran klavyesi, en az 3 karakter).
///
/// "Onaylıyorum" → [gonder] açıklamayla çağrılır; pencere o sürede kilitli
/// (yükleniyor, düğmeler kapalı, geri/dışarı dokunuş kapatmaz → çift
/// gönderim yok). [gonder] null dönerse pencere kapanır (işlendi); metin
/// dönerse hata pencere İÇİNDE gösterilir, pencere açık kalır.
/// "Onaylamıyorum", ✕, dışarı dokunuş, Esc ve geri: hiçbir şey gönderilmez.
/// Dönüş: true = gönderildi, false = vazgeçildi.
///
/// [iade] = true: aynı pencere "İptal / İade onayı" olarak açılır (kırmızı
/// onay düğmesi, iade hazır açıklamaları). İade ikramdan AYRI raporlanır.
Future<bool> ikramOnayPenceresi(BuildContext context, List<IkramSatiri> satirlar,
    {required Future<String?> Function(String neden) gonder, bool iade = false}) async {
  final hazirlar = iade ? iadeHazirAciklamalar : ikramHazirAciklamalar;
  final aciklama = TextEditingController();
  String? secili; // seçili hazır açıklama ya da 'Diğer'
  var mesgul = false;
  String? hata;
  final toplamAdet = satirlar.fold<int>(0, (t, x) => t + x.adet);
  final toplamTutar = satirlar.fold<int>(0, (t, x) => t + x.tutar);

  final r = await pencereAc<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, yenile) {
      final metin = aciklama.text.trim();
      final gecerli = metin.length >= 3;
      final dar = MediaQuery.sizeOf(ctx).width < 600;

      void vazgec() {
        if (mesgul) return;
        EkranKlavyesi.kapat();
        Navigator.pop(ctx, false);
      }

      Future<void> onayla() async {
        if (mesgul || !gecerli) return;
        EkranKlavyesi.kapat();
        yenile(() {
          mesgul = true;
          hata = null;
        });
        String? sonuc;
        try {
          sonuc = await gonder(metin);
        } catch (_) {
          sonuc = 'Beklenmeyen hata. Bağlantıyı kontrol edip tekrar deneyin.';
        }
        if (!ctx.mounted) return;
        if (sonuc == null) {
          Navigator.pop(ctx, true);
        } else {
          yenile(() {
            mesgul = false;
            hata = sonuc;
          });
        }
      }

      Widget hazir(String ad, {bool diger = false}) {
        final secik = secili == ad;
        return SizedBox(
          width: dar ? (MediaQuery.sizeOf(ctx).width - 32 - 48 - 8) / 2 : 136,
          child: OutlinedButton(
            key: ValueKey('ikram-hazir-$ad'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.centerLeft,
              shape: RoundedRectangleBorder(borderRadius: koseYuvarlak),
              side: BorderSide(color: secik ? Renk.marka : Renk.cizgi),
              backgroundColor: secik ? Renk.markaAcik : Renk.yuzey,
              foregroundColor: secik ? Renk.marka : Renk.yazi,
              textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
            onPressed: mesgul
                ? null
                : () => yenile(() {
                      secili = ad;
                      hata = null;
                      if (diger) {
                        if (hazirlar.contains(aciklama.text)) aciklama.clear();
                      } else {
                        aciklama.text = ad;
                        aciklama.selection = TextSelection.collapsed(offset: ad.length);
                      }
                    }),
            child: Text(ad, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        );
      }

      return PopScope(
        canPop: !mesgul,
        child: ValueListenableBuilder<bool>(
          valueListenable: EkranKlavyesi.acik,
          builder: (ctx, klavye, _) => AlertDialog(
            key: const ValueKey('ikram-onay'),
            alignment: klavye ? Alignment.topCenter : null,
            scrollable: true,
            insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: dar ? 12 : 24),
            title: Row(children: [
              Expanded(child: Text(iade ? 'İptal / İade onayı' : 'İkram onayı')),
              IconButton(onPressed: mesgul ? null : vazgec, icon: const Icon(Icons.close_rounded, size: 20), tooltip: 'Kapat'),
            ]),
            content: SizedBox(
              width: 640,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                    iade
                        ? 'Bu ürünler parası alınmadan adisyondan düşülecek (iptal / iade). Emin misiniz?'
                        : 'Bu ürünleri ikram etmek istediğinizden emin misiniz?',
                    style: const TextStyle(fontSize: 15)),
                const SizedBox(height: 12),
                // Ürünler
                Container(
                  decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: SingleChildScrollView(
                        child: Column(children: [
                          for (var i = 0; i < satirlar.length; i++)
                            Container(
                              key: ValueKey('ikram-satir-$i'),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(color: Renk.ic, border: i == 0 ? null : Border(top: BorderSide(color: Renk.cizgi))),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text.rich(TextSpan(children: [
                                      TextSpan(text: '${satirlar[i].adet}× ', style: const TextStyle(fontWeight: FontWeight.w700)),
                                      TextSpan(text: satirlar[i].ad),
                                    ]), style: const TextStyle(fontSize: 14)),
                                    if (satirlar[i].detay.isNotEmpty)
                                      Text(satirlar[i].detay, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
                                    if (satirlar[i].adet < satirlar[i].satirAdedi)
                                      Text('${satirlar[i].satirAdedi - satirlar[i].adet} adet adisyonda ücretli kalır',
                                          style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
                                  ]),
                                ),
                                const SizedBox(width: 10),
                                Text(para(satirlar[i].tutar), style: const TextStyle(fontSize: 14, fontFeatures: [FontFeature.tabularFigures()])),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(color: Renk.yuzey, border: Border(top: BorderSide(color: Renk.cizgi))),
                      child: Row(children: [
                        Expanded(
                          child: Text('${satirlar.length} kalem · $toplamAdet adet ${iade ? 'iptal / iade' : 'ikram'} edilecek', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
                        ),
                        Text(para(toplamTutar),
                            key: const ValueKey('ikram-toplam'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 16),
                Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Açıklama'),
                  TextSpan(text: ' *', style: TextStyle(color: Renk.hata)),
                ]), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final a in hazirlar) hazir(a),
                  hazir('Diğer', diger: true),
                ]),
                const SizedBox(height: 10),
                KlavyeliAlan(
                  key: const ValueKey('ikram-aciklama'),
                  controller: aciklama,
                  maxLength: 190,
                  decoration: const InputDecoration(hintText: 'Açıklamayı yazın ya da yukarıdan seçin…', counterText: ''),
                  onChanged: (v) => yenile(() {
                    hata = null;
                    secili = hazirlar.contains(v) ? v : (v.trim().isEmpty ? (secili == 'Diğer' ? 'Diğer' : null) : 'Diğer');
                  }),
                ),
                const SizedBox(height: 6),
                Text(
                  metin.isNotEmpty && !gecerli ? 'Açıklama en az 3 karakter olmalı.' : 'Açıklama zorunlu; Z raporunda ve denetim kaydında görünür.',
                  style: TextStyle(fontSize: 12.5, color: metin.isNotEmpty && !gecerli ? Renk.hata : Renk.ikinci),
                ),
                if (hata != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('ikram-hata'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.hataKenar)),
                    child: Text(hata!, style: TextStyle(fontSize: 13.5, color: Renk.hata)),
                  ),
                ],
              ]),
            ),
            actions: [
              OutlinedButton(
                key: const ValueKey('ikram-onaylamiyorum'),
                onPressed: mesgul ? null : vazgec,
                child: const Text('Onaylamıyorum'),
              ),
              FilledButton(
                key: const ValueKey('ikram-onayliyorum'),
                style: iade ? FilledButton.styleFrom(backgroundColor: Renk.hata, foregroundColor: Colors.white) : null,
                onPressed: mesgul || !gecerli ? null : onayla,
                child: mesgul
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Onaylıyorum'),
              ),
            ],
          ),
        ),
      );
    }),
  );
  EkranKlavyesi.kapat();
  return r ?? false;
}

Future<String?> odemeyiKaldirPenceresi(BuildContext context) {
  var neden = '';
  return kasaPenceresi<String>(
    context,
    baslik: 'Ödemeyi kaldır',
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Tahsilat hiç olmamış sayılır; adisyon yeniden açılır. Nakitse çekmece defterine ters kayıt düşer.', style: TextStyle(fontSize: 13)),
      const SizedBox(height: 12),
      FormAlani(etiket: 'Neden', child: NedenSecici(tur: 'order_refund', degisti: (v) => yenile(() => neden = v))),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: Renk.hata),
        onPressed: neden.trim().length < 3 ? null : () => Navigator.pop(ctx, neden.trim()),
        child: const Text('Ödemeyi iptal et'),
      ),
    ],
  );
}

Future<({int tutar, String neden})?> iadePenceresi(BuildContext context, Json odeme) {
  final kalan = tamSayi(odeme['amount_minor']) - tamSayi(odeme['refunded_total_minor']);
  final tutar = TextEditingController(text: paraGirdisi(kalan));
  var neden = '';
  return kasaPenceresi<({int tutar, String neden})>(
    context,
    baslik: 'İade',
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${odeme['method_label'] ?? ''} — ödeme ${para(tamSayi(odeme['amount_minor']))}; iade edilebilir kalan ${para(kalan)}.',
          style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 12),
      FormAlani(
        etiket: 'İade tutarı (₺)',
        child: TextField(controller: tutar, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
      ),
      const SizedBox(height: 10),
      FormAlani(etiket: 'Neden', child: NedenSecici(tur: 'order_refund', degisti: (v) => yenile(() => neden = v))),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: Renk.hata),
        onPressed: neden.trim().length < 3
            ? null
            : () {
                final t = paraCoz(tutar.text);
                if (t == null || t <= 0) {
                  ctx.bildir2('Tutar geçersiz', 'Pozitif bir iade tutarı girin.', hata: true);
                  return;
                }
                Navigator.pop(ctx, (tutar: t, neden: neden.trim()));
              },
        child: const Text('İade et'),
      ),
    ],
  );
}

/// Ödeme yöntemini değiştir → (yeni yöntem, açıklama).
Future<({String yontem, String? neden})?> yontemDegistirPenceresi(BuildContext context, Json odeme) {
  String? secili;
  final aciklama = TextEditingController();
  final mevcut = '${odeme['method'] ?? ''}';
  return kasaPenceresi<({String yontem, String? neden})>(
    context,
    baslik: 'Ödeme yöntemini değiştir',
    genislik: 420,
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Renk.bilgiZemin, borderRadius: koseYuvarlak, border: Border.all(color: Renk.bilgiKenar)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: para(tamSayi(odeme['amount_minor'])), style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' şu an '),
            TextSpan(text: '${odeme['method_label'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' olarak kayıtlı. Yeni yöntemi seçin — tutar değişmez; kasa çekmecesi, raporlar ve gün sonu birlikte düzelir.'),
          ]),
          style: TextStyle(fontSize: 13, color: Renk.bilgi),
        ),
      ),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 3.6,
        children: [
          for (final y in kasadaGorunenYontemler.where((y) => y.$1 != mevcut))
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: secili == y.$1 ? Renk.markaAcik : null,
                foregroundColor: secili == y.$1 ? Renk.marka : Renk.yazi,
                side: BorderSide(color: secili == y.$1 ? Renk.marka : Renk.cizgi),
              ),
              onPressed: () => yenile(() => secili = y.$1),
              icon: Icon(yontemSimgesi(y.$1, y.$3), size: 16),
              label: Text(y.$2, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
      const SizedBox(height: 10),
      FormAlani(
        etiket: 'Açıklama',
        ipucu: 'İsteğe bağlı — denetim kaydında görünür',
        child: TextField(controller: aciklama, decoration: const InputDecoration(hintText: 'ör. yanlışlıkla nakit seçildi')),
      ),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      FilledButton(
        onPressed: secili == null ? null : () => Navigator.pop(ctx, (yontem: secili!, neden: aciklama.text.trim().isEmpty ? null : aciklama.text.trim())),
        child: const Text('Kaydet'),
      ),
    ],
  );
}

/* ───────── Hesabı böl (§4.5) ───────── */

Future<int?> hesabiBolPenceresi(BuildContext context, {required int kalan, int? misafir}) {
  final c = TextEditingController(text: misafir != null && misafir > 1 ? '$misafir' : '');
  return kasaPenceresi<int>(
    context,
    baslik: 'Hesabı böl',
    icerik: (ctx, yenile) {
      final n = int.tryParse(c.text.trim()) ?? 0;
      final pay = n >= 2 ? (kalan / n).ceil() : 0;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(TextSpan(children: [
          const TextSpan(text: 'Kalan '),
          TextSpan(text: para(kalan), style: const TextStyle(fontWeight: FontWeight.w700)),
          const TextSpan(text: ' kaç kişiye bölünecek?'),
        ])),
        const SizedBox(height: 10),
        Wrap(spacing: 6, children: [
          for (final k in const [2, 3, 4, 5, 6, 8])
            ChoiceChip(
              label: Text('$k'),
              selected: n == k,
              onSelected: (_) => yenile(() => c.text = '$k'),
            ),
        ]),
        const SizedBox(height: 10),
        FormAlani(
          etiket: 'Kişi sayısı',
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(hintText: 'ör. 5'),
            onChanged: (_) => yenile(() {}),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Text('Kişi başı', style: TextStyle(color: Renk.ikinci)),
          const Spacer(),
          Text(para(pay), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
        const SizedBox(height: 6),
        Text('Yukarı yuvarlanır (eksik tahsilat olmaz); kalan tutar her ödemeden sonra yeniden hesaplanır.',
            style: TextStyle(fontSize: 12, color: Renk.ikinci)),
      ]);
    },
    dugmeler: (ctx, yenile) {
      final n = int.tryParse(c.text.trim()) ?? 0;
      final pay = n >= 2 ? (kalan / n).ceil() : 0;
      return [
        OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
        FilledButton(onPressed: pay <= 0 ? null : () => Navigator.pop(ctx, pay), child: const Text('Tutara yaz')),
      ];
    },
  );
}

/* ───────── Fiş yazıcısı (§4.18) ───────── */

/// Döner: seçilen yazıcı id'si (0 = seçimi kaldır), null = değişiklik yok;
/// `deneme` true ise "Deneme fişi bas" istendi.
Future<({int? yazici, bool deneme})?> yaziciPenceresi(BuildContext context,
    {required List<Json> yazicilar, required int? secili, required bool ajanVar, required bool adisyonVar}) {
  var s = secili;
  return kasaPenceresi<({int? yazici, bool deneme})>(
    context,
    baslik: 'Fiş yazıcısı',
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Kasa fişlerinin hangi yazıcıdan çıkacağını seçin. Seçim işletme genelinde saklanır; fiş kuyruğa gider ve yazdırma ajanı doğru yazıcıya basar.',
        style: TextStyle(fontSize: 13, color: Renk.ikinci),
      ),
      const SizedBox(height: 10),
      if (yazicilar.isEmpty)
        Text('Tanımlı yazıcı yok. Ayarlar > Yazıcılar bölümünden ekleyin.', style: TextStyle(fontSize: 13, color: Renk.uyari))
      else
        DropdownButtonFormField<int>(
          initialValue: s ?? 0,
          isExpanded: true,
          items: [
            const DropdownMenuItem(value: 0, child: Text('Yazıcı seçilmedi')),
            for (final y in yazicilar)
              DropdownMenuItem(
                value: tamSayi(y['id']),
                child: Text(
                    '${y['name']} · ${y['station_label'] ?? y['station'] ?? ''}${y['connection'] == 'os' ? ' · bilgisayara tanımlı' : (y['target'] != null ? ' · ${y['target']}' : '')}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => yenile(() => s = v == 0 ? null : v),
        ),
      if (s != null && !ajanVar) ...[
        const SizedBox(height: 8),
        Text('Yazdırma ajanı çevrimdışı; fişler kuyrukta bekler, ajan açılınca basılır.', style: TextStyle(fontSize: 12, color: Renk.uyari)),
      ],
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx, (yazici: s ?? 0, deneme: false)), child: const Text('Kapat')),
      if (s != null) FilledButton(onPressed: adisyonVar ? () => Navigator.pop(ctx, (yazici: s, deneme: true)) : null, child: const Text('Deneme fişi bas')),
    ],
  );
}

/* ───────── Fiş önizleme (renderPaymentTicketBody) ───────── */

class FisGorunumu extends StatelessWidget {
  const FisGorunumu({super.key, required this.fis});
  final Json fis;

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12, color: Colors.black, height: 1.35);
    final satirlar = (fis['lines'] as List? ?? const []).whereType<Map>().toList();
    final toplamlar = (fis['totals'] as List? ?? const []).whereType<Map>().toList();
    final odemeler = (fis['payments'] as List? ?? const []).whereType<Map>().toList();
    final alt = (fis['footer'] as List? ?? const []).map((e) => '$e').toList();
    Widget cizgi([bool kalin = false]) => Container(margin: const EdgeInsets.symmetric(vertical: 6), height: kalin ? 2 : 1, color: Colors.black);
    Widget iki(String a, String b, {bool kalin = false, bool ters = false}) => Container(
          color: ters ? Colors.black : null,
          padding: ters ? const EdgeInsets.symmetric(horizontal: 4, vertical: 3) : EdgeInsets.zero,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(a, style: mono.copyWith(fontWeight: kalin || ters ? FontWeight.w800 : null, color: ters ? Colors.white : null, fontSize: ters ? 15 : null))),
            Text(b, style: mono.copyWith(fontWeight: kalin || ters ? FontWeight.w800 : null, color: ters ? Colors.white : null, fontSize: ters ? 15 : null)),
          ]),
        );
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('${fis['business'] ?? ''}'.toUpperCase(), textAlign: TextAlign.center, style: mono.copyWith(fontSize: 16, fontWeight: FontWeight.w800)),
        if ('${fis['branch'] ?? ''}'.isNotEmpty) Text('${fis['branch']}', textAlign: TextAlign.center, style: mono.copyWith(fontSize: 11)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(border: Border.all(color: Colors.black)),
          child: Text('${fis['kindLabel'] ?? ''}', textAlign: TextAlign.center, style: mono.copyWith(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 6),
        iki('${fis['destination'] ?? ''}', '#${fis['orderNo'] ?? ''}', kalin: true),
        Text('${fis['time'] ?? ''}', style: mono.copyWith(fontSize: 11)),
        if ((fis['staff'] ?? '').toString().isNotEmpty) Text('Personel: ${fis['staff']}', style: mono.copyWith(fontSize: 11)),
        cizgi(true),
        iki('ÜRÜN', 'TUTAR', kalin: true),
        cizgi(),
        for (final s in satirlar) iki('${s['name']}', '${s['amount'] ?? ''}'),
        cizgi(),
        for (final t in toplamlar) iki('${t['label']}', '${t['value']}', ters: t['big'] == true),
        if (odemeler.isNotEmpty) ...[cizgi(true), for (final p in odemeler) iki('${p['label']}', '${p['value'] ?? ''}')],
        cizgi(true),
        for (final f in alt) Text(f, textAlign: TextAlign.center, style: mono.copyWith(fontSize: 11)),
        Text('✂ - - - - - - - - - - - -', textAlign: TextAlign.center, style: mono.copyWith(fontSize: 11)),
      ]),
    );
  }
}

/// Önizleme; döner true → "Yazdır" (kuyruğa gönder).
Future<bool> fisOnizle(BuildContext context, {required String baslik, required Json fis, required String? yaziciAdi}) async {
  final r = await kasaPenceresi<bool>(
    context,
    baslik: baslik,
    genislik: 420,
    icerik: (ctx, yenile) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .6),
        color: Renk.ic,
        padding: const EdgeInsets.all(10),
        child: SingleChildScrollView(child: FisGorunumu(fis: fis)),
      ),
      const SizedBox(height: 8),
      Text(
        yaziciAdi != null
            ? 'Fiş, seçili $yaziciAdi yazıcısına gönderilir.'
            : 'Yazıcı seçilmedi. Fişi basmak için "Fiş yazıcısı" bölümünden bir kasa yazıcısı seçin.',
        style: TextStyle(fontSize: 12, color: Renk.ikinci),
      ),
    ]),
    dugmeler: (ctx, yenile) => [
      OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Kapat')),
      FilledButton.icon(
        onPressed: yaziciAdi == null ? null : () => Navigator.pop(ctx, true),
        icon: const Icon(Icons.print_outlined, size: 16),
        label: const Text('Bas'),
      ),
    ],
  );
  return r ?? false;
}

/* ───────── Ürün ekle (OrderAddItemDialog) ───────── */

/// Adisyona ürün ekleme penceresi: arama + kategori sekmeleri + görselli,
/// yalnız görünen satırları kuran liste. Katalog bellekteki depodan gelir
/// (bir kez yüklenir); arama 200 ms gecikmeyle süzülür, süzülmüş liste
/// sekme/arama değişmedikçe yeniden hesaplanmaz.
Future<Urun?> urunSecPenceresi(BuildContext context, Katalog katalog, {String kanal = 'table'}) =>
    pencereAc<Urun>(context: context, builder: (_) => _UrunSecPenceresi(katalog: katalog, kanal: kanal));

class _UrunSecPenceresi extends StatefulWidget {
  const _UrunSecPenceresi({required this.katalog, required this.kanal});
  final Katalog katalog;
  final String kanal;

  @override
  State<_UrunSecPenceresi> createState() => _UrunSecPenceresiState();
}

class _UrunSecPenceresiState extends State<_UrunSecPenceresi> {
  static const _sik = -1;
  static const _tum = 0;
  late int _kategori = widget.katalog.sikKullanilan.isNotEmpty ? _sik : _tum;
  String _arama = '';
  Timer? _gecikme;
  late List<Urun> _liste = _suz();
  final _aramaDenetim = TextEditingController();

  @override
  void dispose() {
    _gecikme?.cancel();
    _aramaDenetim.dispose();
    super.dispose();
  }

  List<Urun> _suz() {
    final k = widget.katalog;
    if (_arama.isNotEmpty) {
      final n = aramaAnahtari(_arama);
      return k.urunler.where((u) => u.arama.contains(n)).toList();
    }
    return switch (_kategori) {
      _sik => k.sikKullanilan,
      _tum => k.urunler,
      _ => k.kategoriUrunleri(_kategori),
    };
  }

  void _aramaDegisti(String v) {
    _gecikme?.cancel();
    _gecikme = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() {
        _arama = v.trim();
        _liste = _suz();
      });
    });
  }

  void _kategoriSec(int id) => setState(() {
        _kategori = id;
        _liste = _suz();
      });

  @override
  Widget build(BuildContext context) {
    final ekran = MediaQuery.sizeOf(context);
    final dar = ekran.width < 600;
    final k = widget.katalog;
    final sekmeler = <(int, String)>[
      if (k.sikKullanilan.isNotEmpty) (_sik, 'Sık eklenenler'),
      (_tum, 'Tümü'),
      for (final c in k.doluKategoriler) (c.id, c.ad),
    ];

    Widget sekme(int id, String ad) {
      final secili = _arama.isEmpty && _kategori == id;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: secili ? Renk.markaAcik : Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: koseYuvarlak, side: BorderSide(color: secili ? Renk.marka : Renk.cizgi)),
          child: Dokun(
            customBorder: RoundedRectangleBorder(borderRadius: koseYuvarlak),
            onTap: () => _kategoriSec(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(ad, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: secili ? Renk.marka : Renk.ikinci)),
              ),
            ),
          ),
        ),
      );
    }

    final govde = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(children: [
          Icon(Icons.add_shopping_cart_outlined, size: 20, color: Renk.marka),
          const SizedBox(width: 8),
          const Expanded(child: Text('Adisyona ürün ekle', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          IconButton(tooltip: 'Kapat', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: KlavyeliAlan(
          key: const ValueKey('urun-ara'),
          controller: _aramaDenetim,
          autofocus: !dar,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Ürün ara…', prefixIcon: Icon(Icons.search_rounded, size: 18), isDense: true),
          onChanged: _aramaDegisti,
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 34,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [for (final (id, ad) in sekmeler) sekme(id, ad)],
        ),
      ),
      const SizedBox(height: 8),
      Divider(height: 1, color: Renk.cizgi),
      Expanded(
        child: _liste.isEmpty
            ? Center(child: Text('Ürün bulunamadı', style: TextStyle(color: Renk.ikinci)))
            : ListView.builder(
                key: ValueKey('urun-liste-$_kategori-$_arama'),
                itemCount: _liste.length,
                itemExtent: 68,
                itemBuilder: (_, i) => RepaintBoundary(
                  child: _UrunSatiri(urun: _liste[i], kanal: widget.kanal, bas: () => Navigator.pop(context, _liste[i])),
                ),
              ),
      ),
    ]);

    return Dialog(
      insetPadding: dar ? const EdgeInsets.all(12) : const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
      shape: RoundedRectangleBorder(borderRadius: koseYuvarlak),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: dar ? ekran.width : 560,
        height: (ekran.height * (dar ? .9 : .82)).clamp(360.0, 760.0),
        child: govde,
      ),
    );
  }
}

class _UrunSatiri extends StatelessWidget {
  const _UrunSatiri({required this.urun, required this.kanal, required this.bas});
  final Urun urun;
  final String kanal;
  final VoidCallback bas;

  static const _boy = 48.0;

  @override
  Widget build(BuildContext context) {
    final u = urun;
    final g = u.gorsel;
    final px = (_boy * MediaQuery.devicePixelRatioOf(context)).round();
    final yer = Container(
      width: _boy,
      height: _boy,
      color: Renk.ic,
      alignment: Alignment.center,
      child: Icon(Icons.restaurant_menu_rounded, size: 20, color: Renk.soluk),
    );
    return Dokun(
      onTap: u.mevcut ? bas : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Row(children: [
          ClipRRect(
            borderRadius: koseYuvarlak,
            child: g == null
                ? yer
                : svgMi(g)
                    ? UrunGorseli(g, genislik: _boy, yukseklik: _boy, yedek: yer)
                    : CachedNetworkImage(
                    cacheManager: GorselOnbellek.yonetici,
                    imageUrl: g,
                    width: _boy,
                    height: _boy,
                    fit: BoxFit.cover,
                    memCacheWidth: px,
                    memCacheHeight: px,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, _) => yer,
                    errorWidget: (_, _, _) => yer,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              UrunAdi(
                u.ad,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.25, color: u.mevcut ? Renk.yazi : Renk.soluk),
              ),
              if (u.secimGerekir)
                Text(u.varyantlar.length > 1 ? 'Seçenekli · boy seçimi' : 'Seçenekli', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
            ]),
          ),
          const SizedBox(width: 10),
          Text(
            u.mevcut ? u.fiyatEtiketi(kanal) : 'Tükendi',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: u.mevcut ? Renk.yazi : Renk.hata,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.add_circle_outline_rounded, size: 20, color: u.mevcut ? Renk.marka : Renk.soluk),
        ]),
      ),
    );
  }
}
