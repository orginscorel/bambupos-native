// TANI (2027-01-01, Cofil): ÖKC bağlantısı neden kopuyor? Kasadaki PC'yi tarar, BULGULAR + ham
// çıktıyı sunucuya gönderir (POST api/v1/fiscal/agent/tani). Hiçbir ayarı DEĞİŞTİRMEZ, hiçbir
// programı kapatmaz — yalnız okur.
//   • Aynı portu (59000) dinleyen / ÖKC'ye bağlı başka program var mı (ör. başka yazarkasa köprüsü)
//   • Yazarkasa / ödeme / köprü benzeri süreçler + cmd/powershell/node/java komut satırları
//   • ÖKC ve modeme ping (kayıp, gecikme), ağ kartları (Wi-Fi/kablo, hız, DHCP), Wi-Fi sinyali
//   • Güvenlik duvarı profili, ağ profili (Ortak/Özel), antivirüs, güç planı, COM/USB aygıtları
//   • connect.log'daki son 60 dk zaman aşımı / yeniden bağlanma sayıları
// Tetik: açılıştan 90 sn sonra bir kez; 10 dk'da ≥3 soket zaman aşımı (en sık 30 dk'da bir);
// sunucu isterse (heartbeat yanıtında tani_iste).

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace BamBumPos.Connect
{
    internal static class Tani
    {
        static int _calisiyor;
        static DateTime _sonOtomatik = DateTime.MinValue;
        static readonly object ZKilit = new object();
        static readonly List<DateTime> ZamanAsimlari = new List<DateTime>();

        static readonly Regex Supheli = new Regex(
            @"kardo|beko|gmp|ecr|okc|ökc|inpos|exttest|pavo|hugin|profilo|vera|ingenico|verifone|yazarkasa|yazar_kasa|bridge|kopru|köprü|fiscal|odeme|ödeme|payment|teraz",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        static readonly Regex Kabuk = new Regex(@"^(cmd|powershell|pwsh|node|java|javaw|python|pythonw|dotnet|php|conhost|wscript|cscript)$", RegexOptions.IgnoreCase);

        /// <summary>Günlük her satırda çağırır: soket zaman aşımlarını sayar.</summary>
        public static void GunlukSatiri(string m)
        {
            if (m == null || m.IndexOf("InposSocketTimeoutError", StringComparison.Ordinal) < 0) return;
            lock (ZKilit)
            {
                ZamanAsimlari.Add(DateTime.UtcNow);
                ZamanAsimlari.RemoveAll(t => (DateTime.UtcNow - t).TotalMinutes > 10);
            }
        }

        /// <summary>Otomatik tetik gerekli mi (10 dk'da ≥3 zaman aşımı, 30 dk ara)?</summary>
        public static bool OtomatikGerekli()
        {
            lock (ZKilit)
            {
                ZamanAsimlari.RemoveAll(t => (DateTime.UtcNow - t).TotalMinutes > 10);
                return ZamanAsimlari.Count >= 3 && (DateTime.UtcNow - _sonOtomatik).TotalMinutes >= 30;
            }
        }

        public static void Tetikle(SunucuIstemci sunucu, string neden, CihazAyari ayar)
        {
            if (Interlocked.CompareExchange(ref _calisiyor, 1, 0) != 0) return;
            if (neden == "otomatik") lock (ZKilit) _sonOtomatik = DateTime.UtcNow;
            var t = new Thread(() =>
            {
                try
                {
                    Gunluk.Yaz("tanı başladı (" + neden + ")");
                    var r = Uret(neden, ayar);
                    var y = sunucu.Tani(r);
                    Gunluk.Yaz("tanı gönderildi: " + (y.Basarili ? "ok" : y.Hata) + " · bulgu=" + ((List<string>)r["bulgular"]).Count);
                }
                catch (Exception ex) { Gunluk.Hata("tanı", ex); }
                finally { Interlocked.Exchange(ref _calisiyor, 0); }
            });
            t.IsBackground = true; t.Name = "tani"; t.Priority = ThreadPriority.BelowNormal;
            t.Start();
        }

        static int _logCalisiyor;

        /// <summary>CONNECT.LOG GÖNDER (2027-01-01): yönetim istediğinde günlük (gzip+base64) sunucuya yüklenir.
        /// Güncel dosya 2 MB'den küçükse bir önceki (connect.1.log) de başa eklenir. Salt-okur.</summary>
        public static void LogGonder(SunucuIstemci sunucu)
        {
            if (Interlocked.CompareExchange(ref _logCalisiyor, 1, 0) != 0) return;
            var t = new Thread(() =>
            {
                try
                {
                    Gunluk.Yaz("connect.log yönetimden istendi — gönderiliyor");
                    var yol = Gunluk.Yol;
                    byte[] ham;
                    using (var ms = new MemoryStream())
                    {
                        var onceki = yol == null ? null : yol.Replace("connect.log", "connect.1.log");
                        var fi = yol == null ? null : new FileInfo(yol);
                        if (onceki != null && File.Exists(onceki) && (fi == null || !fi.Exists || fi.Length < 2L * 1024 * 1024))
                            DosyaEkle(ms, onceki);
                        if (fi != null && fi.Exists) DosyaEkle(ms, yol);
                        ham = ms.ToArray();
                    }
                    byte[] gz;
                    using (var ms = new MemoryStream())
                    {
                        using (var z = new System.IO.Compression.GZipStream(ms, System.IO.Compression.CompressionLevel.Optimal, true)) z.Write(ham, 0, ham.Length);
                        gz = ms.ToArray();
                    }
                    var govde = new Dictionary<string, object>
                    {
                        { "surum", Program.Surum },
                        { "bilgisayar", Environment.MachineName },
                        { "boyut", ham.Length },
                        { "gz", Convert.ToBase64String(gz) },
                    };
                    var y = sunucu.Log(govde);
                    Gunluk.Yaz("connect.log gönderildi: " + (y.Basarili ? "ok" : y.Hata) + " · " + (ham.Length / 1024) + " KB");
                }
                catch (Exception ex) { Gunluk.Hata("connect.log gönderimi", ex); }
                finally { Interlocked.Exchange(ref _logCalisiyor, 0); }
            });
            t.IsBackground = true; t.Name = "log"; t.Priority = ThreadPriority.BelowNormal;
            t.Start();
        }

        static void DosyaEkle(MemoryStream hedef, string yol)
        {
            using (var f = new FileStream(yol, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                f.CopyTo(hedef);
        }

        // ------------------------------------------------------------------

        sealed class Surec { public int Pid; public string Ad; public string Yol; public string Komut; }
        sealed class Tcp { public string Yerel; public string Uzak; public string Durum; public int Pid; public int YerelPort; public string UzakIp; }

        static Dictionary<string, object> Uret(string neden, CihazAyari ayar)
        {
            var bulgular = new List<string>();
            var ham = new StringBuilder();
            int port = ayar != null && ayar.Port > 0 ? ayar.Port : CihazAyari.VarsayilanPort;
            int benimPid = Process.GetCurrentProcess().Id;

            // 1) Süreçler (WMI: komut satırı ile; olmazsa Process)
            var surecler = Surecler();
            Func<int, string> ad = pid => { Surec s; return SurecBul(surecler, pid, out s) ? s.Ad : ("pid " + pid); };

            // 2) TCP tablosu
            var tcp = Netstat();
            var dinleyenler = tcp.Where(x => x.Durum == "LISTENING" && x.YerelPort == port).ToList();
            var baskaDinleyen = dinleyenler.Where(x => x.Pid != benimPid).ToList();
            foreach (var d in baskaDinleyen)
                bulgular.Add("KRİTİK: " + port + " portunu BAŞKA program da dinliyor: " + ad(d.Pid) + " (pid " + d.Pid + ", " + d.Yerel + "). ÖKC bağlantıyı ona da açabilir → zaman aşımı.");
            if (dinleyenler.Count > 0 && dinleyenler.All(x => x.Pid != benimPid))
                bulgular.Add("KRİTİK: " + port + " portunu Connect değil başka program tutuyor.");

            // ÖKC IP'si: bizim porta gelen kurulu bağlantının uzak ucu
            var okcBag = tcp.Where(x => x.YerelPort == port && x.Durum == "ESTABLISHED").ToList();
            var okcIpler = okcBag.Select(x => x.UzakIp).Where(x => !string.IsNullOrEmpty(x)).Distinct().ToList();
            // 1.1.6: kurulu bağlantı yoksa (tanı yeniden bağlanma anına denk gelmiş olabilir) ÖKC IP'si
            // aynı porttaki kapanmış/bekleyen bağlantılardan bulunur → ping yine yapılır.
            if (okcIpler.Count == 0)
                okcIpler = tcp.Where(x => x.YerelPort == port && !string.IsNullOrEmpty(x.UzakIp) && x.Durum != "LISTENING").Select(x => x.UzakIp).Distinct().ToList();
            if (okcBag.Count == 0) bulgular.Add("UYARI: Tanı anında ÖKC ile kurulu TCP bağlantısı yoktu (" + port + "); yeniden bağlanma anına denk gelmiş olabilir.");
            if (okcBag.Count > 1) bulgular.Add("UYARI: " + port + " portunda " + okcBag.Count + " kurulu bağlantı var (" + string.Join(", ", okcBag.Select(x => x.Uzak + "→" + ad(x.Pid))) + ").");
            foreach (var b in okcBag.Where(x => x.Pid != benimPid))
                bulgular.Add("KRİTİK: ÖKC bağlantısı (" + b.Uzak + ") BAŞKA programa gitmiş: " + ad(b.Pid) + " (pid " + b.Pid + ").");
            foreach (var ip in okcIpler)
                foreach (var b in tcp.Where(x => x.UzakIp == ip && x.YerelPort != port && x.Pid != benimPid))
                    bulgular.Add("KRİTİK: ÖKC'ye (" + ip + ") başka program da bağlı: " + ad(b.Pid) + " (" + b.Yerel + " → " + b.Uzak + ", " + b.Durum + ").");

            // Connect kopyası
            var connectlar = surecler.Where(s => s.Ad.IndexOf("BamBumPosConnect", StringComparison.OrdinalIgnoreCase) >= 0).ToList();
            if (connectlar.Count > 1)
                bulgular.Add("KRİTİK: " + connectlar.Count + " adet BamBumPOS Connect çalışıyor (" + string.Join(", ", connectlar.Select(s => "pid " + s.Pid)) + "). Tek olmalı.");

            // Şüpheli süreçler (yazarkasa/ödeme/köprü) + kabuklar
            var supheliler = surecler.Where(s => s.Pid != benimPid && s.Ad.IndexOf("BamBumPos", StringComparison.OrdinalIgnoreCase) < 0
                && (Supheli.IsMatch(s.Ad) || s.Ad.ToLowerInvariant().Contains("pos") || Supheli.IsMatch(s.Yol ?? "") || (Kabuk.IsMatch(s.Ad) && !string.IsNullOrEmpty(s.Komut) && s.Ad.ToLowerInvariant() != "conhost"))).ToList();
            foreach (var s in supheliler)
            {
                var portlar = tcp.Where(x => x.Pid == s.Pid && x.Durum == "LISTENING").Select(x => x.YerelPort).Distinct().OrderBy(x => x).ToList();
                var okcye = okcIpler.Any(ip => tcp.Any(x => x.Pid == s.Pid && x.UzakIp == ip));
                bulgular.Add((okcye ? "KRİTİK" : "BİLGİ") + ": Çalışan program: " + s.Ad + " (pid " + s.Pid + ")"
                    + (portlar.Count > 0 ? " dinlediği portlar: " + string.Join(",", portlar) : "")
                    + (okcye ? " · ÖKC'ye BAĞLI" : "")
                    + (string.IsNullOrEmpty(s.Komut) ? (string.IsNullOrEmpty(s.Yol) ? "" : " · " + s.Yol) : " · komut: " + Kisalt(s.Komut, 300)));
            }

            // 3) Ağ kartları
            var kartlar = new StringBuilder();
            string agGecidi = null; bool wifi = false, kablo = false;
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up || ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                IPInterfaceProperties p; try { p = ni.GetIPProperties(); } catch { continue; }
                var v4 = p.UnicastAddresses.Where(u => u.Address.AddressFamily == AddressFamily.InterNetwork).Select(u => u.Address + "/" + MaskeUzunluk(u)).ToList();
                if (v4.Count == 0) continue;
                var gw = p.GatewayAddresses.Select(g => g.Address).FirstOrDefault(g => g.AddressFamily == AddressFamily.InterNetwork);
                if (gw != null && agGecidi == null) agGecidi = gw.ToString();
                bool dhcp = false; try { dhcp = p.GetIPv4Properties().IsDhcpEnabled; } catch { }
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211) wifi = true; else if (ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet || ni.NetworkInterfaceType == NetworkInterfaceType.GigabitEthernet) kablo = true;
                kartlar.AppendLine("  " + ni.Name + " [" + ni.NetworkInterfaceType + "] " + ni.Description + " · " + (ni.Speed / 1000000) + " Mbps · IP " + string.Join(",", v4) + " · ağ geçidi " + (gw == null ? "-" : gw.ToString()) + " · DHCP " + (dhcp ? "AÇIK" : "kapalı"));
                if (ayar != null && !string.IsNullOrEmpty(ayar.DinlemeIp) && ayar.DinlemeIp != "0.0.0.0" && v4.Any(x => x.StartsWith(ayar.DinlemeIp + "/")) && dhcp)
                    bulgular.Add("UYARI: Bilgisayarın ÖKC'nin bağlandığı IP'si (" + ayar.DinlemeIp + ") DHCP ile alınıyor; modem yeniden başlayınca değişebilir → modemde sabitleyin.");
            }
            if (wifi && !kablo) bulgular.Add("UYARI: Bilgisayar yalnız Wi-Fi ile bağlı.");
            string wlan = wifi ? Komut("netsh", "wlan show interfaces", 8000) : "";
            var sinyal = Regex.Match(wlan ?? "", @"(Signal|Sinyal)\s*:\s*(\d+)\s*%", RegexOptions.IgnoreCase);
            if (sinyal.Success && int.Parse(sinyal.Groups[2].Value) < 70) bulgular.Add("UYARI: Bilgisayarın Wi-Fi sinyali zayıf: %" + sinyal.Groups[2].Value + ".");

            // 4) Ping
            var pingler = new StringBuilder();
            foreach (var ip in okcIpler) PingOzet("ÖKC " + ip, ip, 30, bulgular, pingler, true);
            if (agGecidi != null) PingOzet("Modem " + agGecidi, agGecidi, 15, bulgular, pingler, false);

            // 5) Sistem
            string fw = Komut("netsh", "advfirewall show currentprofile", 8000);
            string profil = Komut("powershell", "-NoProfile -NonInteractive -Command \"Get-NetConnectionProfile | Format-List Name,InterfaceAlias,NetworkCategory\"", 12000);
            if (Regex.IsMatch(profil ?? "", @"NetworkCategory\s*:\s*Public", RegexOptions.IgnoreCase))
                bulgular.Add("UYARI: Ağ profili 'Ortak' (Public): güvenlik duvarı yerel bağlantıları kısıtlayabilir → 'Özel' yapın.");
            string guc = Komut("powercfg", "/getactivescheme", 5000);
            string av = Wmi(@"root\SecurityCenter2", "SELECT displayName FROM AntiVirusProduct", "displayName");
            string com = Wmi(@"root\CIMV2", "SELECT Name FROM Win32_PnPEntity WHERE Name LIKE '%(COM%'", "Name");

            // 6) Günlük istatistiği (son 60 dk)
            int zaman = 0, yeniden = 0, endSale = 0; string son = "";
            try
            {
                var yol = Gunluk.Yol;
                if (yol != null && File.Exists(yol))
                {
                    var satirlar = SonSatirlar(yol, 3000);
                    var sinir = DateTime.Now.AddMinutes(-60);
                    foreach (var s in satirlar)
                    {
                        DateTime t;
                        if (s.Length < 19 || !DateTime.TryParseExact(s.Substring(0, 19), "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out t) || t < sinir) continue;
                        if (s.Contains("InposSocketTimeoutError")) zaman++;
                        if (s.Contains("yeniden bağlanılıyor")) yeniden++;
                        if (s.Contains("EndSale:")) endSale++;
                    }
                    son = string.Join(Environment.NewLine, satirlar.Skip(Math.Max(0, satirlar.Count - 150)).Where(x => x.IndexOf("kısımlar okundu", StringComparison.Ordinal) < 0));
                }
            }
            catch (Exception ex) { son = "günlük okunamadı: " + ex.Message; }
            if (zaman > 0 || yeniden > 0)
                bulgular.Add("BİLGİ: Son 60 dk: " + zaman + " soket zaman aşımı, " + yeniden + " yeniden bağlanma, " + endSale + " EndSale hatası.");
            if (bulgular.All(b => !b.StartsWith("KRİTİK")) && (zaman > 0 || yeniden > 0))
            {
                bool agKotu = bulgular.Any(b => b.Contains("bağlantısı kötü"));
                bulgular.Add(agKotu
                    ? "SONUÇ: Bilgisayarda çakışan program yok; ağda kayıp/gecikme var (ÖKC Wi-Fi / modem). Ping sonuçlarına bakın."
                    : okcIpler.Count > 0
                        ? "SONUÇ: Bilgisayarda çakışan program yok, ağ temiz (ÖKC ping kayıpsız). Zaman aşımları ÖKC'nin meşgulken (kart/banka, fiş basımı) geç yanıt vermesinden."
                        : "SONUÇ: Bilgisayarda çakışan program yok; ÖKC IP'si tanı anında bulunamadı, ÖKC ping'i yapılamadı.");
            }

            ham.AppendLine("== Connect " + Program.Surum + " · neden: " + neden + " · pid " + benimPid + " · port " + port + " · dinleme " + (ayar == null ? "-" : ayar.DinlemeIp) + " · sicil " + (ayar == null ? "-" : ayar.SeriNo));
            ham.AppendLine("== Windows " + Environment.OSVersion + " · 64bit OS " + Environment.Is64BitOperatingSystem + " · açık kalma " + TimeSpan.FromMilliseconds(Environment.TickCount & int.MaxValue).ToString(@"d\.hh\:mm") + " · kullanıcı " + Environment.UserName + " · makine " + Environment.MachineName);
            ham.AppendLine("== Ağ kartları"); ham.Append(kartlar);
            if (wifi) { ham.AppendLine("== Wi-Fi"); ham.AppendLine(wlan); }
            ham.AppendLine("== Ping"); ham.Append(pingler);
            ham.AppendLine("== " + port + " portu ve ÖKC bağlantıları");
            foreach (var x in tcp.Where(x => x.YerelPort == port || okcIpler.Contains(x.UzakIp))) ham.AppendLine("  " + x.Durum + " " + x.Yerel + " → " + x.Uzak + " · " + ad(x.Pid) + " (" + x.Pid + ")");
            ham.AppendLine("== Dinleyen portlar (LISTENING)");
            foreach (var g in tcp.Where(x => x.Durum == "LISTENING").GroupBy(x => x.Pid).OrderBy(g => ad(g.Key)))
                ham.AppendLine("  " + ad(g.Key) + " (" + g.Key + "): " + string.Join(",", g.Select(x => x.YerelPort).Distinct().OrderBy(x => x)));
            ham.AppendLine("== Süreçler (" + surecler.Count + ")");
            foreach (var s in surecler.OrderBy(s => s.Ad, StringComparer.OrdinalIgnoreCase))
                ham.AppendLine("  " + s.Ad + " (" + s.Pid + ")" + (string.IsNullOrEmpty(s.Yol) ? "" : " " + s.Yol) + (string.IsNullOrEmpty(s.Komut) || !(Kabuk.IsMatch(s.Ad) || Supheli.IsMatch(s.Ad)) ? "" : " :: " + Kisalt(s.Komut, 400)));
            ham.AppendLine("== Güvenlik duvarı"); ham.AppendLine(fw);
            ham.AppendLine("== Ağ profili"); ham.AppendLine(profil);
            ham.AppendLine("== Antivirüs: " + av);
            ham.AppendLine("== Güç planı: " + guc);
            ham.AppendLine("== COM/USB aygıtları: " + com);
            ham.AppendLine("== connect.log son satırlar"); ham.AppendLine(son);

            return new Dictionary<string, object> {
                { "neden", neden },
                { "surum", Program.Surum },
                { "yerel_zaman", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") },
                { "yerel_utc", DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ") },
                { "bulgular", bulgular },
                { "rapor", ham.ToString() },
            };
        }

        static void PingOzet(string baslik, string ip, int adet, List<string> bulgular, StringBuilder sb, bool okc)
        {
            int kayip = 0; var sureler = new List<long>();
            try
            {
                using (var p = new Ping())
                    for (int i = 0; i < adet; i++)
                    {
                        try { var r = p.Send(ip, 1000); if (r.Status == IPStatus.Success) sureler.Add(r.RoundtripTime); else kayip++; }
                        catch { kayip++; }
                        Thread.Sleep(200);
                    }
            }
            catch (Exception ex) { sb.AppendLine("  " + baslik + ": ping yapılamadı: " + ex.Message); return; }
            var ort = sureler.Count > 0 ? sureler.Average() : 0; var enC = sureler.Count > 0 ? sureler.Max() : 0;
            sb.AppendLine("  " + baslik + ": " + adet + " ping, kayıp " + kayip + ", ort " + ort.ToString("0") + " ms, en çok " + enC + " ms · " + string.Join(" ", sureler));
            if (kayip > 0 || enC >= 100 || ort >= 20)
                bulgular.Add((okc ? "KRİTİK" : "UYARI") + ": " + baslik + " bağlantısı kötü: %" + (kayip * 100 / adet) + " kayıp, ort " + ort.ToString("0") + " ms, en çok " + enC + " ms."
                    + (okc ? " → ÖKC'nin Wi-Fi'ı / modemle arası sorunlu (kablo, modeme yakınlık, Wi-Fi uyku ayarı)." : ""));
        }

        static List<Surec> Surecler()
        {
            var l = new List<Surec>();
            try
            {
                using (var q = new ManagementObjectSearcher("SELECT ProcessId,Name,ExecutablePath,CommandLine FROM Win32_Process"))
                    foreach (ManagementObject o in q.Get())
                        using (o)
                        {
                            var n = (o["Name"] as string) ?? "";
                            if (n.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) n = n.Substring(0, n.Length - 4);
                            l.Add(new Surec { Pid = Convert.ToInt32(o["ProcessId"]), Ad = n, Yol = o["ExecutablePath"] as string, Komut = o["CommandLine"] as string });
                        }
                if (l.Count > 0) return l;
            }
            catch (Exception ex) { Gunluk.Yaz("tanı: WMI süreç listesi alınamadı: " + ex.Message); }
            foreach (var p in Process.GetProcesses())
                try { l.Add(new Surec { Pid = p.Id, Ad = p.ProcessName }); } catch { } finally { p.Dispose(); }
            return l;
        }

        static bool SurecBul(List<Surec> l, int pid, out Surec s) { s = l.FirstOrDefault(x => x.Pid == pid); return s != null; }

        static List<Tcp> Netstat()
        {
            var l = new List<Tcp>();
            var c = Komut("netstat", "-ano -p TCP", 15000) ?? "";
            foreach (var satir in c.Split('\n'))
            {
                var p = Regex.Split(satir.Trim(), @"\s+");
                if (p.Length < 5 || !p[0].Equals("TCP", StringComparison.OrdinalIgnoreCase)) continue;
                int pid; if (!int.TryParse(p[4], out pid)) continue;
                var t = new Tcp { Yerel = p[1], Uzak = p[2], Durum = p[3].ToUpperInvariant(), Pid = pid };
                int i = t.Yerel.LastIndexOf(':'); int yp; if (i > 0 && int.TryParse(t.Yerel.Substring(i + 1), out yp)) t.YerelPort = yp;
                int j = t.Uzak.LastIndexOf(':'); if (j > 0) t.UzakIp = t.Uzak.Substring(0, j);
                if (t.UzakIp == "0.0.0.0" || t.UzakIp == "*") t.UzakIp = null;
                // Türkçe Windows durum adları
                if (t.Durum == "DİNLİYOR" || t.Durum == "DINLIYOR") t.Durum = "LISTENING";
                if (t.Durum == "KURULDU") t.Durum = "ESTABLISHED";
                l.Add(t);
            }
            return l;
        }

        static string Komut(string exe, string arg, int zamanMs)
        {
            try
            {
                var si = new ProcessStartInfo(exe, arg)
                {
                    UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = false,
                    StandardOutputEncoding = Encoding.GetEncoding(CultureInfo.CurrentCulture.TextInfo.OEMCodePage),
                };
                using (var p = Process.Start(si))
                {
                    var cikti = p.StandardOutput.ReadToEndAsync();
                    if (!p.WaitForExit(zamanMs)) { try { p.Kill(); } catch { } return "(zaman aşımı: " + exe + ")"; }
                    return cikti.Result;
                }
            }
            catch (Exception ex) { return "(" + exe + " çalıştırılamadı: " + ex.Message + ")"; }
        }

        static string Wmi(string kapsam, string sorgu, string alan)
        {
            try
            {
                var l = new List<string>();
                using (var q = new ManagementObjectSearcher(kapsam, sorgu))
                    foreach (ManagementObject o in q.Get()) using (o) l.Add(Convert.ToString(o[alan]));
                return l.Count == 0 ? "-" : string.Join(" | ", l);
            }
            catch (Exception ex) { return "(okunamadı: " + ex.Message + ")"; }
        }

        static List<string> SonSatirlar(string yol, int adet)
        {
            using (var fs = new FileStream(yol, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                long bas = Math.Max(0, fs.Length - 1024 * 1024);
                fs.Seek(bas, SeekOrigin.Begin);
                using (var r = new StreamReader(fs, new UTF8Encoding(false)))
                {
                    var l = r.ReadToEnd().Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries).ToList();
                    if (bas > 0 && l.Count > 0) l.RemoveAt(0);
                    return l.Skip(Math.Max(0, l.Count - adet)).ToList();
                }
            }
        }

        static int MaskeUzunluk(UnicastIPAddressInformation u)
        {
            try { return u.PrefixLength; } catch { return 0; }
        }

        static string Kisalt(string s, int n) { return s == null ? "" : (s.Length <= n ? s : s.Substring(0, n) + "…"); }
    }
}
