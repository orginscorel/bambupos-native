// BamBumPOS Connect — İnPOS m530 ÖKC mali iş köprüsü (x86, .NET Framework 4.8, pencere yok).
//
//   bambumpos-connect.exe --server <https url> --token <ajan jetonu> [--data-dir <dizin>]
//        [--sdk-dir <dizin>] [--serial <12 hane>] [--port <n>] [--listen-ip <ip>] [--app-no <n>]
//        [--card-wait <sn>] [--poll <sn>] [--no-key-block]
//   bambumpos-connect.exe --self-test [--sdk-dir <dizin>] [--data-dir <dizin>]   → SDK üyelerini doğrular (0/1)
//   bambumpos-connect.exe --stop                                                  → çalışan örneği temiz kapatır
//   bambumpos-connect.exe --version
//
// Tek örnek: adlandırılmış mutex. Kapanış: --stop (adlandırılmış olay) → tuş kilidi açılır, CloseAll.

using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace BamBumPos.Connect
{
    internal static class Program
    {
        public const string Surum = "1.1.7";
        const string MutexAdi = "BamBumPosConnect_Tek_v1";
        const string DurOlayiAdi = "BamBumPosConnect_Dur_v1";

        [DllImport("kernel32.dll")]
        static extern bool AttachConsole(int dwProcessId);

        /// <summary>WinExe: komut satırından çağrıldıysa ebeveyn konsola yaz (--self-test çıktısı görünsün).</summary>
        static void KonsolaBaglan()
        {
            try
            {
                if (AttachConsole(-1))
                {
                    var o = new StreamWriter(Console.OpenStandardOutput(), new UTF8Encoding(false)) { AutoFlush = true };
                    Console.SetOut(o);
                    Console.WriteLine();
                }
            }
            catch { }
        }

        [STAThread]
        static int Main(string[] args)
        {
            KonsolaBaglan();
            string hata;
            var a = Ayarlar.Oku(args, out hata);
            if (hata != null)
            {
                Console.WriteLine("Hata: " + hata);
                Console.WriteLine("Kullanım: bambumpos-connect.exe --server <https url> --token <jeton> [--data-dir <dizin>] | --self-test | --stop | --version");
                return 2;
            }
            if (a.SurumGoster) { Console.WriteLine("bambumpos-connect " + Surum); return 0; }

            try { Directory.CreateDirectory(a.VeriDizini); } catch (Exception ex) { Console.WriteLine("Veri dizini oluşturulamadı: " + ex.Message); return 3; }
            Gunluk.Baslat(a.VeriDizini);
            AppDomain.CurrentDomain.UnhandledException += (s, e) => Gunluk.Hata("yakalanmamış", e.ExceptionObject as Exception);

            if (a.KendiniSina) return KendiniSina(a);
            if (a.Durdur) return Durdur();

            bool yeni;
            Mutex mutex = MutexAl(out yeni);
            if (!yeni)
            {
                Gunluk.Yaz("başka bir örnek çalışıyor; çıkılıyor");
                Console.WriteLine("BamBumPOS Connect zaten çalışıyor.");
                return 4;
            }

            try
            {
                Environment.CurrentDirectory = a.SdkDizini; // üretici günlükleri SDK dizinine yazılsın
            }
            catch { }

            Gunluk.Yaz("=== BamBumPOS Connect " + Surum + " başladı; sunucu=" + a.Sunucu + " veri=" + a.VeriDizini + " sdk=" + a.SdkDizini
                       + " 64bit=" + Environment.Is64BitProcess + " tuşKilidi=" + a.TusKilidi);

            // 1.1.5 (2027-01-01): Connect ödeme işini bekletmesin — kasada başka programlar (Kardo vb.)
            // işlemciyi meşgul etse de Windows önce Connect'i çalıştırır.
            try { System.Diagnostics.Process.GetCurrentProcess().PriorityClass = System.Diagnostics.ProcessPriorityClass.High; }
            catch (Exception ex) { Gunluk.Yaz("öncelik yükseltilemedi: " + ex.Message); }

            using (var dur = OlayOlustur())
            {
                var isci = new Isci(a, dur);
                var tDurum = new Thread(() => DurumYazici.Calistir(a.VeriDizini, dur)) { IsBackground = true, Name = "durum" };
                var tHb = new Thread(isci.HeartbeatDongusu) { IsBackground = true, Name = "heartbeat" };
                var tCihaz = new Thread(isci.CihazDongusu) { IsBackground = false, Name = "cihaz", Priority = ThreadPriority.AboveNormal };
                tCihaz.SetApartmentState(ApartmentState.STA); // ExtTest UI iş parçacığı gibi; tüm SDK çağrıları burada
                var tYerel = new Thread(() => { try { YerelKanal.Calistir(dur); } catch (Exception ex) { Gunluk.Hata("yerel kanal", ex); } }) { IsBackground = true, Name = "yerel" };
                tDurum.Start(); tHb.Start(); tCihaz.Start();
                try { tYerel.Start(); } catch (Exception ex) { Gunluk.Hata("yerel kanal", ex); } // salt-okur ek; çalışmasa da Connect çalışır

                dur.WaitOne();
                Gunluk.Yaz("durdurma isteği alındı; süren iş bitirilecek");
                Durum.O.Guncelle(d => d.Asama = "Kapanıyor");
                // Süren mali iş yarıda kesilmez (kart bekleme dahil); en çok 10 dk beklenir.
                if (!tCihaz.Join(TimeSpan.FromMinutes(10))) Gunluk.Yaz("cihaz iş parçacığı zamanında bitmedi");
                tHb.Join(TimeSpan.FromSeconds(5));
                tDurum.Join(TimeSpan.FromSeconds(5));
            }

            Gunluk.Yaz("=== kapandı");
            try { mutex.ReleaseMutex(); } catch { }
            return 0;
        }

        static Mutex MutexAl(out bool yeni)
        {
            Mutex m;
            try { m = new Mutex(true, "Global\\" + MutexAdi, out yeni); }
            catch (UnauthorizedAccessException) { m = new Mutex(true, "Local\\" + MutexAdi, out yeni); }
            if (!yeni)
            {
                // Önceki örnek çöktüyse mutex terk edilmiştir → devral.
                try { if (m.WaitOne(0)) yeni = true; }
                catch (AbandonedMutexException) { yeni = true; }
            }
            return m;
        }

        static EventWaitHandle OlayOlustur()
        {
            bool yeni;
            try { return new EventWaitHandle(false, EventResetMode.ManualReset, "Global\\" + DurOlayiAdi, out yeni); }
            catch (UnauthorizedAccessException) { return new EventWaitHandle(false, EventResetMode.ManualReset, "Local\\" + DurOlayiAdi, out yeni); }
        }

        static int Durdur()
        {
            EventWaitHandle ev;
            if (!EventWaitHandle.TryOpenExisting("Global\\" + DurOlayiAdi, out ev) && !EventWaitHandle.TryOpenExisting("Local\\" + DurOlayiAdi, out ev))
            {
                Console.WriteLine("Çalışan BamBumPOS Connect yok.");
                return 0;
            }
            using (ev) ev.Set();
            Console.WriteLine("Durdurma isteği gönderildi.");
            // Kapanmayı bekle (mutex serbest kalınca).
            var bitis = DateTime.UtcNow.AddSeconds(60);
            while (DateTime.UtcNow < bitis)
            {
                Mutex m;
                if (!Mutex.TryOpenExisting("Global\\" + MutexAdi, out m) && !Mutex.TryOpenExisting("Local\\" + MutexAdi, out m)) return 0;
                m.Dispose();
                Thread.Sleep(500);
            }
            Console.WriteLine("Uyarı: Connect 60 sn içinde kapanmadı (süren mali iş olabilir).");
            return 5;
        }

        /// <summary>--self-test: SDK'yı yükler, gereken her tip/metot/alanı adla çözer, OK/MISSING yazar.
        /// Cihaz GEREKMEZ. Çıkış kodu: 0 = hepsi tamam, 1 = eksik var.</summary>
        static int KendiniSina(Ayarlar a)
        {
            var sb = new StringBuilder();
            Action<string> yaz = s => { Console.WriteLine(s); sb.AppendLine(s); };
            bool tamam = true;
            yaz("BamBumPOS Connect " + Surum + " — SDK öz sınaması");
            yaz("SDK dizini: " + a.SdkDizini);
            yaz("İşlem: " + (Environment.Is64BitProcess ? "64 bit (HATA: x86 gerekir)" : "32 bit"));
            if (Environment.Is64BitProcess) tamam = false;

            var dosyalar = new List<string> { InposSdk.DotNetDll };
            dosyalar.AddRange(InposSdk.YerelDosyalar);
            foreach (var d in dosyalar)
            {
                bool mevcut = File.Exists(Path.Combine(a.SdkDizini, d));
                yaz((mevcut ? "OK      " : "MISSING ") + "dosya " + d);
                if (!mevcut) tamam = false;
            }
            foreach (var d in new[] { "QtGui4.dll", "inposgmp3.exe" })
                yaz((File.Exists(Path.Combine(a.SdkDizini, d)) ? "OK      " : "bilgi   ") + "dosya " + d + " (yalnız eşleme aracı için)");

            InposSdk sdk = null;
            if (tamam)
            {
                try
                {
                    sdk = InposSdk.Yukle(a.SdkDizini, false);
                    foreach (var kv in sdk.CozumListesi)
                    {
                        yaz((kv.Value ? "OK      " : "MISSING ") + kv.Key);
                        if (!kv.Value) tamam = false;
                    }
                }
                catch (Exception ex)
                {
                    yaz("MISSING InposExt.Net.dll yüklenemedi: " + InposSdk.YuklemeHatasiMesaji(ex));
                    tamam = false;
                }
            }

            if (sdk != null && sdk.EksikUyeler().Count == 0)
            {
                try
                {
                    var v = sdk.Version(); // yerel inposext.dll + Qt + OpenSSL + VC++ burada yüklenir
                    yaz("OK      yerel inposext.dll yüklendi, InposExt.Version() = " + v);
                }
                catch (Exception ex)
                {
                    yaz("MISSING yerel kitaplık: " + InposSdk.YuklemeHatasiMesaji(ex));
                    tamam = false;
                }
            }

            yaz(tamam ? "SONUÇ: OK" : "SONUÇ: EKSİK VAR");
            try { File.WriteAllText(Path.Combine(a.VeriDizini, "self-test.txt"), sb.ToString(), new UTF8Encoding(false)); } catch { }
            return tamam ? 0 : 1;
        }
    }
}
