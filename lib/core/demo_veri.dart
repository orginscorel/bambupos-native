import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'bicim.dart';
import 'demo_tedarik.dart';
import 'raporlar.dart';

/// DEMO kipi: `--dart-define=DEMO=1`. Eşleme/oturum atlanır, bütün uçlar
/// bu SENTETİK veriyle yanıtlanır (gerçek kişi/işletme verisi YOK).
/// Oluştur/düzenle/sil eylemleri bellekte çalışır; uygulama kapanınca sıfırlanır.
const demoKipi = String.fromEnvironment('DEMO') == '1';

const demoPatronAdi = 'Deniz Akın';

/// Kurgusal bir kafe: "Martı Kahve · Moda (Demo)".
class DemoSunucu implements HttpClientAdapter {
  DemoSunucu({DateTime? simdi, this.gecikme = const Duration(milliseconds: 180)}) : _sabitAn = simdi {
    _kur();
  }

  final DateTime? _sabitAn;
  final Duration gecikme;
  DateTime get _an => _sabitAn ?? DateTime.now();
  final _rnd = math.Random(7);
  int _sira = 1000;

  static const personel = [
    (1, 'Ayşe Yılmaz', 'Barista'),
    (2, 'Mert Kaya', 'Garson'),
    (3, 'Elif Demir', 'Garson'),
    (4, 'Can Öztürk', 'Mutfak'),
    (5, 'Zeynep Arslan', 'Kasa'),
    (6, 'Burak Şahin', 'Garson'),
    (7, 'Selin Koç', 'Barista'),
    (8, 'Emre Aydın', 'Mutfak'),
  ];

  late List<Map<String, dynamic>> _gorevler;
  late List<Map<String, dynamic>> _vardiyalar;
  late List<Map<String, dynamic>> _izinler;
  late List<Map<String, dynamic>> _takaslar;
  late List<Map<String, dynamic>> _bildirimler;
  late List<Map<String, dynamic>> _kayitlar;
  late final _tedarik = DemoTedarik(() => _an);

  Map<String, dynamic> _kisi(int id) {
    final p = personel.firstWhere((e) => e.$1 == id, orElse: () => personel.first);
    return {'id': p.$1, 'name': p.$2, 'position': p.$3};
  }

  DateTime get _bugun => DateTime(_an.year, _an.month, _an.day);
  String _utc(DateTime d) => d.toUtc().toIso8601String();

  void _kur() {
    final g = _bugun;
    DateTime at(int gun, int saat, [int dk = 0]) => DateTime(g.year, g.month, g.day + gun, saat, dk);
    _gorevler = [
      _gorev('Espresso makinesi kireç temizliği', 'Haftalık bakım; filtreleri de değiştir.', 1, 'high', at(0, _an.hour - 1), 'open'),
      _gorev('Teras masalarını hazırla', 'Minderler + şemsiyeler', 2, 'normal', at(0, 17), 'in_progress'),
      _gorev('Süt ve şurup sayımı', null, 7, 'normal', at(0, 20), 'open'),
      _gorev('Haftalık tedarikçi siparişi', 'Kahve çekirdeği 6 kg, yulaf sütü 2 koli', 5, 'high', at(1, 11), 'open'),
      _gorev('Vitrin tatlılarını yenile', null, 4, 'low', at(1, 9), 'open'),
      _gorev('Kasa raporunu kontrol et', null, 5, 'normal', at(-1, 23), 'done'),
      _gorev('Menü panosunu güncelle', 'Kış içecekleri eklenecek', null, 'low', null, 'open'),
      // Fotoğraflı onay (2026-10-30): personel bitirip onaya gönderdi.
      {
        ..._gorev('Bar tezgahını temizle', 'Raflar dahil', 3, 'normal', at(0, 16), 'review'),
        'onay_destekli': true,
        'onay': {'durum': 'pending', 'bekliyor': true, 'gonderim': _utc(_an.subtract(const Duration(minutes: 12))), 'not': 'Tezgah ve raflar silindi', 'inceleyen': null, 'inceleme': null, 'gerekce': null},
      },
    ];
    _vardiyalar = [];
    final hb = g.subtract(Duration(days: g.weekday - 1));
    for (var d = -1; d < 14; d++) {
      final gun = hb.add(Duration(days: d));
      for (final p in personel) {
        if ((p.$1 + d) % 7 == 0) continue; // haftalık izin günü
        final sabah = (p.$1 + d) % 2 == 0;
        final bas = DateTime(gun.year, gun.month, gun.day, sabah ? 8 : 15, p.$1 == 4 && sabah ? 30 : 0);
        _vardiyalar.add({
          'id': ++_sira,
          'branch_id': 1,
          'user_id': p.$1,
          'user': _kisi(p.$1),
          'position': p.$3,
          'starts_at': _utc(bas),
          'ends_at': _utc(bas.add(const Duration(hours: 8))),
          'break_min': 30,
          'note': p.$1 == 5 && sabah ? 'Kasa açılışı' : null,
          'repeat_group': p.$1 == 1 ? 'seri-1' : null,
        });
      }
    }
    _izinler = [
      {'id': 1, 'user': _kisi(3), 'type': 'annual', 'starts_on': Bicim.iso(at(3, 0)), 'ends_on': Bicim.iso(at(5, 0)), 'reason': 'Aile ziyareti', 'status': 'pending', 'created_at': _utc(at(0, 9, 12))},
      {'id': 2, 'user': _kisi(8), 'type': 'sick', 'starts_on': Bicim.iso(at(1, 0)), 'ends_on': Bicim.iso(at(1, 0)), 'reason': 'Doktor randevusu', 'status': 'pending', 'created_at': _utc(at(0, 10, 40))},
    ];
    final sw = _vardiyalar.firstWhere((v) => v['user_id'] == 6 && DateTime.parse(v['starts_at'] as String).isAfter(_an));
    _takaslar = [
      {'id': 1, 'shift': {...sw}, 'requested_by': _kisi(6), 'target_user': _kisi(2), 'reason': 'Sınavım var, Mert devralabilir', 'status': 'pending', 'created_at': _utc(at(0, 8, 5))},
    ];
    _bildirimler = [
      {'id': 34, 'type': 'iptal_yuksek', 'title': 'Bugün iptal/iade yüksek: 1.240 ₺', 'body': '18 kalem, 1.240 ₺ · cironun %9’u · 14 günlük ortalama 410 ₺. Kim, neyi, neden iptal etti: Raporlar › İptal.', 'read': false, 'created_at': _utc(at(0, 10, 30))},
      {'id': 33, 'type': 'gunluk_ozet', 'title': 'Dünün özeti: 21.480 ₺ ciro', 'body': '168 adisyon, ortalama 127,86 ₺ · geçen haftanın aynı gününe göre +%12 · iptal/iade 310 ₺ (4), ikram 185 ₺ · çapraz satış: öneri 96 kez gösterildi, 23 eklendi (%24); kampanyalı 14 satış, 420 ₺ indirim', 'read': false, 'created_at': _utc(at(0, 9, 30))},
      {'id': 32, 'type': 'purchase_invoice', 'title': 'Yeni alış faturası: Ege Süt Ürünleri', 'body': '₺2.962,38 · vade 15 gün', 'read': false, 'created_at': _utc(at(0, 9, 40)), 'data': {'url': '/tedarik/fatura/501', 'purchase_order_id': 501}},
      {'id': 31, 'title': 'Yeni izin talebi', 'body': 'Elif Demir · Yıllık izin · 3 gün', 'read': false, 'created_at': _utc(at(0, 9, 12))},
      {'id': 30, 'title': 'Stok kritik', 'body': 'Yulaf sütü 2 litrenin altına düştü', 'read': false, 'created_at': _utc(at(0, 8, 47))},
      {'id': 28, 'type': 'supplier_due', 'title': 'Vadesi geçen tedarikçi ödemeleri', 'body': '2 fatura gecikti · ₺3.120', 'read': true, 'created_at': _utc(at(-1, 9, 15)), 'data': {'url': '/tedarik/faturalar?durum=gecikti'}},
      {'id': 29, 'title': 'Gün sonu alındı', 'body': 'Dün ₺21.480 ciro, 168 adisyon', 'read': true, 'created_at': _utc(at(-1, 23, 58))},
    ];
    _kayitlar = [];
    for (final v in _vardiyalar) {
      final bas = DateTime.parse(v['starts_at'] as String).toLocal();
      if (!(bas.year == g.year && bas.month == g.month && bas.day == g.day) || bas.isAfter(_an)) continue;
      final id = v['user_id'] as int;
      if (id == 6) continue; // gelmedi
      final gec = id == 2 ? 14 : (id * 3) % 5;
      final giris = bas.add(Duration(minutes: gec));
      final son = DateTime.parse(v['ends_at'] as String).toLocal();
      final cikti = son.isBefore(_an);
      _kayitlar.add({
        'id': ++_sira,
        'user': _kisi(id),
        'clock_in_at': _utc(giris),
        'clock_out_at': cikti ? _utc(son.add(const Duration(minutes: 4))) : null,
        'method_in': 'qr',
        'break_total_min': cikti ? 30 : 0,
        'worked_min': (cikti ? son : _an).difference(giris).inMinutes - (cikti ? 30 : 0),
        'late_min': gec > 5 ? gec : 0,
        'overtime_min': 0,
        'status': cikti ? 'closed' : 'open',
        'approved_at': null,
        'edit_reason': null,
        '_vardiya': v,
      });
    }
  }

  Map<String, dynamic> _gorev(String b, String? a, int? kisi, String o, DateTime? son, String st) => {
        'id': ++_sira,
        'title': b,
        'description': a,
        'priority': o,
        'status': st,
        'due_at': son == null ? null : _utc(son),
        'branch_id': 1,
        'herkese_acik': kisi == null,
        'assigned_to': kisi == null ? null : _kisi(kisi),
        'created_by': {'id': 99, 'name': demoPatronAdi},
        'created_at': _utc(_an.subtract(const Duration(hours: 20))),
        'completed_at': st == 'done' ? _utc(_an.subtract(const Duration(hours: 10))) : null,
      };

  /* ───────── Satış verisi ───────── */

  /// Saat başı ciro (kuruş) — kafe eğrisi; gün tohumuyla hafif değişir.
  int _saatCiro(DateTime gun, int h) {
    const egri = [0, 0, 0, 0, 0, 0, 0, 2, 6, 9, 8, 7, 9, 11, 10, 8, 9, 11, 13, 14, 12, 9, 5, 2];
    final tohum = (gun.day * 31 + gun.month * 7 + h * 13) % 17;
    final hafta = gun.weekday >= 6 ? 1.3 : 1.0;
    return (egri[h] * 15500 * hafta * (0.85 + tohum / 50)).round();
  }

  List<Map<String, dynamic>> _saatler(DateTime gun, {int? kadar}) => [
        for (var h = 0; h < 24; h++)
          {
            'hour': h,
            'revenue_minor': kadar != null && h > kadar ? 0 : _saatCiro(gun, h),
            'orders': kadar != null && h > kadar ? 0 : (_saatCiro(gun, h) / 12800).round(),
          },
      ];

  int _gunCiro(DateTime gun, {int? kadar}) => _saatler(gun, kadar: kadar).fold(0, (a, h) => a + (h['revenue_minor'] as int));

  Map<String, dynamic> _ozet(DateTime a, DateTime b) {
    final bugunMu = b == _bugun;
    final kadar = bugunMu ? _an.hour : null;
    final gunler = <DateTime>[for (var d = a; !d.isAfter(b); d = d.add(const Duration(days: 1))) d];
    final ciro = gunler.fold<int>(0, (t, g) => t + _gunCiro(g, kadar: g == _bugun ? kadar : null));
    final uzun = gunler.length;
    final oa = a.subtract(Duration(days: uzun));
    final onceki = [for (var i = 0; i < uzun; i++) oa.add(Duration(days: i))].fold<int>(0, (t, g) => t + _gunCiro(g, kadar: bugunMu && g == oa.add(Duration(days: uzun - 1)) ? kadar : null));
    final adisyon = (ciro / 12800).round();
    final saat = <int, int>{};
    for (final g in gunler) {
      for (final h in _saatler(g, kadar: g == _bugun ? kadar : null)) {
        saat[h['hour'] as int] = (saat[h['hour'] as int] ?? 0) + (h['revenue_minor'] as int);
      }
    }
    double? yz(num x, num y) => y <= 0 ? null : double.parse(((x - y) * 100 / y).toStringAsFixed(1));
    final pk = saat.entries.reduce((x, y) => x.value >= y.value ? x : y).key;
    final mesaide = _kayitlar.where((k) => k['clock_out_at'] == null).map((k) {
      final g = DateTime.parse(k['clock_in_at'] as String).toLocal();
      return {...k['user'] as Map, 'since': k['clock_in_at'], 'worked_minutes': _an.difference(g).inMinutes};
    }).toList();
    final gelecek = _vardiyalar.where((v) {
      final s = DateTime.parse(v['starts_at'] as String).toLocal();
      return s.isAfter(_an) && s.day == _an.day;
    }).map((v) => {...v['user'] as Map, 'start': v['starts_at']}).toList();
    final nakit = (ciro * .34).round(), kart = (ciro * .58).round(), yemek = ciro - nakit - kart;
    return {
      'range': {'from': Bicim.iso(a), 'to': Bicim.iso(b), 'branch_id': 1, 'timezone': 'Europe/Istanbul'},
      'sales': {
        'revenue_minor': ciro,
        'orders': adisyon,
        'avg_basket_minor': adisyon == 0 ? 0 : (ciro / adisyon).round(),
        'cancelled_orders': uzun > 1 ? uzun * 2 : 1,
        'prev': {'revenue_minor': onceki, 'orders': (onceki / 12800).round(), 'avg_basket_minor': 12650},
        'delta_pct': {'revenue': yz(ciro, bugunMu && uzun == 1 ? _gunCiro(a.subtract(const Duration(days: 1)), kadar: kadar) : onceki), 'orders': 4.2, 'avg_basket': 1.6},
      },
      'by_day': [for (final g in gunler) {'date': Bicim.iso(g), 'revenue_minor': _gunCiro(g, kadar: g == _bugun ? kadar : null), 'orders': (_gunCiro(g) / 12800).round()}],
      'by_hour': [for (var h = 0; h < 24; h++) {'hour': h, 'revenue_minor': saat[h] ?? 0, 'orders': ((saat[h] ?? 0) / 12800).round()}],
      'by_weekday': [for (var d = 0; d < 7; d++) {'weekday': d, 'revenue_minor': gunler.where((g) => g.weekday - 1 == d).fold<int>(0, (t, g) => t + _gunCiro(g)), 'orders': 0}],
      'payment_mix': {
        'total_minor': ciro,
        'rows': [
          {'method': 'card', 'label': 'Kredi kartı', 'amount_minor': kart, 'count': (adisyon * .6).round(), 'share': 58},
          {'method': 'cash', 'label': 'Nakit', 'amount_minor': nakit, 'count': (adisyon * .33).round(), 'share': 34},
          {'method': 'meal', 'label': 'Yemek kartı', 'amount_minor': yemek, 'count': (adisyon * .07).round(), 'share': 8},
        ],
      },
      'service_types': {
        'total_minor': ciro,
        'rows': [
          {'label': 'Masada', 'revenue_minor': (ciro * .71).round(), 'orders': (adisyon * .7).round(), 'share': 71},
          {'label': 'Al-götür', 'revenue_minor': (ciro * .21).round(), 'orders': (adisyon * .24).round(), 'share': 21},
          {'label': 'Paket', 'revenue_minor': (ciro * .08).round(), 'orders': (adisyon * .06).round(), 'share': 8},
        ],
      },
      'top_products': [
        {'name': 'Latte', 'qty': (adisyon * .42).round(), 'revenue_minor': (ciro * .19).round()},
        {'name': 'Türk kahvesi', 'qty': (adisyon * .31).round(), 'revenue_minor': (ciro * .11).round()},
        {'name': 'San Sebastian', 'qty': (adisyon * .18).round(), 'revenue_minor': (ciro * .14).round()},
        {'name': 'Filtre kahve', 'qty': (adisyon * .16).round(), 'revenue_minor': (ciro * .07).round()},
        {'name': 'Avokadolu tost', 'qty': (adisyon * .12).round(), 'revenue_minor': (ciro * .09).round()},
      ],
      'top_categories': [
        {'name': 'Sıcak kahveler', 'qty': (adisyon * .9).round(), 'revenue_minor': (ciro * .41).round()},
        {'name': 'Tatlılar', 'qty': (adisyon * .3).round(), 'revenue_minor': (ciro * .22).round()},
        {'name': 'Kahvaltı & tost', 'qty': (adisyon * .2).round(), 'revenue_minor': (ciro * .19).round()},
        {'name': 'Soğuk içecekler', 'qty': (adisyon * .25).round(), 'revenue_minor': (ciro * .18).round()},
      ],
      'discounts': {'discount_minor': (ciro * .02).round(), 'comp_minor': (ciro * .01).round(), 'discount_orders': 4, 'comp_orders': 2, 'iskonto_minor': 0, 'iskonto_orders': 0},
      'open': {'open_orders': 7, 'open_amount_minor': 184500, 'open_tables': 6, 'receivables': {'count': 4, 'total_minor': 612000, 'enabled': true}},
      'staff': {
        'rows': [
          for (final (i, p) in [(0, 2), (1, 3), (2, 6), (3, 1)].map((e) => (e.$1, e.$2)))
            {'user': _kisi(p), 'sales_minor': (ciro * (.31 - i * .06)).round(), 'order_count': (adisyon * (.31 - i * .06)).round()},
        ],
      },
      'on_shift': bugunMu ? mesaide : [],
      'upcoming_today': bugunMu ? gelecek : [],
      'inventory': {
        'critical': 1,
        'low': 2,
        'rows': [
          {'name': 'Yulaf sütü', 'severity': 'critical', 'on_hand': '1,5', 'threshold': '4', 'unit': 'lt'},
          {'name': 'Espresso çekirdeği', 'severity': 'low', 'on_hand': '2,2', 'threshold': '3', 'unit': 'kg'},
          {'name': 'Karton bardak (12oz)', 'severity': 'low', 'on_hand': '140', 'threshold': '200', 'unit': 'adet'},
        ],
      },
      'delivery': null,
      'operations': {
        'covers': (adisyon * 1.7).round(),
        'revenue_per_guest_minor': adisyon == 0 ? 0 : (ciro / (adisyon * 1.7)).round(),
        'avg_service_min': 38,
        'table_turnover': 3.1,
        'qr_share': 18.0,
        'qr_orders': (adisyon * .18).round(),
        'cancellation_rate': 1.2,
        'cancelled_orders': 1,
        'peak_hour': {'hour': pk, 'orders': ((saat[pk] ?? 0) / 12800).round()},
      },
      'debts': {'enabled': true, 'total_minor': 86000, 'count': 3, 'kisi': 3},
      'gelir_gider': {'gelir': {'toplam_minor': ciro}, 'gider_toplam_minor': (ciro * .18).round(), 'gider_adet': 3, 'kalan_minor': (ciro * .82).round()},
      'tahsilat': {'total_minor': ciro, 'count': adisyon, 'nakit_minor': nakit, 'kart_minor': kart, 'eft_minor': 0, 'diger_minor': yemek, 'borc_minor': 24000, 'borc_count': 1},
      'kasa': {'beklenen_minor': nakit + 150000, 'devir_minor': 150000, 'acik_oturum': 1, 'kalemler': [], 'saglama_tamam': true},
      'top_debtors': {
        'enabled': true,
        'rows': [
          {'id': 1, 'name': 'Ofis — Yazılım Ekibi', 'balance_minor': 342000},
          {'id': 2, 'name': 'Komşu Kuaför', 'balance_minor': 158000},
          {'id': 3, 'name': 'Kemal Bey', 'balance_minor': 112000},
        ],
      },
      'is_gunu': {'baslangic_saati': 6, 'gece_minor': 0},
      'open_items': {
        'qty': 11,
        'amount_minor': 184500,
        'rows': [
          {'name': 'Latte', 'qty': 4, 'revenue_minor': 46000},
          {'name': 'Cheesecake', 'qty': 3, 'revenue_minor': 54000},
          {'name': 'Menemen', 'qty': 2, 'revenue_minor': 39000},
        ],
      },
    };
  }

  /* ───────── Analiz panosu (/api/v1/boss/analiz) ───────── */

  /// Patron analiz panosu: bir kafe-restoranın dönemi (ciro, gider, kâr-zarar …).
  Map<String, dynamic> _analiz(Map<String, dynamic> q) {
    final ig = _bugun;
    var a = ig.subtract(const Duration(days: 29)), z = ig;
    switch (q['range']?.toString()) {
      case 'today':
        a = ig;
      case 'yesterday':
        a = z = ig.subtract(const Duration(days: 1));
      case 'week':
        a = ig.subtract(Duration(days: ig.weekday - 1));
      case '7d':
        a = ig.subtract(const Duration(days: 6));
      case 'month':
        a = DateTime(ig.year, ig.month, 1);
      case 'last-month':
        a = DateTime(ig.year, ig.month - 1, 1);
        z = DateTime(ig.year, ig.month, 0);
      case '90d':
        a = ig.subtract(const Duration(days: 89));
      default:
        if (q['from'] != null) {
          a = _gun(q['from']) ?? a;
          z = _gun(q['to']) ?? z;
        }
    }
    final kadar = _an.hour;
    final gunler = <DateTime>[for (var d = a; !d.isAfter(z); d = DateTime(d.year, d.month, d.day + 1)) d];
    // Gün gün doğal dalgalanma (hava, maç, özel gün …)
    double oynak(DateTime g) => 0.82 + ((g.day * 37 + g.month * 11 + g.year) % 31) / 100;
    int ciroO(DateTime g) => (_gunCiro(g) * oynak(g)).round();
    int ciroG(DateTime g) => (_gunCiro(g, kadar: g == ig ? kadar : null) * oynak(g)).round();
    int adisyonG(DateTime g) => (ciroG(g) / 12800).round();
    final n = gunler.length;
    final oncekiGunler = [for (var i = 0; i < n; i++) DateTime(a.year, a.month, a.day - n + i)];
    final ciro = gunler.fold<int>(0, (t, g) => t + ciroG(g));
    final onceki = oncekiGunler.fold<int>(0, (t, g) => t + ciroO(g));
    final adisyon = gunler.fold<int>(0, (t, g) => t + adisyonG(g));
    final adisyonO = oncekiGunler.fold<int>(0, (t, g) => t + (ciroO(g) / 12800).round());
    int pay(double p) => (ciro * p).round();

    // Saatlik toplam + haftanın günü ortalaması
    final saat = List.filled(24, 0), saatA = List.filled(24, 0);
    for (final g in gunler) {
      for (final h in _saatler(g, kadar: g == ig ? kadar : null)) {
        saat[h['hour'] as int] += ((h['revenue_minor'] as int) * oynak(g)).round();
        saatA[h['hour'] as int] += ((h['orders'] as int) * oynak(g)).round();
      }
    }
    final hafta = List.generate(7, (_) => <int>[]);
    for (final g in gunler) {
      hafta[g.weekday - 1].add(ciroG(g));
    }

    // Kâr-zarar: KDV %10, maliyet %34, fire %1,6; giderler günlere dağınık (kira ayın 1'inde …)
    int net(int c) => (c / 1.1).round();
    final kalem = <String, int>{};
    int giderG(DateTime g) {
      var t = 0;
      void ekle(String k, int v) {
        kalem[k] = (kalem[k] ?? 0) + v;
        t += v;
      }

      ekle('Personel maaşları', 600000);
      if (g.day == 1) ekle('Kira', 9000000);
      if (g.day == 10) ekle('Elektrik & doğalgaz', 2480000);
      if (g.day == 12) ekle('Su', 410000);
      if (g.day == 5) ekle('İnternet & yazılım', 290000);
      if (g.day == 3) ekle('Muhasebe', 750000);
      if (g.weekday == 1) ekle('Temizlik malzemesi', 150000);
      if (g.day == 20) ekle('Bakım & onarım', 320000);
      return t;
    }

    final gunKz = [
      for (final g in gunler)
        () {
          final ns = net(ciroG(g));
          final m = (ns * .34).round();
          final gd = giderG(g);
          return {'tarih': Bicim.iso(g), 'net_satis_minor': ns, 'maliyet_minor': m, 'gider_minor': gd, 'net_minor': ns - m - (ns * .016).round() - gd};
        }(),
    ];
    final iade = (net(ciro) * .003).round();
    final netSatis = net(ciro) - iade;
    final smm = (netSatis * .34).round();
    final fire = (netSatis * .016).round();
    final gider = kalem.values.fold<int>(0, (x, y) => x + y);
    final brut = netSatis - smm;
    final kar = brut - fire - gider;
    double? oran(int x) => netSatis > 0 ? double.parse((x * 100 / netSatis).toStringAsFixed(1)) : null;
    final kalemler = kalem.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
    final kalemListe = [
      for (final e in kalemler.take(6)) {'ad': e.key, 'tutar_minor': e.value, 'pay': gider > 0 ? double.parse((e.value * 100 / gider).toStringAsFixed(1)) : 0},
      if (kalemler.length > 6)
        () {
          final k = kalemler.skip(6).fold<int>(0, (x, y) => x + y.value);
          return {'ad': 'Diğer', 'tutar_minor': k, 'pay': gider > 0 ? double.parse((k * 100 / gider).toStringAsFixed(1)) : 0};
        }(),
    ];

    Map<String, dynamic> urun(String ad, double adetP, double ciroP) => {'ad': ad, 'adet': (adisyon * adetP).round(), 'ciro_minor': pay(ciroP)};
    final urunler = [
      urun('Latte', .38, .118),
      urun('San Sebastian', .16, .094),
      urun('Serpme kahvaltı (2 kişilik)', .05, .088),
      urun('Türk kahvesi', .29, .072),
      urun('Avokadolu tost', .11, .061),
      urun('Americano', .17, .052),
      urun('Cool lime', .12, .047),
      urun('Menemen', .07, .041),
      urun('Çay', .44, .039),
      urun('Su', .31, .012),
    ];
    final paylar = [('Sıcak kahveler', .33), ('Kahvaltı', .19), ('Tatlılar', .16), ('Soğuk içecekler', .12), ('Tost & sandviç', .09), ('Çay & bitki çayı', .06), ('Diğer', .05)];
    String yz(double x) => '%${x.toStringAsFixed(1).replaceAll('.', ',')}';
    String tl(int k) => Bicim.para(k, tam: true);
    final hepsiAdet = [...urunler]..sort((x, y) => (y['adet'] as int).compareTo(x['adet'] as int));

    return {
      'donem': {'from': Bicim.iso(a), 'to': Bicim.iso(z), 'gun': n},
      'tur': {'kod': 'restoran', 'ad': 'Kafe & Restoran'},
      'kpi': {
        'ciro_minor': ciro,
        'ciro_onceki_minor': onceki,
        'adisyon': adisyon,
        'adisyon_onceki': adisyonO,
        'sepet_minor': adisyon == 0 ? 0 : (ciro / adisyon).round(),
        'sepet_onceki_minor': adisyonO == 0 ? 0 : (onceki / adisyonO).round(),
        'iptal_adet': (n * 1.4).ceil(),
        'iptal_minor': (n * 1.4).ceil() * 18500,
        'net_kar_minor': kar,
        'net_marj': oran(kar),
        'gider_minor': gider,
        'en_iyi_gun': gunler.isEmpty ? null : Bicim.iso(gunler.reduce((x, y) => ciroG(x) >= ciroG(y) ? x : y)),
        'gun_ort_minor': n == 0 ? 0 : (ciro / n).round(),
      },
      'trend': [
        for (var i = 0; i < n; i++) {'tarih': Bicim.iso(gunler[i]), 'ciro_minor': ciroG(gunler[i]), 'adisyon': adisyonG(gunler[i]), 'onceki_minor': ciroO(oncekiGunler[i])},
      ],
      'saatlik': [for (var h = 0; h < 24; h++) {'saat': h, 'ciro_minor': saat[h], 'adisyon': saatA[h]}],
      'haftanin_gunu': [
        for (var d = 0; d < 7; d++)
          {
            'gun': Bicim.gunKisa[d],
            'ort_ciro_minor': hafta[d].isEmpty ? 0 : (hafta[d].fold<int>(0, (x, y) => x + y) / hafta[d].length).round(),
            'ort_adisyon': hafta[d].isEmpty ? 0 : double.parse((hafta[d].fold<int>(0, (x, y) => x + y) / hafta[d].length / 12800).toStringAsFixed(1)),
          },
      ],
      'kategoriler': [for (final (ad, p) in paylar) {'ad': ad, 'tutar_minor': pay(p), 'pay': p * 100}],
      'urunler': {
        'ciro': urunler.take(8).toList(),
        'adet': hepsiAdet.take(8).toList(),
        'en_az': [
          {'ad': 'Matcha latte', 'adet': (n * .3).ceil(), 'ciro_minor': (n * .3).ceil() * 16500},
          {'ad': 'Glutensiz brownie', 'adet': (n * .4).ceil(), 'ciro_minor': (n * .4).ceil() * 14000},
          {'ad': 'Sıcak çikolata', 'adet': (n * .6).ceil(), 'ciro_minor': (n * .6).ceil() * 12500},
          {'ad': 'Ballı süt', 'adet': (n * .7).ceil(), 'ciro_minor': (n * .7).ceil() * 9000},
          {'ad': 'Kinoa salata', 'adet': n, 'ciro_minor': n * 24500},
        ],
      },
      'odeme': [
        {'ad': 'Kredi kartı', 'tutar_minor': pay(.57), 'pay': 57.0, 'adet': (adisyon * .6).round()},
        {'ad': 'Nakit', 'tutar_minor': pay(.29), 'pay': 29.0, 'adet': (adisyon * .3).round()},
        {'ad': 'Yemek kartı', 'tutar_minor': pay(.1), 'pay': 10.0, 'adet': (adisyon * .08).round()},
        {'ad': 'Havale / EFT', 'tutar_minor': pay(.04), 'pay': 4.0, 'adet': (adisyon * .02).round()},
      ],
      'kanallar': [
        {'ad': 'Masada', 'tutar_minor': pay(.64), 'pay': 64.0, 'adet': (adisyon * .62).round()},
        {'ad': 'Al-götür', 'tutar_minor': pay(.21), 'pay': 21.0, 'adet': (adisyon * .25).round()},
        {'ad': 'QR menü', 'tutar_minor': pay(.09), 'pay': 9.0, 'adet': (adisyon * .09).round()},
        {'ad': 'Online sipariş', 'tutar_minor': pay(.06), 'pay': 6.0, 'adet': (adisyon * .04).round()},
      ],
      'karzarar': {
        'ciro_minor': ciro,
        'kdv_minor': ciro - net(ciro),
        'iade_minor': iade,
        'net_satis_minor': netSatis,
        'smm_minor': smm,
        'brut_kar_minor': brut,
        'brut_marj': oran(brut),
        'fire_minor': fire,
        'gider_minor': gider,
        'sabit_gider_minor': (kalem['Kira'] ?? 0) + (kalem['Personel maaşları'] ?? 0),
        'net_kar_minor': kar,
        'net_marj': oran(kar),
        'durum': kar >= 0 ? 'kar' : 'zarar',
        'indirim_minor': pay(.018),
        'ikram_minor': pay(.009),
        'maliyet_kaynagi': 'recete',
        'maliyetsiz_urun': 3,
        'gider_kalemleri': kalemListe,
        'gunler': gunKz,
      },
      'personel': [
        for (final (i, id) in [2, 3, 1, 6, 7, 5].indexed)
          {
            'ad': personel.firstWhere((p) => p.$1 == id).$2,
            'satis_minor': pay(.27 - i * .04),
            'adisyon': (adisyon * (.27 - i * .04)).round(),
            'sepet_minor': 12400 + i * 310,
            'iptal_orani': [0.8, 1.2, 0.4, 2.1, 0.0, 0.6][i],
            'iade_minor': i == 3 ? 18500 : 0,
          },
      ],
      'fire': [
        {'ad': 'Son kullanma tarihi geçti', 'tutar_minor': (fire * .42).round(), 'adet': (n * .9).ceil()},
        {'ad': 'Döküldü / kırıldı', 'tutar_minor': (fire * .27).round(), 'adet': (n * 1.3).ceil()},
        {'ad': 'Hatalı hazırlık', 'tutar_minor': (fire * .19).round(), 'adet': (n * .7).ceil()},
        {'ad': 'Sayım farkı', 'tutar_minor': (fire * .12).round(), 'adet': (n * .2).ceil()},
      ],
      'ozel': [
        {
          'anahtar': 'servis',
          'baslik': 'Masa servisi',
          'aciklama': 'Masa devri ve tahsilat',
          'tip': 'kpi',
          'kpi': [
            {'ad': 'Masa devri', 'deger': '3,4×'},
            {'ad': 'Masa servisi', 'deger': '${(adisyon * .62).round()}'},
            {'ad': 'Ödeme oranı', 'deger': yz(98.6)},
            {'ad': 'Borca yazılan', 'deger': '${(n * .2).ceil()}'},
          ],
        },
        {
          'anahtar': 'masalar',
          'baslik': 'Masa bazında ciro',
          'aciklama': 'En çok kazandıran masalar ve ortalama oturma süresi',
          'tip': 'cubuk',
          'satirlar': [
            for (final (i, m) in ['Teras 2', 'Salon 4', 'Teras 1', 'Bahçe 3', 'Salon 1', 'Cam kenarı 2'].indexed)
              {'ad': m, 'deger_minor': pay(.082 - i * .009), 'alt': '${(adisyon * (.07 - i * .007)).round()} adisyon · ort. ${48 - i * 4} dk'},
          ],
        },
        {
          'anahtar': 'oneri',
          'baslik': 'Dikkat edilecekler',
          'aciklama': 'Fiyatı ya da reçetesi gözden geçirilecek ürünler',
          'tip': 'liste',
          'satirlar': [
            {'ad': 'Serpme kahvaltı (2 kişilik)', 'deger': yz(41.5), 'alt': 'Maliyet payı yüksek · ${tl(pay(.088))} ciro'},
            {'ad': 'Cool lime', 'deger': yz(18.2), 'alt': 'Bardak maliyeti arttı'},
          ],
        },
      ],
    };
  }

  /* ───────── İstek yönlendirme ───────── */

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (gecikme > Duration.zero) await Future<void>.delayed(gecikme);
    // Tedarik belgeleri: görsel (PNG) / PDF baytları.
    if (o.path.startsWith('/api/v1/tedarik/belge/')) {
      final pdf = o.path.endsWith('/72');
      return ResponseBody.fromBytes(pdf ? demoFaturaPdf() : demoFaturaGorseli(), 200, headers: {
        Headers.contentTypeHeader: [pdf ? 'application/pdf' : 'image/png'],
      });
    }
    final (kod, govde) = _yanit(o.method, o.path, o.queryParameters, o.data is Map ? Map<String, dynamic>.from(o.data as Map) : <String, dynamic>{});
    return ResponseBody.fromString(govde == null ? '' : jsonEncode(govde), kod, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}

  Map<String, dynamic> _asistanBrifing() => {
        'brifing': {
          'olusturuldu': '01.12.2026 21:30',
          'is_gunu': '01.12.2026',
          'gostergeler': [
            {'baslik': 'Bugün ciro', 'deger': '8.420,00 ₺', 'degisim': '+%12,4', 'ton': 'iyi', 'alt': 'geçen hafta aynı gün: 7.490,00 ₺', 'derin': 'Bugün geçen haftanın aynı gününe göre nasıl?'},
            {'baslik': 'Son 7 gün', 'deger': '61.350,00 ₺', 'degisim': '+%4,1', 'ton': 'iyi', 'alt': 'önceki 7 gün: 58.930,00 ₺', 'derin': 'Son 7 gün ciro önceki 7 güne göre neden değişti?'},
            {'baslik': 'Ay sonu tahmini', 'deger': '262.000,00 ₺', 'degisim': null, 'ton': 'notr', 'alt': 'Günlük ortalama 8.450,00 ₺ × 31 gün', 'derin': 'Bu ay sonunda ciro ne olur?'},
            {'baslik': 'Ortalama adisyon (7 gün)', 'deger': '247,00 ₺', 'degisim': '+%1,8', 'ton': 'iyi', 'alt': 'önceki 7 gün: 242,60 ₺', 'derin': 'Ortalama adisyon neden değişti?'},
            {'baslik': 'Adisyon (7 gün)', 'deger': '248', 'degisim': '+%2,1', 'ton': 'iyi', 'alt': 'önceki 7 gün: 243', 'derin': 'Son 7 günde günlük adisyon sayıları'},
            {'baslik': 'Kayıp oranı (7 gün)', 'deger': '%2,3', 'degisim': '−%0,4', 'ton': 'iyi', 'alt': 'iptal + ikram + indirim payı', 'derin': 'Bu hafta iptaller neden yükseldi?'},
          ],
          'icgoruler': [
            {'ton': 'iyi', 'baslik': 'Ciro arttı: +2.420,00 ₺ (son 7 gün)', 'metin': 'Adisyon sayısı 243 → 248 (+1.213,00 ₺ etki), ortalama adisyon 242,60 ₺ → 247,00 ₺ (+1.207,00 ₺ etki). Artışı gelen müşteri sayısı ile sepet büyüklüğü birlikte taşıyor.', 'derin': 'Son 7 gün ciro önceki 7 güne göre neden değişti?'},
            {'ton': 'iyi', 'baslik': 'Yükselen ürünler (7 gün)', 'metin': 'Çıtır Tavuk +1.750,00 ₺ · Limonata +980,00 ₺ · Cheesecake +720,00 ₺', 'derin': 'Son 7 günde en çok satan 10 ürün'},
            {'ton': 'kotu', 'baslik': 'Düşen ürünler (7 gün)', 'metin': 'Salep −1.100,00 ₺ · Sade Soda −640,00 ₺', 'derin': 'Son 7 günde en az satan ürünler'},
            {'ton': 'notr', 'baslik': 'En yoğun saatler (7 gün)', 'metin': '21:00 %24 · 20:00 %19 · 22:00 %16. Personel planını bu saatlere göre yapın.', 'derin': 'Bu hafta en yoğun saat hangisi?'},
            {'ton': 'notr', 'baslik': 'Gün deseni (30 gün)', 'metin': 'En güçlü gün Cumartesi (ort. 11.900,00 ₺), en zayıf Salı (ort. 6.800,00 ₺). Zayıf güne kampanya düşünülebilir.', 'derin': 'Son 30 günde hangi gün daha yoğun?'},
            {'ton': 'notr', 'baslik': 'Tahsilat karması (7 gün)', 'metin': 'Kredi kartı %61 · Nakit %34 · Havale %5', 'derin': 'Son 7 günde ödemeler nakit mi kartla mı yapıldı?'},
          ],
          'kaynak': 'İptal ve ikram hariç kapanmış adisyonlar; iş günü penceresi (gün başlangıcı 06:00). Asistan yalnız okur, hiçbir kaydı değiştirmez.',
        },
        'ornekler': const [
          'Bugün nasıl gidiyor?', 'Bu hafta en çok satan 10 ürün', 'Geçen haftaya göre ciro neden değişti?',
          'En yoğun saat hangisi?', 'Dün ödemeler nakit mi kartla mı?', 'Bu ay sonunda ciro ne olur?',
        ],
        'komutlar': const [
          {'ad': 'Özet', 'soru': 'Bugün nasıl gidiyor?'},
          {'ad': 'Ürünler', 'soru': 'Bu hafta en çok satan 10 ürün'},
          {'ad': 'Ciro neden', 'soru': 'Geçen haftaya göre ciro neden düştü?'},
          {'ad': 'Yoğun saat', 'soru': 'Bu hafta en yoğun saat hangisi?'},
          {'ad': 'Ödeme türü', 'soru': 'Dün ödemeler nakit mi kartla mı yapıldı?'},
          {'ad': 'Tahmin', 'soru': 'Bu ay sonunda ciro ne olur?'},
        ],
      };

  Map<String, dynamic> _asistanSor(String soru) {
    final s = soru.toLowerCase();
    if (s.contains('ürün') || s.contains('satan')) {
      return {
        'anlasildi': true, 'katman': 'kural',
        'cevap': 'Son 7 günde en çok satan ürünler (iptal ve ikram hariç):',
        'tablo': {
          'baslik': 'En çok satan ürünler',
          'basliklar': const ['#', 'Ürün', 'Adet', 'Ciro'],
          'satirlar': const [
            ['1', 'Çıtır Tavuk', '86', '15.480,00 ₺'],
            ['2', 'Bardak Çay', '240', '7.200,00 ₺'],
            ['3', 'Limonata', '92', '6.440,00 ₺'],
            ['4', 'Cheesecake', '54', '9.720,00 ₺'],
            ['5', 'Türk Kahvesi', '61', '4.270,00 ₺'],
          ],
        },
        'grafik': {'baslik': 'Satış adedi', 'seri': const [
          {'etiket': 'Bardak Çay', 'deger': 240, 'metin': '240 adet'},
          {'etiket': 'Limonata', 'deger': 92, 'metin': '92 adet'},
          {'etiket': 'Çıtır Tavuk', 'deger': 86, 'metin': '86 adet'},
          {'etiket': 'Türk Kahvesi', 'deger': 61, 'metin': '61 adet'},
          {'etiket': 'Cheesecake', 'deger': 54, 'metin': '54 adet'},
        ]},
        'kaynak': {'neye': 'satılan ürün adedi (iptal ve ikram hariç)', 'donem': 'son 7 gün'},
        'oneriler': const ['Bu ürünlerin kârlılığı', 'En az satan ürünler'],
      };
    }
    if (s.contains('ödeme') || s.contains('nakit') || s.contains('kart')) {
      return {
        'anlasildi': true, 'katman': 'kural',
        'cevap': 'Son 7 günde tahsilat, ödeme yöntemine göre:',
        'tablo': {'baslik': 'Ödeme türleri', 'basliklar': const ['Tür', 'Adet', 'Tutar', 'Pay'], 'satirlar': const [
          ['Kredi kartı', '151', '37.420,00 ₺', '%61'],
          ['Nakit', '84', '20.860,00 ₺', '%34'],
          ['Havale/EFT', '13', '3.070,00 ₺', '%5'],
        ]},
        'kaynak': {'neye': 'tahsilatın ödeme yöntemine göre dağılımı', 'donem': 'son 7 gün'},
        'oneriler': const ['Bugün ödemeler nasıl?'],
      };
    }
    if (s.contains('neden') || s.contains('düş') || s.contains('değiş')) {
      return {
        'anlasildi': true, 'katman': 'kural',
        'cevap': 'Son 7 gün cirosu önceki 7 güne göre +2.420,00 ₺ (+%4,1). Değişimin ayrıştırması:',
        'bolumler': const [
          {'baslik': 'Neden değişti?', 'maddeler': [
            {'t': 'Adisyon sayısı 243 → 248: ciroya etkisi +1.213,00 ₺', 'ton': 'iyi'},
            {'t': 'Ortalama adisyon 242,60 ₺ → 247,00 ₺: etkisi +1.207,00 ₺', 'ton': 'iyi'},
            {'t': 'En güçlü katkı: Çıtır Tavuk (+1.750,00 ₺)', 'ton': 'iyi'},
            {'t': 'En çok gerileyen: Salep (−1.100,00 ₺)', 'ton': 'kotu'},
          ]},
        ],
        'adimlar': const [
          'İki dönem adisyonları okundu (248 ve 243 adisyon)',
          'Ürün, saat ve personel kırılımı kıyaslandı',
          'Değişim müşteri sayısı ve sepet etkisine ayrıştırıldı',
        ],
        'kaynak': {'neye': 'kapanmış adisyon ve kalemleri (iki dönem)', 'donem': 'son 7 gün'},
        'oneriler': const ['En yoğun saat hangisi?', 'Yükselen ürünler neler?'],
      };
    }
    if (s.contains('saat')) {
      return {
        'anlasildi': true, 'katman': 'kural',
        'cevap': 'Son 7 günde en yoğun saatler (ciroya göre):',
        'grafik': {'baslik': 'Saatlik ciro', 'seri': const [
          {'etiket': '21:00', 'deger': 14720, 'metin': '14.720,00 ₺'},
          {'etiket': '20:00', 'deger': 11650, 'metin': '11.650,00 ₺'},
          {'etiket': '22:00', 'deger': 9810, 'metin': '9.810,00 ₺'},
          {'etiket': '19:00', 'deger': 7340, 'metin': '7.340,00 ₺'},
        ]},
        'kaynak': {'neye': 'kapanış saatine göre ciro', 'donem': 'son 7 gün'},
        'oneriler': const ['Hangi gün daha yoğun?'],
      };
    }
    if (s.contains('tahmin') || s.contains('ay sonu')) {
      return {
        'anlasildi': true, 'katman': 'kural',
        'cevap': 'Bu ayın günlük ortalaması 8.450,00 ₺. Bu hızla ay sonunda tahmini ciro 262.000,00 ₺ olur.',
        'maddeler': const [
          {'t': 'Ayın tamamlanan günlerine göre hesaplandı (bugün hariç)', 'ton': 'notr'},
          {'t': 'Hafta sonları daha güçlü; gerçekleşen bu tahminden yüksek olabilir', 'ton': 'iyi'},
        ],
        'kaynak': {'neye': 'bu ayın tamamlanan günleri', 'donem': 'bu ay'},
        'oneriler': const ['Bu ay geçen aya göre nasıl?'],
      };
    }
    return {
      'anlasildi': true, 'katman': 'kural',
      'cevap': 'Bugün şu ana kadar 8.420,00 ₺ ciro, 34 adisyon (ort. 247,65 ₺). Geçen haftanın aynı gününe göre +%12,4 önde. İyi gidiyor.',
      'tablo': {'baslik': 'Bugün', 'basliklar': const ['Ölçü', 'Bugün', 'Geçen hafta aynı gün'], 'satirlar': const [
        ['Ciro', '8.420,00 ₺', '7.490,00 ₺'],
        ['Adisyon', '34', '31'],
        ['Ortalama adisyon', '247,65 ₺', '241,61 ₺'],
      ]},
      'kaynak': {'neye': 'adisyon (bugün ve geçen hafta aynı gün)', 'donem': 'bugün'},
      'oneriler': const ['En çok satan ürünler', 'En yoğun saat hangisi?'],
    };
  }

  DateTime? _gun(Object? s) => s == null ? null : Bicim.gunCoz(s.toString());

  (int, Object?) _yanit(String m, String yol, Map<String, dynamic> q, Map<String, dynamic> b) {
    final p = yol.replaceFirst(RegExp(r'^https?://[^/]+'), '').split('?').first;
    final seg = p.split('/').where((e) => e.isNotEmpty).toList();
    int? id(int i) => seg.length > i ? int.tryParse(seg[i]) : null;
    final ig = _bugun;

    if (p.contains('surum.json')) return (404, {'message': 'Demo'});
    if (p.startsWith('/api/v1/tedarik/')) return _tedarik.yanit(m, p, q, b);

    // PATRON ASİSTANI — demo (mağaza incelemesi): örnek analiz ve yanıtlar.
    if (p == '/api/v1/boss/asistan/brifing') return (200, _asistanBrifing());
    if (p == '/api/v1/boss/asistan/sor' && m == 'POST') return (200, _asistanSor(b['soru']?.toString() ?? ''));
    if (p == '/api/v1/notifications') {
      return (200, {'items': _bildirimler, 'unread_count': _bildirimler.where((n) => n['read'] != true).length});
    }
    if (p == '/api/v1/notifications/preferences') {
      // 6.2 demo: sahip varsayılanları (mutfak kapalı).
      Map<String, dynamic> t(String k, String ad, String ac, String g, String gAd, bool acik) =>
          {'key': k, 'label': ad, 'description': ac, 'category': g, 'category_label': gAd, 'in_app': acik, 'push': acik};
      return (200, {
        'types': [
          t('purchase_invoice', 'Yeni alış faturası', 'Bir alış faturası ya da irsaliye kaydedildiğinde.', 'stock', 'Stok', true),
          t('supplier_due', 'Tedarikçi vadesi', 'Bir tedarikçi faturasının ödeme vadesi yaklaştığında ya da geçtiğinde.', 'stock', 'Stok', true),
          t('low_stock', 'Düşük stok uyarısı', 'Bir stok kalemi kritik eşiğin altına indiğinde.', 'stock', 'Stok', true),
          t('leave_requested', 'İzin talebi', 'Bir personel izin/rapor talebinde bulunduğunda.', 'staff', 'Personel', true),
          t('staff_break', 'Personel molası', 'Bir personel molaya/tuvalete çıktığında veya döndüğünde.', 'staff', 'Personel', true),
          t('iptal_yuksek', 'Yüksek iptal / iade', 'Gün içindeki iptal/iade tutarı olağan düzeyi aştığında (günde en çok bir kez).', 'isletme', 'İşletme & Raporlar', true),
          t('acik_adisyon', 'Kapanmamış eski adisyon', 'Önceki günlerden kapanmamış adisyon kaldığında (her sabah tek özet).', 'isletme', 'İşletme & Raporlar', true),
          t('gunluk_ozet', 'Günlük özet', 'Her sabah dünün cirosu, iptal/ikram/indirim ve kampanya sonuçları.', 'isletme', 'İşletme & Raporlar', true),
          t('debt_transferred', 'Borca taşındı', 'Bir adisyon ödenmeden borca (şahıs) taşındığında.', 'orders', 'Siparişler', true),
          t('order_placed', 'Yeni sipariş', 'Şubene yeni bir sipariş düştüğünde (mutfak/barista).', 'orders', 'Siparişler', false),
          t('item_ready', 'Sipariş hazır (teslim bekliyor)', 'Bir ürün hazırlanıp teslim beklerken (komi).', 'kitchen', 'Mutfak & Teslim', false),
          t('item_moved', 'Ürün taşındı', 'Bir ürün başka masaya/şahsa taşındığında (yeni sipariş değildir).', 'kitchen', 'Mutfak & Teslim', false),
        ],
      });
    }
    if (p.startsWith('/api/v1/notifications/')) {
      for (final n in _bildirimler) {
        if (p.endsWith('read-all') || n['id'] == id(3)) n['read'] = true;
      }
      return (200, {'ok': true});
    }
    if (p == '/api/v1/boss/overview') {
      final per = q['period']?.toString();
      DateTime a = ig, z = ig;
      if (per == 'week') a = ig.subtract(Duration(days: ig.weekday - 1));
      if (per == 'month') a = DateTime(ig.year, ig.month, 1);
      if (q['from'] != null) {
        a = _gun(q['from']) ?? ig;
        z = _gun(q['to']) ?? a;
      }
      // Demo işletmede çapraz satış eklentisi açık (raporlar listelensin).
      return (200, {
        'data': {
          ..._ozet(a, z),
          'isletme': {
            'eklentiler': {'capraz_satis': true},
          },
        },
      });
    }
    if (p == '/api/v1/boss/analiz') return (200, _analiz(q));
    if (p == '/api/v1/reports/ops-delayed') {
      return (200, {'data': {'rows': [{'id': 1, 'table': 'Teras 3', 'age_minutes': 52, 'total_minor': 46000}]}});
    }
    if (p == '/api/v1/reports/borca-yazilanlar') {
      return (200, {
        'rows': [
          {'name': 'Ofis — Yazılım Ekibi', 'amount_minor': 48000, 'created_at': _utc(_an.subtract(const Duration(hours: 3))), 'kaynak': 'Adisyon M7', 'performed_by': 'Mert Kaya', 'reason': 'Ay sonu ödeme'},
          {'name': 'Kemal Bey', 'amount_minor': 38000, 'created_at': _utc(_an.subtract(const Duration(hours: 5))), 'kaynak': 'Adisyon M2', 'performed_by': 'Zeynep Arslan', 'reason': ''},
        ],
        'kisiler': [
          {'receivable_id': 1, 'name': 'Ofis — Yazılım Ekibi', 'balance_minor': 342000, 'amount_minor': 48000, 'count': 1},
          {'receivable_id': 3, 'name': 'Kemal Bey', 'balance_minor': 112000, 'amount_minor': 38000, 'count': 1},
        ],
        'enabled': true,
        'total_minor': 86000,
        'count': 2,
        'kisi': 2,
      });
    }
    if (p.startsWith('/api/v1/reports/')) {
      final v = _ozetRaporu(seg.last, q);
      return (200, v != null ? {'data': v} : _rapor(seg.last));
    }

    /* Görevler */
    if (p == '/api/v1/tasks' && m == 'GET') {
      return (200, {'tasks': _gorevler, 'staff': [for (final x in personel) _kisi(x.$1)]});
    }
    if (p == '/api/v1/tasks' && m == 'POST') {
      final kisi = b['assigned_to_id'] as int?;
      final t = _gorev(b['title'].toString(), b['description']?.toString(), kisi, b['priority']?.toString() ?? 'normal',
          b['due_at'] == null ? null : DateTime.parse(b['due_at'].toString()).toLocal(), 'open');
      _gorevler.insert(0, t);
      return (201, {'task': t});
    }
    if (seg.length == 5 && seg[2] == 'tasks' && m == 'POST' && (seg[4] == 'onayla' || seg[4] == 'reddet')) {
      final t = _gorevler.where((x) => x['id'] == id(3)).firstOrNull;
      if (t == null) return (404, {'message': 'Görev bulunamadı'});
      if (t['status'] != 'review') return (422, {'message': 'Bu görev onay beklemiyor.'});
      final onay = seg[4] == 'onayla';
      t['status'] = onay ? 'done' : 'in_progress';
      t['completed_at'] = onay ? _utc(_an) : null;
      t['onay'] = {
        ...(t['onay'] as Map? ?? const {}),
        'durum': onay ? 'approved' : 'rejected',
        'bekliyor': false,
        'inceleyen': {'id': 99, 'name': demoPatronAdi},
        'inceleme': _utc(_an),
        'gerekce': onay ? null : b['gerekce'],
      };
      return (200, {'task': t});
    }
    if (seg.length == 4 && seg[2] == 'tasks') {
      final t = _gorevler.where((x) => x['id'] == id(3)).firstOrNull;
      if (t == null) return (404, {'message': 'Görev bulunamadı'});
      if (m == 'DELETE') {
        _gorevler.remove(t);
        return (204, null);
      }
      t.addAll(b);
      if (b['status'] == 'done') t['completed_at'] = _utc(_an);
      return (200, {'task': t});
    }

    /* Vardiya */
    if (p == '/api/v1/shifts/meta') {
      return (200, {
        'staff': [for (final x in personel) _kisi(x.$1)],
        'branches': [{'id': 1, 'name': 'Martı Kahve · Moda (Demo)'}],
        'positions': ['Barista', 'Garson', 'Mutfak', 'Kasa'],
        'default_break_min': 30,
        'can': {'view_all': true, 'manage': true},
      });
    }
    if (p == '/api/v1/shifts/schedule') {
      final a = _gun(q['from']) ?? ig, z = _gun(q['to']) ?? ig.add(const Duration(days: 7));
      return (200, {
        'shifts': _vardiyalar.where((v) {
          final s = DateTime.parse(v['starts_at'] as String).toLocal();
          return !s.isBefore(a) && s.isBefore(z.add(const Duration(days: 1)));
        }).toList(),
        'leaves': _izinler.where((l) => l['status'] == 'approved').toList(),
        'warnings': [
          {'date': Bicim.iso(ig.add(const Duration(days: 2))), 'branch_id': 1, 'position': 'Barista', 'required': 2, 'planned': 1},
        ],
      });
    }
    if (p == '/api/v1/shifts/shifts' && m == 'POST') {
      final out = <Map<String, dynamic>>[];
      final hafta = (b['repeat_weeks'] as int?) ?? 0;
      for (var w = 0; w <= hafta; w++) {
        final s = {
          'id': ++_sira,
          'branch_id': 1,
          'user_id': b['user_id'],
          'user': _kisi(b['user_id'] as int),
          'position': _kisi(b['user_id'] as int)['position'],
          'starts_at': _utc(DateTime.parse(b['starts_at'].toString()).add(Duration(days: 7 * w))),
          'ends_at': _utc(DateTime.parse(b['ends_at'].toString()).add(Duration(days: 7 * w))),
          'break_min': b['break_min'] ?? 0,
          'note': b['note'],
          'repeat_group': hafta > 0 ? 'seri-$_sira' : null,
        };
        _vardiyalar.add(s);
        out.add(s);
      }
      return (201, {'shifts': out, 'skipped': []});
    }
    if (seg.length == 5 && seg[2] == 'shifts' && seg[3] == 'shifts') {
      final v = _vardiyalar.where((x) => x['id'] == id(4)).firstOrNull;
      if (v == null) return (404, {'message': 'Vardiya bulunamadı'});
      if (m == 'DELETE') {
        _vardiyalar.remove(v);
        return (204, null);
      }
      for (final k in ['user_id', 'starts_at', 'ends_at', 'break_min', 'note']) {
        if (b.containsKey(k)) v[k] = b[k];
      }
      v['user'] = _kisi(v['user_id'] as int);
      return (200, {'shift': v});
    }
    if (p == '/api/v1/shifts/day-board') {
      final g = _gun(q['gun']) ?? ig;
      final satir = <Map<String, dynamic>>[];
      for (final x in personel) {
        final v = _vardiyalar.where((s) {
          final d = DateTime.parse(s['starts_at'] as String).toLocal();
          return s['user_id'] == x.$1 && d.year == g.year && d.month == g.month && d.day == g.day;
        }).firstOrNull;
        final k = g == ig ? _kayitlar.where((e) => (e['user'] as Map)['id'] == x.$1).firstOrNull : null;
        if (v == null && k == null) continue;
        final vb = v == null ? null : DateTime.parse(v['starts_at'] as String).toLocal();
        final izinli = _izinler.any((l) => l['status'] == 'approved' && (l['user'] as Map)['id'] == x.$1 && !g.isBefore(_gun(l['starts_on'])!) && !g.isAfter(_gun(l['ends_on'])!));
        final durum = k != null
            ? (k['clock_out_at'] == null ? 'calisiyor' : 'cikti')
            : izinli
                ? 'izinli'
                : (vb != null && vb.isAfter(_an) ? 'bekliyor' : 'gelmedi');
        satir.add({
          'user': _kisi(x.$1),
          'vardiya': v == null ? null : {'id': v['id'], 'starts_at': v['starts_at'], 'ends_at': v['ends_at'], 'break_min': v['break_min'], 'position': v['position']},
          'giris': k?['clock_in_at'],
          'cikis': k?['clock_out_at'],
          'mola_dk': k?['break_total_min'] ?? 0,
          'calisilan_dk': k == null ? 0 : (k['clock_out_at'] == null ? _an.difference(DateTime.parse(k['clock_in_at'] as String)).inMinutes : k['worked_min']),
          'devam': k != null && k['clock_out_at'] == null,
          'gec_dk': k?['late_min'] ?? 0,
          'dakiklik': k == null ? null : ((k['late_min'] as int) > 0 ? 'gec' : 'zamaninda'),
          'durum': durum,
          'izin_adi': izinli ? 'Yıllık izin' : null,
        });
      }
      int say(bool Function(Map<String, dynamic>) f) => satir.where(f).length;
      return (200, {
        'gun': Bicim.iso(g),
        'simdi': _utc(_an),
        'tolerans_dk': 5,
        'satirlar': satir,
        'ozet': {
          'kisi': satir.length,
          'vardiyali': say((s) => s['vardiya'] != null),
          'calisan': say((s) => s['durum'] == 'calisiyor'),
          'gec': say((s) => s['dakiklik'] == 'gec'),
          'gelmedi': say((s) => s['durum'] == 'gelmedi'),
          'izinli': say((s) => s['durum'] == 'izinli'),
          'calisilan_dk': satir.fold<int>(0, (a, s) => a + (s['calisilan_dk'] as int)),
        },
      });
    }
    if (p == '/api/v1/shifts/time-entries') {
      final u = int.tryParse('${q['user_id']}');
      return (200, {'data': [for (final k in _kayitlar) if (u == null || (k['user'] as Map)['id'] == u) Map.of(k)..remove('_vardiya')], 'total': _kayitlar.length});
    }
    if (seg.length >= 5 && seg[3] == 'time-entries') {
      final k = _kayitlar.where((x) => x['id'] == id(4)).firstOrNull;
      if (k == null) return (404, {'message': 'Kayıt bulunamadı'});
      if (seg.length == 6) {
        if (k['clock_out_at'] == null) return (422, {'message': 'Açık kayıt onaylanamaz; önce çıkış yapılmalı.'});
        k['approved_at'] = _utc(_an);
      } else {
        k.addAll({...b}..remove('reason'));
        k['edit_reason'] = b['reason'];
        if (k['clock_out_at'] != null) {
          k['status'] = 'closed';
          k['worked_min'] = DateTime.parse(k['clock_out_at'] as String).difference(DateTime.parse(k['clock_in_at'] as String)).inMinutes - ((k['break_total_min'] as int?) ?? 0);
        }
      }
      return (200, {'entry': k});
    }
    if (p == '/api/v1/shifts/attendance-summary') {
      return (200, {
        'summary': [
          for (final x in personel)
            {
              'user': _kisi(x.$1),
              'days_worked': 3 + x.$1 % 3,
              'worked_min': (3 + x.$1 % 3) * 450 + x.$1 * 13,
              'break_min': 90,
              'overtime_min': x.$1 == 2 ? 75 : (x.$1 == 7 ? 40 : 0),
              'missing_min': x.$1 == 6 ? 480 : 0,
              'late_count': x.$1 == 2 ? 2 : (x.$1 == 4 ? 1 : 0),
              'late_min': x.$1 == 2 ? 26 : 0,
              'early_leave_count': 0,
              'planned_shifts': 5,
              'leave_days': 0,
              'auto_absent_days': x.$1 == 6 ? 1 : 0,
            },
        ],
      });
    }
    if (p == '/api/v1/shifts/leave-requests' && m == 'GET') {
      final st = q['status']?.toString();
      final l = _izinler.where((x) => st == null || x['status'] == st).toList();
      return (200, {'data': l, 'total': l.length});
    }
    if (p == '/api/v1/shifts/leave-requests' && m == 'POST') {
      final l = {
        'id': ++_sira,
        'user': _kisi(b['user_id'] as int),
        'type': b['type'],
        'starts_on': b['starts_on'],
        'ends_on': b['ends_on'],
        'reason': b['reason'],
        'status': 'approved',
        'created_at': _utc(_an),
      };
      _izinler.add(l);
      return (201, {'leave': l});
    }
    if (p == '/api/v1/shifts/swap-requests') {
      final st = q['status']?.toString();
      final l = _takaslar.where((x) => st == null || x['status'] == st).toList();
      return (200, {'data': l, 'total': l.length});
    }
    if (seg.length == 6 && (seg[3] == 'leave-requests' || seg[3] == 'swap-requests')) {
      final liste = seg[3] == 'leave-requests' ? _izinler : _takaslar;
      final x = liste.where((e) => e['id'] == id(4)).firstOrNull;
      if (x == null) return (404, {'message': 'Talep bulunamadı'});
      x['status'] = seg[5] == 'approve' ? 'approved' : 'rejected';
      if (seg[3] == 'swap-requests' && seg[5] == 'approve') {
        final hedef = (b['target_user_id'] as int?) ?? (x['target_user'] as Map?)?['id'] as int?;
        final v = _vardiyalar.where((s) => s['id'] == (x['shift'] as Map)['id']).firstOrNull;
        if (v != null && hedef != null) {
          v['user_id'] = hedef;
          v['user'] = _kisi(hedef);
        }
      }
      return (200, {'ok': true});
    }
    return (404, {'message': 'Demo: bu bölüm örnek veride yok.'});
  }

  /// Rapor katalogundaki sütunlara göre örnek satırlar.

  /// Raporlar › Özet uçları (web OzetTab ile aynı biçim), dönem patron özetinden türetilir.
  Map<String, dynamic>? _ozetRaporu(String k, Map<String, dynamic> q) {
    const anahtarlar = {'finance-summary', 'sales-open-items', 'sales-categories', 'finance-collected', 'sales-daily', 'sales-hourly', 'receivables-summary'};
    if (!anahtarlar.contains(k)) return null;
    final ig = _bugun;
    DateTime a = ig, z = ig;
    switch (q['range']?.toString()) {
      case 'yesterday':
        a = z = ig.subtract(const Duration(days: 1));
      case 'month':
        a = DateTime(ig.year, ig.month, 1);
      default:
        if (q['from'] != null) {
          a = _gun(q['from']) ?? ig;
          z = _gun(q['to']) ?? a;
        }
    }
    final o = _ozet(a, z);
    final s = o['sales'] as Map<String, dynamic>;
    final ciro = s['revenue_minor'] as int, adet = s['orders'] as int;
    final odeme = (o['payment_mix'] as Map)['rows'] as List;
    switch (k) {
      case 'finance-summary':
        final indirim = (ciro * .02).round(), ikram = (ciro * .01).round();
        return {
          'orders': adet, 'gross_minor': ciro, 'net_minor': (ciro / 1.1).round(), 'vat_minor': ciro - (ciro / 1.1).round(),
          'items_total_minor': ciro + indirim + ikram, 'order_discount_minor': indirim, 'iskonto_minor': 0, 'item_discount_minor': 0,
          'discount_total_minor': indirim, 'comp_minor': ikram, 'service_charge_minor': 0, 'cancelled_orders': adet > 0 ? 1 : 0,
          'cancelled_minor': adet > 0 ? 11500 : 0, 'collected_count': adet, 'collected_minor': ciro + 24000, 'tips_minor': (ciro * .015).round(),
          'refund_payments_count': 0, 'refund_payments_minor': 0,
        };
      case 'sales-open-items':
        return (o['open_items'] as Map).cast<String, dynamic>();
      case 'sales-categories':
        return {
          'rows': [
            for (final c in o['top_categories'] as List) {'name': c['name'], 'qty': c['qty'], 'orders': (c['qty'] as int) ~/ 2, 'revenue_minor': c['revenue_minor']},
          ],
        };
      case 'finance-collected':
        final rows = [
          for (final r in odeme) {'key': r['method'], 'label': r['label'], 'count': r['count'], 'amount_minor': r['amount_minor'], 'share': r['share']},
          {'key': 'borc', 'label': 'Borçtan tahsilat', 'count': 1, 'amount_minor': 24000, 'share': 1},
        ];
        return {'total_minor': ciro + 24000, 'total_count': adet + 1, 'borc_minor': 24000, 'tips_minor': 0, 'rows': rows};
      case 'sales-daily':
        return {'days': o['by_day']};
      case 'sales-hourly':
        return {'hours': o['by_hour']};
      case 'receivables-summary':
        return {
          'available': true, 'yazilan_minor': 86000, 'yazilan_adet': 2, 'tahsil_minor': 24000, 'iskonto_minor': 0,
          'acik_borc_sonu_minor': 612000, 'net_degisim_minor': 62000,
        };
    }
    return null;
  }

  Map<String, dynamic> _rapor(String anahtar) {
    final t = raporlar.where((e) => e.anahtar == anahtar).firstOrNull;
    if (t == null) return {'data': {'rows': []}};
    final adlar = ['Latte', 'Türk kahvesi', 'San Sebastian', 'Filtre kahve', 'Avokadolu tost', 'Limonata', 'Menemen', 'Cheesecake'];
    final satir = <Map<String, dynamic>>[];
    for (var i = 0; i < 8; i++) {
      final r = <String, dynamic>{};
      for (final k in t.sutunlar.keys) {
        r[k] = switch (sutunTuru(k)) {
          SutunTur.para || SutunTur.ortalama => (90000 - i * 8500 + _rnd.nextInt(4000)),
          SutunTur.sayi => 60 - i * 6 + _rnd.nextInt(5),
          SutunTur.yuzde => double.parse((24 - i * 2.5).toStringAsFixed(1)),
          SutunTur.tarih => k == 'date' ? Bicim.iso(_bugun.subtract(Duration(days: 7 - i))) : _utc(_an.subtract(Duration(hours: i * 3))),
          SutunTur.evetHayir => i.isEven,
          SutunTur.metin => k == 'hour' ? 9 + i : (k.contains('user') || k.contains('staff') || k == 'waiter' ? personel[i % 8].$2 : adlar[i]),
        };
      }
      satir.add(r);
    }
    return {
      'data': {t.satirlar: satir, 'available': true},
      'filters': {'from': Bicim.iso(_bugun), 'to': Bicim.iso(_bugun)},
    };
  }
}
