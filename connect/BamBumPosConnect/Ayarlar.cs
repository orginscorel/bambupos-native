// Komut satırı + cihaz bağlantı ayarları.
// Öncelik: komut satırı (--serial/--port/--listen-ip/--app-no) > sunucu heartbeat yanıtı
// (fiscal_terminals) > yerel önbellek (<data-dir>\cihaz-ayar.json; sunucuya ulaşılamazsa açılışta).

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace BamBumPos.Connect
{
    internal sealed class Ayarlar
    {
        public string Sunucu;              // https://...
        public string Token;               // X-Agent-Token (PrintAgent jetonu)
        public string VeriDizini;          // durum.json, connect.log, defter.json
        public string SdkDizini;           // InposExt.Net.dll + inposext.dll + Qt/OpenSSL (varsayılan: exe dizini)
        public string SeriNo;              // --serial (12 karakter sicil no)
        public string DinlemeIp;           // --listen-ip
        public int? Port;                  // --port
        public uint? UygulamaNo;           // --app-no (GMP3 uygulama no; test cihazı 1)
        public bool TusKilidi = true;      // --no-key-block ile kapatılır
        public int KartBeklemeSn = 120;    // --card-wait
        public int YoklamaMs = 1000;       // --poll (sn) — 2026-12-08: 3 sn → 1 sn (yalnız sunucu isteği; cihaza gitmez)
        public int HeartbeatMs = 15000;
        public bool KendiniSina;           // --self-test
        public bool Durdur;                // --stop
        public bool SurumGoster;           // --version

        public static string VarsayilanVeriDizini()
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BamBumPOS", "connect");
        }

        public static string ExeDizini() { return AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/'); }

        /// <summary>Argümanları okur; hata varsa hata mesajını döndürür.</summary>
        public static Ayarlar Oku(string[] args, out string hata)
        {
            hata = null;
            var a = new Ayarlar();
            for (int i = 0; i < args.Length; i++)
            {
                string k = args[i];
                Func<string> deger = () =>
                {
                    if (i + 1 >= args.Length) throw new ArgumentException(k + " için değer eksik");
                    return args[++i];
                };
                try
                {
                    switch (k)
                    {
                        case "--server": a.Sunucu = deger().TrimEnd('/'); break;
                        case "--token": a.Token = deger(); break;
                        case "--data-dir": a.VeriDizini = deger(); break;
                        case "--sdk-dir": a.SdkDizini = deger(); break;
                        case "--serial": a.SeriNo = deger().Trim().ToUpperInvariant(); break;
                        case "--listen-ip": a.DinlemeIp = deger().Trim(); break;
                        case "--port": a.Port = int.Parse(deger(), CultureInfo.InvariantCulture); break;
                        case "--app-no": a.UygulamaNo = uint.Parse(deger(), CultureInfo.InvariantCulture); break;
                        case "--card-wait": a.KartBeklemeSn = Math.Max(30, int.Parse(deger(), CultureInfo.InvariantCulture)); break;
                        case "--poll": a.YoklamaMs = Math.Max(1, int.Parse(deger(), CultureInfo.InvariantCulture)) * 1000; break;
                        case "--no-key-block": a.TusKilidi = false; break;
                        case "--self-test": a.KendiniSina = true; break;
                        case "--stop": a.Durdur = true; break;
                        case "--version": a.SurumGoster = true; break;
                        default: throw new ArgumentException("bilinmeyen argüman: " + k);
                    }
                }
                catch (Exception ex) { hata = ex.Message; return a; }
            }

            if (string.IsNullOrEmpty(a.VeriDizini)) a.VeriDizini = VarsayilanVeriDizini();
            if (string.IsNullOrEmpty(a.SdkDizini)) a.SdkDizini = ExeDizini();

            if (a.KendiniSina || a.Durdur || a.SurumGoster) return a;

            if (string.IsNullOrEmpty(a.Sunucu)) { hata = "--server zorunlu"; return a; }
            if (string.IsNullOrEmpty(a.Token)) { hata = "--token zorunlu"; return a; }
            Uri u;
            if (!Uri.TryCreate(a.Sunucu, UriKind.Absolute, out u)) { hata = "--server geçerli bir adres değil"; return a; }
            bool yerel = u.IsLoopback;
            if (u.Scheme != Uri.UriSchemeHttps && !(yerel && u.Scheme == Uri.UriSchemeHttp))
            { hata = "--server https olmalı"; return a; }
            if (a.SeriNo != null && a.SeriNo.Length != 12) { hata = "--serial 12 karakter olmalı (cihaz sicil no)"; return a; }
            if (a.Port.HasValue && (a.Port < 1 || a.Port > 65535)) { hata = "--port geçersiz"; return a; }
            return a;
        }
    }

    /// <summary>Cihaza bağlanmak için çözülmüş ayar (inposext_initialize parametreleri).</summary>
    internal sealed class CihazAyari
    {
        public string SeriNo;        // 12 karakter
        public string DinlemeIp;     // PC'nin dinlediği IP (0.0.0.0 = tüm arayüzler)
        public int Port;             // eşlemede cihaza girilen port
        public uint UygulamaNo;      // GMP3 harici uygulama no
        public long? TerminalId;     // fiscal_terminals.id (iş eşlemesi)
        public string Kaynak;        // cli | sunucu | onbellek
        public string Not;           // ör. "device_ip yerel değil → 0.0.0.0"

        public bool Gecerli { get { return !string.IsNullOrEmpty(SeriNo) && SeriNo.Length == 12 && Port > 0; } }

        public string Anahtar() { return SeriNo + "|" + DinlemeIp + "|" + Port + "|" + UygulamaNo; }

        public const int VarsayilanPort = 59000; // ExtTest/inposgmp3 öntanımlı port

        /// <summary>Sunucunun device_ip alanı bu PC'nin adresi ise dinleme IP'si olarak kullanılır;
        /// değilse (ör. cihazın kendi IP'si girilmiş) 0.0.0.0 — inposext PC'de SUNUCU rolündedir.</summary>
        public static string DinlemeIpCoz(string ip, out string not)
        {
            not = null;
            if (string.IsNullOrWhiteSpace(ip)) return "0.0.0.0";
            ip = ip.Trim();
            IPAddress adr;
            if (!IPAddress.TryParse(ip, out adr) || adr.AddressFamily != AddressFamily.InterNetwork)
            { not = "geçersiz IP '" + ip + "' → 0.0.0.0"; return "0.0.0.0"; }
            if (ip == "0.0.0.0") return ip;
            try
            {
                foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
                    foreach (var ua in ni.GetIPProperties().UnicastAddresses)
                        if (ua.Address.Equals(adr)) return ip;
            }
            catch { }
            // Cihazın IP'si girilmişse: bu PC'nin AYNI ağdaki (ilk 3 hane) adresi kullanılır.
            // 0.0.0.0 son çare — inposext eşlemede kayıtlı PC adresini bekler.
            var on = adr.GetAddressBytes();
            try
            {
                foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (ni.OperationalStatus != OperationalStatus.Up || ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                    foreach (var ua in ni.GetIPProperties().UnicastAddresses)
                    {
                        if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                        var b = ua.Address.GetAddressBytes();
                        if (b[0] == on[0] && b[1] == on[1] && b[2] == on[2])
                        {
                            not = "'" + ip + "' bu bilgisayarın adresi değil → aynı ağdaki " + ua.Address + " dinleniyor";
                            return ua.Address.ToString();
                        }
                    }
                }
            }
            catch { }
            not = "'" + ip + "' bu bilgisayarın adresi değil ve aynı ağda adres yok → 0.0.0.0 dinleniyor";
            return "0.0.0.0";
        }

        public Dictionary<string, object> Sozluk()
        {
            return new Dictionary<string, object> {
                { "serial", SeriNo }, { "listen_ip", DinlemeIp }, { "port", Port }, { "app_no", UygulamaNo },
                { "terminal_id", TerminalId }, { "kaynak", Kaynak }, { "not", Not },
            };
        }

        public static CihazAyari Sozlukten(Dictionary<string, object> d)
        {
            if (d == null) return null;
            var c = new CihazAyari
            {
                SeriNo = Js.Str(Js.Al(d, "serial")),
                DinlemeIp = Js.Str(Js.Al(d, "listen_ip")) ?? "0.0.0.0",
                Port = (int)(Js.Long(Js.Al(d, "port")) ?? VarsayilanPort),
                UygulamaNo = (uint)(Js.Long(Js.Al(d, "app_no")) ?? 1),
                TerminalId = Js.Long(Js.Al(d, "terminal_id")),
                Kaynak = "onbellek",
                Not = Js.Str(Js.Al(d, "not")),
            };
            return c.Gecerli ? c : null;
        }
    }
}
