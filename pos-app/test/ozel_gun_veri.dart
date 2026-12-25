// ÖZEL GÜN v3 test verisi (2026-12-25): sunucu nesneleri — onaylı motor.js T tablosundan
// (ton, metin). Yeni temalar için: pin_temasi_test, ekran_goruntusu_test "pin-tema" grubu.
const ozelGunTemalari = <String, Map<String, Object>>{
  'ramazan': {
    'tema': 'ramazan', 'gorunum': 'ramazan', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-ramazan',
    'metin': {'selam': 'Hayırlı Ramazanlar', 'kisa': 'Hayırlı Ramazanlar', 'serit': 'Hayırlı Ramazanlar'},
    'ton': {'ad': 'tema', 'z1': '#1f3a8a', 'z2': '#16307a', 'z3': '#0f2460', 'parlak': '#f5c96b', 'arka1': '#0b1a45', 'arka2': '#081436', 'arka3': '#050c24', 'koyu_alt': '#030716', 'marka': '#1e3a8a', 'marka2': '#2747a8', 'koyu': '#14286b', 'acik': '#e8edfb', 'soluk': '#a9b8e8'},
  },
  'ramazan_bayrami': {
    'tema': 'ramazan_bayrami', 'gorunum': 'ramazan_bayrami', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-ramazan_bayrami',
    'metin': {'selam': 'İyi bayramlar', 'kisa': 'İyi bayramlar', 'serit': 'Ramazan Bayramınız mübarek olsun'},
    'ton': {'ad': 'tema', 'z1': '#0f8a5f', 'z2': '#0b734f', 'z3': '#096243', 'parlak': '#f7d774', 'arka1': '#064a33', 'arka2': '#043a28', 'arka3': '#02261a', 'koyu_alt': '#01150e', 'marka': '#0f7a55', 'marka2': '#14a06f', 'koyu': '#0a5a3e', 'acik': '#e3f6ee', 'soluk': '#9fe0c4'},
  },
  'kurban': {
    'tema': 'kurban', 'gorunum': 'kurban', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-kurban',
    'metin': {'selam': 'İyi bayramlar', 'kisa': 'İyi bayramlar', 'serit': 'Kurban Bayramınız mübarek olsun'},
    'ton': {'ad': 'tema', 'z1': '#0e7c66', 'z2': '#0b6a57', 'z3': '#085746', 'parlak': '#f3cf7a', 'arka1': '#05463a', 'arka2': '#04372d', 'arka3': '#02241e', 'koyu_alt': '#011410', 'marka': '#0d7360', 'marka2': '#129479', 'koyu': '#095545', 'acik': '#e2f5f0', 'soluk': '#a6e3d4'},
  },
  'nisan23': {
    'tema': 'nisan23', 'gorunum': 'nisan23', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-nisan23',
    'metin': {'selam': '23 Nisan kutlu olsun', 'kisa': '23 Nisan kutlu olsun', 'serit': '23 Nisan Ulusal Egemenlik ve Çocuk Bayramı kutlu olsun'},
    'ton': {'ad': 'tema', 'z1': '#e30a17', 'z2': '#c80914', 'z3': '#b00812', 'parlak': '#ff6b74', 'arka1': '#7a0610', 'arka2': '#62050d', 'arka3': '#410309', 'koyu_alt': '#2a0206', 'marka': '#d10a16', 'marka2': '#ef1c28', 'koyu': '#a00812', 'acik': '#fde4e6', 'soluk': '#f7a3a9'},
  },
  'ekim29': {
    'tema': 'ekim29', 'gorunum': 'milli', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-ekim29',
    'metin': {'selam': 'Cumhuriyet Bayramımız kutlu olsun', 'kisa': 'Cumhuriyet Bayramı', 'serit': 'Cumhuriyetimizin 104. yılı kutlu olsun'},
    'ton': {'ad': 'tema', 'z1': '#e30a17', 'z2': '#c80914', 'z3': '#b00812', 'parlak': '#ff5a64', 'arka1': '#7a0610', 'arka2': '#62050d', 'arka3': '#410309', 'koyu_alt': '#2a0206', 'marka': '#d10a16', 'marka2': '#ef1c28', 'koyu': '#a00812', 'acik': '#fde4e6', 'soluk': '#f7a3a9'},
  },
  'kasim10': {
    'tema': 'kasim10', 'gorunum': 'kasim10', 'kar_yogunluk': 'orta', 'durgun': true, 'surum': 't-kasim10',
    'metin': {'selam': 'Saygı ve özlemle anıyoruz', 'kisa': 'Saygıyla anıyoruz', 'serit': 'Ulu Önder Mustafa Kemal Atatürk\'ü saygı ve özlemle anıyoruz'},
    'ton': {'ad': 'tema', 'z1': '#3a3f4b', 'z2': '#2f333d', 'z3': '#262a32', 'parlak': '#9aa1ad', 'arka1': '#1d2027', 'arka2': '#16181e', 'arka3': '#0e1014', 'koyu_alt': '#07080a', 'marka': '#2f3440', 'marka2': '#454b59', 'koyu': '#1f232b', 'acik': '#eceef1', 'soluk': '#b9bec8'},
  },
  'sevgililer': {
    'tema': 'sevgililer', 'gorunum': 'sevgililer', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-sevgililer',
    'metin': {'selam': 'Sevgililer Gününüz kutlu olsun', 'kisa': 'Sevgililer Günü', 'serit': 'Sevgililer Gününüz kutlu olsun'},
    'ton': {'ad': 'tema', 'z1': '#e8457a', 'z2': '#d22f66', 'z3': '#bb2357', 'parlak': '#ffb3c9', 'arka1': '#7d1238', 'arka2': '#640d2c', 'arka3': '#43071c', 'koyu_alt': '#2b0412', 'marka': '#d2306a', 'marka2': '#ee4d85', 'koyu': '#a41f50', 'acik': '#fde7ef', 'soluk': '#f9b4cc'},
  },
  'kadinlar8': {
    'tema': 'kadinlar8', 'gorunum': 'kadinlar8', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-kadinlar8',
    'metin': {'selam': 'Dünya Kadınlar Günü kutlu olsun', 'kisa': '8 Mart kutlu olsun', 'serit': '8 Mart Dünya Kadınlar Günü kutlu olsun'},
    'ton': {'ad': 'tema', 'z1': '#8b4dd8', 'z2': '#7638c4', 'z3': '#632aab', 'parlak': '#ffe066', 'arka1': '#3d1773', 'arka2': '#30115c', 'arka3': '#1f0a3d', 'koyu_alt': '#130626', 'marka': '#7a3fcb', 'marka2': '#9a5ee6', 'koyu': '#5b2799', 'acik': '#f2eafd', 'soluk': '#d9c2f7'},
  },
  'kahve1': {
    'tema': 'kahve1', 'gorunum': 'kahve1', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-kahve1',
    'metin': {'selam': 'Dünya Kahve Günü kutlu olsun', 'kisa': 'Kahve Günü kutlu olsun', 'serit': 'Dünya Kahve Günü kutlu olsun · bugün kahveler bizden keyifli'},
    'ton': {'ad': 'tema', 'z1': '#a0623a', 'z2': '#8a522f', 'z3': '#744325', 'parlak': '#f3c98b', 'arka1': '#4a2a17', 'arka2': '#3a2112', 'arka3': '#26150b', 'koyu_alt': '#170c06', 'marka': '#8a5230', 'marka2': '#a9693f', 'koyu': '#6b3e22', 'acik': '#f7ede4', 'soluk': '#e3c3a3'},
  },
  'ogretmen24': {
    'tema': 'ogretmen24', 'gorunum': 'ogretmen24', 'kar_yogunluk': 'orta', 'durgun': false, 'surum': 't-ogretmen24',
    'metin': {'selam': 'Öğretmenler Günü kutlu olsun', 'kisa': 'Öğretmenler Günü', 'serit': '24 Kasım Öğretmenler Günü kutlu olsun'},
    'ton': {'ad': 'tema', 'z1': '#2f7d4f', 'z2': '#276a43', 'z3': '#1f5837', 'parlak': '#ffe28a', 'arka1': '#173d27', 'arka2': '#12301f', 'arka3': '#0b2014', 'koyu_alt': '#06120b', 'marka': '#2a7047', 'marka2': '#3a9161', 'koyu': '#1e5434', 'acik': '#e6f4ec', 'soluk': '#b5dcc4'},
  },

};
