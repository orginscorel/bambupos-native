// Sunucu HTTP sözleşmesi (FiscalAgentController — X-Agent-Token):
//   POST /api/v1/fiscal/agent/heartbeat   {terminals:[{serial,online,ecr_state,sdk_version,...}], sections:[{section_no,vat_rate,name}]}
//        → {ok, poll_seconds, terminals:[{id,uuid,branch_id,serial_no,device_ip,listen_port,gmp3_application_no}], belirsiz_ack}
//   GET  /api/v1/fiscal/agent/jobs?limit=1 → {jobs:[{id,uuid,idempotency_key,command,terminal_id,amount_minor,payment_type,payload}]}
//   POST /api/v1/fiscal/agent/jobs/{id}/ack {ok, result, error, belirsiz} → {ok, status}
//   GET  /api/v1/fiscal/agent/jobs/{id}/iptal → {iptal} (kasadan sonlandırma, 2026-12-08)

using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;

namespace BamBumPos.Connect
{
    internal sealed class HttpYanit
    {
        public int Kod;
        public Dictionary<string, object> Govde;
        public string Hata;
        public bool Basarili { get { return Kod >= 200 && Kod < 300; } }
    }

    internal sealed class SunucuIstemci : IDisposable
    {
        readonly HttpClient _http;

        public SunucuIstemci(string sunucu, string token)
        {
            // Win7/8.1: TLS 1.2 açıkça istenir.
            try { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
            _http = new HttpClient { BaseAddress = new Uri(sunucu + "/"), Timeout = TimeSpan.FromSeconds(20) };
            _http.DefaultRequestHeaders.Add("X-Agent-Token", token);
            _http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            _http.DefaultRequestHeaders.UserAgent.ParseAdd("bambumpos-connect/" + Program.Surum);
        }

        HttpYanit Gonder(HttpMethod yontem, string yol, object govde)
        {
            var y = new HttpYanit();
            try
            {
                using (var istek = new HttpRequestMessage(yontem, yol.TrimStart('/')))
                {
                    if (govde != null)
                        istek.Content = new StringContent(Js.Yaz(govde), Encoding.UTF8, "application/json");
                    using (var r = _http.SendAsync(istek).GetAwaiter().GetResult())
                    {
                        y.Kod = (int)r.StatusCode;
                        var metin = r.Content.ReadAsStringAsync().GetAwaiter().GetResult();
                        try { y.Govde = Js.Sozluk(Js.Oku(metin)); } catch { y.Govde = null; }
                        if (!y.Basarili)
                            y.Hata = "HTTP " + y.Kod + " " + (Js.Str(Js.Al(y.Govde, "message")) ?? Kisalt(metin, 200));
                    }
                }
            }
            catch (Exception ex)
            {
                y.Kod = 0;
                var ic = ex;
                while (ic.InnerException != null) ic = ic.InnerException;
                y.Hata = "Sunucuya ulaşılamadı: " + ic.Message;
            }
            return y;
        }

        static string Kisalt(string s, int n) { return s == null ? "" : (s.Length <= n ? s : s.Substring(0, n)); }

        public HttpYanit Tani(object govde) { return Gonder(HttpMethod.Post, "api/v1/fiscal/agent/tani", govde); }
        /// <summary>connect.log yükleme (2027-01-01): yönetimden "connect.log'u getir".</summary>
        public HttpYanit Log(object govde) { return Gonder(HttpMethod.Post, "api/v1/fiscal/agent/log", govde); }

        public HttpYanit Heartbeat(object govde) { return Gonder(HttpMethod.Post, "api/v1/fiscal/agent/heartbeat", govde); }

        /// <summary>İş çek. bekleSn &gt; 0: UZUN YOKLAMA (2026-12-09) — sunucu iş gelene kadar en çok bu kadar bekletir,
        /// iş gelir gelmez döner (eski sunucu yok sayar, hemen döner).</summary>
        public HttpYanit Isler(int limit, int bekleSn = 0)
        {
            return Gonder(HttpMethod.Get, "api/v1/fiscal/agent/jobs?limit=" + limit + (bekleSn > 0 ? "&bekle=" + bekleSn : ""), null);
        }

        public HttpYanit Ack(long isId, object govde) { return Gonder(HttpMethod.Post, "api/v1/fiscal/agent/jobs/" + isId + "/ack", govde); }

        /// <summary>Kasadan iptal istendi mi (2026-12-08)? Satış sürerken birkaç saniyede bir sorulur.
        /// Sunucuya ulaşılamazsa false (iptal varsayılmaz; satış kendi akışında sürer).</summary>
        public bool IptalIstendi(long isId)
        {
            try
            {
                using (var cts = new System.Threading.CancellationTokenSource(TimeSpan.FromSeconds(4)))
                using (var istek = new HttpRequestMessage(HttpMethod.Get, "api/v1/fiscal/agent/jobs/" + isId + "/iptal"))
                using (var r = _http.SendAsync(istek, cts.Token).GetAwaiter().GetResult())
                {
                    if (!r.IsSuccessStatusCode) return false;
                    var g = Js.Sozluk(Js.Oku(r.Content.ReadAsStringAsync().GetAwaiter().GetResult()));
                    // KONTROL ET (2027-01-01): kasiyer "Kontrol et" dedi → satış işleyicisi cihazdan hemen doğrular.
                    if (Js.Bool(Js.Al(g, "kontrol"))) SatisIsleyici.KontrolIstendi = true;
                    return Js.Bool(Js.Al(g, "iptal"));
                }
            }
            catch { return false; }
        }

        public void Dispose() { _http.Dispose(); }
    }
}
