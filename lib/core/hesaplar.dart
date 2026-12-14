import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'bildirim.dart';
import 'canli.dart';
import 'durum.dart';
import 'raporlar.dart' show isletmeTezgah;

/// ÇOKLU İŞLETME (2026-12-14): bir patron birden çok işletmeye eşlenebilir.
///
/// Her işletme bir HESAP'tır: kendi çerez klasörü (oturum + "beni hatırla"),
/// kendi önbelleği, kendi kişi adı. Eşlemeler birbirinden bağımsızdır; birine
/// geçmek ötekinin oturumunu düşürmez. Sunucu tarafında değişiklik yok: her
/// eşleme zaten ayrı bir oturum açar.
///
/// GERİYE UYUM: bu sürümden önce eşlenmiş telefonda tek oturum `cerezler/`
/// klasöründedir. O oturum 'h0' kimliğiyle ilk hesap olur — dosya taşınmaz,
/// önbellek ön eki aynı kalır ('onb:'), eşleme kopmaz.
class Hesap {
  Hesap({required this.id, this.isletme = '', this.kisi = '', this.tenantId, this.son});

  factory Hesap.jsondan(Map<String, dynamic> j) => Hesap(
        id: '${j['id']}',
        isletme: '${j['isletme'] ?? ''}',
        kisi: '${j['kisi'] ?? ''}',
        tenantId: (j['tenant'] as num?)?.toInt(),
        son: DateTime.tryParse('${j['son'] ?? ''}'),
      );

  final String id;
  String isletme;
  String kisi;
  int? tenantId;
  DateTime? son;

  String get gorunenAd => isletme.trim().isNotEmpty ? isletme.trim() : 'İşletme';

  Map<String, dynamic> json() => {'id': id, 'isletme': isletme, 'kisi': kisi, 'tenant': tenantId, 'son': son?.toIso8601String()};
}

class Hesaplar {
  Hesaplar._();

  static const _anahtar = 'hesaplar';
  static const _aktifAnahtar = 'hesap_aktif';
  static const ilkId = 'h0';

  /// Kayıtlı (eşlemesi tamamlanmış) işletmeler.
  static final List<Hesap> liste = [];

  /// Şu an Uyg.api'nin bağlı olduğu hesap kimliği (yeni eşleme sürerken kayıtsız olabilir).
  static String aktifId = ilkId;

  /// "Yeni işletme ekle" sırasında geri dönülecek hesap.
  static String? _oncekiId;

  /// Testler: hesap kimliğine göre bellekte istemci kurar (gerçek çerez klasörü yok).
  @visibleForTesting
  static Api Function(String id)? kurucu;

  static Hesap? get aktif => liste.where((h) => h.id == aktifId).firstOrNull;

  /// Eşleme ekranı yeni işletme eklemek için mi açık?
  static bool get ekleniyor => _oncekiId != null;

  static String cerezDizini(String id) => id == ilkId ? 'cerezler' : 'cerezler-$id';

  /// Tercihlerden okur (Uyg.kur'dan önce Uyg.tercih hazır olmalı).
  static void yukle() {
    liste.clear();
    try {
      final ham = Uyg.tercih.getString(_anahtar);
      if (ham != null) {
        for (final j in (jsonDecode(ham) as List).whereType<Map>()) {
          liste.add(Hesap.jsondan(j.cast<String, dynamic>()));
        }
      }
    } catch (_) {}
    final a = Uyg.tercih.getString(_aktifAnahtar);
    aktifId = (a != null && liste.any((h) => h.id == a)) ? a : (liste.isNotEmpty ? liste.first.id : ilkId);
  }

  static Future<void> _kaydet() async {
    await Uyg.tercih.setString(_anahtar, jsonEncode([for (final h in liste) h.json()]));
    await Uyg.tercih.setString(_aktifAnahtar, aktifId);
  }

  /// Uyg.api'yi verilen hesabın çerezleriyle kurar; bellekteki canlı veriler sıfırlanır.
  static Future<void> _baglan(String id) async {
    final oturumDustu = Uyg.api.oturumDustu;
    BildirimMerkezi.durdur();
    Canli.sifirla();
    BildirimMerkezi.sifirla();
    isletmeTezgah.value = false;
    final k = kurucu;
    Uyg.api = k != null ? k(id) : await Api.kur(kullaniciAjani: Uyg.kullaniciAjani, cerezDizini: cerezDizini(id));
    Uyg.api.oturumDustu = oturumDustu;
    Api.hesapOnEki(id);
    aktifId = id;
  }

  /// Kayıtlı bir işletmeye geç (oturum denetimi çağırana kalır).
  static Future<void> gec(String id) async {
    if (id != aktifId) await _baglan(id);
    final h = aktif;
    if (h != null) {
      h.son = DateTime.now();
      if (h.kisi.isNotEmpty) await Uyg.adKaydet(h.kisi);
    }
    _oncekiId = null;
    await _kaydet();
  }

  /// Yeni işletme eşlemesi başlat: boş çerez klasörüyle yeni hesap (listeye eşleme bitince girer).
  static Future<void> yeniBaslat() async {
    // Kabuk kapanırken eski yoklamalar yeni (oturumsuz) istemciyle 401 alıp
    // "oturum düştü" akışını tetiklemesin.
    Uyg.oturumlu = false;
    _oncekiId = aktifId;
    final id = 'h${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    await _baglan(id);
  }

  /// Yeni işletme eklemekten vazgeç: önceki hesaba dön, yarım çerezleri sil.
  static Future<void> vazgec() async {
    final onceki = _oncekiId;
    if (onceki == null) return;
    final yarim = aktifId;
    _oncekiId = null;
    await _baglan(onceki);
    if (!liste.any((h) => h.id == yarim)) await _klasorSil(yarim);
  }

  /// Bu işletme (kişi fark etmez) telefonda zaten ekli mi? Eklenmekte olan hesap hariç.
  static Hesap? ekliIsletme(int? tenantId) =>
      tenantId == null ? null : liste.where((h) => h.tenantId == tenantId && h.id != aktifId).firstOrNull;

  /// Eşleme/giriş tamamlandı: işletme adını sunucudan öğren, listeye ekle/güncelle.
  ///
  /// AYNI İŞLETME ZATEN EKLİYSE (kullanıcı isteği 2026-12-14): mevcut kayıt ve
  /// oturumu ASLA bozulmaz; yeni açılan fazla oturum yerelde atılır, mevcut
  /// işletmeye geçilir ve o kayıt döner (çağıran "zaten ekli" der). Normalde
  /// eşleme ekranı bunu tamamla'dan ÖNCE yakalar; burası yedek güvenlik.
  static Future<Hesap?> tamamlandi({String? kisi}) async {
    String ad = '';
    int? tid;
    try {
      final r = await Uyg.api.get('/api/v1/boss/overview');
      final i = r is Map && r['data'] is Map ? (r['data'] as Map)['isletme'] : null;
      if (i is Map) {
        ad = '${i['ad'] ?? ''}';
        tid = (i['id'] as num?)?.toInt();
      }
    } catch (_) {}
    final k = (kisi ?? Uyg.ad).trim();
    final mevcut = ekliIsletme(tid);
    if (mevcut != null) {
      final fazla = aktifId;
      try {
        await Uyg.api.cerezleriSil();
      } catch (_) {}
      await _baglan(mevcut.id);
      if (fazla != ilkId) await _klasorSil(fazla);
      liste.removeWhere((x) => x.id == fazla);
      await gec(mevcut.id);
      return mevcut;
    }
    var h = aktif;
    if (h == null) {
      h = Hesap(id: aktifId);
      liste.add(h);
    }
    h
      ..isletme = ad.isNotEmpty ? ad : h.isletme
      ..kisi = k.isNotEmpty ? k : h.kisi
      ..tenantId = tid ?? h.tenantId
      ..son = DateTime.now();
    _oncekiId = null;
    await _kaydet();
    return null;
  }

  /// Eski kayıtta işletme adı/kimliği eksikse (ör. çevrimdışı taşındı) sessizce tamamla.
  static Future<void> bilgiTazele() async {
    final h = aktif;
    if (h == null || (h.tenantId != null && h.isletme.isNotEmpty)) return;
    try {
      final r = await Uyg.api.get('/api/v1/boss/overview');
      final i = r is Map && r['data'] is Map ? (r['data'] as Map)['isletme'] : null;
      if (i is! Map) return;
      h
        ..isletme = '${i['ad'] ?? h.isletme}'
        ..tenantId = (i['id'] as num?)?.toInt() ?? h.tenantId;
      await _kaydet();
    } catch (_) {}
  }

  /// İlk açılışta eski tek eşlemeyi ilk hesap olarak kaydet (oturum varsa).
  static Future<void> eskiyiTasi() async {
    if (liste.isNotEmpty) return;
    aktifId = ilkId;
    await tamamlandi();
  }

  /// Açılışta seçim ekranı gerekli mi? (2+ işletme ekliyse kullanıcı seçer.)
  static bool get secimGerekli => liste.length > 1;

  /// Aktif hesabın oturumu düştü (eşleme kaldırıldı): listeden ve diskten sil.
  /// Kalan başka hesap varsa true (seçim ekranına dönülür).
  static Future<bool> dustu() async {
    final id = aktifId;
    liste.removeWhere((h) => h.id == id);
    try {
      await Uyg.api.cerezleriSil();
    } catch (_) {}
    if (id != ilkId) await _klasorSil(id);
    if (liste.isEmpty) {
      // Tek hesap kalmadıysa eski davranış: eşleme ekranı (yeni eşleme ilk hesaba yazılır).
      if (id != ilkId) await _baglan(ilkId);
      aktifId = ilkId;
      await _kaydet();
      return false;
    }
    await _baglan(liste.first.id);
    await _kaydet();
    return true;
  }

  /// Bu telefondan bir işletmeyi kaldır (yalnız yerel; sunucudaki eşleme panelden kaldırılır).
  static Future<void> kaldir(String id) async {
    liste.removeWhere((h) => h.id == id);
    if (id == aktifId) {
      try {
        await Uyg.api.cerezleriSil();
      } catch (_) {}
      if (liste.isNotEmpty) await _baglan(liste.first.id);
    } else {
      await Api.onbellekSilOnEk(id == ilkId ? 'onb:' : 'onb:$id:');
    }
    if (id != ilkId) await _klasorSil(id);
    await _kaydet();
  }

  static Future<void> _klasorSil(String id) async {
    try {
      final d = await getApplicationSupportDirectory();
      final k = Directory('${d.path}${Platform.pathSeparator}${cerezDizini(id)}');
      // Açık (bağlı) ilk hesabın klasörüne dokunulmaz; çerezleri cerezleriSil temizler.
      if (k.existsSync() && !(id == ilkId && id == aktifId)) await k.delete(recursive: true);
    } catch (_) {}
    await Api.onbellekSilOnEk(id == ilkId ? 'onb:' : 'onb:$id:');
  }
}
