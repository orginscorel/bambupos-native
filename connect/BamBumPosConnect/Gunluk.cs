// Günlük (connect.log) — ~5 MB'de döndürülür (connect.1.log .. connect.3.log).
// Ayrıca üretici DLL'inin exe dizinine yazdığı libinposext_*.txt dosyaları 20 MB'yi
// aşınca silinir/boşaltılır (BENİ OKU: "loglar büyük dosyalara dönüşebilir").

using System;
using System.IO;
using System.Text;

namespace BamBumPos.Connect
{
    internal static class Gunluk
    {
        const long AzamiBoyut = 5L * 1024 * 1024;
        const long UreticiAzami = 20L * 1024 * 1024;
        static readonly object Kilit = new object();
        static string _yol;

        public static void Baslat(string veriDizini)
        {
            _yol = Path.Combine(veriDizini, "connect.log");
        }

        public static string Yol { get { return _yol; } }

        public static void Yaz(string m)
        {
            try { Tani.GunlukSatiri(m); } catch { }
            var satir = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff") + " [" + System.Threading.Thread.CurrentThread.ManagedThreadId + "] " + m;
            lock (Kilit)
            {
                try
                {
                    if (_yol == null) return;
                    var fi = new FileInfo(_yol);
                    if (fi.Exists && fi.Length > AzamiBoyut) Dondur();
                    File.AppendAllText(_yol, satir + Environment.NewLine, new UTF8Encoding(false));
                }
                catch { /* günlük yazılamazsa çalışmaya devam */ }
            }
        }

        public static void Hata(string m, Exception ex)
        {
            Yaz("HATA " + m + ": " + (ex == null ? "" : ex.GetType().Name + ": " + ex.Message + Environment.NewLine + ex.StackTrace));
        }

        static void Dondur()
        {
            for (int i = 3; i >= 1; i--)
            {
                var eski = _yol.Replace("connect.log", "connect." + i + ".log");
                var yeni = i == 3 ? null : _yol.Replace("connect.log", "connect." + (i + 1) + ".log");
                try
                {
                    if (!File.Exists(eski)) continue;
                    if (yeni == null) File.Delete(eski);
                    else { if (File.Exists(yeni)) File.Delete(yeni); File.Move(eski, yeni); }
                }
                catch { }
            }
            try { File.Move(_yol, _yol.Replace("connect.log", "connect.1.log")); } catch { }
        }

        /// <summary>Üretici günlüklerini (libinposext_*.txt) temizler. SDK yüklenmeden önce kesin silinir;
        /// SDK dosyayı açık tutuyorsa boşaltmayı dener, olmazsa sessiz geçer.</summary>
        public static void UreticiGunlukleriniTemizle(params string[] dizinler)
        {
            foreach (var d in dizinler)
            {
                if (string.IsNullOrEmpty(d) || !Directory.Exists(d)) continue;
                string[] dosyalar;
                try { dosyalar = Directory.GetFiles(d, "libinposext_*.txt"); } catch { continue; }
                foreach (var f in dosyalar)
                {
                    try
                    {
                        var fi = new FileInfo(f);
                        if (fi.Length <= UreticiAzami) continue;
                        try { File.Delete(f); Yaz("üretici günlüğü silindi: " + fi.Name + " (" + (fi.Length / 1024 / 1024) + " MB)"); continue; }
                        catch (IOException) { }
                        catch (UnauthorizedAccessException) { }
                        // Açık dosya: paylaşımlı açıp boşaltmayı dene.
                        using (var fs = new FileStream(f, FileMode.Open, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete))
                            fs.SetLength(0);
                        Yaz("üretici günlüğü boşaltıldı: " + fi.Name);
                    }
                    catch { /* kilitli — sonraki turda */ }
                }
            }
        }
    }
}
