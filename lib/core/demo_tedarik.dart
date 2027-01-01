import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart';

import 'bicim.dart';

/// DEMO kipi — STOK & TEDARİK uçları (/api/v1/tedarik/*). SENTETİK veri:
/// "Martı Kahve" kurgusal kafesinin tedarikçileri, alış faturaları, stoğu.
/// Fatura ekleme ve akıllı okuma bellekte çalışır.
class DemoTedarik {
  DemoTedarik(this._an) {
    _kur();
  }

  final DateTime Function() _an;
  DateTime get _bugun {
    final n = _an();
    return DateTime(n.year, n.month, n.day);
  }

  int _sira = 500;
  final _taraSay = <int, int>{};

  static const _depolar = [
    {'id': 1, 'ad': 'Ana depo', 'varsayilan': true},
    {'id': 2, 'ad': 'Bar', 'varsayilan': false},
  ];

  final _tedarikciler = <Map<String, dynamic>>[
    {'id': 1, 'ad': 'Anadolu Kahve Kavurma', 'telefon': '0216 555 01 20', 'vergi_no': '0680412345', 'eposta': 'siparis@anadolukahve.example', 'vade_gun': 30},
    {'id': 2, 'ad': 'Ege Süt Ürünleri', 'telefon': '0232 555 44 10', 'vergi_no': '3250098761', 'eposta': 'satis@egesut.example', 'vade_gun': 15},
    {'id': 3, 'ad': 'Moda Unlu Mamuller', 'telefon': '0532 555 18 07', 'vergi_no': '6120034519', 'eposta': '', 'vade_gun': 7},
    {'id': 4, 'ad': 'Yıldız Ambalaj', 'telefon': '0212 555 73 33', 'vergi_no': '9870011220', 'eposta': 'info@yildizambalaj.example', 'vade_gun': 30},
    {'id': 5, 'ad': 'Taze Meyve Hal', 'telefon': '0535 555 62 90', 'vergi_no': '', 'eposta': '', 'vade_gun': 0},
    {'id': 6, 'ad': 'Şurup Dünyası', 'telefon': '0216 555 90 45', 'vergi_no': '8150066432', 'eposta': 'bayi@surupdunyasi.example', 'vade_gun': 45},
  ];

  /// Stok kalemleri: (id, ad, birim, miktar, kritik, asgari, son alış kuruş, kdv, tedarikçi, depo, barkod, ek birimler)
  static const _kalemTanim = <(int, String, String, double, double?, double?, int, int, int, int, String, List<(String, double)>)>[
    (11, 'Kahve çekirdeği (espresso)', 'kg', 2.4, 3, 6, 98000, 10, 1, 1, '', [('g', 0.001)]),
    (12, 'Kahve çekirdeği (filtre)', 'kg', 4.8, 2, 4, 86000, 10, 1, 1, '', [('g', 0.001)]),
    (13, 'Süt', 'lt', 18, 10, 20, 3250, 1, 2, 2, '8690000000011', [('ml', 0.001)]),
    (14, 'Yulaf sütü', 'lt', 1.5, 2, 6, 8990, 10, 2, 2, '8690000000028', [('koli (12 lt)', 12)]),
    (15, 'Krema', 'adet', 7, 3, 6, 5400, 10, 2, 2, '8690000000123', []),
    (16, 'Karton bardak 8 oz', 'adet', 140, 200, 500, 180, 20, 4, 1, '', [('koli (1000)', 1000)]),
    (17, 'Karton bardak 12 oz', 'adet', 820, 200, 500, 210, 20, 4, 1, '', [('koli (1000)', 1000)]),
    (18, 'Bardak kapağı', 'adet', 0, 300, 600, 90, 20, 4, 1, '', [('koli (1000)', 1000)]),
    (19, 'Karamel şurubu', 'lt', 0.6, 1, 2, 42000, 20, 6, 2, '', []),
    (20, 'Vanilya şurubu', 'lt', 2.2, 1, 2, 41000, 20, 6, 2, '', []),
    (21, 'Çikolata sosu', 'kg', 3.1, 1, 2, 36500, 10, 6, 2, '', []),
    (22, 'Kruvasan', 'adet', 9, 6, 12, 2800, 10, 3, 2, '', []),
    (23, 'Limon', 'kg', 1.2, 1, 3, 4500, 1, 5, 2, '', []),
    (24, 'Portakal', 'kg', 6.5, 2, 5, 3800, 1, 5, 2, '', []),
    (25, 'Siyah çay', 'kg', 3.0, 1, 2, 28000, 10, 1, 1, '', [('g', 0.001)]),
    (26, 'Peçete', 'paket', 34, 10, 20, 4500, 20, 4, 1, '', []),
    (27, 'Şeker çubuk', 'adet', 1900, 500, 1000, 12, 10, 4, 1, '', [('koli (2000)', 2000)]),
    (28, 'Cheesecake (bütün)', 'adet', 2, 1, 3, 52000, 10, 3, 2, '', []),
  ];

  late List<Map<String, dynamic>> _faturalar;

  String _ymd(DateTime d) => Bicim.iso(d);
  String _sayi(double v) => (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(v * 10 == (v * 10).roundToDouble() ? 1 : 2)).replaceAll('.', ',');

  Map<String, dynamic> _ted(int id) => _tedarikciler.firstWhere((t) => t['id'] == id);

  void _kur() {
    final g = _bugun;
    final rnd = math.Random(11);
    _faturalar = [];
    // 6 ay geriye: her tedarikçiden düzenli alım. (gün önce, tedarikçi, kalemler [(kalem id, miktar)], ödenen oranı)
    final plan = <(int, int, List<(int, double)>, double)>[
      (1, 2, [(13, 36), (14, 12), (15, 10)], 0),
      (2, 3, [(22, 40), (28, 2)], 0),
      (3, 1, [(11, 6), (12, 4), (25, 2)], 0),
      (5, 4, [(16, 2000), (18, 2000), (26, 20)], .4),
      (6, 5, [(23, 4), (24, 12)], 1),
      (9, 6, [(19, 3), (20, 3), (21, 4)], 0),
      (12, 2, [(13, 36), (14, 12)], 0),
      (16, 3, [(22, 40)], 0),
      (19, 2, [(13, 36), (15, 8)], 0),
      (22, 1, [(11, 5), (12, 3)], .5),
      (24, 3, [(22, 36), (28, 3)], 0),
      (27, 5, [(23, 3), (24, 10)], 1),
      (33, 2, [(13, 30), (14, 12)], 1),
      (38, 4, [(17, 2000), (27, 2000)], 1),
      (45, 1, [(11, 6), (25, 2)], 1),
      (52, 6, [(19, 2), (20, 2)], 0),
    ];
    for (final (gun, t, kalemler, oran) in plan) {
      _faturalar.add(_fatura(g.subtract(Duration(days: gun)), t, kalemler, oran));
    }
    // Daha eski aylar (grafik için): ödenmiş özet faturalar.
    for (var ay = 2; ay <= 5; ay++) {
      for (var i = 0; i < 5 + rnd.nextInt(3); i++) {
        final t = 1 + rnd.nextInt(6);
        final d = DateTime(g.year, g.month - ay, 3 + i * 5);
        final kalemler = _kalemTanim.where((k) => k.$9 == t).take(3).map((k) => (k.$1, k.$7 < 1000 ? 1000.0 + rnd.nextInt(4) * 500 : k.$7 < 10000 ? 20.0 + rnd.nextInt(20) : 3.0 + rnd.nextInt(5))).toList();
        if (kalemler.isEmpty) continue;
        _faturalar.add(_fatura(d, t, kalemler, 1));
      }
    }
    // Bir irsaliye (faturası gelmedi)
    _faturalar.add({
      ..._fatura(g.subtract(const Duration(days: 2)), 4, [(26, 10)], 0),
      'no': '',
      'irsaliye': true,
      'tur': 'irsaliye',
    });
    _faturalar.sort((a, b) => (b['tarih'] as String).compareTo(a['tarih'] as String));
  }

  Map<String, dynamic> _fatura(DateTime tarih, int t, List<(int, double)> kalemler, double odenenOran) {
    final ted = _ted(t);
    final id = ++_sira;
    var toplam = 0;
    final satirlar = <Map<String, dynamic>>[];
    for (final (kid, mik) in kalemler) {
      final k = _kalemTanim.firstWhere((e) => e.$1 == kid);
      final net = (k.$7 * mik).round();
      final tutar = (net * (1 + k.$8 / 100)).round();
      toplam += tutar;
      satirlar.add({'ad': k.$2, 'miktar': _sayi(mik), 'birim': k.$3, 'birim_fiyat_minor': k.$7, 'kdv': '${k.$8}', 'tutar_minor': tutar});
    }
    final vg = ted['vade_gun'] as int;
    final vade = tarih.add(Duration(days: vg));
    final odenen = (toplam * odenenOran).round();
    final onek = (ted['ad'] as String).substring(0, 3).toUpperCase().replaceAll('Ş', 'S').replaceAll('İ', 'I').replaceAll('Ü', 'U');
    final f = <String, dynamic>{
      'id': id,
      'no': '$onek${tarih.year}${(id * 37 % 100000).toString().padLeft(6, '0')}',
      'tedarikci': ted['ad'],
      'tedarikci_id': t,
      'tarih': _ymd(tarih),
      'vade': vg > 0 ? _ymd(vade) : _ymd(tarih),
      'toplam_minor': toplam,
      'odenen_minor': odenen,
      'irsaliye': false,
      '_kalemler': satirlar,
      '_odemeler': odenen > 0 ? [{'tarih': _ymd(tarih.add(Duration(days: math.min(vg, 3)))), 'tutar_minor': odenen, 'sekil': vg == 0 ? 'cash' : 'transfer'}] : <Map<String, dynamic>>[],
      '_depo': satirlar.isEmpty ? null : (_kalemTanim.firstWhere((e) => e.$2 == satirlar.first['ad']).$10 == 1 ? 'Ana depo' : 'Bar'),
    };
    return f;
  }

  Map<String, dynamic> _satir(Map<String, dynamic> f) {
    final toplam = f['toplam_minor'] as int;
    final odenen = f['odenen_minor'] as int;
    final kalan = math.max(0, toplam - odenen);
    final irsaliye = f['irsaliye'] == true;
    final vade = Bicim.gunCoz(f['vade'] as String?);
    final durum = irsaliye
        ? 'acik'
        : kalan == 0
            ? 'odendi'
            : vade != null && vade.isBefore(_bugun)
                ? 'gecikti'
                : odenen > 0
                    ? 'kismi'
                    : 'acik';
    return {
      for (final e in f.entries)
        if (!e.key.startsWith('_') && e.key != 'tur') e.key: e.value,
      'kalan_minor': irsaliye ? 0 : kalan,
      'durum': durum,
    };
  }

  List<Map<String, dynamic>> get _satirlar => [for (final f in _faturalar) _satir(f)];

  Map<String, dynamic> _bakiye(Map<String, dynamic> t) {
    final f = _satirlar.where((x) => x['tedarikci_id'] == t['id'] && x['irsaliye'] != true).toList();
    int top(String k) => f.fold<int>(0, (a, x) => a + (x[k] as int));
    final odemeler = _faturalar.where((x) => x['tedarikci_id'] == t['id']).expand((x) => x['_odemeler'] as List).toList();
    odemeler.sort((a, b) => (b['tarih'] as String).compareTo(a['tarih'] as String));
    return {
      'id': t['id'],
      'ad': t['ad'],
      'telefon': t['telefon'],
      'vade_gun': t['vade_gun'],
      'borc_minor': top('toplam_minor'),
      'odenen_minor': top('odenen_minor'),
      'kalan_minor': top('kalan_minor'),
      'gecikmis_minor': f.where((x) => x['durum'] == 'gecikti').fold<int>(0, (a, x) => a + (x['kalan_minor'] as int)),
      'fatura_adet': f.length,
      'son_odeme': odemeler.isEmpty ? null : odemeler.first['tarih'],
    };
  }

  Map<String, dynamic> _stokSatiri((int, String, String, double, double?, double?, int, int, int, int, String, List<(String, double)>) k) {
    final m = k.$4;
    final durum = m <= 0
        ? 'tukendi'
        : k.$5 != null && m <= k.$5!
            ? 'kritik'
            : k.$6 != null && m <= k.$6!
                ? 'dusuk'
                : 'iyi';
    return {
      'id': k.$1,
      'ad': k.$2,
      'birim': k.$3,
      'miktar_milli': (m * 1000).round(),
      'miktar': _sayi(m),
      'kritik': k.$5 == null ? null : _sayi(k.$5!),
      'asgari': k.$6 == null ? null : _sayi(k.$6!),
      'deger_minor': (m * k.$7).round(),
      'durum': durum,
      'takipli': true,
      '_depo': k.$10,
    };
  }

  static const _sira2 = {'tukendi': 0, 'kritik': 1, 'dusuk': 2, 'iyi': 3};

  List<Map<String, dynamic>> _stok({int? depo, bool uyari = false, String ara = ''}) {
    final l = [
      for (final k in _kalemTanim)
        if (depo == null || k.$10 == depo) _stokSatiri(k),
    ].where((s) => (!uyari || s['durum'] != 'iyi') && (ara.isEmpty || (s['ad'] as String).toLowerCase().contains(ara.toLowerCase()))).toList();
    l.sort((a, b) => _sira2[a['durum']]!.compareTo(_sira2[b['durum']]!));
    return [for (final s in l) {...s}..remove('_depo')];
  }

  /* ───────────────────────── Uçlar ───────────────────────── */

  (int, Object?) yanit(String m, String p, Map<String, dynamic> q, Map<String, dynamic> b) {
    final seg = p.split('/').where((e) => e.isNotEmpty).toList(); // api v1 tedarik X Y
    final x = seg.length > 3 ? seg[3] : '';
    final y = seg.length > 4 ? seg[4] : null;
    final g = _bugun;

    if (x == 'durum') {
      return (200, {
        'acik': true, 'gor': true, 'yaz': true, 'odeme': true, 'okuma': true, 'en_cok_mb': 15,
        'turler': {'fatura': 'Alış faturası', 'irsaliyeli_fatura': 'İrsaliyeli fatura', 'irsaliye': 'İrsaliye'},
        'odeme_sekilleri': {'cash': 'Nakit (kasadan)', 'credit_card': 'Kart', 'transfer': 'Havale/EFT', 'other': 'Diğer'},
        'islem': true, 'fire': true,
        'fire_sebepleri': {'dokuldu': 'Döküldü / düştü', 'bozuldu': 'Bozuldu', 'skt': 'Son kullanma tarihi geçti', 'kirildi': 'Kırıldı / hasar', 'diger': 'Diğer'},
      });
    }

    // STOK İŞLEMLERİ (2027-01-01): demo kipinde kalem geçmişi + işlem (kalıcı değil).
    if (x == 'kalem' && y != null) {
      final k0 = _stok().firstWhere((s) => '${s['id']}' == y, orElse: () => _stok().first);
      final kl = k0['birim'] == 'kg' || k0['birim'] == 'lt';
      final pm = k0['birim'] == 'lt' ? 1000 : (k0['birim'] == 'kg' ? 1000 : 0);
      final k = {
        ...k0,
        'alt_birim': kl ? (k0['birim'] == 'kg' ? 'g' : 'ml') : null,
        'alt_carpan': kl ? 1000 : null,
        'adet_miktar': kl,
        'giris_birim': kl ? (k0['birim'] == 'kg' ? 'g' : 'ml') : k0['birim'],
        if (pm > 0) ...{
          'paket_adi': k0['birim'] == 'lt' ? 'şişe' : 'paket',
          'paket_tanim': '1 ${k0['birim'] == 'lt' ? 'şişe' : 'paket'} = $pm ${k0['birim'] == 'kg' ? 'g' : 'ml'}',
          'paket_milli': pm,
          'paket_miktar': '1',
        },
      };
      return (200, {
        'kalem': k,
        'depolar': [for (final d in _depolar) {...d, 'miktar': d['varsayilan'] == true ? k['miktar'] : '0', 'miktar_milli': d['varsayilan'] == true ? k['miktar_milli'] : 0}],
        'hareketler': [
          {'id': 3, 'tur': 'Reçete tüketimi', 'yon': -1, 'miktar': '−0,4 ${k['birim']}', 'zaman': '${DateFormat('dd.MM').format(g)} 09:00', 'depo': _depolar.first['ad'], 'kim': null, 'aciklama': 'Satış tüketimi (günlük)'},
          {'id': 2, 'tur': 'Alış', 'yon': 1, 'miktar': '+5 ${k['birim']}', 'zaman': '${DateFormat('dd.MM').format(g.subtract(const Duration(days: 2)))} 14:20', 'depo': _depolar.first['ad'], 'kim': 'Demo Patron', 'aciklama': 'Alış faturası'},
        ],
      });
    }
    if (x == 'hareket' && m == 'POST') {
      return (200, {'ok': true, 'degisim': true, 'mesaj': 'Demo: işlem kaydedildi (gerçek stok değişmedi).'});
    }

    if (x == 'ozet') {
      final s = _satirlar;
      final buAy = s.where((f) => (f['tarih'] as String).startsWith(_ymd(g).substring(0, 7)) && f['irsaliye'] != true).toList();
      final acik = s.where((f) => f['durum'] != 'odendi').toList();
      final stok = _stok();
      final ayAd = DateFormat('MMM', 'tr_TR');
      final aylar = [
        for (var i = 5; i >= 0; i--)
          () {
            final a = DateTime(g.year, g.month - i, 1);
            final on = _ymd(a).substring(0, 7);
            return {'ay': ayAd.format(a), 'tutar_minor': s.where((f) => (f['tarih'] as String).startsWith(on) && f['irsaliye'] != true).fold<int>(0, (t, f) => t + (f['toplam_minor'] as int))};
          }(),
      ];
      final vade = acik.where((f) {
        final v = Bicim.gunCoz(f['vade'] as String?);
        return f['irsaliye'] != true && v != null && v.difference(g).inDays <= 7;
      }).toList()
        ..sort((a, b) => (a['vade'] as String).compareTo(b['vade'] as String));
      final borclular = [for (final t in _tedarikciler) _bakiye(t)].where((t) => (t['kalan_minor'] as int) > 0).toList()
        ..sort((a, b) => (b['kalan_minor'] as int).compareTo(a['kalan_minor'] as int));
      return (200, {
        'kpi': {
          'bu_ay_minor': buAy.fold<int>(0, (t, f) => t + (f['toplam_minor'] as int)),
          'bu_ay_adet': buAy.length,
          'acik_minor': acik.fold<int>(0, (t, f) => t + (f['kalan_minor'] as int)),
          'gecikmis_minor': acik.where((f) => f['durum'] == 'gecikti').fold<int>(0, (t, f) => t + (f['kalan_minor'] as int)),
          'irsaliye': s.where((f) => f['irsaliye'] == true).length,
          'kritik': stok.where((x) => x['durum'] == 'kritik' || x['durum'] == 'tukendi').length,
          'dusuk': stok.where((x) => x['durum'] == 'dusuk').length,
          'stok_deger_minor': stok.fold<int>(0, (t, x) => t + (x['deger_minor'] as int)),
          'tedarikci': _tedarikciler.length,
        },
        'aylar': aylar,
        'son': s.take(5).toList(),
        'vade': vade,
        'kritik': stok.where((x) => x['durum'] != 'iyi').take(8).toList(),
        'borclular': borclular.take(5).toList(),
        'depolar': [
          for (final d in _depolar)
            {
              'id': d['id'],
              'ad': d['ad'],
              'deger_minor': _stok(depo: d['id'] as int).fold<int>(0, (t, x) => t + (x['deger_minor'] as int)),
              'kalem': _stok(depo: d['id'] as int).length,
            },
        ],
      });
    }

    if (x == 'faturalar' && m == 'GET' && y == null) {
      final durum = q['durum']?.toString() ?? '';
      final ara = (q['ara']?.toString() ?? '').toLowerCase();
      final t = int.tryParse(q['t']?.toString() ?? '');
      final l = _satirlar.where((f) {
        if (t != null && f['tedarikci_id'] != t) return false;
        if (ara.isNotEmpty && !'${f['no']} ${f['tedarikci']}'.toLowerCase().contains(ara)) return false;
        return switch (durum) {
          'acik' => f['durum'] != 'odendi' && f['irsaliye'] != true,
          'odendi' => f['durum'] == 'odendi',
          'gecikti' => f['durum'] == 'gecikti',
          'irsaliye' => f['irsaliye'] == true,
          _ => true,
        };
      }).toList();
      final sayfa = int.tryParse(q['page']?.toString() ?? '') ?? 1;
      const boy = 30;
      return (200, {
        'veri': l.skip((sayfa - 1) * boy).take(boy).toList(),
        'sayfa': sayfa,
        'son_sayfa': math.max(1, (l.length / boy).ceil()),
        'toplam': l.length,
      });
    }

    if (x == 'faturalar' && m == 'GET' && y != null) {
      final f = _faturalar.where((e) => e['id'] == int.tryParse(y)).firstOrNull;
      if (f == null) return (404, {'message': 'Fatura bulunamadı.'});
      final ted = _ted(f['tedarikci_id'] as int);
      final ornek = f == _faturalar.firstWhere((e) => e['tedarikci_id'] == 2, orElse: () => f);
      return (200, {
        ..._satir(f),
        'borc_minor': _satir(f)['kalan_minor'],
        'depo': f['_depo'],
        'not': f['not'] ?? (f['tedarikci_id'] == 2 ? 'Soğuk zincir; teslimatta sıcaklık kontrol edildi.' : null),
        'tedarikci_tel': ted['telefon'],
        'tedarikci_vkn': ted['vergi_no'],
        'kaydeden': f['kaydeden'] ?? 'Zeynep Arslan',
        'kalemler': f['_kalemler'],
        'odemeler': f['_odemeler'],
        'belgeler': f['_belgeler'] ??
            (ornek || f['id'] == _faturalar.first['id']
                ? [
                    {'id': 71, 'ad': 'fatura-foto.jpg', 'mime': 'image/png', 'gorsel': true, 'url': '/api/v1/tedarik/belge/71'},
                    {'id': 72, 'ad': '${f['no']}.pdf', 'mime': 'application/pdf', 'gorsel': false, 'url': '/api/v1/tedarik/belge/72'},
                  ]
                : [
                    {'id': 73, 'ad': 'fatura.jpg', 'mime': 'image/png', 'gorsel': true, 'url': '/api/v1/tedarik/belge/73'},
                  ]),
      });
    }

    if (x == 'tedarikciler' && y == null) {
      final ara = (q['ara']?.toString() ?? '').toLowerCase();
      final l = [for (final t in _tedarikciler) if (ara.isEmpty || (t['ad'] as String).toLowerCase().contains(ara)) _bakiye(t)]
        ..sort((a, b) => (b['kalan_minor'] as int).compareTo(a['kalan_minor'] as int));
      return (200, {
        'veri': l,
        'toplam_kalan_minor': l.fold<int>(0, (t, x) => t + (x['kalan_minor'] as int)),
        'toplam_gecikmis_minor': l.fold<int>(0, (t, x) => t + (x['gecikmis_minor'] as int)),
      });
    }

    if (x == 'tedarikciler' && y != null) {
      final t = _tedarikciler.where((e) => e['id'] == int.tryParse(y)).firstOrNull;
      if (t == null) return (404, {'message': 'Tedarikçi bulunamadı.'});
      final alim = _satirlar.where((f) => f['tedarikci_id'] == t['id']).toList();
      final fiyatlar = <Map<String, dynamic>>[];
      for (final k in _kalemTanim.where((k) => k.$9 == t['id'])) {
        final sayi = _faturalar.where((f) => f['tedarikci_id'] == t['id'] && (f['_kalemler'] as List).any((s) => s['ad'] == k.$2)).length;
        if (sayi == 0) continue;
        // Önceki alış: kurgusal küçük oynama (bir kısmı zamlı, bir kısmı indirimli).
        final oynama = [1.0, .92, 1.0, .97, 1.06, .9][k.$1 % 6];
        fiyatlar.add({'ad': k.$2, 'birim': k.$3, 'son_minor': k.$7, 'onceki_minor': sayi > 1 ? (k.$7 * oynama).round() : null});
      }
      return (200, {
        ...t,
        'bakiye': _bakiye(t),
        'alimlar': alim,
        'fiyatlar': fiyatlar,
        'ekstre': const [],
      });
    }

    if (x == 'stok') {
      final depo = int.tryParse(q['depo']?.toString() ?? '');
      final l = _stok(depo: depo, uyari: q['durum'] == 'uyari', ara: q['ara']?.toString() ?? '');
      final hepsi = _stok(depo: depo);
      return (200, {
        'depolar': _depolar,
        'depo': depo,
        'sayim': {
          'toplam': hepsi.length,
          'kritik': hepsi.where((s) => s['durum'] == 'kritik' || s['durum'] == 'tukendi').length,
          'dusuk': hepsi.where((s) => s['durum'] == 'dusuk').length,
          'deger_minor': hepsi.fold<int>(0, (t, s) => t + (s['deger_minor'] as int)),
        },
        'veri': l,
      });
    }

    if (x == 'transferler') {
      DateTime z(int gun, int s, int d) => DateTime(g.year, g.month, g.day - gun, s, d);
      String zs(DateTime d) => DateFormat('yyyy-MM-dd HH:mm').format(d);
      return (200, {
        'veri': [
          {'id': 9, 'zaman': zs(z(0, 9, 40)), 'kalem': 'Süt', 'miktar': '12 lt', 'deger_minor': 39000, 'aciklama': 'Sabah açılışı', 'kaynak': 'Ana depo', 'hedef': 'Bar', 'kim': 'Ayşe Yılmaz'},
          {'id': 8, 'zaman': zs(z(0, 9, 38)), 'kalem': 'Kahve çekirdeği (espresso)', 'miktar': '2 kg', 'deger_minor': 196000, 'aciklama': '', 'kaynak': 'Ana depo', 'hedef': 'Bar', 'kim': 'Ayşe Yılmaz'},
          {'id': 7, 'zaman': zs(z(1, 16, 5)), 'kalem': 'Karton bardak 12 oz', 'miktar': '500 adet', 'deger_minor': 105000, 'aciklama': 'Hafta sonu hazırlığı', 'kaynak': 'Ana depo', 'hedef': 'Bar', 'kim': 'Selin Koç'},
          {'id': 6, 'zaman': zs(z(2, 18, 30)), 'kalem': 'Cheesecake (bütün)', 'miktar': '1 adet', 'deger_minor': 52000, 'aciklama': 'Vitrin iadesi', 'kaynak': 'Bar', 'hedef': 'Ana depo', 'kim': 'Can Öztürk'},
          {'id': 5, 'zaman': zs(z(3, 10, 12)), 'kalem': 'Vanilya şurubu', 'miktar': '1 lt', 'deger_minor': 41000, 'aciklama': '', 'kaynak': 'Ana depo', 'hedef': 'Bar', 'kim': 'Zeynep Arslan'},
        ],
      });
    }

    if (x == 'form') {
      final secim = <Map<String, dynamic>>[
        for (final k in _kalemTanim)
          {
            'v': 'k:${k.$1}',
            'ad': k.$2,
            'tip': 'stok',
            'b': [
              {'ad': k.$3, 'c': 1},
              for (final (ad, c) in k.$12) {'ad': ad, 'c': c},
            ],
            'f': k.$7,
            'kdv': '${k.$8}',
            'bk': k.$11,
          },
        {'v': 'u:301', 'ad': 'Su 0,5 lt', 'tip': 'urun', 'alt': 'İçecekler', 'b': [{'ad': 'adet', 'c': 1}, {'ad': 'koli (24)', 'c': 24}], 'f': 650, 'kdv': '1', 'bk': '8690000000500'},
        {'v': 'u:302', 'ad': 'Maden suyu', 'tip': 'urun-yeni', 'alt': 'İçecekler', 'b': [{'ad': 'adet', 'c': 1}], 'f': 0, 'kdv': '1', 'bk': ''},
      ];
      return (200, {
        'tedarikciler': [for (final t in _tedarikciler) {'id': t['id'], 'ad': t['ad'], 'vade_gun': t['vade_gun'], 'vergi_no': t['vergi_no']}],
        'depolar': _depolar,
        'on_depo': 1,
        'secim': secim,
        'bugun': _ymd(g),
        'okuma': true,
      });
    }

    if (x == 'tara' && m == 'POST') {
      final id = 9000 + (++_sira);
      _taraSay[id] = 0;
      return (200, {'ok': true, 'belge_id': id, 'motor': true, 'bekle': true});
    }

    if (x == 'tara' && y != null) {
      final id = int.tryParse(y) ?? 0;
      final n = _taraSay[id] = (_taraSay[id] ?? 0) + 1;
      if (n <= 1) return (200, {'ok': true, 'durum': 'kuyrukta', 'belge_id': id, 'sira': 1});
      if (n <= 4) return (200, {'ok': true, 'durum': 'okunuyor', 'belge_id': id});
      return (200, {'ok': true, 'durum': 'okundu', 'belge_id': id, 'sonuc': demoOkumaSonucu(g)});
    }

    if (x == 'faturalar' && m == 'POST') {
      final t = _tedarikciler.where((e) => e['id'] == b['supplier_id']).firstOrNull;
      if (t == null) return (422, {'message': 'Tedarikçi seçin.', 'errors': {'supplier_id': ['Tedarikçi seçin.']}});
      final no = (b['belge_no'] ?? '').toString().trim();
      if (no.isNotEmpty && _faturalar.any((f) => f['tedarikci_id'] == t['id'] && f['no'] == no)) {
        return (422, {'message': 'Bu fatura numarası bu tedarikçide zaten kayıtlı.', 'errors': {'belge_no': ['Bu fatura numarası bu tedarikçide zaten kayıtlı.']}});
      }
      double sayi(Object? v) => double.tryParse((v ?? '').toString().replaceAll('.', '').replaceAll(',', '.')) ?? 0;
      final kalemler = b['stok_girisi'] == true ? (b['kalemler'] as List? ?? const []).whereType<Map>().toList() : const <Map>[];
      final kdvDahil = b['kdv_dahil'] != false;
      var toplam = 0;
      final satirlar = <Map<String, dynamic>>[];
      for (final k in kalemler) {
        final mik = sayi(k['miktar']);
        final fiyat = sayi(k['fiyat']);
        final kdv = sayi(k['kdv']);
        final tutar = ((kdvDahil ? mik * fiyat : mik * fiyat * (1 + kdv / 100)) * 100).round();
        toplam += tutar;
        final kid = int.tryParse(k['kalem'].toString().replaceFirst(RegExp(r'^[ku]:'), ''));
        final tanim = _kalemTanim.where((e) => e.$1 == kid).firstOrNull;
        satirlar.add({
          'ad': k['yeni_ad'] ?? tanim?.$2 ?? 'Kalem',
          'miktar': _sayi(mik),
          'birim': k['yeni_birim'] ?? tanim?.$3 ?? 'adet',
          'birim_fiyat_minor': (fiyat * 100).round(),
          'kdv': kdv.round().toString(),
          'tutar_minor': tutar,
        });
      }
      final elle = (sayi(b['toplam']) * 100).round();
      if (elle > 0) toplam = elle;
      final tarih = Bicim.gunCoz(b['tarih']?.toString()) ?? g;
      final odendi = b['odendi'] == true;
      final f = <String, dynamic>{
        'id': ++_sira,
        'no': no,
        'tedarikci': t['ad'],
        'tedarikci_id': t['id'],
        'tarih': _ymd(tarih),
        'vade': b['vade'] ?? _ymd(tarih),
        'toplam_minor': toplam,
        'odenen_minor': odendi ? toplam : 0,
        'irsaliye': b['tur'] == 'irsaliye',
        'not': b['not'],
        'kaydeden': 'Deniz Akın',
        '_kalemler': satirlar,
        '_odemeler': odendi ? [{'tarih': _ymd(g), 'tutar_minor': toplam, 'sekil': b['odeme_sekli'] ?? 'cash'}] : <Map<String, dynamic>>[],
        '_depo': b['stok_girisi'] == true ? (_depolar.firstWhere((d) => d['id'] == b['warehouse_id'], orElse: () => _depolar.first)['ad']) : null,
        '_belgeler': b['taranan_belge'] != null ? [{'id': 71, 'ad': 'fatura-foto.jpg', 'mime': 'image/png', 'gorsel': true, 'url': '/api/v1/tedarik/belge/71'}] : <Map<String, dynamic>>[],
      };
      _faturalar.insert(0, f);
      final tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2).format(toplam / 100);
      return (201, {
        'ok': true,
        'id': f['id'],
        'mesaj': [
          'Alış faturası kaydedildi',
          if (satirlar.isNotEmpty) '${satirlar.length} kalem stoğa girdi',
          odendi ? '$tl peşin ödendi' : '$tl borç yazıldı',
        ].join(' · '),
      });
    }

    return (404, {'message': 'Demo: bu bölüm örnek veride yok.'});
  }

  /// Demo "akıllı okuma" sonucu: Ege Süt Ürünleri faturası (KDV hariç birim fiyatlar).
  static Map<String, dynamic> demoOkumaSonucu(DateTime bugun) => {
        'tedarikci': {'ad': 'EGE SÜT ÜRÜNLERİ GIDA SAN. TİC. A.Ş.', 'vergi_no': '3250098761'},
        'tedarikci_id': 2,
        'belge_no': 'EGS2026000184',
        'tarih': Bicim.iso(bugun),
        'vade': null,
        'toplam': 2816.94,
        'kdv_toplam': 172.14,
        'kalemler': [
          {'ad': 'SÜT 1 LT', 'miktar': 24, 'birim': 'LT', 'birim_fiyat': 32.5, 'kdv': 1, 'tutar': 780.0, 'item_id': 13},
          {'ad': 'Yulaf Sütü Barista 1L', 'miktar': 12, 'birim': 'lt', 'birim_fiyat': 89.9, 'kdv': 10, 'tutar': 1078.8, 'item_id': 14},
          {'ad': 'Laktozsuz Süt 1L', 'miktar': 6, 'birim': 'ADET', 'birim_fiyat': 41.0, 'kdv': 1, 'tutar': 246.0, 'item_id': null},
          {'ad': 'Çırpma Kreması 200 ml', 'miktar': 10, 'birim': 'adet', 'birim_fiyat': 54.0, 'kdv': 10, 'tutar': 540.0, 'barkod': '8690000000123', 'item_id': null},
        ],
        'guven': .93,
      };
}

/* ───────────────────────── Demo belge dosyaları ───────────────────────── */

Uint8List? _gorselOnbellek;

/// Demo fatura fotoğrafı (PNG, saf Dart ile çizilir — ağ/varlık gerekmez).
Uint8List demoFaturaGorseli() => _gorselOnbellek ??= _faturaPng();

Uint8List _faturaPng() {
  const w = 300, h = 420;
  final px = Uint8List(w * h * 3);
  void kutu(int x, int y, int bw, int bh, int r, int g, int b) {
    for (var j = math.max(0, y); j < math.min(h, y + bh); j++) {
      for (var i = math.max(0, x); i < math.min(w, x + bw); i++) {
        final o = (j * w + i) * 3;
        px[o] = r;
        px[o + 1] = g;
        px[o + 2] = b;
      }
    }
  }

  // Masa zemini + hafif eğik kâğıt hissi için gölge
  kutu(0, 0, w, h, 70, 64, 92);
  kutu(18, 16, 268, 396, 40, 36, 60);
  kutu(14, 12, 268, 396, 250, 249, 245);
  // Başlık: logo + firma adı
  kutu(30, 28, 34, 34, 84, 67, 210);
  kutu(74, 30, 120, 10, 30, 30, 40);
  kutu(74, 46, 90, 6, 150, 150, 160);
  kutu(74, 56, 70, 6, 150, 150, 160);
  kutu(206, 30, 62, 14, 225, 29, 72);
  kutu(206, 50, 62, 6, 150, 150, 160);
  // Alıcı / tarih blokları
  for (var i = 0; i < 3; i++) {
    kutu(30, 86 + i * 12, 110 - i * 18, 6, 120, 120, 130);
    kutu(186, 86 + i * 12, 82 - i * 10, 6, 120, 120, 130);
  }
  // Tablo başlığı
  kutu(26, 134, 244, 18, 230, 228, 248);
  for (final x in [32, 148, 188, 228]) {
    kutu(x, 140, 30, 6, 84, 67, 210);
  }
  // Satırlar
  for (var r = 0; r < 7; r++) {
    final y = 160 + r * 24;
    kutu(32, y, 96 - (r % 3) * 14, 6, 60, 60, 70);
    kutu(152, y, 20, 6, 90, 90, 100);
    kutu(190, y, 26, 6, 90, 90, 100);
    kutu(230, y, 34, 6, 40, 40, 50);
    kutu(26, y + 14, 244, 1, 225, 225, 232);
  }
  // Toplam kutusu
  kutu(160, 334, 110, 1, 200, 200, 210);
  kutu(166, 344, 40, 6, 120, 120, 130);
  kutu(226, 344, 38, 6, 120, 120, 130);
  kutu(166, 358, 40, 6, 120, 120, 130);
  kutu(226, 358, 38, 6, 120, 120, 130);
  kutu(160, 372, 110, 22, 20, 18, 58);
  kutu(168, 380, 36, 7, 255, 255, 255);
  kutu(222, 379, 42, 9, 56, 189, 248);
  // Kaşe
  kutu(36, 350, 70, 44, 232, 236, 250);
  kutu(42, 360, 58, 5, 84, 67, 210);
  kutu(42, 372, 44, 5, 84, 67, 210);
  return _pngKodla(w, h, px);
}

Uint8List _pngKodla(int w, int h, Uint8List rgb) {
  // Ham satırlar (filtre 0) → zlib "stored" blokları (sıkıştırmasız, saf Dart).
  final ham = BytesBuilder();
  for (var y = 0; y < h; y++) {
    ham.addByte(0);
    ham.add(Uint8List.sublistView(rgb, y * w * 3, (y + 1) * w * 3));
  }
  final veri = ham.toBytes();
  final z = BytesBuilder()..add([0x78, 0x01]);
  for (var i = 0; i < veri.length; i += 65535) {
    final n = math.min(65535, veri.length - i);
    final son = i + n >= veri.length;
    z
      ..addByte(son ? 1 : 0)
      ..add([n & 0xff, n >> 8, (~n) & 0xff, ((~n) >> 8) & 0xff])
      ..add(Uint8List.sublistView(veri, i, i + n));
  }
  var a = 1, b = 0;
  for (final x in veri) {
    a = (a + x) % 65521;
    b = (b + a) % 65521;
  }
  final adler = (b << 16) | a;
  z.add([(adler >> 24) & 0xff, (adler >> 16) & 0xff, (adler >> 8) & 0xff, adler & 0xff]);

  final png = BytesBuilder()..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void parca(String tur, List<int> d) {
    final t = ascii.encode(tur);
    png
      ..add(_be32(d.length))
      ..add(t)
      ..add(d)
      ..add(_be32(_crc32([...t, ...d])));
  }

  parca('IHDR', [..._be32(w), ..._be32(h), 8, 2, 0, 0, 0]);
  parca('IDAT', z.toBytes());
  parca('IEND', const []);
  return png.toBytes();
}

List<int> _be32(int v) => [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

final _crcTablo = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> d) {
  var c = 0xFFFFFFFF;
  for (final x in d) {
    c = _crcTablo[(c ^ x) & 0xff] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Demo e-Fatura PDF'i (tek sayfa, düz metin).
Uint8List demoFaturaPdf() {
  const metin = 'BT /F1 18 Tf 60 760 Td (Demo e-Fatura) Tj 0 -28 Td /F1 11 Tf (Ege Sut Urunleri - EGS2026000171) Tj '
      '0 -18 Td (Bu belge BamBumPOS Patron demo verisidir.) Tj ET';
  final nesneler = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${metin.length} >>\nstream\n$metin\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final sb = StringBuffer('%PDF-1.4\n');
  final konum = <int>[];
  for (var i = 0; i < nesneler.length; i++) {
    konum.add(sb.length);
    sb.write('${i + 1} 0 obj\n${nesneler[i]}\nendobj\n');
  }
  final xref = sb.length;
  sb.write('xref\n0 ${nesneler.length + 1}\n0000000000 65535 f \n');
  for (final k in konum) {
    sb.write('${k.toString().padLeft(10, '0')} 00000 n \n');
  }
  sb.write('trailer\n<< /Size ${nesneler.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(sb.toString()));
}
