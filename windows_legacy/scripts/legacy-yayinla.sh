#!/bin/bash
# BamBumPOS Windows Legacy — sunucuda yayın (bambumpos.com/indir/pos-legacy/).
#
#   bash legacy-yayinla.sh <yayin_surumu> "<sürüm notu>"     ör. 1.2.53.1
#
# GitHub Release'ten (etiket pos-legacy-v<sürüm>) kurulum + taşınabilir paketi ve
# .sha256 dosyalarını indirir, SHA-256'yı doğrular, dosyaları sürümlü adla
# yerleştirir ve surum.json'ı EN SON yazar (doğrulanmamış dosya ilan edilmez).
# Ana kanal (/indir/pos/) ve onun surum.json'ı DEĞİŞMEZ.
set -euo pipefail
SURUM="${1:?sürüm gerekli (ör. 1.2.53.1)}"
NOT="${2:-}"
[[ "$SURUM" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "sürüm biçimi: 1.2.53.1"; exit 1; }
R=orginscorel/bambupos-native
ETIKET="pos-legacy-v$SURUM"
HEDEF=/home/bambumpos/public_html/indir/pos-legacy
SITE=https://bambumpos.com/indir/pos-legacy
TOKEN=$(cat /root/.config/bambumpos/github.token)
GECICI=$(mktemp -d)
trap 'rm -rf "${GECICI:?}"' EXIT

api() { curl -fsSL -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }
# Dosya indirme: TEK Accept başlığı (octet-stream). api()'nin JSON başlığıyla
# birlikte gönderilirse GitHub dosya yerine JSON döndürür.
indir() { curl -fsSL -H "Authorization: Bearer $TOKEN" -H "Accept: application/octet-stream" -o "$1" "$2"; }
api "https://api.github.com/repos/$R/releases/tags/$ETIKET" > "$GECICI/rel.json"
for ad in Windows-Legacy-x64-Setup.exe Windows-Legacy-x64-Portable.zip Windows-Legacy-x64-Setup.exe.sha256 Windows-Legacy-x64-Portable.zip.sha256; do
  id=$(python3 -c "import json,sys; print(next(a['id'] for a in json.load(open(sys.argv[1]))['assets'] if a['name']==sys.argv[2]))" "$GECICI/rel.json" "$ad")
  indir "$GECICI/$ad" "https://api.github.com/repos/$R/releases/assets/$id"
done
# Özet karşılaştırması elle: CI'nın .sha256 dosyasında satır sonu yok; eski
# coreutils `sha256sum -c` bunu biçimsiz sayıyor.
dogrula() { # <dosya> <beklenen>
  local g; g=$(sha256sum "$1" | cut -d' ' -f1)
  [[ "$g" == "$2" ]] || { echo "SHA-256 TUTMUYOR: $1 ($g != $2)"; exit 1; }
  echo "SHA-256 doğru: $(basename "$1")"
}
SHA_KUR=$(tr -d '\r\n' < "$GECICI/Windows-Legacy-x64-Setup.exe.sha256" | cut -d' ' -f1)
SHA_ZIP=$(tr -d '\r\n' < "$GECICI/Windows-Legacy-x64-Portable.zip.sha256" | cut -d' ' -f1)
[[ "$SHA_KUR" =~ ^[0-9a-f]{64}$ && "$SHA_ZIP" =~ ^[0-9a-f]{64}$ ]] || { echo "geçersiz .sha256"; exit 1; }
dogrula "$GECICI/Windows-Legacy-x64-Setup.exe" "$SHA_KUR"
dogrula "$GECICI/Windows-Legacy-x64-Portable.zip" "$SHA_ZIP"

mkdir -p "$HEDEF"
KUR="BamBumPOS-POS-$SURUM-Windows7-x64-Kurulum.exe"
ZIP="BamBumPOS-POS-$SURUM-Windows7-x64-Tasinabilir.zip"
\cp "$GECICI/Windows-Legacy-x64-Setup.exe" "$HEDEF/$KUR"
\cp "$GECICI/Windows-Legacy-x64-Portable.zip" "$HEDEF/$ZIP"
# Uygulama indirdiği dosyayı <adres>.sha256 ile doğrular.
printf '%s  %s\n' "$SHA_KUR" "$KUR" > "$HEDEF/$KUR.sha256"
printf '%s  %s\n' "$SHA_ZIP" "$ZIP" > "$HEDEF/$ZIP.sha256"
dogrula "$HEDEF/$KUR" "$SHA_KUR"
dogrula "$HEDEF/$ZIP" "$SHA_ZIP"

python3 - "$HEDEF/surum.json.yeni" "$SURUM" "$NOT" "$KUR" "$ZIP" "$SHA_KUR" "$SHA_ZIP" "$SITE" "$ETIKET" \
  "$(stat -c %s "$HEDEF/$KUR")" "$(stat -c %s "$HEDEF/$ZIP")" <<'PY'
import json, sys, datetime
out, surum, notu, kur, zp, sk, sz, site, etiket, bk, bz = sys.argv[1:]
json.dump({
    'surum': surum,
    'kanal': 'windows_legacy',
    'notlar': notu,
    'yayin_tarihi': datetime.date.today().isoformat(),
    'kaynak': f'https://github.com/orginscorel/bambupos-native/releases/tag/{etiket}',
    'indir': {'windows_legacy': f'{site}/{kur}'},
    'dosyalar': [
        {'anahtar': 'windows_legacy', 'platform': 'Windows 7 / 8.1 · kurulum', 'ad': kur, 'yol': f'/indir/pos-legacy/{kur}', 'boyut': int(bk), 'sha256': sk},
        {'anahtar': 'windows_legacy_zip', 'platform': 'Windows 7 / 8.1 · taşınabilir', 'ad': zp, 'yol': f'/indir/pos-legacy/{zp}', 'boyut': int(bz), 'sha256': sz},
    ],
}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
PY
\mv -f "$HEDEF/surum.json.yeni" "$HEDEF/surum.json"
chown -R bambumpos:bambumpos "$HEDEF"
echo "Yayında: $SITE/surum.json → $SURUM"
