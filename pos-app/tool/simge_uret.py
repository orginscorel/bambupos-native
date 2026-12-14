#!/usr/bin/env python3
"""ÖZEL GÜN SİMGELERİ (2026-12-14) — tek kaynaktan tüm platform varlıkları.

    python3 tool/simge_uret.py

Üretir (tema başına):
  assets/simge/tema/<tema>.png (1024, çalışma anı: macOS Dock / önizleme)
  assets/simge/tema/<tema>.ico (Windows pencere/görev çubuğu)
  ios/Runner/Assets.xcassets/Simge-<tema>.appiconset (alternatif iOS simgesi)
  android/app/src/main/res/{mipmap,drawable}-*/ic_launcher_<tema>*.png + anydpi-v26 xml
  macos/Runner/Assets.xcassets/Simge-<tema>.imageset (Dock simgesi)
Yeni tema eklemek: TEMALAR'a SVG süsleme ekle, sunucu takviminde aynı anahtarı kullan.
"""
import json, os, subprocess, tempfile

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOR = '#5443D2'

def glif(renk='#fff'):
    return (f'<g fill="none" stroke="{renk}" stroke-width="72" stroke-linecap="round" stroke-linejoin="round">'
            '<rect x="240" y="240" width="192" height="192" rx="48"/><rect x="592" y="240" width="192" height="192" rx="48"/>'
            '<rect x="240" y="592" width="192" height="192" rx="48"/><path d="M592 592h96"/><path d="M688 688v96"/><path d="M784 592v192"/></g>')

def hilal(cx, cy, r, renk, zemin):
    # Hilal: dolu daire − kaydırılmış zemin rengi daire; yanında beş köşeli yıldız.
    import math
    yildiz = []
    sx, sy, R, ri = cx + r * 1.05, cy, r * .42, r * .17
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = R if i % 2 == 0 else ri
        yildiz.append(f'{sx + rr * math.cos(a):.1f},{sy + rr * math.sin(a):.1f}')
    return (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{renk}"/>'
            f'<circle cx="{cx + r * .25:.1f}" cy="{cy}" r="{r * .8:.1f}" fill="{zemin}"/>'
            f'<polygon points="{" ".join(yildiz)}" fill="{renk}" transform="rotate(-18 {sx:.1f} {sy:.1f})"/>')

def kar(x, y, b, o=.55):
    k = f'<g stroke="#fff" stroke-width="{b*.16:.1f}" stroke-linecap="round" opacity="{o}">'
    for a in (0, 60, 120):
        k += f'<line x1="{x}" y1="{y-b}" x2="{x}" y2="{y+b}" transform="rotate({a} {x} {y})"/>'
    return k + '</g>'

# Her tema: (zemin SVG, ön plan SVG) — ön plan şeffaf zemin üzerinde (Android adaptive).
def tema_yilbasi():
    zemin = (f'<defs><linearGradient id="z" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6A55F0"/><stop offset="1" stop-color="#3A2CA8"/></linearGradient></defs>'
             '<rect width="1024" height="1024" fill="url(#z)"/>')
    on = (glif() +
          kar(118, 560, 34) + kar(910, 150, 30) + kar(900, 900, 38) + kar(120, 905, 26) + kar(520, 948, 22, .4) + kar(905, 520, 20, .4) +
          # Noel Baba şapkası sol üst karenin üstünde
          '<path d="M205 236 C 215 150, 270 78, 360 64 C 440 52, 515 80, 548 140 C 505 128, 478 150, 470 236 Z" fill="#E53935"/>'
          '<path d="M360 64 C 440 52, 515 80, 548 140" fill="none" stroke="#B71C1C" stroke-width="12" opacity=".45"/>'
          '<rect x="184" y="198" width="304" height="76" rx="38" fill="#fff"/>'
          '<circle cx="552" cy="146" r="42" fill="#fff"/>')
    return zemin, on

def tema_bayram():
    zemin = ('<defs><linearGradient id="z" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1F1A5C"/><stop offset="1" stop-color="#4B3CC4"/></linearGradient></defs>'
             '<rect width="1024" height="1024" fill="url(#z)"/>')
    on = (glif() + hilal(470, 112, 62, '#F5C451', '#211C62') +
          ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#F5C451" opacity="{o}"/>' for x, y, r, o in
                  [(120, 140, 9, .9), (905, 110, 7, .8), (930, 560, 8, .7), (95, 560, 6, .6), (150, 920, 7, .6), (880, 915, 9, .8), (515, 950, 6, .5)]))
    return zemin, on

def tema_milli():
    zemin = '<rect width="1024" height="1024" fill="#E30A17"/>'
    on = glif() + hilal(470, 112, 62, '#fff', '#E30A17')
    return zemin, on

TEMALAR = {'yilbasi': tema_yilbasi, 'bayram': tema_bayram, 'milli': tema_milli}

def svg(icerik, boy=1024, kutu='0 0 1024 1024'):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{boy}" height="{boy}" viewBox="{kutu}">{icerik}</svg>'

def cizdir(svg_metin, cikti, boy):
    os.makedirs(os.path.dirname(cikti), exist_ok=True)
    with tempfile.NamedTemporaryFile('w', suffix='.svg', delete=False) as f:
        f.write(svg_metin)
    subprocess.run(['rsvg-convert', '-w', str(boy), '-h', str(boy), '-o', cikti, f.name], check=True)
    os.unlink(f.name)

def main():
    yogunluk = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    res = os.path.join(KOK, 'android/app/src/main/res')
    for ad, f in TEMALAR.items():
        zemin, on = f()
        tam = zemin + on
        cizdir(svg(tam), os.path.join(KOK, f'assets/simge/tema/{ad}.png'), 1024)
        # Windows .ico
        gec = tempfile.mkdtemp()
        parcalar = []
        for b in (16, 24, 32, 48, 64, 128, 256):
            p = os.path.join(gec, f'{b}.png'); cizdir(svg(tam), p, b); parcalar.append(p)
        subprocess.run(['convert', *parcalar, os.path.join(KOK, f'assets/simge/tema/{ad}.ico')], check=True)
        # iOS alternatif simge (tek boy 1024, Xcode 14+)
        ios = os.path.join(KOK, f'ios/Runner/Assets.xcassets/Simge-{ad}.appiconset')
        cizdir(svg(tam), os.path.join(ios, 'simge.png'), 1024)
        subprocess.run(['convert', os.path.join(ios, 'simge.png'), '-background', 'white', '-alpha', 'remove', '-alpha', 'off', os.path.join(ios, 'simge.png')], check=True)
        json.dump({'images': [{'filename': 'simge.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}], 'info': {'author': 'xcode', 'version': 1}},
                  open(os.path.join(ios, 'Contents.json'), 'w'), indent=2)
        # macOS Dock: yuvarlak köşeli plaka (%80) + gölge payı
        mac = os.path.join(KOK, f'macos/Runner/Assets.xcassets/Simge-{ad}.imageset')
        plaka = (f'<defs><clipPath id="k"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath></defs>'
                 f'<g clip-path="url(#k)"><g transform="translate(100 100) scale(.8046875)">{tam}</g></g>')
        cizdir(svg(plaka), os.path.join(mac, 'simge.png'), 1024)
        json.dump({'images': [{'filename': 'simge.png', 'idiom': 'universal'}], 'info': {'author': 'xcode', 'version': 1}},
                  open(os.path.join(mac, 'Contents.json'), 'w'), indent=2)
        # Android: eski tip (yuvarlak kare) + adaptive (zemin + ön plan, 108dp; içerik 72dp)
        for y, k in yogunluk.items():
            kare = (f'<defs><clipPath id="k"><rect x="0" y="0" width="1024" height="1024" rx="180"/></clipPath></defs><g clip-path="url(#k)">{tam}</g>')
            cizdir(svg(kare), os.path.join(res, f'mipmap-{y}/ic_launcher_{ad}.png'), int(48 * k))
            buyuk = int(108 * k)
            on_svg = f'<g transform="translate(170.67 170.67) scale(.6666)">{on}</g>'
            cizdir(svg(on_svg), os.path.join(res, f'drawable-{y}/ic_launcher_{ad}_on.png'), buyuk)
            cizdir(svg(zemin), os.path.join(res, f'drawable-{y}/ic_launcher_{ad}_zemin.png'), buyuk)
        os.makedirs(os.path.join(res, 'mipmap-anydpi-v26'), exist_ok=True)
        open(os.path.join(res, f'mipmap-anydpi-v26/ic_launcher_{ad}.xml'), 'w').write(
            '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            f'  <background android:drawable="@drawable/ic_launcher_{ad}_zemin"/>\n  <foreground android:drawable="@drawable/ic_launcher_{ad}_on"/>\n</adaptive-icon>\n')
        print('tamam:', ad)

if __name__ == '__main__':
    main()
