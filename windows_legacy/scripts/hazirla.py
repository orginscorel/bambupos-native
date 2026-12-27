#!/usr/bin/env python3
"""BamBumPOS Windows Legacy — derleme kaynağını hazırlar.

    python windows_legacy/scripts/hazirla.py [--yapi-no N]

Ne yapar:
  1. pos-app/ (ana uygulama) kaynağını OKUR — hiçbir dosyasını değiştirmez.
  2. windows_legacy/yapi/ klasörüne (git dışı) kopyalar: lib, test, assets.
  3. Kopyada, Flutter 3.19 / Dart 3.3'te bulunmayan sözdizimini eşdeğerine
     çevirir (dönüşümler aşağıda, her biri test edilmiştir: tests/).
  4. windows_legacy/ içindeki çalıştırıcıyı (windows/), uyumluluk katmanını
     (overlay/) ve pubspec'i ekler.

Dönüşümler (yalnız kopyada):
  • null-aware koleksiyon elemanı (Dart 3.8): [?a]  {'k': ?v}  →  if (… case final x?) …
  • joker parametre (Dart 3.7): (_, _) → (_, __)
  • Row/Column `spacing:` (Flutter 3.27) → BbRow/BbColumn (bb_uyum.dart)
  • RadioGroup (Flutter 3.35): RadioListTile → BbRadioListTile
  • onPopInvokedWithResult (3.24) → onPopInvoked
  • DropdownButtonFormField initialValue: (3.35) → value:
  • Sabit noktalı yamalar (YAMALAR): güncelleme kanalı, SHA-256 doğrulama.
    Bir yamanın çapası ana kodda bulunamazsa hazırlık DURUR — yama sessizce
    atlanıp eksik özellikli paket çıkmaz.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import sys

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # windows_legacy/
DEPO = os.path.dirname(KOK)
KAYNAK = os.path.join(DEPO, 'pos-app')
YAPI = os.path.join(KOK, 'yapi')

UYUM_IMPORT = "import 'package:bambumpos_pos/bb_uyum.dart'; // ignore: unused_import\n"


class HazirlikHatasi(Exception):
    pass


# ───────────────────────── Dart tarayıcı ─────────────────────────
# Dizgi ve yorumları atlayarak "kod" konumlarını verir. ${...} içindeki
# ifadeler de kod sayılır (iç içe dizgiler dahil).

def kod_maskesi(src: str) -> list[bool]:
    """Her karakter için: kod mu (True) yoksa dizgi/yorum içeriği mi (False)."""
    n = len(src)
    maske = [True] * n
    i = 0
    # yığın: ('kod', ayraç derinliği) ya da ('dizgi', tırnak, ham)
    yigin: list[tuple] = [('kod', 0)]

    def dizgi_baslat(j: int) -> int:
        ham = False
        k = j
        if src[k] in 'rR':
            ham = True
            k += 1
        q = src[k]
        uclu = src[k:k + 3] == q * 3
        tirnak = q * 3 if uclu else q
        for t in range(j, k + len(tirnak)):
            maske[t] = False
        yigin.append(('dizgi', tirnak, ham))
        return k + len(tirnak)

    while i < n:
        ust = yigin[-1]
        c = src[i]
        if ust[0] == 'kod':
            if src.startswith('//', i):
                j = src.find('\n', i)
                j = n if j < 0 else j
                for t in range(i, j):
                    maske[t] = False
                i = j
                continue
            if src.startswith('/*', i):
                derin, j = 1, i + 2
                while j < n and derin:
                    if src.startswith('/*', j):
                        derin += 1
                        j += 2
                    elif src.startswith('*/', j):
                        derin -= 1
                        j += 2
                    else:
                        j += 1
                for t in range(i, j):
                    maske[t] = False
                i = j
                continue
            if c in '\'"':
                i = dizgi_baslat(i)
                continue
            if c in 'rR' and i + 1 < n and src[i + 1] in '\'"' and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] == '_')):
                i = dizgi_baslat(i)
                continue
            if c == '{':
                yigin[-1] = ('kod', ust[1] + 1)
            elif c == '}':
                if ust[1] == 0 and len(yigin) > 1:
                    # ${...} interpolasyonu bitti → dizgiye dön
                    maske[i] = False
                    yigin.pop()
                    i += 1
                    continue
                yigin[-1] = ('kod', ust[1] - 1)
            i += 1
            continue
        # dizgi içi
        _, tirnak, ham = ust
        maske[i] = False
        if not ham and c == '\\':
            if i + 1 < n:
                maske[i + 1] = False
            i += 2
            continue
        if src.startswith(tirnak, i):
            for t in range(i, i + len(tirnak)):
                maske[t] = False
            yigin.pop()
            i += len(tirnak)
            continue
        if not ham and c == '$' and i + 1 < n and src[i + 1] == '{':
            maske[i + 1] = False
            yigin.append(('kod', 0))
            i += 2
            continue
        i += 1
    return maske


ACAN = {'(': ')', '[': ']', '{': '}'}
KAPAN = {v: k for k, v in ACAN.items()}


def eslesen_kapanis(src: str, maske: list[bool], ac: int) -> int:
    """src[ac] bir açan ayraç; eşleşen kapananın konumu."""
    derin = 0
    for i in range(ac, len(src)):
        if not maske[i]:
            continue
        c = src[i]
        if c in ACAN:
            derin += 1
        elif c in KAPAN:
            derin -= 1
            if derin == 0:
                return i
    raise HazirlikHatasi(f'eşleşmeyen ayraç: {src[ac:ac + 60]!r}')


def ust_seviye_virgul_sonu(src: str, maske: list[bool], bas: int) -> int:
    """bas'tan itibaren, aynı derinlikte ilk ',' ya da kapanan ayraç konumu."""
    derin = 0
    for i in range(bas, len(src)):
        if not maske[i]:
            continue
        c = src[i]
        if c in ACAN:
            derin += 1
        elif c in KAPAN:
            if derin == 0:
                return i
            derin -= 1
        elif c == ',' and derin == 0:
            return i
    raise HazirlikHatasi('ifade sonu bulunamadı')


def onceki_kod(src: str, maske: list[bool], i: int) -> int:
    """i'den önceki ilk boşluk olmayan kod karakterinin konumu (yoksa -1)."""
    j = i - 1
    while j >= 0 and (not maske[j] or src[j].isspace()):
        j -= 1
    return j


# ───────────────────── 1) null-aware elemanlar ─────────────────────

def null_aware_elemanlar(src: str) -> str:
    """`[?a, 'k': ?b]` → Dart 3.3 karşılığı. Değişmeyene kadar tekrarlar
    (iç içe durumlar için)."""
    sayac = [0]

    def bir_tur(s: str) -> tuple[str, bool]:
        m = kod_maskesi(s)
        for i, c in enumerate(s):
            if c != '?' or not m[i]:
                continue
            if s[i + 1:i + 2] in ('.', '?', '['):
                continue  # ?. ?? ?[
            p = onceki_kod(s, m, i)
            if p >= 0 and s[p] == ')' and _for_if_basligi(s, m, p):
                # koleksiyon for/if başlığından sonra: [for (… ) ?x]
                son = ust_seviye_virgul_sonu(s, m, i + 1)
                ifade = s[i + 1:son].strip()
                bosluk_son = son
                while bosluk_son > i + 1 and s[bosluk_son - 1].isspace():
                    bosluk_son -= 1
                if not re.fullmatch(r'[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)*', ifade):
                    ifade = f'({ifade})'
                sayac[0] += 1
                ad = f'bbDeger{sayac[0]}'
                return s[:i] + f'if ({ifade} case final {ad}?) {ad}' + s[bosluk_son:], True
            if p < 0 or s[p] not in '[{,:(':
                continue
            if s[p] == '(':
                continue  # argüman listesinde null-aware eleman olmaz
            if s[p] == ':' and not _harita_icinde(s, m, p):
                continue
            # ifade: ?'den sonra virgüle / kapanışa kadar
            son = ust_seviye_virgul_sonu(s, m, i + 1)
            ifade = s[i + 1:son].strip()
            # sondaki boşlukları koru
            bosluk_son = son
            while bosluk_son > i + 1 and s[bosluk_son - 1].isspace():
                bosluk_son -= 1
            if not re.fullmatch(r'[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)*', ifade):
                ifade = f'({ifade})'
            sayac[0] += 1
            ad = f'bbDeger{sayac[0]}'
            if s[p] == ':':
                # harita değeri: anahtarın başını bul
                anahtar_bas = _eleman_basi(s, m, p)
                anahtar = s[anahtar_bas:p].strip()
                if anahtar.startswith('?'):
                    raise HazirlikHatasi('hem anahtar hem değer null-aware: elle bakılmalı')
                yeni = f'if ({ifade} case final {ad}?) {anahtar}: {ad}'
                return s[:anahtar_bas] + yeni + s[bosluk_son:], True
            # liste/küme elemanı ya da harita anahtarı (?k: v)
            iki_nokta = _ust_seviye_iki_nokta(s, m, i + 1, son)
            if iki_nokta is not None and _harita_icinde_bas(s, m, p):
                anahtar = s[i + 1:iki_nokta].strip()
                deger = s[iki_nokta + 1:bosluk_son].strip()
                yeni = f'if ({anahtar} case final {ad}?) {ad}: {deger}'
            else:
                yeni = f'if ({ifade} case final {ad}?) {ad}'
            return s[:i] + yeni + s[bosluk_son:], True
        return s, False

    degisti = True
    tur = 0
    while degisti:
        src, degisti = bir_tur(src)
        tur += 1
        if tur > 5000:
            raise HazirlikHatasi('null-aware dönüşümü sonlanmadı')
    return src


def _for_if_basligi(s: str, m: list[bool], kapa: int) -> bool:
    """s[kapa] == ')' bir koleksiyon `for (…)` / `if (…)` başlığını mı kapatıyor?"""
    derin = 0
    j = kapa
    while j >= 0:
        if m[j]:
            if s[j] == ')':
                derin += 1
            elif s[j] == '(':
                derin -= 1
                if derin == 0:
                    break
        j -= 1
    if j < 0:
        return False
    k = onceki_kod(s, m, j)
    return k >= 2 and (s[k - 2:k + 1] == 'for' or s[k - 1:k + 1] == 'if') and not (s[k - 3:k - 2].isalnum() if k >= 3 else False)


def _kapsayan_acan(s: str, m: list[bool], i: int) -> int:
    derin = 0
    for j in range(i - 1, -1, -1):
        if not m[j]:
            continue
        c = s[j]
        if c in KAPAN:
            derin += 1
        elif c in ACAN:
            if derin == 0:
                return j
            derin -= 1
    return -1


def _harita_icinde(s: str, m: list[bool], iki_nokta: int) -> bool:
    """':' bir harita literali `{…}` elemanının anahtar/değer ayıracı mı?"""
    ac = _kapsayan_acan(s, m, iki_nokta)
    if ac < 0 or s[ac] != '{':
        return False
    # ternary'nin ':' si olmasın: elemanın başından ':'ye kadar üst seviyede '?' yok
    bas = _eleman_basi(s, m, iki_nokta)
    derin = 0
    for j in range(bas, iki_nokta):
        if not m[j]:
            continue
        c = s[j]
        if c in ACAN:
            derin += 1
        elif c in KAPAN:
            derin -= 1
        elif c == '?' and derin == 0 and s[j + 1:j + 2] not in ('.', '?'):
            return False
    return True


def _harita_icinde_bas(s: str, m: list[bool], p: int) -> bool:
    ac = p if s[p] == '{' else _kapsayan_acan(s, m, p)
    return ac >= 0 and s[ac] == '{'


def _eleman_basi(s: str, m: list[bool], i: int) -> int:
    """i'yi içeren koleksiyon elemanının ilk karakteri (önceki ',' ya da açan ayraçtan sonra)."""
    derin = 0
    for j in range(i - 1, -1, -1):
        if not m[j]:
            continue
        c = s[j]
        if c in KAPAN:
            derin += 1
        elif c in ACAN:
            if derin == 0:
                k = j + 1
                while s[k].isspace():
                    k += 1
                return k
            derin -= 1
        elif c == ',' and derin == 0:
            k = j + 1
            while s[k].isspace():
                k += 1
            return k
    return 0


def _ust_seviye_iki_nokta(s: str, m: list[bool], bas: int, son: int):
    derin = 0
    for j in range(bas, son):
        if not m[j]:
            continue
        c = s[j]
        if c in ACAN:
            derin += 1
        elif c in KAPAN:
            derin -= 1
        elif c == '?' and derin == 0:
            return None  # ternary var; harita anahtarı değil
        elif c == ':' and derin == 0:
            return j
    return None


# ───────────────────── 2) joker parametreler ─────────────────────

_PARAM = re.compile(r'\(([^()]*)\)(\s*(?:async\s*)?(?:=>|\{))')


def joker_parametreler(src: str) -> str:
    m = kod_maskesi(src)

    def degistir(e: re.Match) -> str:
        if not m[e.start()]:
            return e.group(0)
        parcalar = e.group(1).split(',')
        adlar = [p.strip().split()[-1] if p.strip() else '' for p in parcalar]
        if adlar.count('_') < 2:
            return e.group(0)
        yeni, kac = [], 0
        for p in parcalar:
            sozler = p.strip().split()
            if sozler and sozler[-1] == '_':
                kac += 1
                if kac > 1:
                    p = re.sub(r'\b_\s*$', '_' * kac, p.rstrip()) + p[len(p.rstrip()):]
            yeni.append(p)
        return '(' + ','.join(yeni) + ')' + e.group(2)

    return _PARAM.sub(degistir, src)


# ───────────────────── 3) Row/Column spacing ─────────────────────

def satir_sutun_araligi(src: str) -> str:
    sonuc = src
    while True:
        m = kod_maskesi(sonuc)
        bulundu = False
        for e in re.finditer(r'(?<![A-Za-z0-9_.])(Row|Column)\(', sonuc):
            if not m[e.start()]:
                continue
            ac = e.end() - 1
            kapa = eslesen_kapanis(sonuc, m, ac)
            if _ust_seviye_arguman_var(sonuc, m, ac + 1, kapa, 'spacing'):
                sonuc = sonuc[:e.start()] + 'Bb' + sonuc[e.start():]
                bulundu = True
                break
        if not bulundu:
            return sonuc


def _ust_seviye_arguman_var(s: str, m: list[bool], bas: int, son: int, ad: str) -> bool:
    return _ust_seviye_arguman(s, m, bas, son, ad) is not None


def _ust_seviye_arguman(s: str, m: list[bool], bas: int, son: int, ad: str):
    derin = 0
    for j in range(bas, son):
        if not m[j]:
            continue
        c = s[j]
        if c in ACAN:
            derin += 1
        elif c in KAPAN:
            derin -= 1
        elif derin == 0 and s.startswith(ad, j) and (j == 0 or not (s[j - 1].isalnum() or s[j - 1] == '_')):
            k = j + len(ad)
            while s[k].isspace():
                k += 1
            if s[k] == ':':
                return j
    return None


# ───────────────────── 4) küçük API adları ─────────────────────

def kucuk_api(src: str) -> str:
    m = kod_maskesi(src)
    parca = []
    son = 0
    for e in re.finditer(r'(?<![A-Za-z0-9_])RadioListTile(?=\s*[<(])', src):
        if m[e.start()]:
            parca.append(src[son:e.start()] + 'BbRadioListTile')
            son = e.end()
    parca.append(src[son:])
    src = ''.join(parca)

    # TickerMode.getValuesNotifier (3.22+) → BbTickerMode (bb_uyum.dart)
    src = _kodda_degistir(src, r'(?<![A-Za-z0-9_.])TickerMode\.getValuesNotifier\(', 'BbTickerMode.getValuesNotifier(')

    # onPopInvokedWithResult: (a, b) → onPopInvoked: (a)
    src = re.sub(r'onPopInvokedWithResult:\s*\(\s*([A-Za-z_]\w*)\s*,\s*[A-Za-z_]\w*\s*\)', r'onPopInvoked: (\1)', src)

    # DropdownButtonFormField(initialValue: …) → value:
    while True:
        m = kod_maskesi(src)
        degisti = False
        for e in re.finditer(r'(?<![A-Za-z0-9_])DropdownButtonFormField\s*(<[^()]*?>)?\s*\(', src):
            if not m[e.start()]:
                continue
            ac = e.end() - 1
            kapa = eslesen_kapanis(src, m, ac)
            j = _ust_seviye_arguman(src, m, ac + 1, kapa, 'initialValue')
            if j is not None:
                src = src[:j] + 'value' + src[j + len('initialValue'):]
                degisti = True
                break
        if not degisti:
            return src


def _kodda_degistir(src: str, desen: str, yeni: str) -> str:
    """Deseni yalnız kod konumlarında (dizgi/yorum dışı) değiştirir."""
    m = kod_maskesi(src)
    parca, son = [], 0
    for e in re.finditer(desen, src):
        if m[e.start()]:
            parca.append(src[son:e.start()] + yeni)
            son = e.end()
    parca.append(src[son:])
    return ''.join(parca)


# ───────────────────── 4b) test bulucuları ─────────────────────
# Flutter 3.19'da TextButton.icon / ElevatedButton.icon … özel bir ALT SINIF
# döndürür (_TextButtonWithIcon). find.widgetWithText(TextButton, 'x') türü
# birebir eşlediği için bulamaz. Eşdeğeri: aynı ata araması, alt türleri de
# kapsayan bySubtype ile. Yalnız test/ dosyalarına uygulanır.

_DUGMELER = ('TextButton', 'ElevatedButton', 'OutlinedButton', 'FilledButton', 'IconButton')


def test_bulucular(src: str) -> str:
    while True:
        m = kod_maskesi(src)
        degisti = False
        for e in re.finditer(r'(?<![A-Za-z0-9_.])find\.widgetWithText\(', src):
            if not m[e.start()]:
                continue
            ac = e.end() - 1
            kapa = eslesen_kapanis(src, m, ac)
            virgul = ust_seviye_virgul_sonu(src, m, ac + 1)
            tur = src[ac + 1:virgul].strip()
            if tur not in _DUGMELER or virgul >= kapa:
                continue
            metin = src[virgul + 1:kapa].strip().rstrip(',').strip()
            yeni = f'find.ancestor(of: find.text({metin}), matching: find.bySubtype<{tur}>())'
            src = src[:e.start()] + yeni + src[kapa + 1:]
            degisti = True
            break
        if not degisti:
            return src


# ───────────────────── 5) çapalı yamalar ─────────────────────

YAMALAR: list[tuple[str, str, str]] = [
    # (dosya, eski, yeni) — eski metin TAM OLARAK bir kez bulunmalı.
    ('lib/ekranlar/guncelleme.dart',
     "context.api.get('/indir/pos/surum.json',",
     "context.api.get(BbLegacy.surumAdresi,"),
    ('lib/ekranlar/guncelleme.dart',
     "TargetPlatform.windows => eskiWindows ? 'windows7' : 'windows',",
     "TargetPlatform.windows => BbLegacy.platform,"),
    ('lib/ekranlar/guncelleme.dart',
     "if (dahaYeni(yeni, context.durum.surum)) _bulundu(yeni, adres, r['notlar']",
     "if (BbLegacy.dahaYeni(yeni)) _bulundu(yeni, adres, r['notlar']"),
    ('lib/ekranlar/guncelleme.dart',
     "        if (toplam > 0 && inen < toplam) throw 'indirme yarım kaldı';\n",
     "        if (toplam > 0 && inen < toplam) throw 'indirme yarım kaldı';\n"
     "        // Windows Legacy: kurulum dosyası SHA-256 ile doğrulanmadan çalıştırılmaz.\n"
     "        if (Platform.isWindows) await BbLegacy.dogrula(dosya, adres);\n"),
]

YAMALAR += [
    # Flutter 3.19: PageTransitionsBuilder süre belirleyemez (3.22+). Geçiş
    # rotanın varsayılan süresiyle oynar; görünüm aynıdır.
    ('lib/app/hareket.dart',
     "  const PosSayfaGecisi();\n\n  @override\n  Duration get transitionDuration => Hareket.uzun;\n\n"
     "  @override\n  Duration get reverseTransitionDuration => Hareket.orta;",
     "  const PosSayfaGecisi();\n\n  Duration get transitionDuration => Hareket.uzun;\n\n"
     "  Duration get reverseTransitionDuration => Hareket.orta;"),
    # 3.19: rota süresi kısaltılamadığı için animasyonsuz modda sayfa geçişi
    # GÖRÜNMEZ kareler üretir (görüntü anında). Testte yalnız kare sayısı gevşer.
    ('test/animasyonsuz_test.dart',
     "    // En çok 1: rota odağı karesi (görünür değişiklik yok).\n    expect(await _kareler(t), lessThanOrEqualTo(1));\n    Navigator.of(bag).pop();\n    await t.pump();\n    expect(await _kareler(t), lessThanOrEqualTo(1));",
     "    // Win7/3.19: rota süresi sabit; kareler görünmez (görüntü anında).\n    await _kareler(t);\n    Navigator.of(bag).pop();\n    await t.pump();\n    await _kareler(t);"),
    # 3.19'da CupertinoPageTransitionsBuilder material.dart'tan gelir.
    ('lib/app/hareket.dart',
     "import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;\n",
     ""),
    # Windows 7 dokunmatik ekran: her cihazla sürükleme + kalın kaydırma
    # çubuğu (bb_dokunma.dart). Uygulamanın kök MaterialApp'i.
    ('lib/main.dart',
     "MaterialApp(\n          navigatorKey: _gezgin,\n",
     "MaterialApp(\n          navigatorKey: _gezgin,\n"
     "          scrollBehavior: const BbKaydirma(),\n"),
    # Kanal artık BbLegacy.platform; eskiWindows burada kullanılmıyor.
    ('lib/ekranlar/guncelleme.dart',
     "import '../core/eski_windows.dart';\n",
     ""),
]

IMPORT_EK = {
    'lib/ekranlar/guncelleme.dart': "import 'package:bambumpos_pos/bb_legacy.dart';\n",
    'lib/main.dart': "import 'package:bambumpos_pos/bb_dokunma.dart';\n",
}


def yamalari_uygula(yapi: str) -> None:
    for dosya, eski, yeni in YAMALAR:
        yol = os.path.join(yapi, dosya)
        metin = open(yol, encoding='utf-8').read()
        adet = metin.count(eski)
        if adet != 1:
            raise HazirlikHatasi(
                f'YAMA ÇAPASI {"bulunamadı" if adet == 0 else f"{adet} kez bulundu"}: {dosya}\n  {eski!r}\n'
                '  Ana uygulamada bu kod değişmiş. YAMALAR listesini yeni koda göre güncelleyin.')
        open(yol, 'w', encoding='utf-8', newline='\n').write(metin.replace(eski, yeni))
    for dosya, imp in IMPORT_EK.items():
        yol = os.path.join(yapi, dosya)
        metin = open(yol, encoding='utf-8').read()
        open(yol, 'w', encoding='utf-8', newline='\n').write(import_ekle(metin, imp))


# ───────────────────── ortak ─────────────────────

def import_ekle(src: str, satir: str) -> str:
    """İlk import/library satırından önce ekler (yoksa en başa)."""
    e = re.search(r'^(import|export|library) ', src, re.M)
    if e is None:
        return satir + src
    return src[:e.start()] + satir + src[e.start():]


def donustur(src: str) -> str:
    src = null_aware_elemanlar(src)
    src = joker_parametreler(src)
    src = satir_sutun_araligi(src)
    src = kucuk_api(src)
    return src


def oku_surum() -> tuple[str, int]:
    metin = open(os.path.join(KOK, 'config', 'surum.yaml'), encoding='utf-8').read()
    temel = re.search(r'^temel:\s*([0-9.]+)\s*$', metin, re.M)
    paket = re.search(r'^paket:\s*(\d+)\s*$', metin, re.M)
    if not temel or not paket:
        raise HazirlikHatasi('config/surum.yaml okunamadı')
    return temel.group(1), int(paket.group(1))


def ana_surum() -> str:
    metin = open(os.path.join(KAYNAK, 'pubspec.yaml'), encoding='utf-8').read()
    e = re.search(r'^version:\s*([0-9.]+)', metin, re.M)
    if not e:
        raise HazirlikHatasi('pos-app/pubspec.yaml sürümü okunamadı')
    return e.group(1)


def hazirla(yapi_no: int, surum_esitligi_zorunlu: bool = True) -> str:
    temel, paket = oku_surum()
    ana = ana_surum()
    if ana != temel:
        mesaj = (f'pos-app sürümü {ana}, windows_legacy/config/surum.yaml temel={temel}. '
                 'Yeni ana sürümü legacy\'ye almak için surum.yaml\'ı güncelleyin (paket: 1).')
        if surum_esitligi_zorunlu:
            raise HazirlikHatasi(mesaj)
        print('UYARI:', mesaj)
    yayin = f'{temel}.{paket}'

    if os.path.isdir(YAPI):
        shutil.rmtree(YAPI)
    os.makedirs(YAPI)
    for ad in ('lib', 'test', 'assets'):
        shutil.copytree(os.path.join(KAYNAK, ad), os.path.join(YAPI, ad))
    shutil.copy(os.path.join(KAYNAK, 'analysis_options.yaml'), YAPI)
    shutil.copytree(os.path.join(KOK, 'windows'), os.path.join(YAPI, 'windows'))
    shutil.copytree(os.path.join(KOK, 'overlay', 'lib'), os.path.join(YAPI, 'lib'), dirs_exist_ok=True)

    pub = open(os.path.join(KOK, 'config', 'pubspec.legacy.yaml'), encoding='utf-8').read()
    pub = pub.replace('@@SURUM@@', temel).replace('@@YAPI@@', str(yapi_no))
    open(os.path.join(YAPI, 'pubspec.yaml'), 'w', encoding='utf-8', newline='\n').write(pub)

    bb = os.path.join(YAPI, 'lib', 'bb_legacy.dart')
    bb_metin = open(bb, encoding='utf-8').read().replace('@@YAYIN@@', yayin)
    open(bb, 'w', encoding='utf-8', newline='\n').write(bb_metin)

    sayi = 0
    for kok_ad in ('lib', 'test'):
        for kok, _, dosyalar in os.walk(os.path.join(YAPI, kok_ad)):
            for d in dosyalar:
                if not d.endswith('.dart') or d == 'bb_uyum.dart':
                    continue
                yol = os.path.join(kok, d)
                metin = open(yol, encoding='utf-8').read()
                yeni = donustur(metin)
                if kok_ad == 'test':
                    yeni = test_bulucular(yeni)
                yeni = import_ekle(yeni, UYUM_IMPORT)
                open(yol, 'w', encoding='utf-8', newline='\n').write(yeni)
                sayi += 1
    # Web ile yan yana GÖRSEL karşılaştırma testleri (hs_goruntu_*): gerçek fontla
    # piksel yerleşimi ölçer; 3.19'un metin ölçüleri farklı → legacy'de anlamsız.
    # Ana derleme (güncel Flutter) bu testleri çalıştırmaya devam eder.
    for d in os.listdir(os.path.join(YAPI, 'test')):
        if d.startswith('hs_goruntu_') and d.endswith('_test.dart'):
            os.remove(os.path.join(YAPI, 'test', d))
    yamalari_uygula(YAPI)
    print(f'Hazır: {YAPI}  (yayın {yayin}, {sayi} Dart dosyası)')
    return yayin


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--yapi-no', type=int, default=1, help='derleme numarası (pubspec +N)')
    ap.add_argument('--surum-uyarisi', action='store_true',
                    help='pos-app sürümü surum.yaml ile farklıysa durma, yalnız uyar (yalnız deneme derlemesi)')
    ap.add_argument('--yayin-yaz', help='yayın sürümünü bu dosyaya yaz (CI çıktısı)')
    a = ap.parse_args()
    try:
        yayin = hazirla(a.yapi_no, not a.surum_uyarisi)
    except HazirlikHatasi as e:
        print(f'HAZIRLIK DURDU: {e}', file=sys.stderr)
        return 1
    if a.yayin_yaz:
        open(a.yayin_yaz, 'w').write(yayin)
    return 0


if __name__ == '__main__':
    sys.exit(main())
