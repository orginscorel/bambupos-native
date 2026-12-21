#!/usr/bin/env bash
# Google Play paketi (.aab) denetimi — CI'da AAB derlendikten sonra çalışır.
#   bash tool/play-denetle.sh <paket.aab>
# 1) İmza: kalıcı BamBumPOS anahtarı (SHA-256 14:68:D0…1C:DD) olmalı — bu anahtar
#    Play uygulama imzalama anahtarı olur; siteden kurulan APK'larla aynıdır.
# 2) Birleşik manifest: uygulama içi APK kurulum izni/bileşeni OLMAMALI.
# Biri tutmazsa çıkış 1 (paket yüklenmez).
set -euo pipefail
AAB="$1"
BEKLENEN="14:68:D0:06:4A:CD:33:6C:0C:7A:DC:E6:B1:F8:C1:9C:25:03:41:57:82:A5:B1:4F:69:63:50:3A:A5:8E:1C:DD"
hata=0

echo "── İmza"
if [ -f android/key.properties ]; then
  GERCEK=$(keytool -printcert -jarfile "$AAB" | awk '/SHA256:/{print $2; exit}')
  if [ "$GERCEK" = "$BEKLENEN" ]; then echo "tamam: $GERCEK"; else echo "::error::AAB imzası kalıcı anahtar değil: ${GERCEK:-yok}"; hata=1; fi
else
  echo "::warning::key.properties yok — AAB debug imzalı, Play'e YÜKLENMEZ"
fi

echo "── Manifest"
BT="$RUNNER_TEMP/bundletool.jar"
M="$RUNNER_TEMP/aab-manifest.xml"
if curl -sfL -o "$BT" https://github.com/google/bundletool/releases/download/1.18.1/bundletool-all-1.18.1.jar \
   && java -jar "$BT" dump manifest --bundle "$AAB" > "$M" 2>/dev/null; then
  grep -oE 'android:(versionCode|versionName|minSdkVersion|targetSdkVersion)="[^"]*"' "$M" | sort -u
  grep -oE 'uses-permission[^>]*android:name="[^"]*"' "$M" | sed 's/.*android:name=//' | sort -u
else
  # bundletool yoksa: protobuf manifestinde dizgiler düz UTF-8 durur.
  unzip -p "$AAB" base/manifest/AndroidManifest.xml > "$M"
  grep -aoE 'android\.permission\.[A-Z_]+' "$M" | sort -u
fi
for yasak in android.permission.REQUEST_INSTALL_PACKAGES android.permission.INSTALL_PACKAGES sk.fourq.otaupdate android.permission.SCHEDULE_EXACT_ALARM android.permission.FOREGROUND_SERVICE_DATA_SYNC; do
  if grep -aq "$yasak" "$M"; then echo "::error::AAB manifestinde $yasak var"; hata=1; fi
done
[ $hata -eq 0 ] && echo "AAB denetimi geçti."
exit $hata
