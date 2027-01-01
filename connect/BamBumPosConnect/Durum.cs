// Durum özeti — ev sahibi uygulama (Flutter) <data-dir>\durum.json'u okur.
// Tüm iş parçacıkları buraya yazar (kilitli); DurumYazici her 3 sn'de dosyaya döker.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Threading;

namespace BamBumPos.Connect
{
    internal sealed class Durum
    {
        public static readonly Durum O = new Durum();
        readonly object _k = new object();

        public string Surum = Program.Surum;
        public bool Sdk;
        public string SdkSurum;
        public string SdkMesaj;
        public bool Bagli;
        public int EcrState = -1;
        public int SaleState = -1;
        public string CihazSeri;
        public string Ip;
        public int Port;
        public string AyarKaynak;
        public string AyarNot;
        public string SonHata;
        public DateTime? SonHataZaman;
        public long? SonIsId;
        public string SonIsSonuc;      // basarili | basarisiz | belirsiz
        public string SonIsMesaj;
        public uint? SonIsFis, SonIsZ;
        public bool? TuslarKilitli;
        public long? IslenenIs;
        public string Asama;           // kullanıcıya kısa ipucu (ör. "Kart bekleniyor")
        public DateTime? SonHeartbeat;
        public string SunucuHata;
        public bool SunucuBelirsizDestekli;
        /// <summary>Yerel kanal portu (127.0.0.1) — 0: kapalı.</summary>
        public int YerelPort;
        /// <summary>1.1.8: ÖKC'yi başka bilgisayar yönetiyor (sunucu heartbeat'te bildirir) → o bilgisayarın adı; null: bu bilgisayar yönetiyor.</summary>
        public string YonetenBaska;
        /// <summary>Son işin sonucu sunucuya ulaştı mı (ack). Uygulama bunu görünce sunucuya hemen sorar.</summary>
        public bool SonIsAck;
        public List<Dictionary<string, object>> Kisimlar = new List<Dictionary<string, object>>();

        public void Guncelle(Action<Durum> a) { lock (_k) a(this); }

        public T Oku<T>(Func<Durum, T> f) { lock (_k) return f(this); }

        public void Hata(string m)
        {
            lock (_k) { SonHata = m; SonHataZaman = DateTime.UtcNow; }
            Gunluk.Yaz("durum hata: " + m);
        }

        static string Iso(DateTime? t) { return t.HasValue ? t.Value.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture) : null; }

        public Dictionary<string, object> Sozluk()
        {
            lock (_k)
            {
                return new Dictionary<string, object> {
                    { "surum", Surum },
                    { "zaman", Iso(DateTime.UtcNow) },
                    { "pid", Process.GetCurrentProcess().Id },
                    { "sdk", Sdk },
                    { "sdk_surum", SdkSurum },
                    { "sdk_mesaj", SdkMesaj },
                    { "bagli", Bagli },
                    { "ecr_state", EcrState < 0 ? null : new Dictionary<string, object> { { "kod", EcrState }, { "ad", Ecr.Ad(EcrState) }, { "aciklama", Ecr.Tr(EcrState) } } },
                    { "sale_state", SaleState < 0 ? null : new Dictionary<string, object> { { "kod", SaleState }, { "ad", Satis.Ad(SaleState) } } },
                    { "cihaz_seri", CihazSeri },
                    { "ip", Ip },
                    { "port", Port == 0 ? (object)null : Port },
                    { "ayar_kaynak", AyarKaynak },
                    { "ayar_not", AyarNot },
                    { "son_hata", SonHata },
                    { "son_hata_zaman", Iso(SonHataZaman) },
                    { "son_is", SonIsId == null ? null : new Dictionary<string, object> {
                        { "id", SonIsId }, { "sonuc", SonIsSonuc }, { "mesaj", SonIsMesaj }, { "fis_no", SonIsFis }, { "z_no", SonIsZ }, { "ack", SonIsAck } } },
                    { "islenen_is", IslenenIs },
                    { "asama", Asama },
                    { "yerel_port", YerelPort == 0 ? (object)null : YerelPort },
                    { "yonetmiyor", YonetenBaska != null },
                    { "yoneten_bilgisayar", YonetenBaska },
                    { "tuslar_kilitli", TuslarKilitli },
                    { "kisimlar", Kisimlar },
                    { "sunucu", new Dictionary<string, object> { { "son_heartbeat", Iso(SonHeartbeat) }, { "hata", SunucuHata }, { "belirsiz_ack", SunucuBelirsizDestekli } } },
                };
            }
        }
    }

    internal static class DurumYazici
    {
        public static void Calistir(string veriDizini, WaitHandle dur)
        {
            var yol = Path.Combine(veriDizini, "durum.json");
            do
            {
                try { Js.DosyayaYaz(yol, Js.Yaz(Durum.O.Sozluk())); }
                catch (Exception ex) { Gunluk.Hata("durum.json yazılamadı", ex); }
            } while (!dur.WaitOne(3000));
            try { Js.DosyayaYaz(yol, Js.Yaz(Durum.O.Sozluk())); } catch { }
        }
    }
}
