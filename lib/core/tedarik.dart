import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'api.dart';
import 'durum.dart';
import 'onbellek.dart';

/// STOK & TEDARİK (2026-12-18) — alış faturası, tedarikçi borcu, stok/depo.
///
/// Sunucu: /api/v1/tedarik/* (personel oturumuyla, host'tan bağımsız).
/// Stok eklentisi kapalıysa tüm uçlar 404 → bölüm tamamen gizlenir.
/// `durum`: {acik, gor, yaz, odeme, okuma, en_cok_mb, turler, odeme_sekilleri}.
class Tedarik {
  Tedarik._();

  static const ucDurum = '/api/v1/tedarik/durum';
  static const ucOzet = '/api/v1/tedarik/ozet';

  /// null = bilinmiyor / kapalı / yetki yok → bölüm gizli.
  static final durum = ValueNotifier<Map<String, dynamic>?>(null);

  static bool get gor => durum.value?['acik'] != false && durum.value?['gor'] == true;
  static bool get yaz => gor && durum.value?['yaz'] == true;
  static bool get odeme => gor && durum.value?['odeme'] == true;
  static bool get okuma => gor && durum.value?['okuma'] != false;
  static int get enCokMb => (durum.value?['en_cok_mb'] as num?)?.toInt() ?? 15;

  static Map<String, String> get turler {
    final t = durum.value?['turler'];
    if (t is Map && t.isNotEmpty) return t.map((k, v) => MapEntry(k.toString(), v.toString()));
    return const {'fatura': 'Alış faturası', 'irsaliyeli_fatura': 'İrsaliyeli fatura', 'irsaliye': 'İrsaliye'};
  }

  static Map<String, String> get odemeSekilleri {
    final t = durum.value?['odeme_sekilleri'];
    if (t is Map && t.isNotEmpty) return t.map((k, v) => MapEntry(k.toString(), v.toString()));
    return const {'cash': 'Nakit (kasadan)', 'credit_card': 'Kart', 'transfer': 'Havale/EFT', 'other': 'Diğer'};
  }

  /// Önbellekteki son durum (açılışta ağ beklemeden kartı çizmek için).
  static void onbellektenYukle() {
    durum.value ??= Onbellek.harita(ucDurum, enEski: const Duration(days: 3));
  }

  /// Yetkiyi tazeler. 404 (eklenti kapalı) / 403 → gizli. Ağ hatasında eldeki kalır.
  static Future<Map<String, dynamic>?> yukle() async {
    try {
      final r = await Uyg.api.get(ucDurum);
      final m = r is Map ? Map<String, dynamic>.from(r) : null;
      durum.value = m;
      Onbellek.yaz(ucDurum, m);
      return m;
    } on ApiHata catch (e) {
      if (e.kod == 404 || e.kod == 403 || e.kod == 401) {
        durum.value = null;
        Onbellek.yaz(ucDurum, null);
      }
      return durum.value;
    }
  }
}

/* ───────────────────────── Veri yardımcıları ───────────────────────── */

Map<String, dynamic> harita(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> haritaListesi(Object? v) =>
    v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

int kurus(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;

/// Kullanıcının yazdığı Türkçe sayı ("1.250,50", "12,5", "3") → double.
double? sayiOku(String s) {
  var t = s.trim().replaceAll(' ', '').replaceAll('₺', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', ''); // "1.250" = bin iki yüz elli
  }
  return double.tryParse(t);
}

/// Sayıyı sunucunun beklediği Türkçe metne çevirir: 2.5 → "2,5", 40 → "40".
String sayiYaz(num v, {int enCokOndalik = 4}) {
  var s = v.toStringAsFixed(enCokOndalik);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s.replaceAll('.', ',');
}

/// TL tutarı form alanı için: 1250.5 → "1.250,50".
String tlYaz(num v) => NumberFormat('#,##0.00', 'tr_TR').format(v);

final _tarihUzun = DateFormat('d MMMM yyyy', 'tr_TR');
final _tarihKisa = DateFormat('d MMM', 'tr_TR');
final _tarihOrta = DateFormat('d MMM yyyy', 'tr_TR');

DateTime? tarihOku(Object? s) {
  if (s == null) return null;
  final t = s.toString();
  if (t.isEmpty) return null;
  return DateTime.tryParse(t.length == 10 ? '${t}T00:00:00' : t);
}

String tarihYaz(Object? s, {bool uzun = false, bool yilsiz = false}) {
  final d = tarihOku(s);
  if (d == null) return '—';
  if (uzun) return _tarihUzun.format(d);
  final buYil = d.year == DateTime.now().year;
  return (yilsiz || buYil) ? _tarihKisa.format(d) : _tarihOrta.format(d);
}

String tarihApi(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Vade metni: "3 gün geçti", "Bugün", "Yarın", "5 gün kaldı".
String? vadeYaz(Object? vade) {
  final v = tarihOku(vade);
  if (v == null) return null;
  final simdi = DateTime.now();
  final bugun = DateTime(simdi.year, simdi.month, simdi.day);
  final fark = DateTime(v.year, v.month, v.day).difference(bugun).inDays;
  if (fark < 0) return '${-fark} gün geçti';
  if (fark == 0) return 'Bugün';
  if (fark == 1) return 'Yarın';
  return '$fark gün kaldı';
}

/// Kısa para: ₺1,2 B / ₺12,4 bin (büyük KPI'lar ve çubuk etiketleri için).
String paraKisa(num kurus) {
  final tl = kurus / 100;
  final m = tl.abs();
  final f = NumberFormat('#,##0.#', 'tr_TR');
  if (m >= 1000000) return '₺${f.format(tl / 1000000)} Mn';
  if (m >= 10000) return '₺${f.format(tl / 1000)} bin';
  return '₺${NumberFormat('#,##0', 'tr_TR').format(tl)}';
}
