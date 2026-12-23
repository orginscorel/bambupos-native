import 'dart:math' as math;
import 'bicim.dart';
import 'kategori_simgeleri.dart';

typedef Json = Map<String, dynamic>;

Json _json(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};
List<Json> _liste(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String? _metin(Object? v) => v?.toString();

/* ───────────── Oturum ───────────── */

class Oturum {
  Oturum(this.ham);
  final Json ham;

  Json get _cihaz => _json(ham['cihaz']);
  int get cihazId => tamSayi(_cihaz['id']);
  String get cihazAd => _metin(_cihaz['ad']) ?? 'Cihaz';
  String get istasyon => _metin(_cihaz['istasyon']) ?? '';
  String get istasyonEtiket => _metin(_cihaz['istasyon_etiket']) ?? istasyon;
  bool get paraGorur => _cihaz['para'] == true;
  bool get kilitli => _cihaz['kilitli'] == true;

  String get isletme => _metin(_json(ham['isletme'])['ad']) ?? '';
  String get isletmeKod => _metin(_json(ham['isletme'])['kod']) ?? '';
  /// İşletme logosu (sunucu göreli yolu, '/storage/…'); yoksa null.
  String? get isletmeLogo => _metin(_json(ham['isletme'])['logo']);
  // Zaman-ücretli mekân (bilardo/internet/PS): masa başı saatlik süre ücreti.
  bool get sureUcretli => _json(_json(ham['isletme_turu'])['yetenekler'])['sure_ucreti'] == true;
  String? get sube => _metin(_json(ham['sube'])['ad']);
  int get subeId => tamSayi(_json(ham['sube'])['id']);

  Json? get _operator => ham['operator'] is Map ? _json(ham['operator']) : null;
  bool get operatorVar => _operator != null;

  /// Personel başka bir cihazda PIN girdiği için bu cihazdan düştü (1.2.44).
  bool get baskaCihazdaGirdi => !operatorVar && ham['operator_dusme'] == 'baska_cihaz';
  String get operatorAd => _metin(_operator?['name']) ?? '';
  int get operatorId => tamSayi(_operator?['id']);

  /// İŞLETME TÜRÜ (sunucu IsletmeTuru::apiPaketi). Bilinmiyorsa (eski
  /// sunucu / alan yok) restoran akışı — bugünkü davranış aynen.
  Json get isletmeTuru => _json(ham['isletme_turu']);

  /// Self servis kafe tezgâhı (yalnız 'tezgah' => true gelirse).
  bool get tezgahTuru => isletmeTuru['tezgah'] == true;

  /// Market / manav / bakkal hızlı satış akışı.
  bool get hizliSatisTuru => isletmeTuru['akis'] == 'hizli_satis';
  String get operatorRol => _metin(_operator?['rol']) ?? '';

  late final Set<String> yetkiler =
      (ham['yetkiler'] is List ? (ham['yetkiler'] as List).map((e) => e.toString()) : const <String>[]).toSet();

  bool yetki(String anahtar) => yetkiler.contains(anahtar);
  bool get carilerAcik => _json(ham['ozellikler'])['cariler'] == true;

  /// Web alt şeridinin sunucu verisi (posSerit): künye, kısayollar, cihaz durumu.
  Json get serit => _json(ham['serit']);
  Json get seritKimlik => _json(serit['kimlik']);
  List<Json> get seritKisayol => _liste(serit['kisayol']);
  List<Json> get seritCihaz => _liste(serit['cihaz']);

  /// Giriş ekranı servis şeridi (sunucu GirisEkrani::servisler, 2026-12-22): yalnız
  /// işletmede tanımlı servisler — {k: yazici|etiket|mutfak|okc|musteri|online…, durum, balon}.
  /// Eski sunucuda yok (boş liste).
  List<Json> get girisServis => _liste(serit['girisServis']);
  String get panelSurum => _metin(serit['surum']) ?? '';

  /// Kişinin KDS istasyon aileleri (web auth.stations); boş = kısıt yok.
  List<String> get istasyonlar => (ham['istasyonlar'] is List) ? (ham['istasyonlar'] as List).map((e) => '$e').toList() : const [];

  /// Siparişler ekranı sekme sırası (işletme ayarı, 2026-10-28):
  /// 'durum_once' → Boş · Açık · alanlar; 'alan_once' → alanlar · Açık · Boş.
  String get masaSekmeSirasi => _metin(_json(ham['ayarlar'])['masa_sekme_sirasi']) ?? 'durum_once';

  /// Şahıslar sekmesinde yeni (web gibi) kart görünümü. İşletme yönetimi ›
  /// Ekran yönetimi'nden açılır; açılmadıkça eski kartlar AYNEN.
  bool get sahisYeniKart => _metin(_json(ham['ayarlar'])['sahis_kart']) == 'yeni';

  /// MÜŞTERİ EKRANI (İşletme yönetimi › Cihaz ayarları): otomatik, logo, birim,
  /// karsilama, tesekkur, tesekkur_sn. Sunucu eskiyse boş → varsayılanlar.
  Json get musteriEkrani => _json(_json(ham['ayarlar'])['musteri_ekrani']);

  /// CİHAZ AYARLARI (2026-11-29): İşletme yönetimi › Cihazlar › Cihaz ayarları.
  /// Bu cihazın istasyon grubu için (kasa / siparis / hazirlik) işletmenin
  /// DEĞİŞTİRDİĞİ boşta kilit ayarı. null → ayar yok, bugünkü kural.
  /// mod: kilitle | hatirlat | kapali (null = değişmedi); dakika: null = 3.
  ({String? mod, int? dakika})? get cihazKilit {
    final grup = switch (istasyon) {
      '' => null,
      // Self kafe (2026-12-04): ayrı kasa yok — kasa eşli cihaz da tezgâhtır (CihazKilit::grup).
      'kasa' => tezgahTuru ? 'siparis' : 'kasa',
      'order_entry' => 'siparis',
      _ => 'hazirlik',
    };
    if (grup == null) return null;
    final g = _json(_json(_json(ham['ayarlar'])['cihaz_kilit'])[grup]);
    if (g.isEmpty) return null;
    final mod = _metin(g['mod']);
    final dk = tamSayi(g['dakika']);
    return (
      mod: const {'kilitle', 'hatirlat', 'kapali'}.contains(mod) ? mod : null,
      dakika: dk > 0 ? dk : null,
    );
  }

  /// EKRAN YÖNETİMİ (2026-11-29): İşletme yönetimi › Ekran yönetimi.
  /// Sipariş ekranının ürün ızgarası ekran türüne göre (telefon / küçük /
  /// tablet / geniş). Tür, ekranın mantıksal genişliğinden seçilir; sınırlar
  /// sunucudan gelir (web ile aynı). null → ayar yok, bugünkü düzen.
  EkranTuru? ekranTuru(double genislik) {
    final d = _json(_json(ham['ayarlar'])['ekran_duzeni']);
    final turler = _json(d['turler']);
    for (final e in _json(d['sinirlar']).entries) {
      final s = _json(e.value);
      final enAz = tamSayi(s['min']);
      final enCok = s['max'] == null ? null : tamSayi(s['max']);
      if (genislik >= enAz && (enCok == null || genislik < enCok + 1)) {
        final t = _json(turler[e.key]);
        if (t.isEmpty) return null;
        return EkranTuru(
          sutun: tamSayi(t['sutun']),
          oto: tamSayi(t['oto']),
          boyut: _metin(t['boyut']) ?? 'oto',
          gorsel: _metin(t['gorsel']) ?? 'oto',
        );
      }
    }
    return null;
  }

  /// İşletme Yönetimi › Eklentiler. Liste hiç gelmediyse (eski sunucu)
  /// varsayılan AÇIK sayılır — sunucu zaten kapalı özelliğin verisini vermez.
  bool eklenti(String anahtar, {bool varsayilan = true}) {
    final e = ham['eklentiler'];
    if (e is! Map || !e.containsKey(anahtar)) return varsayilan;
    return e[anahtar] == true;
  }

  /// MANUEL İSKONTO eklentisi (2026-10-27): kasada "Tutar yaz", "%" ve
  /// "Hesabı şu tutara indir". Kapalıyken yalnız hazır indirimler görünür.
  /// Sunucu bunu `eklentiler` haritasına koyar; eski/farklı biçimler de
  /// kabul edilir (`ozellikler` listesi ya da haritası, düz `manuel_iskonto`).
  /// Hiçbir yerde yoksa KAPALI (eklentiler varsayılan kapalı gelir).
  bool get manuelIskonto {
    const k = 'manuel_iskonto';
    final e = ham['eklentiler'];
    if (e is Map && e.containsKey(k)) return e[k] == true;
    final oz = ham['ozellikler'];
    if (oz is List && oz.any((x) => '$x' == k)) return true;
    if (oz is Map && oz.containsKey(k)) return oz[k] == true;
    return ham[k] == true;
  }

  /// Sunucu saati ile cihaz saati arasındaki fark (süre rozetleri doğru olsun).
  Duration get saatFarki {
    final t = DateTime.tryParse(_metin(ham['sunucu_saati']) ?? '');
    return t == null ? Duration.zero : t.difference(DateTime.now());
  }
}

/* ───────────── Pano ───────────── */

class AdisyonOzet {
  AdisyonOzet(this.ham);
  final Json ham;

  int get id => tamSayi(ham['id']);
  int get surum => tamSayi(ham['version']);
  String? get masaAdi => _metin(ham['table_name']);
  String? get cariAdi => _metin(ham['receivable_name']);
  String get kanal => _metin(ham['channel']) ?? 'table';
  String get kanalEtiket => _metin(ham['channel_label']) ?? '';
  String get durum => _metin(ham['status']) ?? '';
  String get durumEtiket => _metin(ham['status_label']) ?? '';
  bool get acik => ham['is_open'] == true;
  int get kalemSayisi => tamSayi(ham['items_count']);
  int get servisEdilen => tamSayi(ham['served_count']);
  String get kaynakEtiket => _metin(ham['source_label']) ?? '';
  String get servisTuruEtiket => _metin(ham['service_type_label']) ?? '';
  String get servisTuru => _metin(ham['service_type']) ?? '';
  String get odemeDurumu => _metin(ham['payment_state']) ?? 'unpaid';
  String get odemeEtiket => _metin(ham['payment_label']) ?? '';
  List<String> get bagliMasalar => (ham['linked_table_names'] is List) ? (ham['linked_table_names'] as List).map((e) => e.toString()).toList() : const [];
  int get toplam => tamSayi(ham['total_minor']);
  int get odenen => tamSayi(ham['paid_minor']);
  int get kalan => tamSayi(ham['remaining_minor']);
  int get araToplam => tamSayi(ham['items_total_minor']);
  int get indirim => tamSayi(ham['discount_minor']) + tamSayi(ham['iskonto_minor']);
  int get ikram => tamSayi(ham['comp_total_minor']);
  /// Kasa iptal / iade toplamı (2026-10-30; ikramdan ayrı).
  int get iade => tamSayi(ham['iade_total_minor']);
  int get servisUcreti => tamSayi(ham['service_charge_minor']);
  int get yuvarlama => tamSayi(ham['rounding_minor']);
  int? get kisi => ham['guest_count'] == null ? null : tamSayi(ham['guest_count']);
  /// OYUN DURUMU (bilardo/PS/internet): sunucu board'u her adisyonda döner — {saniye,
  /// saatlik_minor, acilis_minor, tutar_minor, basladi, durduruldu, bitti}. Yoksa null.
  Json? get oyun => ham['oyun'] is Map ? _json(ham['oyun']) : null;
  String? get not => _metin(ham['note']);
  String? get musteri => _metin(ham['customer_name']);
  String? get acan => _metin(ham['opened_by']);
  String? get acilis => _metin(ham['placed_at']) ?? _metin(ham['created_at']);
  bool get hesapIstendi => durum == 'bill_requested';
  bool get onayBekliyor => durum == 'pending_approval';
  /// Self (gel-al / telefon) adisyonu: masasız 'pickup' kanalı (2026-10-30).
  bool get selfMi => kanal == 'pickup' && ham['table_id'] == null;

  String get baslik => masaAdi ?? cariAdi ?? musteri ?? (kanalEtiket.isNotEmpty ? '$kanalEtiket #$id' : 'Adisyon #$id');
}

class Masa {
  Masa(this.ham);
  final Json ham;

  int get id => tamSayi(ham['id']);
  String get ad => _metin(ham['name']) ?? '';
  String get alan => _metin(ham['area_name']) ?? 'Salon';
  int? get numara => ham['number'] == null ? null : tamSayi(ham['number']);
  int? get kapasite => ham['capacity'] == null ? null : tamSayi(ham['capacity']);
  int get alanSira => tamSayi(ham['area_sort'], 9999);
  String get durum => _metin(ham['status']) ?? 'available';
  late final List<AdisyonOzet> adisyonlar = _liste(ham['orders']).map(AdisyonOzet.new).toList();
  Json? get rezervasyon => ham['reservation'] is Map ? _json(ham['reservation']) : null;
  Json? get bagli => ham['linked_to'] is Map ? _json(ham['linked_to']) : null;

  bool get dolu => adisyonlar.isNotEmpty;
  bool get servisDisi => durum == 'out_of_service';
}

/// Ekran yönetiminde bir ekran türünün ayarı (bkz. [Oturum.ekranTuru]).
class EkranTuru {
  const EkranTuru({required this.sutun, required this.boyut, required this.gorsel, this.oto = 0});

  /// 0 = otomatik; 2..8 yan yana ürün.
  final int sutun;

  /// "Otomatik"in sabit sayısı (self kafe tezgâhı; 0 = sunucu vermedi → sığdığı kadar).
  final int oto;

  /// Ekranda kullanılacak sütun: seçilen ya da otomatiğin sabit sayısı (0 = sığdığı kadar).
  int get etkinSutun => sutun > 0 ? sutun : oto;

  /// oto | komp | normal | buyuk
  final String boyut;

  /// oto (eklenti ayarı) | goster | gizle
  final String gorsel;
}

class CariKart {
  CariKart(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  String get ad => _metin(ham['name']) ?? '';
  int get borc => tamSayi(ham['balance_minor']);
  late final List<AdisyonOzet> adisyonlar = _liste(ham['orders']).map(AdisyonOzet.new).toList();
}

class ServisTalebi {
  ServisTalebi(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  String get tur => _metin(ham['kind']) ?? '';
  String get etiket => _metin(ham['kind_label']) ?? 'Talep';
  int? get masaId => ham['table_id'] == null ? null : tamSayi(ham['table_id']);
  String get masa => _metin(ham['table_name']) ?? '';
  String? get zaman => _metin(ham['created_at']);
}

class Pano {
  Pano(Json ham)
      : masalar = _liste(ham['tables']).map(Masa.new).toList(),
        cariler = _liste(ham['receivables']).map(CariKart.new).toList(),
        kanalSiparisleri = _liste(ham['channel_orders']).map(AdisyonOzet.new).toList(),
        onayBekleyen = _liste(ham['pending_approval']).map(AdisyonOzet.new).toList(),
        talepler = _liste(ham['service_requests']).map(ServisTalebi.new).toList();

  final List<Masa> masalar;
  final List<CariKart> cariler;
  final List<AdisyonOzet> kanalSiparisleri;
  final List<AdisyonOzet> onayBekleyen;
  final List<ServisTalebi> talepler;

  /// Alan sekmeleri, işletmenin tanımladığı sırayla.
  List<String> get alanlar {
    final sira = <String, int>{};
    for (final m in masalar) {
      sira.putIfAbsent(m.alan, () => m.alanSira);
    }
    final l = sira.keys.toList()..sort((a, b) => sira[a]!.compareTo(sira[b]!));
    return l;
  }

  /// Masa / cari / kanal fark etmeksizin tüm açık adisyonlar (kasa listesi).
  List<AdisyonOzet> get acikAdisyonlar {
    final gorulen = <int>{};
    final l = <AdisyonOzet>[];
    for (final a in [
      ...masalar.expand((m) => m.adisyonlar),
      ...cariler.expand((c) => c.adisyonlar),
      ...kanalSiparisleri,
    ]) {
      if (a.acik && gorulen.add(a.id)) l.add(a);
    }
    return l;
  }
}

/* ───────────── Adisyon detayı ───────────── */

class Kalem {
  Kalem(this.ham);
  final Json ham;

  int get id => tamSayi(ham['id']);
  int? get urunId => ham['product_id'] == null ? null : tamSayi(ham['product_id']);
  String get ad => _metin(ham['name']) ?? '';
  String? get varyant => _metin(ham['variant_name']);
  int get adet => tamSayi(ham['qty']);
  int get bekleyenAdet => tamSayi(ham['pending_qty']);
  String get durum => _metin(ham['status']) ?? '';
  String get durumEtiket => _metin(ham['status_label']) ?? '';
  bool get aktif => ham['is_active'] == true;
  /// Ücretsiz düşülen satır: ikram YA DA iptal / iade (sunucuda ikisi de is_comp).
  bool get ikram => ham['is_comp'] == true;
  /// Kasa iptal / iade satırı (müşteri iade etti / ödemeden gitti).
  bool get iade => ham['is_iade'] == true;
  bool get odendi => ham['is_settled'] == true;

  /// Ödenmemiş adet: sunucu `unpaid_qty` verirse o, yoksa ödenmemiş satırın
  /// tamamı (kısmi ödemede sunucu satırı böler).
  int get odenmemisAdet => odendi ? 0 : (ham['unpaid_qty'] == null ? adet : tamSayi(ham['unpaid_qty']).clamp(0, adet));
  int get tutar => tamSayi(ham['line_total_minor']);

  /// KALEM BAZLI ADİSYON İNDİRİMİ (sunucu 2026-11-26): hazır yüzde indirimin
  /// bu satıra düşen payı. `tutar` bu indirim düşülmüş (tahsil edilecek) tutardır.
  int get adisyonIndirim => tamSayi(ham['adisyon_indirim_minor']);

  /// Satırın indirimsiz (liste) tutarı — fişte satır bununla yazılır, indirim
  /// altta "İndirim" satırında düşülür (Ara toplam ile tutarlı). Eski sunucu: tutar.
  int get listeTutar => ham['liste_tutar_minor'] == null ? tutar : tamSayi(ham['liste_tutar_minor']);

  /// Satıra düşen toplam indirim (satır + adisyon indirimi). Kısmi adet tutarı
  /// sunucunun bölme hesabıyla birebir: adet × birim − ⌊indirim × adet / toplam⌋.
  int get indirimToplam => tamSayi(ham['discount_minor']);

  /// Satırın n adedinin tahsil tutarı (tamamı = satır toplamı).
  int payTutari(int n) {
    if (n >= adet) return tutar;
    if (adet <= 0 || n <= 0) return 0;
    final t = n * birimFiyat - (indirimToplam * n) ~/ adet;
    return t < 0 ? 0 : t;
  }
  String? get not => _metin(ham['note']);
  String? get istasyon => _metin(ham['station_label']);
  bool get hazirliksiz => ham['no_prep'] == true;
  List<String> get secenekler =>
      _liste(ham['options']).map((o) => _metin(o['option_name']) ?? '').where((s) => s.isNotEmpty).toList();

  /// Henüz hazırlığa gitmemiş satır (silinebilir, iptal gerekmez).
  bool get taslak => durum == 'placed' && bekleyenAdet >= adet;
  int get birimFiyat => tamSayi(ham['unit_price_minor']) + tamSayi(ham['options_price_minor']);
  String? get ikramNedeni => _metin(ham['comp_reason']);
  /// Kalemin ilk eklenme saati ve ekleyeni (web: kalem dökümü).
  ({String? saat, String? kisi}) get ilkEkleme {
    final d = _liste(ham['dokum']);
    if (d.isEmpty) return (saat: null, kisi: null);
    return (saat: _metin(d.first['saat']), kisi: _metin(d.first['kisi']));
  }
}

class Adisyon extends AdisyonOzet {
  Adisyon(super.ham);

  late final List<Kalem> kalemler = _liste(ham['items']).map(Kalem.new).toList();
  List<Kalem> get aktifKalemler => kalemler.where((k) => k.aktif).toList();
  int get gonderilmemis => aktifKalemler.fold(0, (t, k) => t + (k.hazirliksiz ? 0 : k.bekleyenAdet));
  late final List<Json> olaylar = _liste(ham['events']);

  /// Bu adisyon başka bir adisyona BİRLEŞTİRİLEREK kapandıysa hedefi
  /// (2026-10-30). Sunucu `birlestirilen_hedef_id` verir (zinciri izler);
  /// eski sunucuda kapalı adisyonun `merged_into` olayından okunur.
  ({int id, String? masa})? get birlestirilenHedef {
    if (acik) return null;
    Json? olay;
    for (final o in olaylar) {
      if (o['type'] == 'merged_into') {
        olay = o;
        break;
      }
    }
    final yuk = olay == null ? null : _json(olay['payload']);
    final sunucu = tamSayi(ham['birlestirilen_hedef_id']);
    final id = sunucu > 0 ? sunucu : tamSayi(yuk?['target_order_id']);
    if (id <= 0 || id == this.id) return null;
    return (id: id, masa: _metin(yuk?['to']));
  }
}

/* ───────────── Katalog ───────────── */

class Kategori {
  Kategori(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  int? get ustId => ham['parent_id'] == null ? null : tamSayi(ham['parent_id']);
  String get ad => _metin(ham['name']) ?? '';
  String? get renk => _metin(ham['color']);
  /// Sunucunun çözdüğü simge anahtarı (2026-12-15); eski katalogda yok → icon/addan tahmin.
  String get simge => kategoriSimgeAnahtari(simge: _metin(ham['simge']), icon: _metin(ham['icon']), ad: ad);
}

class Varyant {
  Varyant(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  String get ad => _metin(ham['name']) ?? '';
  int get fiyat => tamSayi(ham['price_minor']);
  bool get varsayilan => ham['is_default'] == true;
}

class Secenek {
  Secenek(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  String get ad => _metin(ham['name']) ?? '';
  int get fiyat => tamSayi(ham['price_minor']);
  bool get varsayilan => ham['is_default'] == true;
  /// Servis tipi simgesi (2026-12-19, web 0.38.0): 'burada' / 'paket'; eski katalogda yok.
  String? get ikon => _metin(ham['ikon']);
  /// Bu üründe seçilince stoktan düşen kalemler (2026-12-21, web birebir); eski katalogda null.
  List<String>? get dusum => ham['dusum'] is List ? [for (final x in ham['dusum'] as List) '$x'] : null;
}

class SecenekGrubu {
  SecenekGrubu(this.ham);
  final Json ham;
  int get id => tamSayi(ham['id']);
  String get ad => _metin(ham['name']) ?? '';
  bool get tekli => (_metin(ham['selection_type']) ?? 'single') == 'single';
  bool get zorunlu => ham['is_required'] == true;
  int get ucretsizLimit => tamSayi(ham['free_limit']);
  int get enAz => tamSayi(ham['min_select']);
  int? get enCok => ham['max_select'] == null ? null : tamSayi(ham['max_select']);
  late final List<Secenek> secenekler = _liste(ham['options']).map(Secenek.new).toList();
}

class Urun {
  Urun(this.ham) : arama = aramaAnahtari(_metin(ham['name']) ?? '');
  final Json ham;
  final String arama;

  int get id => tamSayi(ham['id']);
  int? get kategoriId => ham['category_id'] == null ? null : tamSayi(ham['category_id']);
  String get ad => _metin(ham['name']) ?? '';
  /// Ürün etiketi (konsol › ürün › "Ürün etiketi", 2026-12-20), ör. "GYM SHAKE"; yoksa null.
  String? get rozet => _metin(ham['rozet']);
  /// Çapraz satış önerileri (eklenti açıksa; önerilen ürün id'leri, sıralı). Kapalı/yoksa boş.
  List<int> get capraz => [for (final x in (ham['capraz'] is List ? ham['capraz'] as List : const [])) if (x is num) x.toInt()];
  /// Çapraz TEKLİF (sunucu 0.38.85): önerilen id → şu an geçerli teklif (tur, hedef, metin, eski/yeni fiyat).
  Map<String, dynamic>? caprazTeklif(int onerilenId) {
    final m = ham['capraz_teklif'];
    if (m is! Map) return null;
    final t = m['$onerilenId'];
    return t is Map ? t.cast<String, dynamic>() : null;
  }
  int get fiyat {
    final ind = ham['discounted_price_minor'];
    return ind != null ? tamSayi(ind) : tamSayi(ham['price_minor']);
  }

  bool get mevcut => ham['is_available'] != false;
  int get kullanim => tamSayi(ham['eklenme_adedi']);

  /// Sunucu sık satılan sırası (1 = en çok satılan; null = satışı yok). Eski sunucuda alan yok.
  int? get sikSira => ham['sik_sira'] == null ? null : tamSayi(ham['sik_sira']);
  String? get gorsel => _metin(ham['image_thumb_url']) ?? _metin(ham['image_url']);
  late final List<Varyant> varyantlar = _liste(ham['variants']).map(Varyant.new).toList();
  late final List<SecenekGrubu> gruplar = _liste(ham['option_groups']).map(SecenekGrubu.new).toList();

  bool get secimGerekir => varyantlar.length > 1 || gruplar.any((g) => g.secenekler.isNotEmpty);

  /// Kombo / menü slotu ürünü (2026-12-20, konsol Menü slotları). Eski sunucuda alan yok → false.
  bool get kombo => ham['is_combo'] == true;
  int get minAdet => tamSayi(ham['min_order_qty'], 1).clamp(1, 100);
  int get maxAdet => ham['max_order_qty'] == null ? 99 : tamSayi(ham['max_order_qty'], 99);

  /// Web: kanal fiyatı (kiosk / paket / qr), yoksa indirimli ya da liste fiyatı.
  /// Gel-al (pickup, Self satış) sunucuda LİSTE fiyatıyla satılır
  /// (OrderChannel::Pickup → null); paket fiyatı gösterilmez.
  int kanalFiyati(String kanal) {
    final alan = switch (kanal) {
      'kiosk' => 'kiosk_price_minor',
      'package' => 'package_price_minor',
      'qr' => 'qr_price_minor',
      _ => null,
    };
    if (alan != null && ham[alan] != null) return tamSayi(ham[alan]);
    return fiyat;
  }

  /// Kart fiyat etiketi: varyant>1 ise "min – max" (eşitse tek), değilse kanal fiyatı.
  String fiyatEtiketi(String kanal) {
    if (varyantlar.length > 1) {
      final f = varyantlar.map((v) => v.fiyat).toList()..sort();
      return f.first == f.last ? para(f.first) : '${para(f.first, simge: false)} – ${para(f.last)}';
    }
    return para(kanalFiyati(kanal));
  }

  /// Varsayılan varyantla görünen fiyat.
  int get gorunenFiyat {
    if (varyantlar.isEmpty) return fiyat;
    final v = varyantlar.firstWhere((v) => v.varsayilan, orElse: () => varyantlar.first);
    return v.fiyat > 0 ? v.fiyat : fiyat;
  }
}

class Katalog {
  Katalog(Json ham)
      : kategoriler = _liste(ham['categories']).map(Kategori.new).toList(),
        urunler = _liste(ham['products']).map(Urun.new).toList(),
        happyHour = _json(ham['happy_hour']);

  final List<Kategori> kategoriler;

  /// Sunucunun happy hour katmanı (HappyHourMotoru::katalogKatmani): {aktif, fiyatlar}. Boş = yok.
  final Json happyHour;

  /// Şu an geçerli kurallar ({ad, bitis, bitis_ts}); süresi dolmuşlar elenir.
  List<Json> get hhAktif {
    final simdi = DateTime.now().millisecondsSinceEpoch / 1000;
    return [
      for (final a in _liste(happyHour['aktif']))
        if (((a['bitis_ts'] as num?) ?? 0) > simdi) a,
    ];
  }

  /// Ürünün HH fiyatı (pickup/pos kanalı): (f: hh, l: liste) ya da null. İstemci HESAPLAMAZ.
  ({int f, int l})? hhFiyat(Urun u, {int? varyantId}) {
    if (hhAktif.isEmpty) return null;
    final fy = _json(happyHour['fiyatlar']);
    final x = _json(_json(fy['pickup'])['${u.id}']).isNotEmpty ? _json(_json(fy['pickup'])['${u.id}']) : _json(_json(fy['pos'])['${u.id}']);
    if (x.isEmpty) return null;
    final v = x['v'] is Map ? (x['v'] as Map) : const {};
    int? vf(int id) => (v['$id'] as num?)?.toInt();
    if (varyantId != null) {
      final f = vf(varyantId);
      final l = u.varyantlar.where((e) => e.id == varyantId).firstOrNull?.fiyat;
      return f != null && l != null && f < l ? (f: f, l: l) : null;
    }
    if (u.varyantlar.isNotEmpty) {
      final l = u.varyantlar.map((e) => e.fiyat).reduce(math.min);
      final f = u.varyantlar.map((e) => vf(e.id) ?? e.fiyat).reduce(math.min);
      return f < l ? (f: f, l: l) : null;
    }
    final f = (x['f'] as num?)?.toInt() ?? 0, l = (x['l'] as num?)?.toInt() ?? 0;
    return f < l ? (f: f, l: l) : null;
  }
  final List<Urun> urunler;

  late final Map<int, Urun> _idIle = {for (final u in urunler) u.id: u};
  Urun? urun(int id) => _idIle[id];

  /// En sık eklenenler (sunucu zaten kullanım sırasıyla gönderiyor).
  late final List<Urun> sikKullanilan = urunler.where((u) => u.kullanim > 0).take(30).toList();

  /// Ürünü olan kategoriler (boş sekme gösterilmez). Alt kategorinin
  /// ürünleri üst kategoride de listelenir.
  late final List<Kategori> doluKategoriler = () {
    final dolu = urunler.map((u) => u.kategoriId).whereType<int>().toSet();
    final ust = {for (final k in kategoriler) k.id: k.ustId};
    final kok = <int>{};
    for (final id in dolu) {
      var k = id;
      var guvenlik = 0;
      while (ust[k] != null && guvenlik++ < 8) {
        k = ust[k]!;
      }
      kok.add(k);
    }
    return kategoriler.where((k) => k.ustId == null && kok.contains(k.id)).toList();
  }();

  late final Map<int, List<Urun>> _kategoriUrunleri = () {
    final ust = {for (final k in kategoriler) k.id: k.ustId};
    final m = <int, List<Urun>>{};
    for (final u in urunler) {
      var k = u.kategoriId;
      var guvenlik = 0;
      while (k != null && guvenlik++ < 8) {
        (m[k] ??= []).add(u);
        k = ust[k];
      }
    }
    return m;
  }();

  List<Urun> kategoriUrunleri(int kategoriId) => _kategoriUrunleri[kategoriId] ?? const [];
}

/* ───────────── Doğum günü kutlaması ───────────── */

/// DOĞUM GÜNÜ (1.2.178): PIN girişi yanıtındaki `dogum_gunu` nesnesi.
/// Sunucu 'pos' kanalını kendisi kaydeder; uygulama yalnız gösterir.
/// Savunmalı okuma: `kutla` tam olarak true değilse ya da başlık
/// kurulamıyorsa kutlama YOK (null).
class DogumGunu {
  const DogumGunu({required this.baslik, this.ad = '', this.yas, this.mesaj = '', this.imza = '', this.ustYazi = 'Doğum günün kutlu olsun'});

  final String ad;
  final int? yas;
  final String baslik;
  final String mesaj;
  final String imza;
  final String ustYazi;

  static DogumGunu? coz(Object? ham) {
    if (ham is! Map || ham['kutla'] != true) return null;
    String m(Object? v) => v is String ? v.trim() : (v is num ? v.toString() : '');
    final ad = m(ham['ad']);
    var baslik = m(ham['baslik']);
    if (baslik.isEmpty && ad.isNotEmpty) baslik = 'İyi ki doğdun, $ad!';
    if (baslik.isEmpty) return null;
    final y = ham['yas'];
    final yas = y is num ? y.toInt() : int.tryParse(m(y));
    final ust = m(ham['ust_yazi']);
    return DogumGunu(
      ad: ad,
      yas: yas != null && yas > 0 && yas < 130 ? yas : null,
      baslik: baslik,
      mesaj: m(ham['mesaj']),
      imza: m(ham['imza']),
      ustYazi: ust.isEmpty ? 'Doğum günün kutlu olsun' : ust,
    );
  }
}
