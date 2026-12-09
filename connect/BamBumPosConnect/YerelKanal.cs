// YEREL KANAL (2026-12-09) — aynı bilgisayardaki BamBumPOS uygulaması Connect'in canlı
// durumunu internetten geçmeden okur: http://127.0.0.1:<port>/durum
//
// SALT-OKUR: yalnız durum verir; ödeme / satış / iptal BURADAN YAPILAMAZ. Ödemenin tek
// kaynağı sunucudur (çift tahsilat riski yok). Uygulama bu kanalla cihaz aşamasını anında
// gösterir ve iş bitince (ack gidince) sunucuya hemen sorar → pencere beklemeden kapanır.
//
// Yalnız loopback (127.0.0.1) dinlenir: ağdan erişilemez, güvenlik duvarı sormaz.
// Tarayıcıdan okunmaya karşı Host denetlenir, Origin başlığı olan istek reddedilir.
using System;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace BamBumPos.Connect
{
    internal static class YerelKanal
    {
        public const int IlkPort = 47219;
        const int PortSayisi = 5;

        public static void Calistir(WaitHandle dur)
        {
            TcpListener dinleyici = null;
            int port = 0;
            for (int p = IlkPort; p < IlkPort + PortSayisi && dinleyici == null; p++)
            {
                try
                {
                    var d = new TcpListener(IPAddress.Loopback, p);
                    d.Start(16);
                    dinleyici = d;
                    port = p;
                }
                catch (SocketException) { }
            }
            if (dinleyici == null)
            {
                Gunluk.Yaz("yerel kanal açılamadı (" + IlkPort + "-" + (IlkPort + PortSayisi - 1) + " dolu); uygulama sunucu üzerinden çalışır");
                return;
            }
            Durum.O.Guncelle(x => x.YerelPort = port);
            Gunluk.Yaz("yerel kanal 127.0.0.1:" + port);

            // Kapanışta dinleyiciyi durdur (AcceptTcpClient bloklamasını kırar).
            ThreadPool.RegisterWaitForSingleObject(dur, (s, t) => { try { dinleyici.Stop(); } catch { } }, null, -1, true);

            while (true)
            {
                TcpClient c;
                try { c = dinleyici.AcceptTcpClient(); }
                catch (Exception)
                {
                    if (dur.WaitOne(0)) return;
                    Thread.Sleep(200);
                    continue;
                }
                ThreadPool.QueueUserWorkItem(_ => Yanitla(c));
            }
        }

        static void Yanitla(TcpClient c)
        {
            try
            {
                using (c)
                {
                    c.ReceiveTimeout = 2000;
                    c.SendTimeout = 2000;
                    var s = c.GetStream();
                    var istek = BasligiOku(s);
                    int kod;
                    string govde;
                    Yonlendir(istek, out kod, out govde);
                    var b = Encoding.UTF8.GetBytes(govde);
                    var bas = "HTTP/1.1 " + kod + (kod == 200 ? " OK" : kod == 403 ? " Forbidden" : " Not Found") + "\r\n"
                              + "Content-Type: application/json; charset=utf-8\r\n"
                              + "Cache-Control: no-store\r\n"
                              + "Connection: close\r\n"
                              + "Content-Length: " + b.Length + "\r\n\r\n";
                    var hb = Encoding.ASCII.GetBytes(bas);
                    s.Write(hb, 0, hb.Length);
                    s.Write(b, 0, b.Length);
                    s.Flush();
                }
            }
            catch (Exception ex)
            {
                Gunluk.Yaz("yerel kanal yanıt hatası: " + ex.Message);
            }
        }

        /// <summary>İstek başlığını okur (en çok 8 KB; gövde okunmaz).</summary>
        static string BasligiOku(NetworkStream s)
        {
            var tampon = new byte[8192];
            int n = 0;
            while (n < tampon.Length)
            {
                int r = s.Read(tampon, n, tampon.Length - n);
                if (r <= 0) break;
                n += r;
                var metin = Encoding.ASCII.GetString(tampon, 0, n);
                if (metin.IndexOf("\r\n\r\n", StringComparison.Ordinal) >= 0) return metin;
            }
            return Encoding.ASCII.GetString(tampon, 0, n);
        }

        static void Yonlendir(string istek, out int kod, out string govde)
        {
            kod = 404;
            govde = "{\"hata\":\"yok\"}";
            if (string.IsNullOrEmpty(istek)) return;
            var satirlar = istek.Split(new[] { "\r\n" }, StringSplitOptions.None);
            var ilk = satirlar[0].Split(' ');
            if (ilk.Length < 2) return;

            string host = null;
            bool origin = false;
            for (int i = 1; i < satirlar.Length; i++)
            {
                var sat = satirlar[i];
                int k = sat.IndexOf(':');
                if (k <= 0) continue;
                var ad = sat.Substring(0, k).Trim().ToLowerInvariant();
                var deger = sat.Substring(k + 1).Trim().ToLowerInvariant();
                if (ad == "host") host = deger;
                else if (ad == "origin") origin = true;
            }
            // Tarayıcı (başka site) ve DNS rebinding: yalnız loopback adı, Origin'siz istek.
            bool hostTamam = host != null && (host.StartsWith("127.0.0.1", StringComparison.Ordinal) || host.StartsWith("localhost", StringComparison.Ordinal));
            if (!hostTamam || origin)
            {
                kod = 403;
                govde = "{\"hata\":\"izin yok\"}";
                return;
            }

            var yol = ilk[1];
            int q = yol.IndexOf('?');
            if (q >= 0) yol = yol.Substring(0, q);
            if (ilk[0] == "GET" && yol == "/durum")
            {
                kod = 200;
                govde = Js.Yaz(Durum.O.Sozluk());
            }
        }
    }
}
