# Yerel yedek paketler (yalnız Windows Legacy derlemesi)

Ana uygulamanın kullandığı bazı eklentilerin Windows 7'de karşılığı yok. Bu
klasördeki paketler aynı adı ve kodun kullandığı API'yi birebir sağlar, bu
yüzden `pos-app/lib` kaynağı değiştirilmeden derlenir. Hiçbiri yerel (C++)
kod içermez; Windows paketine DLL eklemez.

| Paket | Ana uygulamada | Windows Legacy'de |
|---|---|---|
| share_plus | Yalnız Android/iOS'ta QR paylaşımı | Çağrılmaz (kod Windows'ta dosyayı İndirilenler'e kaydeder). Çağrılırsa `UnsupportedError`. |
| flutter_local_notifications | Windows 10+ toast bildirimi | Windows 7'de toast altyapısı (WinRT) yok. Ana kod Windows 7'de zaten çağırmaz; bildirim = uygulama içi baloncuk + ses + görev çubuğu yanıp sönmesi. Windows 10'da legacy paket çalışırsa da sistem bildirimi gösterilmez. |
| ota_update | Yalnız Android APK güncellemesi | Çağrılmaz. Çağrılırsa akış hata olayı verir. |
| image_picker | Tezgâh ürün düzenlemede fotoğraf çek / dosyadan | Görsel seçimi yok; çağrılırsa `UnsupportedError` (arayüz "desteklenmiyor" der). |

Ana uygulama bu paketlerden yeni bir API kullanmaya başlarsa CI'daki
`flutter analyze` adımı durur; burada aynı adla eklenmesi gerekir.
