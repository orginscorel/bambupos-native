// KATEGORİ SİMGELERİ (2026-12-15) — OTOMATİK: sunucu resources/js/data/kategori-simgeleri.json
// ile birebir (web tezgâhı ve konsol aynı çizimleri kullanır). Elle düzenlemeyin; JSON değişirse yeniden üretin.
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Anahtar → 24x24 SVG iç çizimi (stroke=currentColor yerine renk ile boyanır).
const Map<String, String> kategoriSimgeleri = {
  // Servis seçimi (2026-12-16, web AppIcon ile aynı).
  'fincan': '<path d="M4 10h12v3a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5z"/><path d="M16 11h1.5a2.5 2.5 0 0 1 0 5H15"/><path d="M3 21h16"/><path d="M8 3c-.6 1 .6 2 0 3"/><path d="M12 3c-.6 1 .6 2 0 3"/>',
  'cam-bardak': '<path d="M5.12 4.1A1 1 0 0 1 6.11 3h11.78a1 1 0 0 1 1 1.1L17.19 20.21A2 2 0 0 1 15.2 22H8.8a2 2 0 0 1-2-1.79z"/><path d="M6 12a5 5 0 0 1 6 0 5 5 0 0 0 6 0"/>',
  'pipetli-bardak': '<path d="M5.5 8h13l-1.4 12.3A2 2 0 0 1 15.1 22H8.9a2 2 0 0 1-2-1.7z"/><path d="M6.4 14.5a5 5 0 0 1 5.6 0 5 5 0 0 0 5.6 0"/><path d="m12.5 8 2-6h2.5"/>',
  'plastik-bardak': '<path d="m6 8 1.75 12.28a2 2 0 0 0 2 1.72h4.54a2 2 0 0 0 2-1.72L18 8"/><path d="M5 8h14"/><path d="M7 15a6.47 6.47 0 0 1 5 0 6.47 6.47 0 0 0 5 0"/><path d="m12 8 1-6h2"/>',
  'karton-bardak': '<path d="M5 6h14"/><path d="M6.2 6 7 3h10l.8 3"/><path d="m6.5 6 1.6 14.2A1.5 1.5 0 0 0 9.6 21.5h4.8a1.5 1.5 0 0 0 1.5-1.3L17.5 6"/><path d="M7.3 11h9.4"/><path d="M7.9 16h8.2"/>',
  'espresso': '<path d="M5 9h11v4a5 5 0 0 1-5 5h-1a5 5 0 0 1-5-5Z"/><path d="M16 10.5h1.5a2.5 2.5 0 0 1 0 5H16"/><path d="M3 21h16"/><path d="M9 3c-.8 1 .8 2 0 3"/><path d="M12.5 3c-.8 1 .8 2 0 3"/>',
  'kahve': '<path d="M10 2v2"/><path d="M14 2v2"/><path d="M6 2v2"/><path d="M16 8a1 1 0 0 1 1 1v8a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1h14a4 4 0 1 1 0 8h-1"/>',
  'turk_kahvesi': '<path d="M5 9h9l-1.2 9.2A2 2 0 0 1 10.8 20H8.2a2 2 0 0 1-2-1.8Z"/><path d="M4 9h11"/><path d="m14.5 11 7-3"/><path d="M8 3c-.7.9.7 1.8 0 3"/><path d="M11 3c-.7.9.7 1.8 0 3"/>',
  'soguk_kahve': '<path d="m6 8 1.75 12.28a2 2 0 0 0 2 1.72h4.54a2 2 0 0 0 2-1.72L18 8"/><path d="M5 8h14"/><path d="M7 15a6.47 6.47 0 0 1 5 0 6.47 6.47 0 0 0 5 0"/><path d="m12 8 1-6h2"/>',
  'frappe': '<path d="M6 11h12l-1.4 9.3a2 2 0 0 1-2 1.7H9.4a2 2 0 0 1-2-1.7Z"/><path d="M5 11h14"/><path d="M7 11a5 5 0 0 1 10 0"/><path d="m13 6 2-4"/><path d="M8.5 15.5h7"/>',
  'cay': '<path d="M8 3h8l-1.6 6.8L16 18a2 2 0 0 1-2 2h-4a2 2 0 0 1-2-2l1.6-8.2Z"/><path d="M5 22h14"/><path d="M9.4 9h5.2"/>',
  'sicak_icecek': '<path d="M4 10h12v6a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4Z"/><path d="M16 11h1a2.5 2.5 0 0 1 0 5h-1"/><path d="M8 3c-1 1.2 1 2.3 0 3.5"/><path d="M12 3c-1 1.2 1 2.3 0 3.5"/>',
  'soguk_icecek': '<path d="M5 3h14l-1.6 16.2A2 2 0 0 1 15.4 21H8.6a2 2 0 0 1-2-1.8Z"/><path d="M5.6 9h12.8"/><rect x="8.5" y="11.5" width="3" height="3" rx=".6"/><rect x="12.5" y="14" width="3" height="3" rx=".6"/>',
  'limonata': '<path d="M21.66 17.67a1.08 1.08 0 0 1-.04 1.6A12 12 0 0 1 4.73 2.38a1.1 1.1 0 0 1 1.61-.04z"/><path d="M19.65 15.66A8 8 0 0 1 8.35 4.34"/><path d="m14 10-5.5 5.5"/><path d="M14 17.85V10H6.15"/>',
  'smoothie': '<path d="M6 9h12l-1.5 11.2a2 2 0 0 1-2 1.8h-5a2 2 0 0 1-2-1.8Z"/><path d="M5 9h14"/><path d="m13 9 2.5-7"/><circle cx="18" cy="5.5" r="2.5"/>',
  'su': '<path d="M10 2h4"/><path d="M10 2v3L8 8v12a2 2 0 0 0 2 2h4a2 2 0 0 0 2-2V8l-2-3V2"/><path d="M8 13h8"/>',
  'tatli': '<circle cx="9" cy="7" r="2"/><path d="M7.2 7.9 3 11v9c0 .6.4 1 1 1h16c.6 0 1-.4 1-1v-9c0-2-3-6-7-8l-3.6 2.6"/><path d="M16 13H3"/><path d="M16 17H3"/>',
  'pasta': '<path d="M3 20h18"/><path d="M4 20v-6a3 3 0 0 1 3-3h10a3 3 0 0 1 3 3v6"/><path d="M12 11V8"/><circle cx="12" cy="6" r="1.4"/><path d="M4 15c2 1.4 3.4 1.4 5.3 0 1.9-1.4 3.4-1.4 5.3 0 1.6 1.2 2.9 1.4 4.4.4"/>',
  'kurabiye': '<path d="M12 2a10 10 0 1 0 10 10 4 4 0 0 1-5-5 4 4 0 0 1-5-5"/><path d="M8.5 8.5v.01"/><path d="M16 15.5v.01"/><path d="M12 12v.01"/><path d="M11 17v.01"/><path d="M7 14v.01"/>',
  'firin': '<path d="m4.6 13.11 5.79-3.21c1.89-1.05 4.79 1.78 3.71 3.71l-3.22 5.81C8.8 23.16.79 15.23 4.6 13.11Z"/><path d="m10.5 9.5-1-2.29C9.2 6.48 8.8 6 8 6H4.5C2.79 6 2 6.5 2 8.5a7.71 7.71 0 0 0 2 4.83"/><path d="M8 6c0-1.55.24-4-2-4-2 0-2.5 2.17-2.5 4"/><path d="m14.5 13.5 2.29 1c.73.3 1.21.7 1.21 1.5v3.5c0 1.71-.5 2.5-2.5 2.5a7.71 7.71 0 0 1-4.83-2"/><path d="M18 16c1.55 0 4-.24 4 2 0 2-2.17 2.5-4 2.5"/>',
  'simit': '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3"/><path d="M7.5 8v.01"/><path d="M16.5 7.5v.01"/><path d="M17 16v.01"/><path d="M8 16.5v.01"/><path d="M12 5.5v.01"/>',
  'sandvic': '<path d="M3 11v3a1 1 0 0 0 1 1h16a1 1 0 0 0 1-1v-3"/><path d="M12 19H4a1 1 0 0 1-1-1v-2a1 1 0 0 1 1-1h16a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1h-3.83"/><path d="m3 11 7.77-6.04a2 2 0 0 1 2.46 0L21 11H3Z"/><path d="M12.97 19.77 7 15h12.5l-3.75 4.5a2 2 0 0 1-2.78.27Z"/>',
  'kahvalti': '<circle cx="11.5" cy="12.5" r="3.5"/><path d="M3 8c0-3.5 2.5-6 6.5-6 5 0 4.83 3 7.5 5s5 2 5 6c0 4.5-2.5 6.5-7 6.5-2.5 0-2.5 2.5-6 2.5s-7-2-7-5.5c0-3 1.5-3 1.5-5C3.5 10 3 9 3 8Z"/>',
  'salata': '<path d="M7 21h10"/><path d="M12 21a9 9 0 0 0 9-9H3a9 9 0 0 0 9 9Z"/><path d="M11.38 12a2.4 2.4 0 0 1-.4-4.77 2.4 2.4 0 0 1 3.2-2.77 2.4 2.4 0 0 1 3.47-.63 2.4 2.4 0 0 1 3.37 3.37 2.4 2.4 0 0 1-1.1 3.7 2.51 2.51 0 0 1 .03 1.1"/><path d="m13 12 4-4"/><path d="M10.9 7.25A3.99 3.99 0 0 0 4 10c0 .73.2 1.41.54 2"/>',
  'dondurma': '<path d="m7 11 4.08 10.35a1 1 0 0 0 1.84 0L17 11"/><path d="M17 7A5 5 0 0 0 7 7"/><path d="M17 7a2 2 0 0 1 0 4H7a2 2 0 0 1 0-4"/>',
  'atistirmalik': '<path d="M18 8a2 2 0 0 0 0-4 2 2 0 0 0-4 0 2 2 0 0 0-4 0 2 2 0 0 0-4 0 2 2 0 0 0 0 4"/><path d="M10 22 9 8"/><path d="m14 22 1-14"/><path d="M20 8c.5 0 .9.4.8 1l-2.6 12c-.1.5-.7 1-1.2 1H7c-.6 0-1.1-.4-1.2-1L3.2 9c-.1-.6.3-1 .8-1Z"/>',
  'yemek': '<path d="M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2"/><path d="M7 2v20"/><path d="M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7"/>',
  'diger': '<path d="M11.525 2.295a.53.53 0 0 1 .95 0l2.31 4.679a2.12 2.12 0 0 0 1.595 1.16l5.166.756a.53.53 0 0 1 .294.904l-3.736 3.638a2.12 2.12 0 0 0-.611 1.878l.882 5.14a.53.53 0 0 1-.771.56l-4.618-2.428a2.12 2.12 0 0 0-1.973 0L6.396 21.01a.53.53 0 0 1-.77-.56l.881-5.139a2.12 2.12 0 0 0-.611-1.879L2.16 9.795a.53.53 0 0 1 .294-.906l5.165-.755a2.12 2.12 0 0 0 1.597-1.16z"/>',
};

/// Eski kayıt değerleri (coffee/glass/…) → yeni anahtar.
const Map<String, String> _eskiSimge = {'coffee': 'kahve', 'glass': 'soguk_icecek', 'cup': 'soguk_icecek', 'cake': 'pasta', 'bread': 'firin', 'utensils': 'yemek'};

/// Sunucunun çözdüğü `simge` yoksa (eski önbellekli katalog) icon/addan tahmin — KategoriSimgesi::coz ile aynı.
String kategoriSimgeAnahtari({String? simge, String? icon, String ad = ''}) {
  if (simge != null && kategoriSimgeleri.containsKey(simge)) return simge;
  if (icon != null && kategoriSimgeleri.containsKey(icon)) return icon;
  return kategoriSimgeTahmin(ad, _eskiSimge[icon]);
}

String kategoriSimgeTahmin(String ad, [String? varsayilan]) {
  final a = '${ad.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase()} ';
  const kural = <String, List<String>>{
    'turk_kahvesi': ['türk kahve', 'yöresel', 'dibek', 'menengiç', 'osmanlı'],
    'frappe': ['frappe', 'frozen', 'frappuccino'],
    'soguk_kahve': ['soğuk kahve', 'iced', 'cold brew', 'buzlu kahve'],
    'espresso': ['espresso'],
    'cay': ['çay', 'bitki'],
    'sicak_icecek': ['sıcak içecek', 'sıcak çikolata', 'salep'],
    'smoothie': ['smoothie', 'milkshake', 'shake'],
    'limonata': ['limonata', 'meyve suyu', 'taze sıkma', 'fresh'],
    'su': ['su ', 'maden suyu', 'soda', 'şişe'],
    'soguk_icecek': ['soğuk', 'meşrubat', 'içecek', 'ferah'],
    'dondurma': ['dondurma', 'gelato'],
    'kurabiye': ['kurabiye', 'cookie', 'bisküvi'],
    'tatli': ['tatlı', 'cheesecake', 'dilim'],
    'pasta': ['pasta', 'kek'],
    'simit': ['simit', 'poğaça', 'açma'],
    'firin': ['fırın', 'kruvasan', 'croissant', 'unlu'],
    'sandvic': ['sandviç', 'tost', 'wrap', 'panini', 'bagel'],
    'kahvalti': ['kahvaltı', 'omlet', 'yumurta'],
    'salata': ['salata', 'bowl'],
    'atistirmalik': ['atıştır', 'cips', 'kuruyemiş', 'snack'],
    'yemek': ['yemek', 'ana yemek', 'makarna', 'burger', 'pizza'],
    'kahve': ['kahve', 'coffee', 'latte', 'mocha', 'filtre'],
  };
  for (final e in kural.entries) {
    if (e.value.any(a.contains)) return e.key;
  }
  return varsayilan ?? 'diger';
}

/// Kategori simgesi (web ile aynı çizim).
class KategoriSimgesi extends StatelessWidget {
  const KategoriSimgesi(this.anahtar, {super.key, this.boyut = 22, this.renk});

  final String anahtar;
  final double boyut;
  final Color? renk;

  @override
  Widget build(BuildContext context) {
    final ic = kategoriSimgeleri[anahtar] ?? kategoriSimgeleri['diger']!;
    final r = renk ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF334155);
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">$ic</svg>',
      width: boyut,
      height: boyut,
      colorFilter: ColorFilter.mode(r, BlendMode.srcIn),
    );
  }
}
