#!/usr/bin/env python3
"""ÖZEL GÜN SİMGELERİ v2 (2026-12-25) — POS / Patron / Personel, tek kaynak.

    python3 tool/simge_uret_v2.py pos      /root/work/bambupos-native/pos-app
    python3 tool/simge_uret_v2.py patron   /root/work/patron-app   [--varsayilan]
    python3 tool/simge_uret_v2.py personel /root/work/personel-app

Tasarım (onaylı önizleme: claude.ai/artifact/SErmCmJnM6GqJSZ5wkCe7j v4):
  • Logo her temada büyük (ölçek .84, sol üste 62 px kayık), yumuşak gölgeli.
  • Bardak etiketinin özel gün çizimleri (tool/simge_maske/*.png, koyuluk = alfa)
    zeminin tonuna boyanıp logonun arkasında sağ alta taşar. Atatürk portreleri
    kırmızı üzerine koyu kırmızı çift ton.
  • Patron logosu = POS logosu + sağ üstte altın taç (taç temalarda da altın).

Üretir (tema başına; hedef uygulamada klasör varsa):
  assets/simge/tema/<t>.png (1024) + <t>.ico (Windows)
  ios/Runner/Assets.xcassets/Simge-<t>.appiconset (iOS alternatif simge, 1024)
  android/app/src/main/res/mipmap-*/ic_launcher_<t>.png + drawable-*/ic_launcher_<t>_{zemin,on}.png + anydpi-v26 xml
  macos/Runner/Assets.xcassets/Simge-<t>.imageset (Dock)
--varsayilan (yalnız patron): assets/simge/{simge,on_plan,zemin}.png yeni varsayılan logo.
Geriye uyum: 'bayram' (= ramazan_bayrami) ve 'milli' (= ekim29) adları da üretilir.
"""
import json, math, os, subprocess, sys, tempfile

ARAC = os.path.dirname(os.path.abspath(__file__))
MASKE = os.path.join(ARAC, 'simge_maske')

# ── Logo ──
def kare(x, y, r='#fff'):
    return f'<rect x="{x}" y="{y}" width="192" height="192" rx="48" fill="none" stroke="{r}" stroke-width="72"/>'

def cizgi(d, r='#fff'):
    return f'<path d="{d}" fill="none" stroke="{r}" stroke-width="72" stroke-linecap="round" stroke-linejoin="round"/>'

def uc_kare(r='#fff'):
    return kare(240, 240, r) + kare(592, 240, r) + kare(240, 592, r)

def pos_alt(r='#fff'):
    return cizgi('M592 592h96', r) + cizgi('M688 688v96', r) + cizgi('M784 592v192', r)

ALTIN = '#F2C46B'
TAC = (f'<path d="M600 230 L600 128 L650 168 L688 104 L726 168 L776 128 L776 230 Z" fill="{ALTIN}" '
       f'stroke="{ALTIN}" stroke-width="22" stroke-linejoin="round"/>')

GLIF = {
    'pos': lambda: uc_kare() + pos_alt(),
    'patron': lambda: uc_kare() + pos_alt() + TAC,
    'personel': lambda: uc_kare() + '<circle cx="720" cy="720" r="188" fill="#fff"/><circle cx="720" cy="676" r="50" fill="#38BDF8"/>'
                                    '<path d="M634 806a86 86 0 0 1 172 0Z" fill="#38BDF8"/>',
}
PATRON_ZEMIN = ('#5A49DA', '#2B2180')

# ── Tema motifleri ──
def yildiz(cx, cy, R, renk):
    p = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        r = R if i % 2 == 0 else R * .42
        p.append(f'{cx + r * math.cos(a):.1f},{cy + r * math.sin(a):.1f}')
    return f'<polygon points="{" ".join(p)}" fill="{renk}"/>'

BAYRAK = ('<g transform="translate(470 430) rotate(-6)"><path d="M0 40 C120 0 240 80 380 40 C470 15 520 30 560 50 L560 420 '
          'C520 400 470 385 380 410 C240 450 120 370 0 410Z" fill="#E30A17"/><circle cx="215" cy="225" r="92" fill="#fff"/>'
          '<circle cx="242" cy="225" r="74" fill="#E30A17"/><polygon points="330,225 287,239 314,202 314,248 287,211" fill="#fff"/>'
          '<rect x="-26" y="20" width="22" height="700" rx="10" fill="#E8D7B0"/></g>')

SVG_MOTIF = {
    'yaz': '<g transform="translate(720 760)"><path d="M-82 -20 L0 230 L82 -20Z"/><circle cx="-44" cy="-56" r="70"/><circle cx="44" cy="-56" r="70"/>'
           '<circle cx="0" cy="-130" r="72"/></g><g transform="translate(860 200)"><circle r="70"/>'
           + ''.join(f'<rect x="-10" y="-140" width="20" height="44" rx="10" transform="rotate({i * 45})"/>' for i in range(8)) + '</g>',
    'kurulus': '<g transform="translate(730 800)"><rect x="-170" y="-40" width="340" height="170" rx="26"/><rect x="-120" y="-170" width="240" height="140" rx="22"/>'
               '<rect x="-12" y="-262" width="24" height="90" rx="8"/><path d="M0 -330 Q30 -290 0 -270 Q-30 -290 0 -330Z"/></g>',
    'kampanya': '<g transform="translate(740 760) rotate(-14)"><path d="M-200 -120 H120 L230 0 L120 120 H-200 Q-230 120 -230 90 V-90 Q-230 -120 -200 -120Z"/>'
                '<circle cx="130" cy="0" r="26" fill="#000"/></g>',
    'ogretmen': '<g transform="translate(760 770)"><path d="M0 -120 C-40 -170 -150 -150 -150 -30 C-150 90 -60 170 0 140 C60 170 150 90 150 -30 C150 -150 40 -170 0 -120Z"/>'
                '<path d="M0 -130 Q10 -200 70 -220 Q60 -160 0 -130Z"/></g><g transform="translate(560 900) rotate(-35)">'
                '<rect x="-30" y="-170" width="60" height="250" rx="10"/><path d="M-30 80 L0 150 L30 80Z"/></g>',
}

# anahtar: (zemin1, zemin2, motif) — motif: ('m', maske, renk, opaklık, x, y, w) | ('s', svg_anahtar, renk, opaklık) | ('svg', ham)
TEMALAR = {
    'yilbasi': ('#4B3BD6', '#1E1670', ('m', 'yilbasi', '#ffffff', .92, 470, 430, 640)),
    'ramazan': ('#262063', '#0F0C33', ('m', 'ramazan', '#F5C451', 1, 470, 420, 640)),
    'ramazan_bayrami': ('#13707F', '#123A86', ('m', 'ramazan', '#FFD98A', 1, 470, 420, 640)),
    'kurban': ('#228560', '#0E4630', ('m', 'kurban', '#06241A', 1, 430, 470, 680)),
    'nisan23': ('#F0212C', '#B10612', ('m', 'nisan23', '#FFD43B', 1, 460, 420, 640)),
    'mayis19': ('#F0212C', '#B10612', ('m', 'mayis19', '#5A0008', 1, 420, 360, 720)),
    'agustos30': ('#5E0A12', '#2A0408', ('svg', BAYRAK)),
    'ekim29': ('#F0212C', '#B10612', ('m', 'kasim10', '#4A0007', 1, 470, 340, 720)),
    'sevgililer': ('#F0567E', '#9A3BD8', ('m', 'sevgililer', '#ffffff', .95, 470, 460, 600)),
    'kadinlar8': ('#B4458F', '#5E2785', ('m', 'kadinlar8', '#FFD1E8', 1, 500, 420, 620)),
    'kahve1': ('#8A5530', '#3A2014', ('m', 'kahve1', '#F1D2AE', 1, 470, 470, 600)),
    'ogretmen24': ('#1F7A5A', '#124F63', ('s', 'ogretmen', '#FFE2A0', 1)),
    'yaz': ('#16A0DC', '#FF9F4A', ('s', 'yaz', '#FFF3D6', 1)),
    'kurulus': ('#6B4BE0', '#2E1F8F', ('s', 'kurulus', '#FFD98A', 1)),
    'kampanya': ('#FF7A1A', '#E0304C', ('s', 'kampanya', '#FFE2C2', 1)),
}
ESKI_AD = {'bayram': 'ramazan_bayrami', 'milli': 'ekim29'}

def zemin_svg(z1, z2):
    return (f'<defs><linearGradient id="z" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{z1}"/>'
            f'<stop offset="1" stop-color="{z2}"/></linearGradient></defs><rect width="1024" height="1024" fill="url(#z)"/>')

def motif_svg(m):
    if m[0] == 'm':
        _, ad, renk, op, x, y, w = m
        import base64
        veri = base64.b64encode(open(os.path.join(MASKE, ad + '.png'), 'rb').read()).decode()
        return (f'<mask id="mm" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024"><image xlink:href="data:image/png;base64,{veri}" x="{x}" y="{y}" width="{w}" height="{w}" preserveAspectRatio="xMidYMid meet"/></mask>'
                f'<rect width="1024" height="1024" fill="{renk}" opacity="{op}" mask="url(#mm)"/>')
    if m[0] == 's':
        _, ad, renk, op = m
        return f'<g fill="{renk}" opacity="{op}">{SVG_MOTIF[ad]}</g>'
    return m[1]

GOLGE = ('<filter id="g" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur in="SourceAlpha" stdDeviation="14"/>'
         '<feOffset dy="10" result="b"/><feFlood flood-color="#000" flood-opacity=".28"/><feComposite in2="b" operator="in"/>'
         '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>')

def logo_katman(uyg, tema):
    s = 'translate(450 450) scale(.84) translate(-512 -512)' if tema else 'translate(512 512) scale(.96) translate(-512 -512)'
    return f'<defs>{GOLGE}</defs><g filter="url(#g)"><g transform="{s}">{GLIF[uyg]()}</g></g>'

def svg(icerik, boy=1024):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{boy}" height="{boy}" '
            f'viewBox="0 0 1024 1024">{icerik}</svg>')

def cizdir(metin, cikti, boy):
    os.makedirs(os.path.dirname(cikti), exist_ok=True)
    with tempfile.NamedTemporaryFile('w', suffix='.svg', delete=False) as f:
        f.write(metin)
    subprocess.run(['rsvg-convert', '-w', str(boy), '-h', str(boy), '-o', cikti, f.name], check=True)
    os.unlink(f.name)

def katmanlar(uyg, tema):
    """(zemin, ön plan) — ön plan şeffaf zeminde logo (Android adaptive)."""
    if tema:
        z1, z2, m = TEMALAR[tema]
        return zemin_svg(z1, z2) + motif_svg(m), logo_katman(uyg, True)
    return zemin_svg(*PATRON_ZEMIN), logo_katman(uyg, False)

def ico_yaz(pngler, cikti):
    """PNG sıkıştırmalı ICO (Vista+/Win7 destekler): BMP katmanlara göre ~%85 küçük."""
    import struct
    veriler = [open(p, 'rb').read() for p in pngler]
    boylar = [struct.unpack('>II', v[16:24]) for v in veriler]
    bas = struct.pack('<HHH', 0, 1, len(veriler))
    ofs = 6 + 16 * len(veriler)
    dizin = b''
    for (w, h), v in zip(boylar, veriler):
        dizin += struct.pack('<BBBBHHII', w % 256, h % 256, 0, 0, 1, 32, len(v), ofs)
        ofs += len(v)
    open(cikti, 'wb').write(bas + dizin + b''.join(veriler))

def platformlar(kok, uyg, ad, zemin, on):
    tam = zemin + on
    res = os.path.join(kok, 'android/app/src/main/res')
    cizdir(svg(tam), os.path.join(kok, f'assets/simge/tema/{ad}.png'), 1024)
    gec = tempfile.mkdtemp()
    parca = []
    for b in (16, 24, 32, 48, 64, 128, 256):
        p = os.path.join(gec, f'{b}.png'); cizdir(svg(tam), p, b); parca.append(p)
    ico_yaz(parca, os.path.join(kok, f'assets/simge/tema/{ad}.ico'))
    if os.path.isdir(os.path.join(kok, 'ios/Runner/Assets.xcassets')):
        ios = os.path.join(kok, f'ios/Runner/Assets.xcassets/Simge-{ad}.appiconset')
        p = os.path.join(ios, 'simge.png')
        cizdir(svg(tam), p, 1024)
        subprocess.run(['convert', p, '-background', 'white', '-alpha', 'remove', '-alpha', 'off', p], check=True)
        json.dump({'images': [{'filename': 'simge.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}],
                   'info': {'author': 'xcode', 'version': 1}}, open(os.path.join(ios, 'Contents.json'), 'w'), indent=2)
    if os.path.isdir(os.path.join(kok, 'macos/Runner/Assets.xcassets')):
        mac = os.path.join(kok, f'macos/Runner/Assets.xcassets/Simge-{ad}.imageset')
        plaka = (f'<defs><clipPath id="k"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath></defs>'
                 f'<g clip-path="url(#k)"><g transform="translate(100 100) scale(.8046875)">{tam}</g></g>')
        cizdir(svg(plaka), os.path.join(mac, 'simge.png'), 1024)
        json.dump({'images': [{'filename': 'simge.png', 'idiom': 'universal'}], 'info': {'author': 'xcode', 'version': 1}},
                  open(os.path.join(mac, 'Contents.json'), 'w'), indent=2)
    if os.path.isdir(res):
        for y, k in {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}.items():
            kare_ = f'<defs><clipPath id="kk"><rect width="1024" height="1024" rx="180"/></clipPath></defs><g clip-path="url(#kk)">{tam}</g>'
            cizdir(svg(kare_), os.path.join(res, f'mipmap-{y}/ic_launcher_{ad}.png'), int(48 * k))
            b = int(108 * k)
            # Adaptive: 1024 tasarım 108dp tuvalin ortadaki 72dp'sine; zemin taşma payını gradyanla doldurur.
            cizdir(svg(f'<g transform="translate(170.67 170.67) scale(.6666)">{on}</g>'), os.path.join(res, f'drawable-{y}/ic_launcher_{ad}_on.png'), b)
            zg = zemin.replace('<rect width="1024" height="1024" fill="url(#z)"/>', '<rect x="-400" y="-400" width="1824" height="1824" fill="url(#z)"/>')
            cizdir(svg(f'<g transform="translate(170.67 170.67) scale(.6666)">{zg}</g>'), os.path.join(res, f'drawable-{y}/ic_launcher_{ad}_zemin.png'), b)
        os.makedirs(os.path.join(res, 'mipmap-anydpi-v26'), exist_ok=True)
        open(os.path.join(res, f'mipmap-anydpi-v26/ic_launcher_{ad}.xml'), 'w').write(
            '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            f'  <background android:drawable="@drawable/ic_launcher_{ad}_zemin"/>\n  <foreground android:drawable="@drawable/ic_launcher_{ad}_on"/>\n</adaptive-icon>\n')

def main():
    if len(sys.argv) < 3 or sys.argv[1] not in GLIF:
        sys.exit(__doc__)
    uyg, kok = sys.argv[1], os.path.abspath(sys.argv[2])
    if '--varsayilan' in sys.argv:
        assert uyg == 'patron', 'yalnız Patron varsayılan logosu değişti'
        zemin, on = katmanlar(uyg, None)
        cizdir(svg(zemin + on), os.path.join(kok, 'assets/simge/simge.png'), 1024)
        cizdir(svg(f'<g transform="translate(170.67 170.67) scale(.6666)">{on}</g>'), os.path.join(kok, 'assets/simge/on_plan.png'), 1024)
        cizdir(svg(zemin.replace('<rect width="1024" height="1024" fill="url(#z)"/>', '<rect width="1024" height="1024" fill="url(#z)"/>')), os.path.join(kok, 'assets/simge/zemin.png'), 1024)
        cizdir(svg(zemin + on), os.path.join(kok, 'assets/simge/logo.png'), 1024)
        print('varsayılan: tamam')
    for ad in list(TEMALAR) + list(ESKI_AD):
        zemin, on = katmanlar(uyg, ESKI_AD.get(ad, ad))
        platformlar(kok, uyg, ad, zemin, on)
        print('tamam:', uyg, ad)

if __name__ == '__main__':
    main()
