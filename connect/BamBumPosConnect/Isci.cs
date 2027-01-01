// İŞÇİ — iki iş parçacığı:
//   • Heartbeat (15 sn): önbellekteki cihaz durumu + kısımlar → sunucu; yanıttaki terminal ayarları alınır.
//     SDK'ya DOKUNMAZ (inposext çağrıları yalnız cihaz iş parçacığında).
//   • Cihaz (STA): SDK yükleme, bağlantı kontrolü, bekleyen ack'ler, iş çekme/işleme, belirsiz izleme.
// Kapanışta (dur olayı) cihaz iş parçacığı UnblockEcrKeys + CloseAll yapar.

using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace BamBumPos.Connect
{
    internal sealed class Isci
    {
        readonly Ayarlar _a;
        readonly SunucuIstemci _sunucu;
        readonly Defter _defter;
        readonly WaitHandle _dur;
        readonly object _ayarKilit = new object();
        CihazAyari _sunucuAyari;          // heartbeat'ten gelen
        readonly DateTime _baslangic = DateTime.UtcNow;
        bool _ilkTani;
        InposSdk _sdk;
        Cihaz _cihaz;
        SatisIsleyici _isleyici;
        DateTime _sonSdkDenemesi = DateTime.MinValue;
        DateTime _sonGunlukTemizlik = DateTime.MinValue;
        DateTime _sonIzleme = DateTime.MinValue;
        volatile bool _sunucuBelirsizDestekli;
        bool _acilisKurtarmaYapildi;

        public Isci(Ayarlar a, WaitHandle dur)
        {
            _a = a;
            _dur = dur;
            _sunucu = new SunucuIstemci(a.Sunucu, a.Token);
            _defter = new Defter(a.VeriDizini);
            var onbellek = OnbellektenOku();
            if (onbellek != null) _sunucuAyari = onbellek;
        }

        bool Durdu { get { return _dur.WaitOne(0); } }

        // =====================================================================
        // HEARTBEAT
        // =====================================================================

        public void HeartbeatDongusu()
        {
            // Aşama değişince (kart bekleniyor → Giriş'e basın…) erken gönderilir; en sık 1,5 sn'de bir.
            var olaylar = new WaitHandle[] { _dur, SatisIsleyici.AsamaOlayi };
            while (true)
            {
                var son = DateTime.UtcNow;
                try { Heartbeat(); }
                catch (Exception ex) { Gunluk.Hata("heartbeat", ex); }
                if (WaitHandle.WaitAny(olaylar, _a.HeartbeatMs) == 0) break;
                var kalan = 1500 - (int)(DateTime.UtcNow - son).TotalMilliseconds;
                if (kalan > 0 && _dur.WaitOne(kalan)) break;
            }
        }

        // 1.1.5: kasada açık başka POS / yazarkasa programları (Kardo vb.) — yönetimde uyarı olarak gösterilir.
        static readonly System.Text.RegularExpressions.Regex DigerPos = new System.Text.RegularExpressions.Regex(
            @"^(kardo|exttest|inposgmp3|samba|adisyo|pavo|hugin)", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        string[] _digerPos = new string[0];
        DateTime _digerPosZaman = DateTime.MinValue;

        string[] DigerPosProgramlari()
        {
            if ((DateTime.UtcNow - _digerPosZaman).TotalSeconds < 60) return _digerPos;
            _digerPosZaman = DateTime.UtcNow;
            try
            {
                var adlar = new List<string>();
                foreach (var p in System.Diagnostics.Process.GetProcesses())
                {
                    try { if (DigerPos.IsMatch(p.ProcessName)) adlar.Add(p.ProcessName); } catch { }
                    finally { p.Dispose(); }
                }
                _digerPos = adlar.GroupBy(x => x, StringComparer.OrdinalIgnoreCase)
                    .Select(g => g.Count() > 1 ? g.Key + " ×" + g.Count() : g.Key).OrderBy(x => x).ToArray();
            }
            catch (Exception ex) { Gunluk.Yaz("süreç listesi okunamadı: " + ex.Message); }
            return _digerPos;
        }

        void Heartbeat()
        {
            bool sdk = Durum.O.Oku(x => x.Sdk);
            bool bagli = Durum.O.Oku(x => x.Bagli);
            int ecr = Durum.O.Oku(x => x.EcrState);
            var seri = Durum.O.Oku(x => x.CihazSeri);
            // "online" = SDK yüklü + cihazla bağlantı canlı (son kontrol başarılı). Ajan ayakta ama cihaz
            // kullanılamıyorsa online=false gider → FiscalGate kapanır (sahte "hazır" yok).
            bool online = sdk && bagli && ecr >= 0 && ecr != Ecr.Initialization;
            var terminal = new Dictionary<string, object> {
                { "serial", seri ?? "" }, { "online", online },
                { "ecr_state", ecr >= 0 ? Ecr.Ad(ecr) : null },
                { "sdk_version", Durum.O.Oku(x => x.SdkSurum) },
                { "agent", "bambumpos-connect/" + Program.Surum },
                { "sdk_ok", sdk }, { "mesaj", Durum.O.Oku(x => x.SdkMesaj ?? x.SonHata ?? x.Asama) },
                { "diger_pos", DigerPosProgramlari() },
            };
            var govde = new Dictionary<string, object> {
                { "terminals", new object[] { terminal } },
                { "sections", Durum.O.Oku(x => x.Kisimlar.ToArray()) },
                // Teslim kaybı kurtarma: sunucu, aldı sanıp defterde olmayan işi yeniden kuyruğa alır.
                { "defter_isleri", _defter.SonIdler(200) },
            };
            var y = _sunucu.Heartbeat(govde);
            if (!y.Basarili)
            {
                Durum.O.Guncelle(x => x.SunucuHata = y.Hata);
                Gunluk.Yaz("heartbeat başarısız: " + y.Hata);
                return;
            }
            _sunucuBelirsizDestekli = Js.Bool(Js.Al(y.Govde, "belirsiz_ack"));
            // 1.1.8 YÖNETEN BİLGİSAYAR: ÖKC'yi başka bilgisayar yönetiyorsa bu bilgisayar beklemede (iş almaz).
            bool yonetmiyor = Js.Bool(Js.Al(y.Govde, "yonetmiyor"));
            string yoneten = yonetmiyor ? (Js.Str(Js.Al(y.Govde, "yoneten_bilgisayar")) ?? "başka bir bilgisayar") : null;
            bool oncekiYonetmiyor = Durum.O.Oku(x => x.YonetenBaska != null);
            if (yonetmiyor != oncekiYonetmiyor)
                Gunluk.Yaz(yonetmiyor ? "ÖKC'yi " + yoneten + " yönetiyor → bu bilgisayar beklemede" : "ÖKC yönetimi bu bilgisayarda");
            Durum.O.Guncelle(x => { x.SunucuHata = null; x.SonHeartbeat = DateTime.UtcNow; x.SunucuBelirsizDestekli = _sunucuBelirsizDestekli; x.YonetenBaska = yoneten; });

            // TANI (2027-01-01): sunucu isterse / sık zaman aşımında / açılıştan 90 sn sonra bir kez.
            try
            {
                CihazAyari tAyar; lock (_ayarKilit) tAyar = _sunucuAyari;
                if (Js.Bool(Js.Al(y.Govde, "log_iste"))) Tani.LogGonder(_sunucu);
                if (Js.Bool(Js.Al(y.Govde, "tani_iste"))) Tani.Tetikle(_sunucu, "sunucu", tAyar);
                else if (Tani.OtomatikGerekli()) Tani.Tetikle(_sunucu, "otomatik", tAyar);
                else if (!_ilkTani && (DateTime.UtcNow - _baslangic).TotalSeconds >= 90) { _ilkTani = true; Tani.Tetikle(_sunucu, "acilis", tAyar); }
            }
            catch (Exception ex) { Gunluk.Hata("tanı tetik", ex); }

            var secilen = TerminalSec(Js.Liste(Js.Al(y.Govde, "terminals")));
            if (secilen != null)
            {
                lock (_ayarKilit)
                {
                    bool degisti = _sunucuAyari == null || _sunucuAyari.Anahtar() != secilen.Anahtar() || _sunucuAyari.TerminalId != secilen.TerminalId;
                    _sunucuAyari = secilen;
                    if (degisti) OnbellegeYaz(secilen);
                }
            }
        }

        CihazAyari TerminalSec(List<object> liste)
        {
            var adaylar = new List<Dictionary<string, object>>();
            foreach (var o in liste)
            {
                var t = Js.Sozluk(o);
                if (t == null) continue;
                var seri = (Js.Str(Js.Al(t, "serial_no")) ?? "").Trim().ToUpperInvariant();
                if (seri.Length != 12) continue;
                adaylar.Add(t);
            }
            Dictionary<string, object> s = null;
            if (!string.IsNullOrEmpty(_a.SeriNo))
                s = adaylar.FirstOrDefault(a2 => (Js.Str(Js.Al(a2, "serial_no")) ?? "").Trim().ToUpperInvariant() == _a.SeriNo);
            else if (adaylar.Count > 0)
            {
                s = adaylar[0];
                if (adaylar.Count > 1) Gunluk.Yaz("birden çok aktif terminal; ilki seçildi (" + Js.Str(Js.Al(s, "serial_no")) + "). --serial ile belirtin.");
            }
            if (s == null) return null;
            string not;
            var c = new CihazAyari
            {
                SeriNo = (Js.Str(Js.Al(s, "serial_no")) ?? "").Trim().ToUpperInvariant(),
                DinlemeIp = CihazAyari.DinlemeIpCoz(Js.Str(Js.Al(s, "device_ip")), out not),
                Port = (int)(Js.Long(Js.Al(s, "listen_port")) ?? CihazAyari.VarsayilanPort),
                UygulamaNo = (uint)(Js.Long(Js.Al(s, "gmp3_application_no")) ?? 1),
                TerminalId = Js.Long(Js.Al(s, "id")),
                Kaynak = "sunucu",
                Not = not,
            };
            return c.Gecerli ? c : null;
        }

        string OnbellekYolu { get { return Path.Combine(_a.VeriDizini, "cihaz-ayar.json"); } }

        CihazAyari OnbellektenOku()
        {
            try { return File.Exists(OnbellekYolu) ? CihazAyari.Sozlukten(Js.Sozluk(Js.Oku(File.ReadAllText(OnbellekYolu)))) : null; }
            catch { return null; }
        }

        void OnbellegeYaz(CihazAyari c)
        {
            try { Js.DosyayaYaz(OnbellekYolu, Js.Yaz(c.Sozluk())); } catch (Exception ex) { Gunluk.Hata("cihaz-ayar.json", ex); }
        }

        /// <summary>Komut satırı > sunucu > önbellek birleşimi.</summary>
        CihazAyari EtkinAyar()
        {
            CihazAyari temel;
            lock (_ayarKilit) temel = _sunucuAyari;
            var c = new CihazAyari
            {
                SeriNo = _a.SeriNo ?? (temel != null ? temel.SeriNo : null),
                Port = _a.Port ?? (temel != null ? temel.Port : CihazAyari.VarsayilanPort),
                UygulamaNo = _a.UygulamaNo ?? (temel != null ? temel.UygulamaNo : 1),
                TerminalId = temel != null ? temel.TerminalId : null,
                Kaynak = (_a.SeriNo != null || _a.Port.HasValue || _a.DinlemeIp != null || _a.UygulamaNo.HasValue) ? "cli" : (temel != null ? temel.Kaynak : null),
            };
            string not = temel != null ? temel.Not : null;
            c.DinlemeIp = _a.DinlemeIp != null ? CihazAyari.DinlemeIpCoz(_a.DinlemeIp, out not) : (temel != null ? temel.DinlemeIp : "0.0.0.0");
            c.Not = not;
            return c.Gecerli ? c : null;
        }

        // =====================================================================
        // CİHAZ İŞ PARÇACIĞI
        // =====================================================================

        public void CihazDongusu()
        {
            Gunluk.UreticiGunlukleriniTemizle(_a.SdkDizini, Ayarlar.ExeDizini(), Environment.CurrentDirectory);
            do
            {
                try { Tur(); }
                catch (Exception ex)
                {
                    Gunluk.Hata("cihaz döngüsü", ex);
                    if (InposSdk.KaliciMi(ex)) SdkDusur(ex);
                    else Durum.O.Hata("Beklenmeyen hata: " + ex.Message);
                }
                finally { Durum.O.Guncelle(d => d.IslenenIs = null); }
            } while (!_dur.WaitOne(_uzunYoklama ? 20 : _a.YoklamaMs)); // uzun yoklamada sunucu zaten bekletti

            // Temiz çıkış: tuş kilidini aç, bağlantıyı kapat.
            try { if (_cihaz != null) _cihaz.Kapat(); } catch (Exception ex) { Gunluk.Hata("kapanış", ex); }
            Gunluk.Yaz("cihaz iş parçacığı bitti");
        }

        void SdkDusur(Exception ex)
        {
            var m = InposSdk.YuklemeHatasiMesaji(ex);
            Durum.O.Guncelle(d => { d.Sdk = false; d.SdkMesaj = m; d.Bagli = false; d.EcrState = -1; d.SaleState = -1; });
            Durum.O.Hata(m);
            _sdk = null; _cihaz = null; _isleyici = null;
        }

        /// <summary>Son iş isteğinde sunucu uzun yoklamayı uyguladı mı (2026-12-09).</summary>
        bool _uzunYoklama;
        const int UzunYoklamaSn = 6;

        void Tur()
        {
            _uzunYoklama = false;
            if ((DateTime.UtcNow - _sonGunlukTemizlik).TotalMinutes >= 10)
            {
                _sonGunlukTemizlik = DateTime.UtcNow;
                Gunluk.UreticiGunlukleriniTemizle(_a.SdkDizini, Ayarlar.ExeDizini(), Environment.CurrentDirectory);
            }

            // Ack kuyruğu SDK'dan bağımsız (sunucuya ulaşınca gider).
            BekleyenAckleriGonder();

            if (_sdk == null)
            {
                // Dosyalar sonradan (ev sahibi uygulama indirince) gelebilir → dakikada bir tekrar dene.
                if ((DateTime.UtcNow - _sonSdkDenemesi).TotalSeconds < 60) return;
                _sonSdkDenemesi = DateTime.UtcNow;
                try
                {
                    var sdk = InposSdk.Yukle(_a.SdkDizini, true);
                    var surum = sdk.Version(); // yerel inposext.dll burada yüklenir (VC++ eksikse DllNotFound)
                    _sdk = sdk;
                    _cihaz = new Cihaz(sdk, _a);
                    _isleyici = new SatisIsleyici(_cihaz, _a, _defter);
                    Durum.O.Guncelle(d => { d.Sdk = true; d.SdkSurum = surum; d.SdkMesaj = null; d.SonHata = null; });
                    Gunluk.Yaz("İnPOS SDK yüklendi, sürüm " + surum + " (" + _a.SdkDizini + ")");
                }
                catch (Exception ex)
                {
                    SdkDusur(ex);
                    return;
                }
            }

            var ayar = EtkinAyar();
            if (ayar == null)
            {
                Durum.O.Guncelle(d => { d.Asama = "Cihaz ayarı bekleniyor (sicil no / port — işletme panelinde İnPOS ayarı)"; d.Bagli = false; });
                return;
            }
            _cihaz.AyarUygula(ayar);
            _cihaz.BaglantiKontrol();

            if (!_acilisKurtarmaYapildi) { AcilisKurtarma(); _acilisKurtarmaYapildi = true; }

            // İşler (birer birer — claim edilen iş beklemesin).
            if (Durdu) return;
            var y = _sunucu.Isler(1, UzunYoklamaSn);
            if (!y.Basarili) { Durum.O.Guncelle(d => d.SunucuHata = y.Hata); return; }
            _uzunYoklama = Js.Bool(Js.Al(y.Govde, "uzun"));
            foreach (var o in Js.Liste(Js.Al(y.Govde, "jobs")))
            {
                var jd = Js.Sozluk(o);
                if (jd == null) continue;
                // Tuşlar YALNIZ iş sürerken kilitli (2026-12-06): sürekli kilit cihazı "donmuş"
                // gösteriyordu; personel işler arasında cihazı serbestçe kullanabilmeli.
                // Yeni satıştan ÖNCE belirsiz kalan satış kanıtlanmaya çalışılır (yeni satış açılınca
                // fiş no karşılaştırması güvenilmez olur → kanıt fırsatı kaçar).
                if (_defter.Durumda("belirsiz").Count > 0) { try { BelirsizleriIzle(); } catch (Exception ex) { Gunluk.Hata("belirsiz izleme", ex); } }
                _cihaz.IsBasladi();
                try
                {
                    var mis = MaliIs.Coz(jd);
                    if (mis != null && mis.Komut == "sale") { try { _cihaz.IsOncesiYokla(); } catch (Exception ex) { Gunluk.Hata("satış öncesi yoklama", ex); } }
                    IsIsle(mis);
                }
                finally { _cihaz.IsBitti(); }
                if (Durdu) return;
            }

            // 2027-01-01: belirsiz satış kanıtı 10 sn → 3 sn; "Kontrol et" (jobs yanıtında belirsiz_kontrol) anında.
            if (Js.Bool(Js.Al(y.Govde, "belirsiz_kontrol"))) _sonIzleme = DateTime.MinValue;
            if ((DateTime.UtcNow - _sonIzleme).TotalSeconds >= 3) { _sonIzleme = DateTime.UtcNow; BelirsizleriIzle(); }
            if (Durum.O.Oku(d => d.IslenenIs) == null && _cihaz.Bagli)
                Durum.O.Guncelle(d => { if (d.Asama != null && d.Asama.StartsWith("Cihaz")) return; d.Asama = null; });
        }

        // =====================================================================
        // İŞ İŞLEME
        // =====================================================================

        void IsIsle(MaliIs job)
        {
            Gunluk.Yaz("iş alındı #" + job.Id + " " + job.Komut + " key=" + job.Anahtar + " tutar=" + job.Tutar);
            Durum.O.Guncelle(d => { d.IslenenIs = job.Id; d.Asama = "İş #" + job.Id + " işleniyor"; });

            // Defterde varsa ASLA yeniden çalıştırma.
            var eski = _defter.Bul(job.Id, job.Anahtar);
            if (eski != null)
            {
                Gunluk.Yaz("iş#" + job.Id + " defterde var (durum=" + eski.Durum + ", iş#" + eski.Id + ") → yeniden çalıştırılmaz");
                if (eski.AckGovdesi != null)
                {
                    if (eski.Id == job.Id) AckGonder(eski);
                    else Ack(job.Id, eski.AckGovdesi); // aynı idempotency_key, farklı iş: aynı sonucu bildir
                }
                else if (eski.Durum == "basladi")
                    SonucYaz(eski, job.Id, IsSonucu.Belirsiz("İş daha önce başlatıldı ama sonucu kaydedilmedi (yeniden başlatma). Cihazda kontrol edin."));
                return;
            }

            var kayit = _defter.Baslat(job.Id, job.Anahtar, job.Komut);
            IsSonucu sonuc;
            DefterKaydi hedef = null;
            IsSonucu hedefSonucu = null;
            try
            {
                if (_cihaz != null && job.TerminalId.HasValue && _cihaz.AyarBilgisi != null && _cihaz.AyarBilgisi.TerminalId.HasValue
                    && job.TerminalId.Value != _cihaz.AyarBilgisi.TerminalId.Value)
                    sonuc = IsSonucu.Basarisiz("Bu iş başka bir mali cihaza ait (terminal " + job.TerminalId + "); bu bilgisayarın cihazı " + _cihaz.AyarBilgisi.TerminalId + ".");
                else if (job.Komut == "reconnect")
                {
                    // Kasadan "Bağlantıyı yenile": cihazı yeniden başlatmadan SDK oturumu sıfırlanır.
                    sonuc = _cihaz != null && _cihaz.TamSifirla("kasadan istendi")
                        ? new IsSonucu { Tur = SonucTuru.Basarili, Mesaj = "Cihaz bağlantısı yenilendi." }
                        : IsSonucu.Basarisiz("Cihaz yeniden bağlanmadı. Cihazda İnPOS uygulamasının açık ve aynı ağda olduğunu kontrol edin.");
                }
                else if (_isleyici == null) sonuc = IsSonucu.Basarisiz("İnPOS SDK yüklü değil; cihaza satış gönderilmedi.");
                else if (job.Komut == "sale") { var isNo = job.Id; sonuc = _isleyici.SatisYap(job, kayit, () => _sunucu.IptalIstendi(isNo)); }
                else if (job.Komut == "cancel") sonuc = _isleyici.Iptal(job, out hedef, out hedefSonucu);
                else sonuc = IsSonucu.Basarisiz("Desteklenmeyen mali komut: " + job.Komut);
            }
            catch (Exception ex)
            {
                Gunluk.Hata("iş#" + job.Id, ex);
                bool kalici = InposSdk.KaliciMi(ex);
                // Cihaza dokunulmuş olabilir → belirsiz (satış başlamadıysa bile güvenli taraf).
                sonuc = kayit.SatisSirasi > 0 || kayit.FisNo > 0
                    ? IsSonucu.Belirsiz("Beklenmeyen hata: " + ex.Message)
                    : IsSonucu.Basarisiz("Beklenmeyen hata (cihaza satış gönderilmedi): " + ex.Message);
                if (kalici) SdkDusur(ex);
            }

            SonucYaz(kayit, job.Id, sonuc);

            if (hedef != null && hedefSonucu != null)
            {
                Gunluk.Yaz("iptal sonrası hedef iş#" + hedef.Id + " → " + hedefSonucu.TurAdi);
                SonucYaz(hedef, hedef.Id, hedefSonucu);
            }
        }

        static Dictionary<string, object> AckGovdesi(IsSonucu s)
        {
            var r = new Dictionary<string, object>(s.Sonuc);
            if (s.Fis.Var && !r.ContainsKey("receipt_no") && s.Tur != SonucTuru.Basarili)
            {
                r["fis_no"] = (long)s.Fis.FisNo;   // bilgi amaçlı (receipt_no yalnız başarıda)
                r["z_no_bilgi"] = (long)s.Fis.ZNo;
            }
            r["sonuc"] = s.TurAdi;
            r["mesaj"] = s.Mesaj;
            r["agent"] = "bambumpos-connect/" + Program.Surum;
            var g = new Dictionary<string, object> {
                { "ok", s.Tur == SonucTuru.Basarili },
                { "result", r },
                { "error", s.Tur == SonucTuru.Basarili ? null : Kisalt(s.Mesaj, 240) },
            };
            if (s.Tur == SonucTuru.Belirsiz) g["belirsiz"] = true;
            return g;
        }

        static string Kisalt(string s, int n) { return s == null ? null : (s.Length <= n ? s : s.Substring(0, n)); }

        /// <summary>Sonucu deftere yazar ve ack'ler. Belirsiz + sunucu desteklemiyorsa ack GÖNDERİLMEZ (iş claimed → PENDING).</summary>
        void SonucYaz(DefterKaydi kayit, long isId, IsSonucu s)
        {
            Gunluk.Yaz("iş#" + isId + " sonuç=" + s.TurAdi + " " + s.Fis + " — " + s.Mesaj);
            var govde = AckGovdesi(s);
            _defter.Guncelle(kayit, k =>
            {
                k.Sonuc = s.TurAdi;
                k.Mesaj = s.Mesaj;
                if (s.Fis.Var) { k.FisNo = s.Fis.FisNo; k.ZNo = s.Fis.ZNo; if (s.Fis.EkuNo > 0) k.EkuNo = s.Fis.EkuNo; }
                k.AckGovdesi = govde;
                k.AckGonderildi = false;
                k.Durum = s.Tur == SonucTuru.Belirsiz ? "belirsiz" : "sonuc";
            });
            Durum.O.Guncelle(d =>
            {
                d.SonIsId = isId; d.SonIsSonuc = s.TurAdi; d.SonIsMesaj = s.Mesaj; d.SonIsAck = false;
                d.SonIsFis = s.Fis.Var ? (uint?)s.Fis.FisNo : null; d.SonIsZ = s.Fis.Var ? (uint?)s.Fis.ZNo : null;
                d.Asama = s.Tur == SonucTuru.Belirsiz ? "Sonuç belirsiz — cihazı kontrol edin: " + s.Mesaj : null;
            });
            AckGonder(kayit);
        }

        void AckGonder(DefterKaydi k)
        {
            if (k.AckGovdesi == null || k.AckGonderildi) return;
            bool belirsiz = Js.Bool(Js.Al(k.AckGovdesi, "belirsiz"));
            if (belirsiz && !_sunucuBelirsizDestekli)
            {
                Gunluk.Yaz("iş#" + k.Id + " belirsiz; sunucu 'belirsiz_ack' desteklemiyor → ack gönderilmedi (iş sunucuda bekler)");
                return;
            }
            if (Ack(k.Id, k.AckGovdesi))
            {
                _defter.Guncelle(k, x => { x.AckGonderildi = true; if (x.Durum == "sonuc") x.Durum = "bitti"; });
                long kid = k.Id;
                Durum.O.Guncelle(d => { if (d.SonIsId == kid) d.SonIsAck = true; });
            }
        }

        /// <summary>true: sunucu aldı (ya da iş artık yok → tekrar denemenin anlamı yok).</summary>
        bool Ack(long isId, Dictionary<string, object> govde)
        {
            var y = _sunucu.Ack(isId, govde);
            if (y.Basarili) { Gunluk.Yaz("ack iş#" + isId + " ok=" + Js.Al(govde, "ok") + " → " + Js.Str(Js.Al(y.Govde, "status"))); return true; }
            if (y.Kod == 404) { Gunluk.Yaz("ack iş#" + isId + ": iş sunucuda yok (404) — bırakıldı"); return true; }
            Gunluk.Yaz("ack iş#" + isId + " gönderilemedi: " + y.Hata + " (tekrar denenecek)");
            Durum.O.Guncelle(d => d.SunucuHata = y.Hata);
            return false;
        }

        void BekleyenAckleriGonder()
        {
            foreach (var k in _defter.AckBekleyenler())
            {
                // Sunucu belirsiz ack'i desteklemiyorsa sessizce beklet (her turda günlük kirletme).
                if (!_sunucuBelirsizDestekli && Js.Bool(Js.Al(k.AckGovdesi, "belirsiz"))) continue;
                AckGonder(k);
            }
        }

        /// <summary>Açılışta: önceki çalışmada "basladi" kalan işler (çökme/kapanma) belirsiz sayılır.</summary>
        void AcilisKurtarma()
        {
            foreach (var k in _defter.Durumda("basladi"))
            {
                Gunluk.Yaz("açılış kurtarma: iş#" + k.Id + " yarım kalmış");
                var s = (k.Komut == "sale" && k.FisNo > 0) ? _isleyici.BelirsiziCoz(k) : null;
                SonucYaz(k, k.Id, s ?? IsSonucu.Belirsiz("Connect iş sırasında kapandı; sonuç doğrulanamadı. Cihazda kontrol edin."));
            }
        }

        /// <summary>Belirsiz satışlar için kanıt arar (24 saat); bulunca aynı işe ok=true ack'i gider.</summary>
        void BelirsizleriIzle()
        {
            if (_cihaz == null || !_cihaz.Bagli) return;
            foreach (var k in _defter.Durumda("belirsiz"))
            {
                if (Durdu) return;
                DateTime olusma;
                if (DateTime.TryParse(k.Olusma, null, System.Globalization.DateTimeStyles.RoundtripKind, out olusma)
                    && (DateTime.UtcNow - olusma).TotalHours > 24)
                {
                    _defter.Guncelle(k, x => x.Durum = "kapandi");
                    continue;
                }
                if (k.Komut != "sale") continue;
                IsSonucu s;
                try { s = _isleyici.BelirsiziCoz(k); }
                catch (Exception ex) { Gunluk.Hata("izleme iş#" + k.Id, ex); continue; }
                if (s == null) continue;
                Gunluk.Yaz("belirsiz iş#" + k.Id + " cihazdan KANITLANDI → ok ack");
                s.Mesaj = "Sonradan doğrulandı: " + s.Mesaj;
                SonucYaz(k, k.Id, s);
            }
        }
    }
}
