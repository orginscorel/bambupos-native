// MALİ SATIŞ / İPTAL AKIŞI — ExtTest.cs 0.19.2 algoritmasının portu.
//   Hazırlık: EcrState → Login (InposEcrLogin) → ZReportRequired ise DUR (otomatik Z YOK)
//             → MainMenu/Idle → StartSale → SaleState (fişNo/zNo)
//   Kalemler: AddSaleItem (birim kuruş, multiplier = adet×1000, kısım, satır indirimi)
//   Ödeme:    tek ödeme → EndSale(tip); çoklu → her biri AddPayment + CheckPayment
//             (first/second ReceiptData + CompareTotals + checkSaleEnd); kartta
//             InposSaleWaitingForTransactionCompleted bitene kadar beklenir.
//   Başarı YALNIZ kanıtla: cihaz ana menüye döndü + ReceiptData(fiş) toplam = beklenen ve
//   ödenen ≥ toplam. Aksi hâlde BELİRSİZ (asla sahte başarı yok).
// Kesin başarısızlık yalnız ödeme ALINMADIĞI kanıtlanınca (ödenen = 0) verilir.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Threading;

namespace BamBumPos.Connect
{
    internal sealed class SatisIsleyici
    {
        readonly Cihaz _c;
        readonly InposSdk _s;
        readonly Ayarlar _a;
        readonly Defter _defter;

        public SatisIsleyici(Cihaz c, Ayarlar a, Defter defter) { _c = c; _s = c.Sdk; _a = a; _defter = defter; }

        /// <summary>İş başında önceki satışın işyeri nüshası için en çok bekleme.</summary>
        const int NushaBeklemeSn = 30;
        /// <summary>Kart beklerken art arda bağlantı hatası toleransı (her biri zaten yeniden bağlanmayı dener).</summary>
        const int KartBaglantiTolerans = 3;
        /// <summary>Satış sonu (fiş/ana menü) durum yoklama aralığı. Kart beklerken 1 sn kalır (cihaz bankayla konuşur).</summary>
        const int SonucYoklamaMs = 250;
        /// <summary>Kart beklerken durum yoklama aralığı (2026-12-09: 1 sn → 0,3 sn; onay anında görülür).</summary>
        const int KartYoklamaMs = 300;
        /// <summary>Ödeme sonrası hızlı fiş kanıtı denemeleri arası (tek ReceiptData okuması).</summary>
        const int KanitAraligiMs = 600;
        /// <summary>Satış sonunda bağlantı koparsa yeniden bağlanıp sormaya devam süresi (2026-12-09, Roka masa 14).</summary>
        const int SonucBaglantiToleransSn = 45;
        /// <summary>Erken onaydan sonra gelen yeni satış, önceki fişin basılıp cihazın ana menüye dönmesini en çok bu kadar bekler.</summary>
        const int OncekiBitisBeklemeSn = 40;
        /// <summary>Son ödeme ana menü beklenmeden (erken) onaylandı — yeni satış önceki fişin bitmesini bekler.</summary>
        DateTime _sonErkenOnay = DateTime.MinValue;
        /// <summary>Kart iptali vb. geçici cihaz ekranında satış öncesi bekleme üst sınırı.</summary>
        const int GeciciBeklemeSn = 8;
        static string RetMetni(IsOdemesi o)
        {
            return "Ödeme alınamadı (" + OdemeTipi.Ad(o.Tip) + ": kart reddedildi / işlem iptal — ör. yetersiz bakiye). "
                   + "Tekrar denemek için kasadan yeniden Kart'a basın; kartı POS cihazından ayrıca çekmeyin";
        }
        /// <summary>Satış başlamadan kasadan iptal: kasiyere net yönlendirme (Çamlık masa 27: kart POS'tan ayrıca çekilmişti).</summary>
        const string IptalMetni = "Kasadan iptal edildi; satış cihaza gönderilmedi, ödeme alınmadı. Kartı POS cihazından ayrıca çekmeyin — ödemeyi kasadan yeniden gönderin.";

        // ---- KASADAN İPTAL (2026-12-08): sunucuda "Sonlandır / İptal et" basıldı mı?
        // GMP3 tek iş parçacığı: satış sürerken yeni iş alınamaz → satış döngüleri kendisi sorar.
        Func<bool> _iptalSorgu;
        DateTime _sonIptalSorgu = DateTime.MinValue;
        bool _iptalIstendi;
        bool _iptalBildirildi;

        /// <summary>KONTROL ET (2027-01-01): sunucu iptal yoklamasında "kontrol" derse true olur (tek seferlik).</summary>
        public static volatile bool KontrolIstendi;

        static bool KontrolAl()
        {
            if (!KontrolIstendi) return false;
            KontrolIstendi = false;
            Gunluk.Yaz("kasadan kontrol istendi");
            return true;
        }

        bool KasadanIptal()
        {
            if (_iptalIstendi) return true;
            if (_iptalSorgu == null || (DateTime.UtcNow - _sonIptalSorgu).TotalMilliseconds < 500) return false; // 2027-01-01: 1 sn → 0,5 sn (iptal / Kontrol et anında)
            _sonIptalSorgu = DateTime.UtcNow;
            try { _iptalIstendi = _iptalSorgu(); } catch { _iptalIstendi = false; }
            if (_iptalIstendi) Gunluk.Yaz("kasadan iptal istendi");
            return _iptalIstendi;
        }

        sealed class PlanKalemi
        {
            public string Ad; public ulong Birim; public uint Carpan; public ulong Indirim; public byte Kisim; public long Net;
        }

        sealed class Plan
        {
            public List<PlanKalemi> Kalemler = new List<PlanKalemi>();
            public List<IsOdemesi> Odemeler;
            public long Beklenen;
        }

        static string TL(long kurus)
        {
            return (kurus / 100m).ToString("N2", CultureInfo.GetCultureInfo("tr-TR")) + " TL";
        }

        /// <summary>Aşama değişti → heartbeat erken gönderilsin (kasa ekranındaki talimat 15 sn gecikmesin).</summary>
        internal static readonly AutoResetEvent AsamaOlayi = new AutoResetEvent(false);

        static void Asama(string m)
        {
            Durum.O.Guncelle(d => d.Asama = m);
            if (m != null) Gunluk.Yaz("aşama: " + m);
            AsamaOlayi.Set();
        }

        // =====================================================================
        // PLAN (cihaza dokunmadan doğrulama)
        // =====================================================================

        static string AdTemizle(string s)
        {
            var sb = new StringBuilder();
            foreach (var ch in (s ?? ""))
                sb.Append(char.IsControl(ch) ? ' ' : ch);
            var t = System.Text.RegularExpressions.Regex.Replace(sb.ToString(), @"\s+", " ").Trim();
            if (t.Length == 0) t = "Ürün";
            // Cihaz satırı 48 karakter; wrapper ad tamponu 97 bayt (UTF-8) → ≤48 karakter ve ≤96 bayt.
            if (t.Length > 48) t = t.Substring(0, 48);
            while (Encoding.UTF8.GetByteCount(t) > 96) t = t.Substring(0, t.Length - 1);
            return t;
        }

        Plan Planla(MaliIs job, out string hata)
        {
            hata = null;
            var p = new Plan();
            var kalemler = job.Kalemler();
            if (kalemler.Count == 0) { hata = "Satış kalemi yok."; return null; }

            foreach (var k in kalemler)
            {
                if (k.Adet <= 0 || k.Adet > 4000000) { hata = "Geçersiz adet: " + k.Ad + " (" + k.Adet + ")"; return null; }
                if (k.BirimFiyat < 0) { hata = "Negatif birim fiyat: " + k.Ad; return null; }
                long brut = k.Adet * k.BirimFiyat;
                long net = k.SatirToplami ?? brut;
                if (net > brut) { hata = "Satır toplamı brütten büyük (artırım desteklenmiyor): " + k.Ad; return null; }
                if (net <= 0) continue; // ikram / tamamen indirimli satır fişe yazılmaz

                byte kisim;
                if (k.Kisim.HasValue)
                {
                    if (k.Kisim < 1 || k.Kisim > 8) { hata = "Geçersiz kısım (1-8): " + k.Kisim + " — " + k.Ad; return null; }
                    kisim = (byte)k.Kisim.Value;
                }
                else
                {
                    var bul = _c.KdvKismi((uint)Math.Max(0, k.KdvOrani));
                    // Oran bulunamadıysa cihazda yeni değiştirilmiş olabilir → hemen yeniden oku.
                    if (!bul.HasValue && k.KdvOrani > 0) { _c.KisimlariOku(); bul = _c.KdvKismi((uint)k.KdvOrani); }
                    if (bul.HasValue) kisim = bul.Value;
                    else if (k.KdvOrani <= 0) kisim = 1; // KDV bilinmiyor → varsayılan kısım 1
                    else if (!_c.KisimVar) { hata = "Cihaz kısımları (KDV) okunamadı; kısım eşlemesi yapılamıyor."; return null; }
                    else { hata = "Cihazda %" + (k.KdvOrani / 100m).ToString("0.##", CultureInfo.InvariantCulture) + " KDV'li kısım yok (" + k.Ad + "). Cihazda kısım tanımlayın."; return null; }
                }

                p.Kalemler.Add(new PlanKalemi
                {
                    Ad = AdTemizle(k.Ad),
                    Birim = (ulong)k.BirimFiyat,
                    Carpan = (uint)(k.Adet * 1000),
                    Indirim = (ulong)(brut - net),
                    Kisim = kisim,
                    Net = net,
                });
                p.Beklenen += net;
            }
            if (p.Kalemler.Count == 0 || p.Beklenen <= 0) { hata = "Fişe yazılacak tutarlı kalem yok (toplam 0)."; return null; }

            p.Odemeler = job.Odemeler();
            if (p.Odemeler.Count == 0) { hata = "Ödeme tipi/tutarı yok."; return null; }
            long odemeToplam = 0;
            foreach (var o in p.Odemeler)
            {
                if (o.Tip != OdemeTipi.Nakit && o.Tip != OdemeTipi.KrediKarti && o.Tip != OdemeTipi.YemekKarti)
                { hata = "Bu ödeme tipi İnPOS ile henüz desteklenmiyor: " + OdemeTipi.Ad(o.Tip); return null; }
                if (o.Tutar <= 0) { hata = "Geçersiz ödeme tutarı."; return null; }
                odemeToplam += o.Tutar;
            }
            if (odemeToplam != p.Beklenen)
            {
                hata = "Ödeme tutarı (" + TL(odemeToplam) + ") fiş toplamından (" + TL(p.Beklenen) + ") farklı. " +
                       "Mali fiş tek seferde tüm adisyon tutarıyla kesilir; parçalı ödemeyi tek işte gönderin.";
                return null;
            }
            return p;
        }

        // =====================================================================
        // SATIŞ
        // =====================================================================

        public IsSonucu SatisYap(MaliIs job, DefterKaydi kayit, Func<bool> iptalSorgu = null)
        {
            _iptalSorgu = iptalSorgu; _iptalIstendi = false; _iptalBildirildi = false; _sonIptalSorgu = DateTime.MinValue; KontrolIstendi = false;
            if (KasadanIptal()) return IsSonucu.Basarisiz(IptalMetni);
            string hata;
            var plan = Planla(job, out hata);
            if (plan == null) return IsSonucu.Basarisiz(hata);
            _defter.Guncelle(kayit, k => { k.Beklenen = plan.Beklenen; k.KalemSayisi = plan.Kalemler.Count; });
            Gunluk.Yaz("iş#" + job.Id + " plan: " + plan.Kalemler.Count + " kalem, toplam " + plan.Beklenen + ", ödeme " + plan.Odemeler.Count);

            // ---- bağlantı
            if (!_c.Bagli && !_c.Baglan(TimeSpan.FromSeconds(15)))
                return IsSonucu.Basarisiz("Yazarkasaya bağlanılamadı (cihaz açık, ağda ve eşli mi?). " + (Durum.O.Oku(d => d.SonHata) ?? ""));

            // ---- hazırlık (ExtTest AddSaleItem_Click / fiskes_Click)
            int ecr;
            int e = _c.EcrDurum(out ecr);
            if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Yazarkasa durumu okunamadı", e));

            // CİHAZ HAZIR OLANA KADAR BEKLE (2026-12-09, Çamlık masa 27 düzeltmesi):
            //  • Hemen önceki ödeme ERKEN onaylandıysa (fiş/slip hâlâ basılıyor olabilir) en çok 40 sn.
            //    Bayrak TÜKETİLİR: yalnız hemen sonraki iş bekler (arada başka iş geçtiyse beklemez —
            //    eskiden 100 sn boyunca her satış "Önceki fiş basılıyor" diyordu).
            //  • Kart iptali / kart okuma / ödeme uygulaması gibi GEÇİCİ ekranlarda en çok 12 sn.
            // Satış BAŞLAMADAN beklenir (ödeme alınmaz); ana menüye dönünce anında devam edilir.
            bool oncekiErken = (DateTime.UtcNow - _sonErkenOnay).TotalSeconds < OncekiBitisBeklemeSn + 60;
            _sonErkenOnay = DateTime.MinValue;
            bool gecici = ecr == Ecr.SaleWithCardPaymentCanceled || ecr == Ecr.InsertedCardCheck || ecr == Ecr.PaymentApplicationActive
                          || ecr == Ecr.MealcardApplicationSelection || ecr == Ecr.Initialization || ecr == Ecr.Reports;
            bool bekle = oncekiErken
                ? (ecr != Ecr.MainMenu && ecr != Ecr.Idle && ecr != Ecr.Login && ecr != Ecr.ZReportRequired && ecr != Ecr.PrintingMerchantSlip)
                : gecici;
            if (bekle)
            {
                bool bankaAcik = ecr == Ecr.PaymentApplicationActive || ecr == Ecr.InsertedCardCheck;
                Asama(oncekiErken
                    ? "Önceki fiş basılıyor — bitince bu satış başlayacak (bu ödeme henüz alınmadı)"
                    : bankaAcik
                        ? "Cihazda sisteme bağlı olmayan bir kart işlemi açık — o işlemi cihazda İPTAL edip ana menüye dönün (bu ödeme henüz alınmadı)"
                        : "Cihaz önceki işlemi kapatıyor (" + Ecr.Tr(ecr) + ") — birkaç saniye bekleyin, bu ödeme henüz alınmadı");
                var sinir = DateTime.UtcNow.AddSeconds(oncekiErken ? OncekiBitisBeklemeSn : GeciciBeklemeSn);
                while (ecr != Ecr.MainMenu && ecr != Ecr.Idle && ecr != Ecr.PrintingMerchantSlip && DateTime.UtcNow < sinir)
                {
                    if (KasadanIptal()) return IsSonucu.Basarisiz(IptalMetni);
                    Thread.Sleep(250);
                    if (_c.EcrDurum(out ecr) != Hata.Yok) { ecr = -1; Thread.Sleep(500); }
                }
                e = _c.EcrDurum(out ecr);
                if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Yazarkasa durumu okunamadı", e));
                Gunluk.Yaz("cihaz hazır beklemesi bitti: " + Ecr.Ad(ecr) + (oncekiErken ? " (önceki erken onay)" : ""));
            }

            if (ecr == Ecr.Login)
            {
                Asama("Kasiyer girişi yapılıyor");
                e = _s.Login(Cihaz.T);
                Thread.Sleep(100);
                if (Hata.BaglantiMi(e)) _c.YenidenBaglan(TimeSpan.FromSeconds(30));
                int e2 = _c.EcrDurum(out ecr);
                if (e2 != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Kasiyer girişi sonrası durum okunamadı", e2));
                if (ecr == Ecr.Login) return IsSonucu.Basarisiz(_c.HataMetni("Kasiyer girişi yapılamadı", e));
            }

            if (ecr == Ecr.ZReportRequired)
                return IsSonucu.Basarisiz("Yazarkasa Z raporu istiyor. Cihazdan Z raporunu alın, sonra ödemeyi tekrar deneyin.");

            // ÖNCEKİ SATIŞIN İŞYERİ NÜSHASI (2026-12-08): önceki ödeme fiş kanıtıyla onaylandı ama cihaz
            // nüsha için Giriş tuşunu bekliyor. Hemen reddetmek yerine kısa süre beklenir (satış BAŞLAMADAN
            // — ödeme alınmaz); tuşa basılınca kendiliğinden devam eder.
            if (ecr == Ecr.PrintingMerchantSlip)
            {
                Asama("Önceki işlemin işyeri nüshası bekleniyor — cihazda Giriş tuşuna basın");
                var nushaSinir = DateTime.UtcNow.AddSeconds(NushaBeklemeSn);
                while (ecr == Ecr.PrintingMerchantSlip && DateTime.UtcNow < nushaSinir)
                {
                    if (KasadanIptal()) return IsSonucu.Basarisiz(IptalMetni);
                    Thread.Sleep(1000);
                    e = _c.EcrDurum(out ecr);
                    if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Yazarkasa durumu okunamadı", e));
                }
                if (ecr == Ecr.PrintingMerchantSlip)
                    return IsSonucu.Basarisiz("Yazarkasa önceki işlemin işyeri nüshasını bekliyor. Cihazda Giriş tuşuna basın, sonra ödemeyi tekrar gönderin. (Ödeme alınmadı.)");
            }

            if (ecr == Ecr.Sale)
            {
                var r = AcikSatisiTemizle();
                if (r != null) return r;
                e = _c.EcrDurum(out ecr);
                if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Yazarkasa durumu okunamadı", e));
            }

            if (ecr == Ecr.SaleWithInvoice)
                return IsSonucu.Basarisiz("Cihazda yarım kalmış faturalı satış var; cihazdan tamamlayın.");
            if (ecr != Ecr.MainMenu && ecr != Ecr.Idle)
                return IsSonucu.Basarisiz("Yazarkasa satışa hazır değil: " + Ecr.Tr(ecr) + " (" + Ecr.Ad(ecr) + "). "
                    + "Cihaz ekranındaki uyarıyı onaylayıp (Giriş) ana menüye dönün, sonra ödemeyi kasadan yeniden gönderin. Ödeme alınmadı; kartı POS'tan ayrıca çekmeyin.");

            // ---- satış limiti (ExtTest: limit aşılırsa fatura gerekir)
            ulong limit;
            if (_s.SaleLimit(Cihaz.T, out limit) == Hata.Yok && limit > 0 && (ulong)plan.Beklenen > limit)
                return IsSonucu.Basarisiz("Satış limiti (" + TL((long)limit) + ") aşılıyor; bu tutar için fatura düzenlenmeli.");

            // ---- fiş notu (kasiyer adı alanı; satır 48 karakter)
            var not = job.KasiyerNotu();
            if (!string.IsNullOrEmpty(not))
            {
                e = _s.SetCashierName(Cihaz.T, not.Length > 96 ? not.Substring(0, 96) : not);
                if (e != Hata.Yok) Gunluk.Yaz(_c.HataMetni("SetCashierName (önemsiz)", e));
            }

            // ---- StartSale
            Asama("Satış başlatılıyor");
            long sira = _defter.SonSatisSirasi() + 1;
            _defter.Guncelle(kayit, k => k.SatisSirasi = sira);
            e = _s.StartSale(Cihaz.T);
            if (e != Hata.Yok)
            {
                int e2 = _c.EcrDurum(out ecr);
                if (e2 != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("StartSale", e) + " / durum okunamadı");
                if (ecr == Ecr.MainMenu || ecr == Ecr.Idle)
                {
                    if (!Hata.BaglantiMi(e)) return IsSonucu.Basarisiz(_c.HataMetni("Satış başlatılamadı", e));
                    // 1.1.6 (Cofil iş#5782): aynı bozuk soketle yeniden denemek ikinci zaman aşımı veriyordu →
                    // önce bağlantı yenilenir, cihaz durumu yeniden okunur, satış açılmamışsa bir kez daha başlatılır.
                    Gunluk.Yaz("StartSale: " + Hata.Ad(e) + " → bağlantı yenilenip bir kez daha denenecek");
                    if (!_c.YenidenBaglan(TimeSpan.FromSeconds(10))) return IsSonucu.Basarisiz(_c.HataMetni("Satış başlatılamadı", e) + " / cihaz yeniden bağlanmadı");
                    e2 = _c.EcrDurum(out ecr);
                    if (e2 != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("StartSale", e) + " / durum okunamadı");
                    if (ecr == Ecr.MainMenu || ecr == Ecr.Idle)
                    {
                        e = _s.StartSale(Cihaz.T);
                        if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Satış başlatılamadı", e));
                    }
                    else if (ecr != Ecr.Sale) return IsSonucu.Basarisiz(_c.HataMetni("Satış başlatılamadı", e) + " — " + Ecr.Tr(ecr));
                }
                else if (ecr != Ecr.Sale) return IsSonucu.Basarisiz(_c.HataMetni("Satış başlatılamadı", e) + " — " + Ecr.Tr(ecr));
                // ecr == Sale: komut ulaşmış; aşağıda boş satış doğrulanır.
            }

            var fis = new FisKimligi();
            int sale;
            e = _c.SatisDurum(out sale, ref fis);
            if (e != Hata.Yok || !fis.Var)
                return IptalEtVeSonuc(fis, "Satış başladı ama fiş numarası okunamadı (" + Hata.Ad(e) + ")");
            // 2026-12-09: EKÜ no da yazılır — belirsiz satışın sonradan doğrulanması (BelirsiziCoz) EKÜ'süz fişi okuyamıyordu.
            var acilanFis = fis;
            _defter.Guncelle(kayit, k => { k.FisNo = acilanFis.FisNo; k.ZNo = acilanFis.ZNo; if (acilanFis.EkuNo > 0) k.EkuNo = acilanFis.EkuNo; });
            Gunluk.Yaz("iş#" + job.Id + " satış açıldı " + fis);

            // Başka bir yarım satışa yazmadığımızı doğrula: boş olmalı.
            FisToplam bos;
            e = _c.FisVerisi(ref fis, out bos);
            if (e != Hata.Yok) return IptalEtVeSonuc(fis, _c.HataMetni("Fiş verisi okunamadı", e));
            if (bos.KalemSayisi != 0 || bos.Odenen != 0)
                return IsSonucu.Basarisiz("Cihazdaki açık satış boş değil (" + bos + "); dokunulmadı. Cihazı kontrol edin.");

            // ---- kalemler
            Asama("Kalemler ekleniyor");
            for (int i = 0; i < plan.Kalemler.Count; i++)
            {
                var kal = plan.Kalemler[i];
                KisaToplam kt;
                e = _s.AddSaleItem(Cihaz.T, kal.Ad, kal.Birim, kal.Carpan, kal.Indirim, kal.Kisim, out kt);
                if (e != Hata.Yok)
                {
                    if (Hata.BaglantiMi(e)) _c.YenidenBaglan(TimeSpan.FromSeconds(30));
                    return IptalEtVeSonuc(fis, _c.HataMetni("Kalem eklenemedi (" + (i + 1) + ". " + kal.Ad + ")", e));
                }
            }

            // ---- toplam doğrulama (first)
            FisToplam first;
            e = _c.FisVerisi(ref fis, out first);
            if (e != Hata.Yok) return IptalEtVeSonuc(fis, _c.HataMetni("Kalem sonrası fiş verisi okunamadı", e));
            if ((long)first.Toplam != plan.Beklenen || first.KalemSayisi != plan.Kalemler.Count)
                return IptalEtVeSonuc(fis, "Cihaz toplamı (" + TL((long)first.Toplam) + ", " + first.KalemSayisi + " kalem) beklenenden (" +
                                           TL(plan.Beklenen) + ", " + plan.Kalemler.Count + " kalem) farklı");
            if (first.Odenen != 0) return IsSonucu.Belirsiz("Ödeme gönderilmeden ödeme görünüyor (" + first + "); cihazı kontrol edin.");

            // Ödemeden hemen önce: kasadan iptal edildiyse kart istenmeden satış iptal edilir.
            _sonIptalSorgu = DateTime.MinValue;
            if (KasadanIptal()) return IptalEtVeSonuc(fis, "Kasadan iptal edildi");

            // ---- ödeme (tuşlar açılır: kart okutma / elle onay / nüsha için kasiyer cihaza dokunabilmeli)
            _c.OdemeAsamasi();
            IsSonucu sonuc;
            if (plan.Odemeler.Count == 1 && !plan.Odemeler[0].Kurulus.HasValue)
                sonuc = TekOdeme(plan, ref fis, plan.Odemeler[0]);
            else
                sonuc = CokluOdeme(plan, ref fis);
            if (sonuc != null) { sonuc.Fis = fis; return sonuc; }

            sonuc = Sonuclandir(plan.Beklenen, plan.Kalemler.Count, ref fis);
            sonuc.Fis = fis;
            return sonuc;
        }

        int OdemeGonder(IsOdemesi o)
        {
            if (o.Kurulus.HasValue) return _s.AddPayment(o.Tip, (ulong)o.Tutar, o.Kurulus.Value);
            return _s.AddPayment(o.Tip, (ulong)o.Tutar);
        }

        /// <summary>Tek ödeme: EndSale(paymentType) (ExtTest EndSale_Click). null → Sonuclandir'a geç.</summary>
        IsSonucu TekOdeme(Plan plan, ref FisKimligi fis, IsOdemesi o)
        {
            Asama(o.Tip == OdemeTipi.KrediKarti ? "Kart bekleniyor — müşteri kartını okutsun" : "Ödeme alınıyor (" + OdemeTipi.Ad(o.Tip) + ")");
            bool tekrarlandi = false;
            while (true)
            {
                int e = _s.EndSale(o.Tip);
                if (e == Hata.Yok) break;
                Gunluk.Yaz(_c.HataMetni("EndSale", e));
                if (Hata.BaglantiMi(e) && !tekrarlandi)
                {
                    // Komut cihaza ulaştı mı? Ödemesiz açık satış kararlıysa bir kez daha gönder.
                    FisToplam t; IsSonucu b;
                    int d = OdemeYokMu(ref fis, 0, out t, out b);
                    if (d == 2) return b;
                    if (d == 0) { tekrarlandi = true; continue; }
                    break; // ödeme ilerliyor → bekle/doğrula
                }
                FisToplam t2; IsSonucu b2;
                int d2 = OdemeYokMu(ref fis, 0, out t2, out b2);
                if (d2 == 2) return b2;
                if (d2 == 0) return IptalEtVeSonuc(fis, _c.HataMetni("Ödeme komutu reddedildi", e));
                break;
            }

            var bekle = KartBekle();
            if (bekle != null) return bekle;

            // Satış hâlâ açık ve ödeme yoksa (kart reddi / iptal) — kararlı doğrulamayla.
            int ecr, sale;
            int e3 = _c.EcrSatisDurum(out ecr, out sale);
            if (e3 != Hata.Yok) return IsSonucu.Belirsiz(_c.HataMetni("Ödeme sonrası cihaza ulaşılamadı", e3));
            if (ecr == Ecr.Sale && sale == Satis.WaitingForInput)
            {
                // KART REDDİ (2026-12-09, işletme kararı): kasa meşgul edilmez — ret kararlı biçimde
                // doğrulanınca (~2 sn) satış iptal edilir, pencere "alınamadı" der ve kapanır; kasiyer
                // gerekirse kasadan yeniden Kart'a basar (yeni satış = yeni fiş, sisteme bağlı).
                FisToplam t; IsSonucu b;
                int d = OdemeYokMu(ref fis, 0, out t, out b);
                if (d == 2) return b;
                if (d == 0) return IptalEtVeSonuc(fis, KasadanIptal() ? "Kasadan iptal edildi" : RetMetni(o));
            }
            return null; // Sonuclandir: ana menü + kanıt (kısmi ödeme orada BELİRSİZ olur)
        }

        /// <summary>Ödemenin ALINMADIĞINI kararlı biçimde doğrular: ≥4 ardışık okumada (1 sn arayla) satış açık,
        /// girdi bekliyor ve ödenen = oncekiOdenen. EndSale/AddPayment hemen dönüp cihaz durumu gecikmeli
        /// değişebildiği için tek okumayla iptal ETMEYİZ.
        /// Dönüş: 0 = ödeme kesin yok · 1 = ödeme ilerledi ya da satış kapandı · 2 = belirsiz (belirsiz dolu)</summary>
        int OdemeYokMu(ref FisKimligi fis, ulong oncekiOdenen, out FisToplam son, out IsSonucu belirsiz)
        {
            son = null; belirsiz = null;
            int kararli = 0;
            for (int tur = 0; tur < 30; tur++)
            {
                int ecr, sale;
                int e = _c.EcrSatisDurum(out ecr, out sale);
                if (e != Hata.Yok) { belirsiz = IsSonucu.Belirsiz(_c.HataMetni("Ödeme durumu okunamadı", e)); return 2; }
                bool kartta = (ecr == Ecr.Sale && sale == Satis.WaitingForTransactionCompleted)
                              || ecr == Ecr.InsertedCardCheck || ecr == Ecr.PaymentApplicationActive || ecr == Ecr.MealcardApplicationSelection;
                if (kartta)
                {
                    var b = KartBekle();
                    if (b != null) { belirsiz = b; return 2; }
                    kararli = 0;
                    continue;
                }
                if (!(ecr == Ecr.Sale && sale == Satis.WaitingForInput)) return 1;
                e = _c.FisVerisi(ref fis, out son);
                if (e != Hata.Yok) { belirsiz = IsSonucu.Belirsiz(_c.HataMetni("Ödeme durumu (fiş verisi) okunamadı", e)); return 2; }
                if (son.Odenen != oncekiOdenen) return 1;
                if (++kararli >= 4) return 0;
                Thread.Sleep(500); // 4 kararlı okuma (~2 sn): kart durumuna geçiş sayacı sıfırlar
            }
            belirsiz = IsSonucu.Belirsiz("Ödeme sonrası cihaz durumu netleşmedi.");
            return 2;
        }

        IsSonucu KismiOdeme(FisToplam t)
        {
            var r = IsSonucu.Belirsiz("Kısmi ödeme alındı (" + TL((long)t.Odenen) + " / " + TL((long)t.Toplam) +
                                      "); satış cihazda AÇIK. Cihazdan tamamlayın ya da iptal gönderin.");
            r.Sonuc["odenen_minor"] = (long)t.Odenen;
            return r;
        }

        /// <summary>Ödeme alınamadı (kararlı): hiç ödeme yoksa iptal + kesin ret; önceden ödeme alındıysa BELİRSİZ.</summary>
        IsSonucu OdemeAlinamadi(FisKimligi fis, FisToplam simdiki, string neden)
        {
            if (simdiki == null || simdiki.Odenen == 0) return IptalEtVeSonuc(fis, neden);
            var k = KismiOdeme(simdiki);
            k.Mesaj = neden + ". " + k.Mesaj;
            return k;
        }

        /// <summary>Çoklu ödeme: ExtTest AddPayment_Click (multiplePayment) + CheckPayment. null → Sonuclandir.</summary>
        IsSonucu CokluOdeme(Plan plan, ref FisKimligi fis)
        {
            for (int i = 0; i < plan.Odemeler.Count; i++)
            {
                var o = plan.Odemeler[i];
                Asama((i + 1) + "/" + plan.Odemeler.Count + ". ödeme: " + OdemeTipi.Ad(o.Tip) + " " + TL(o.Tutar) +
                      (o.Tip == OdemeTipi.KrediKarti ? " — kart bekleniyor" : ""));

                // first: ödeme öncesi fiş durumu
                FisToplam first;
                int e = _c.FisVerisi(ref fis, out first);
                if (e != Hata.Yok)
                {
                    if (i == 0) return IptalEtVeSonuc(fis, _c.HataMetni("Ödeme öncesi fiş verisi okunamadı", e));
                    return IsSonucu.Belirsiz(_c.HataMetni("Ödeme öncesi fiş verisi okunamadı (önceki ödemeler alındı)", e));
                }

                e = OdemeGonder(o);
                string neden = (i + 1) + ". ödeme alınamadı (" + OdemeTipi.Ad(o.Tip) + ")";
                if (e != Hata.Yok)
                {
                    Gunluk.Yaz(_c.HataMetni("AddPayment", e));
                    if (Hata.BaglantiMi(e)) _c.YenidenBaglan(TimeSpan.FromSeconds(30));
                    else
                    {
                        FisToplam t; IsSonucu b;
                        int d = OdemeYokMu(ref fis, first.Odenen, out t, out b);
                        if (d == 2) return b;
                        if (d == 0) return OdemeAlinamadi(fis, first, _c.HataMetni(neden, e));
                        // d == 1: komut reddedilmiş görünse de ödeme ilerledi → CheckPayment ile değerlendir
                    }
                }

                bool odemeTamam, satisBitti;
                var r = CheckPayment(ref fis, first, out odemeTamam, out satisBitti);
                if (r != null) return r;
                if (!odemeTamam)
                {
                    FisToplam t; IsSonucu b;
                    int d = OdemeYokMu(ref fis, first.Odenen, out t, out b);
                    if (d == 2) return b;
                    if (d == 0) return OdemeAlinamadi(fis, first, neden);
                    int ecr, sale;
                    if (_c.EcrSatisDurum(out ecr, out sale) != Hata.Yok) return IsSonucu.Belirsiz("Ödeme sonrası cihaza ulaşılamadı.");
                    satisBitti = !(ecr == Ecr.Sale && sale == Satis.WaitingForInput);
                }
                if (satisBitti)
                {
                    if (i < plan.Odemeler.Count - 1) Gunluk.Yaz("satış " + (i + 1) + ". ödemede bitti (kalan ödeme gönderilmedi)");
                    return null;
                }
            }
            return null; // Sonuclandir: satış hâlâ açıksa kısmi/belirsiz orada belirlenir
        }

        /// <summary>Vendor CheckPayment + CompareTotals + checkSaleEnd. null = devam (sonuç out'larda).</summary>
        IsSonucu CheckPayment(ref FisKimligi fis, FisToplam first, out bool odemeTamam, out bool satisBitti)
        {
            odemeTamam = false; satisBitti = false;
            var bekle = KartBekle();
            if (bekle != null) return bekle;

            int ecr, sale;
            int e = _c.EcrSatisDurum(out ecr, out sale);
            if (e != Hata.Yok) return IsSonucu.Belirsiz(_c.HataMetni("Ödeme sonrası cihaza ulaşılamadı", e));

            // CompareTotals: 200 ms bekle, second'ı oku; eşitse ≤10 kez 100 ms arayla tekrar (cihaz yavaş kalabilir).
            Thread.Sleep(200);
            FisToplam second;
            e = _c.FisVerisi(ref fis, out second);
            if (e != Hata.Yok)
            {
                // Satış bittiyse (ana menü) fiş basımı sürüyor olabilir → son doğrulamaya bırak.
                if (ecr == Ecr.MainMenu || ecr == Ecr.Idle || ecr == Ecr.PrintingMerchantSlip) { odemeTamam = true; satisBitti = true; return null; }
                return IsSonucu.Belirsiz(_c.HataMetni("Ödeme sonrası fiş verisi okunamadı", e));
            }
            int sayac = 0;
            while (_s.ToplamlarEsit(first, second) && sayac <= 10)
            {
                Thread.Sleep(100);
                FisToplam yeni;
                if (_c.FisVerisi(ref fis, out yeni) == Hata.Yok) second = yeni;
                sayac++;
            }
            odemeTamam = !_s.ToplamlarEsit(first, second) && second.Odenen > first.Odenen;
            Gunluk.Yaz("CheckPayment first[" + first + "] second[" + second + "] tamam=" + odemeTamam);

            // checkSaleEnd: satış ekranına (girdi bekliyor) döndüyse bitmedi.
            e = _c.EcrSatisDurum(out ecr, out sale);
            if (e != Hata.Yok) return IsSonucu.Belirsiz(_c.HataMetni("Ödeme sonrası cihaza ulaşılamadı", e));
            satisBitti = !(ecr == Ecr.Sale && sale == Satis.WaitingForInput);
            return null;
        }

        /// <summary>Kartlı işlem bitene kadar bekler (InposSaleWaitingForTransactionCompleted / kart ekranları).
        /// Süre dolarsa ya da bağlantı dönmezse BELİRSİZ.</summary>
        IsSonucu KartBekle()
        {
            var bitis = DateTime.UtcNow.AddSeconds(_a.KartBeklemeSn);
            Thread.Sleep(150);
            int ardisikHata = 0;
            while (true)
            {
                int ecr, sale;
                int e = _c.EcrSatisDurum(out ecr, out sale);
                if (e != Hata.Yok)
                {
                    // Kısa kopukluk (cihaz bankayla konuşurken geç yanıt) hemen BELİRSİZ yapmasın:
                    // EcrSatisDurum zaten yeniden bağlanıp bir kez dener; burada en çok 3 tur tanınır.
                    if (++ardisikHata < KartBaglantiTolerans && DateTime.UtcNow < bitis)
                    {
                        Gunluk.Yaz(_c.HataMetni("kart beklerken durum okunamadı (" + ardisikHata + "/" + KartBaglantiTolerans + ")", e));
                        Thread.Sleep(1000);
                        continue;
                    }
                    return IsSonucu.Belirsiz(_c.HataMetni("Ödeme sırasında cihaz bağlantısı koptu", e) + ". Cihazda sonucu kontrol edin.");
                }
                ardisikHata = 0;
                bool kartta = (ecr == Ecr.Sale && sale == Satis.WaitingForTransactionCompleted)
                              || ecr == Ecr.InsertedCardCheck || ecr == Ecr.PaymentApplicationActive
                              || ecr == Ecr.MealcardApplicationSelection;
                if (!kartta) return null;
                if (ecr == Ecr.MealcardApplicationSelection) Asama("Cihazda yemek kartı uygulamasını seçin");
                // Kart POS'ta sürerken GMP3 satışı dışarıdan kesilemez: kasiyer POS'tan iptal etmeli.
                if (KasadanIptal() && !_iptalBildirildi) { _iptalBildirildi = true; Asama("İptal istendi — kart POS'ta okunuyor: POS cihazında da İPTAL tuşuna basın"); }
                if (DateTime.UtcNow > bitis)
                    return IsSonucu.Belirsiz("Kart işlemi " + _a.KartBeklemeSn + " sn içinde tamamlanmadı; cihazda sonucu kontrol edin.");
                Thread.Sleep(KartYoklamaMs);
            }
        }

        /// <summary>checkSaleEnd + son doğrulama. 2026-12-09 "hızlı ve kusursuz": banka onayı/ödeme alınır
        /// alınmaz fiş verisi (ReceiptData) birebir tutuyorsa ÖDENDİ döner — müşteri fişinin basılmasını,
        /// işyeri nüshasını, ana menüyü BEKLEMEZ (kağıt bitse de onay alınmışsa ödendi). Bağlantı koparsa
        /// pes etmez: yeniden bağlanıp sormaya devam eder (Roka masa 14: tek kopuklukta "belirsiz" olmuştu).</summary>
        IsSonucu Sonuclandir(long beklenen, int kalemSayisi, ref FisKimligi fis)
        {
            Asama("Ödeme onayı alınıyor");
            var bitis = DateTime.UtcNow.AddSeconds(60);
            var sonKanit = DateTime.MinValue;
            var sonSinir = DateTime.UtcNow.AddMinutes(5); // kağıt / işyeri nüshası için uzatma tavanı
            var kopmaBasi = DateTime.MinValue;
            int ecr = -1, sale = -1;
            while (true)
            {
                KasadanIptal(); // 2027-01-01: iptal/kontrol yoklaması (0,5 sn aralıkla sunucuya sorar)
                int e = _c.EcrSatisDurum(out ecr, out sale);
                if (e != Hata.Yok)
                {
                    // KONTROL ET: bağlantı sorunluyken de fiş cihazdan okunmaya çalışılır.
                    if (KontrolAl())
                    {
                        Asama("Kasadan kontrol — fiş cihazdan okunuyor");
                        var kk = Dogrula(beklenen, kalemSayisi, ref fis);
                        if (kk.Tur == SonucTuru.Basarili) return Odendi(kk, "kasadan kontrol (bağlantı sorunlu)");
                        Asama("Kontrol: fiş henüz doğrulanamadı — bekleniyor");
                    }
                    // Cihaz fiş basarken / bankayla konuşurken geç yanıt verebilir: EcrSatisDurum zaten yeniden
                    // bağlanır; burada SonucBaglantiToleransSn boyunca sormaya devam edilir.
                    if (kopmaBasi == DateTime.MinValue) kopmaBasi = DateTime.UtcNow;
                    if ((DateTime.UtcNow - kopmaBasi).TotalSeconds < SonucBaglantiToleransSn)
                    {
                        Gunluk.Yaz(_c.HataMetni("satış sonu durum okunamadı, yeniden deneniyor", e));
                        Asama("Cihaz yanıtı bekleniyor — bağlantı yenileniyor");
                        Thread.Sleep(1000);
                        continue;
                    }
                    var kurtar = Dogrula(beklenen, kalemSayisi, ref fis);
                    if (kurtar.Tur == SonucTuru.Basarili) return Odendi(kurtar, "bağlantı koptu ama fiş kanıtlandı");
                    return IsSonucu.Belirsiz(_c.HataMetni("Satış sonu cihaza ulaşılamadı", e) + ". Fiş basılmış olabilir.");
                }
                kopmaBasi = DateTime.MinValue;
                if (ecr == Ecr.MainMenu || ecr == Ecr.Idle) break;

                bool girdiBekliyor = ecr == Ecr.Sale && sale == Satis.WaitingForInput;
                bool kartta = (ecr == Ecr.Sale && sale == Satis.WaitingForTransactionCompleted)
                              || ecr == Ecr.InsertedCardCheck || ecr == Ecr.PaymentApplicationActive
                              || ecr == Ecr.MealcardApplicationSelection || ecr == Ecr.SaleWithCardPaymentCanceled;

                // KONTROL ET: kart POS'ta işlenirken okunmaz (satış sürüyor); aksi hâlde fiş hemen doğrulanır.
                if (KontrolAl())
                {
                    if (kartta || girdiBekliyor) Asama(kartta ? "Kontrol: kart işlemi POS'ta sürüyor" : "Kontrol: ödeme henüz tamamlanmadı");
                    else
                    {
                        Asama("Kasadan kontrol — fiş cihazdan okunuyor");
                        var kk = Dogrula(beklenen, kalemSayisi, ref fis);
                        if (kk.Tur == SonucTuru.Basarili) return Odendi(kk, "kasadan kontrol (" + Ecr.Ad(ecr) + ")");
                    }
                }

                // ERKEN ONAY: ödeme tam ve fiş birebir → hemen ödendi (fiş/nüsha basımı arka planda sürer).
                if (!girdiBekliyor && !kartta && (DateTime.UtcNow - sonKanit).TotalMilliseconds >= KanitAraligiMs)
                {
                    sonKanit = DateTime.UtcNow;
                    var erken = HizliKanit(beklenen, kalemSayisi, ref fis);
                    if (erken != null)
                    {
                        if (ecr == Ecr.PrintingMerchantSlip) erken.Sonuc["isyeri_nushasi_bekliyor"] = true;
                        return Odendi(erken, "erken onay (" + Ecr.Ad(ecr) + " / " + Satis.Ad(sale) + ")");
                    }
                }

                if (girdiBekliyor)
                {
                    // Satış kapanmadı: ödeme yetmedi mi? (kararlı doğrulama; tek okumayla iptal yok)
                    FisToplam t; IsSonucu bel;
                    if (_c.FisVerisi(ref fis, out t) != Hata.Yok)
                        return IsSonucu.Belirsiz("Ödeme sonrası satış kapanmadı ve fiş verisi okunamadı.");
                    if (t.Odenen == 0)
                    {
                        int d = OdemeYokMu(ref fis, 0, out t, out bel);
                        if (d == 2) return bel;
                        if (d == 0) return IptalEtVeSonuc(fis, KasadanIptal() ? "Kasadan iptal edildi" : "Ödeme alınamadı (kart reddedildi / POS'ta iptal edildi)");
                        continue; // durum değişti → döngü yeniden değerlendirir
                    }
                    if ((long)t.Odenen < beklenen) return KismiOdeme(t);
                    // Ödenen tamam ama satış hâlâ açık: kapanması beklenir (süre sınırı altta).
                }
                if (ecr == Ecr.SaleWithCardPaymentCanceled)
                {
                    // POS'ta kart işlemi iptal edildi / reddedildi: cihaz satış ekranına ya da ana menüye döner.
                    Asama("Kart işlemi POS'ta iptal edildi / reddedildi");
                    if (bitis < sonSinir) bitis = DateTime.UtcNow.AddSeconds(60);
                }
                if (ecr == Ecr.PrintingMerchantSlip)
                {
                    // İŞYERİ NÜSHASI: hızlı kanıt yukarıda denendi; okunamadıysa tam doğrulama (yeniden denemeli).
                    Asama("Cihazda Giriş tuşuna basın (işyeri nüshası)");
                    if ((DateTime.UtcNow - sonKanit).TotalSeconds >= 2)
                    {
                        sonKanit = DateTime.UtcNow;
                        var nusha = Dogrula(beklenen, kalemSayisi, ref fis);
                        if (nusha.Tur == SonucTuru.Basarili)
                        {
                            nusha.Sonuc["isyeri_nushasi_bekliyor"] = true;
                            return Odendi(nusha, "işyeri nüshası bekleniyor ama fiş kanıtlandı");
                        }
                    }
                    if (bitis < sonSinir) bitis = DateTime.UtcNow.AddSeconds(60);
                }
                if (_s.CheckPrinterPaper(Cihaz.T) == Hata.KagitYok)
                {
                    Asama("Yazıcıda kağıt yok — kağıt takın");
                    if (bitis < sonSinir) bitis = DateTime.UtcNow.AddSeconds(60);
                }
                if (DateTime.UtcNow > bitis)
                {
                    // Son şans: fiş verisi tam ödenmiş gösteriyorsa başarılı say.
                    var son = Dogrula(beklenen, kalemSayisi, ref fis);
                    if (son.Tur == SonucTuru.Basarili) return Odendi(son, "süre sonunda fiş kanıtlandı");
                    return IsSonucu.Belirsiz("Cihaz ana menüye dönmedi (" + Ecr.Tr(ecr) + "). Fiş basılmış olabilir; cihazı kontrol edin.");
                }
                Thread.Sleep(SonucYoklamaMs);
            }

            var anaMenu = DogrulaYaDaPosIptali(beklenen, kalemSayisi, ref fis);
            return anaMenu.Tur == SonucTuru.Basarili ? Odendi(anaMenu, "ana menüde fiş kanıtlandı") : anaMenu;
        }

        /// <summary>Başarılı sonucu kasaya anında duyurur (heartbeat talimatı) ve günlüğe yazar.</summary>
        IsSonucu Odendi(IsSonucu s, string neden)
        {
            _sonErkenOnay = DateTime.UtcNow;
            Gunluk.Yaz("ÖDENDİ " + s.Fis + " — " + neden);
            Asama(s.Sonuc.ContainsKey("isyeri_nushasi_bekliyor")
                ? "Ödendi — cihazda Giriş tuşuna basın (işyeri nüshası)"
                : "Ödendi — fiş basılıyor");
            return s;
        }

        /// <summary>HIZLI KANIT (2026-12-09): TEK ReceiptData okuması (bekleme / yeniden deneme yok).
        /// Toplam = beklenen, ödenen ≥ toplam ve kalem sayısı birebirse kesin başarı; değilse null.</summary>
        IsSonucu HizliKanit(long beklenen, int kalemSayisi, ref FisKimligi fis)
        {
            var f = fis;
            FisToplam t;
            int e;
            try { e = _s.ReceiptData(Cihaz.T, ref f, out t); }
            catch (Exception ex) { Gunluk.Yaz("hızlı kanıt okunamadı: " + ex.Message); return null; }
            if (e != Hata.Yok || t == null) return null;
            if ((long)t.Toplam != beklenen || (long)t.Odenen < beklenen || (kalemSayisi > 0 && t.KalemSayisi != kalemSayisi)) return null;
            fis = f;
            Gunluk.Yaz("hızlı kanıt " + fis + ": " + t);
            return BasariSonucu(fis, t);
        }

        /// <summary>POS'TA İPTAL TESPİTİ (2026-12-08, Çamlık masa 1): satıcı kart işlemini POS'tan iptal edince
        /// cihaz satışı kapatıp ANA MENÜYE döner ama fiş YOKTUR → ReceiptData "InvalidOperation" verir.
        /// Eskiden bu "Satış bitti ama fiş verisi okunamadı" BELİRSİZ'iydi (ödeme bekliyorda takılıyordu).
        /// Kanıt arandıktan sonra (3 deneme · bağlantı hatası değil · EKÜ'de bu fişin metni yok · cihaz
        /// ana menüde) satış GERÇEKLEŞMEDİ sayılır → kesin ret, ödeme anında "alınmadı".</summary>
        IsSonucu DogrulaYaDaPosIptali(long beklenen, int kalemSayisi, ref FisKimligi fis)
        {
            IsSonucu d = null;
            for (int deneme = 0; deneme < 3; deneme++)
            {
                if (deneme > 0) Thread.Sleep(1000);
                d = Dogrula(beklenen, kalemSayisi, ref fis);
                if (d.Tur == SonucTuru.Basarili) return d;
                if (!(d.Sonuc.ContainsKey("fis_hatasi"))) return d; // fiş okundu ama uyuşmadı → belirsiz kalır
                int kod = Convert.ToInt32(d.Sonuc["fis_hatasi"], CultureInfo.InvariantCulture);
                if (Hata.BaglantiMi(kod)) return d;
            }
            bool ekuVar = d.Sonuc.ContainsKey("eku_metni_var") && Convert.ToBoolean(d.Sonuc["eku_metni_var"], CultureInfo.InvariantCulture);
            int ecr, sale;
            if (ekuVar || _c.EcrSatisDurum(out ecr, out sale) != Hata.Yok || !(ecr == Ecr.MainMenu || ecr == Ecr.Idle)) return d;
            Gunluk.Yaz("fiş " + fis + " yok, cihaz ana menüde, EKÜ'de metin yok → POS'ta iptal / ret sayıldı");
            var r = IsSonucu.Basarisiz(KasadanIptal()
                ? "Kasadan iptal edildi; POS'taki işlem iptal edildi, fiş kesilmedi, ödeme alınmadı."
                : "Kart işlemi POS cihazında iptal edildi ya da banka reddetti (bakiye yetersiz / red / POS hatası); fiş kesilmedi, ödeme alınmadı.");
            r.Sonuc["pos_iptali"] = true;
            r.Fis = fis;
            return r;
        }

        /// <summary>Kanıtlı fiş → başarılı iş sonucu (ack gövdesi).</summary>
        static IsSonucu BasariSonucu(FisKimligi fis, FisToplam t)
        {
            var s = new IsSonucu { Tur = SonucTuru.Basarili, Mesaj = "Mali fiş kesildi: " + fis, Fis = fis };
            s.Sonuc["receipt_no"] = (long)fis.FisNo;
            s.Sonuc["z_no"] = (long)fis.ZNo;
            if (fis.EkuNo > 0) s.Sonuc["eru_no"] = (long)fis.EkuNo;
            s.Sonuc["provider_ref"] = "Z" + fis.ZNo + "-F" + fis.FisNo;
            s.Sonuc["total_amount_minor"] = (long)t.Toplam;
            s.Sonuc["vat_total_minor"] = (long)t.Kdv;
            s.Sonuc["item_count"] = (long)t.KalemSayisi;
            s.Sonuc["odemeler"] = new Dictionary<string, object> {
                { "nakit", (long)t.Nakit }, { "kart", (long)t.Kart }, { "kart_adet", (long)t.KartAdet },
                { "yemek", (long)t.Yemek }, { "diger", (long)t.Diger } };
            if (fis.Zaman > 0) s.Sonuc["fis_zamani_unix"] = (long)fis.Zaman;
            s.Sonuc["dogrulama"] = "receipt_data";
            return s;
        }

        /// <summary>Kanıt: ReceiptData(fiş) — toplam = beklenen, ödenen ≥ toplam (ve kalem sayısı).</summary>
        IsSonucu Dogrula(long beklenen, int kalemSayisi, ref FisKimligi fis)
        {
            FisToplam t;
            int e = _c.FisVerisi(ref fis, out t);
            if (e != Hata.Yok)
            {
                // Bilgi amaçlı: EKÜ'de fiş metni var mı? (kanıt sayılmaz — fiş no iptalde tekrar kullanılabilir)
                string metin = null;
                try { _s.EkuKopyaMetni(Cihaz.T, (ushort)(fis.EkuNo > 0 ? fis.EkuNo : 1), (ushort)fis.ZNo, (ushort)fis.FisNo, out metin); } catch { }
                var b = IsSonucu.Belirsiz(_c.HataMetni("Satış bitti ama fiş verisi okunamadı", e) + ". Doğrulama tekrar denenecek.");
                b.Sonuc["eku_metni_var"] = !string.IsNullOrEmpty(metin);
                b.Sonuc["fis_hatasi"] = e;
                return b;
            }
            Gunluk.Yaz("doğrulama " + fis + ": " + t);
            if ((long)t.Toplam != beklenen || (long)t.Odenen < beklenen || (kalemSayisi > 0 && t.KalemSayisi != kalemSayisi))
            {
                var b = IsSonucu.Belirsiz("Fiş verisi beklenenle uyuşmuyor (" + t + "; beklenen " + beklenen + ", " + kalemSayisi + " kalem).");
                b.Sonuc["fis_verisi"] = t.ToString();
                return b;
            }

            return BasariSonucu(fis, t);
        }

        // =====================================================================
        // İPTAL / YARIM SATIŞ
        // =====================================================================

        /// <summary>CancelSale + ana menüye dönüşü bekle (kart iptalinde kart okutma beklenir).</summary>
        bool SatisiIptalEt(out string mesaj)
        {
            mesaj = null;
            int e = _s.CancelSale(Cihaz.T);
            if (e != Hata.Yok && !Hata.BaglantiMi(e)) { mesaj = _c.HataMetni("CancelSale", e); return false; }
            var bitis = DateTime.UtcNow.AddSeconds(Math.Max(15, _a.KartBeklemeSn));
            while (DateTime.UtcNow < bitis)
            {
                int ecr, sale;
                int e2 = _c.EcrSatisDurum(out ecr, out sale);
                if (e2 == Hata.Yok)
                {
                    if (ecr == Ecr.MainMenu || ecr == Ecr.Idle) return true;
                    if (ecr == Ecr.SaleWithCardPaymentCanceled) Asama("Kart iadesi için cihazda kart okutun");
                    if (ecr == Ecr.Sale && sale == Satis.WaitingForInput && Hata.BaglantiMi(e))
                    {
                        e = _s.CancelSale(Cihaz.T); // komut ulaşmadıysa bir kez daha
                        if (e != Hata.Yok && !Hata.BaglantiMi(e)) { mesaj = _c.HataMetni("CancelSale", e); return false; }
                    }
                }
                Thread.Sleep(1000);
            }
            mesaj = "iptal sonrası cihaz ana menüye dönmedi";
            return false;
        }

        /// <summary>Ödeme ALINMAMIŞ açık satışı iptal eder ve kesin başarısızlık döndürür.</summary>
        IsSonucu IptalEtVeSonuc(FisKimligi fis, string neden)
        {
            Asama("Satış iptal ediliyor");
            string m;
            bool ok = SatisiIptalEt(out m);
            Gunluk.Yaz("iptal " + fis + " (" + neden + "): " + (ok ? "tamam" : m));
            // Çamlık masa 27: ret sonrası banka uygulaması "tekrar dene" ekranında kalabiliyor; oradan
            // çekilen para fişe/sisteme bağlanmaz → kasiyere açıkça söylenir.
            string banka = "";
            int ecr, sale;
            if (_c.EcrSatisDurum(out ecr, out sale) == Hata.Yok
                && (ecr == Ecr.PaymentApplicationActive || ecr == Ecr.InsertedCardCheck || ecr == Ecr.MealcardApplicationSelection))
            {
                banka = " DİKKAT: POS'ta banka ekranı açık kaldı — orada TEKRAR DENEMEYİN, İPTAL'e basıp ana menüye dönün.";
                Gunluk.Yaz("iptal sonrası banka uygulaması açık: " + Ecr.Tr(ecr));
            }
            var r = IsSonucu.Basarisiz(neden + (ok ? ". Satış iptal edildi; ödeme alınmadı." : ". Ödeme alınmadı; cihazdaki açık satış iptal edilemedi (" + m + ").") + banka);
            r.Fis = fis;
            return r;
        }

        /// <summary>İş başında cihaz satışta: ödemesiz yarım satış iptal edilir; ödemeli ise dokunulmaz.</summary>
        IsSonucu AcikSatisiTemizle()
        {
            var fis = new FisKimligi();
            int sale;
            int e = _c.SatisDurum(out sale, ref fis);
            if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Cihazda açık satış var, durumu okunamadı", e));
            if (sale == Satis.WaitingForTransactionCompleted)
                return IsSonucu.Basarisiz("Cihazda süren bir kart işlemi var; bitmesini bekleyin.");
            FisToplam t;
            e = _c.FisVerisi(ref fis, out t);
            if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Cihazda açık satış var, fiş verisi okunamadı", e));
            if (t.Odenen != 0 && t.Toplam > 0 && t.Odenen >= t.Toplam)
                return IsSonucu.Basarisiz("Cihaz önceki fişi (" + fis + ") henüz tamamlamadı (yazıcı / kağıt?). Cihazı kontrol edin, sonra ödemeyi tekrar gönderin. (Ödeme alınmadı.)");
            if (t.Odenen != 0)
            {
                var sahibi = "";
                foreach (var k in _defter.Durumda("belirsiz", "basladi"))
                    if (k.FisNo == fis.FisNo && k.ZNo == fis.ZNo) sahibi = " (iş#" + k.Id + ")";
                return IsSonucu.Basarisiz("Cihazda ödemesi kısmen alınmış yarım satış var " + fis + sahibi + ": " + TL((long)t.Odenen) +
                                          " alındı. Cihazdan tamamlayın ya da iptal gönderin; yeni satış başlatılmadı.");
            }
            Asama("Ödemesiz yarım satış iptal ediliyor");
            string m;
            if (!SatisiIptalEt(out m)) return IsSonucu.Basarisiz("Cihazdaki ödemesiz yarım satış iptal edilemedi: " + m);
            Gunluk.Yaz("ödemesiz yarım satış iptal edildi " + fis + " [" + t + "]");
            return null;
        }

        /// <summary>cancel komutu: hedef satışı (target_key) cihazda iptal eder. hedefSonucu: hedef satış işine
        /// gönderilecek takip ack'i (ör. "iptal edildi" → kesin ret) — yoksa null.</summary>
        public IsSonucu Iptal(MaliIs job, out DefterKaydi hedef, out IsSonucu hedefSonucu)
        {
            hedefSonucu = null;
            hedef = _defter.AnahtarlaBul(job.HedefAnahtar());
            if (hedef == null) return IsSonucu.Basarisiz("İptal edilecek satış bu bilgisayarda işlenmemiş (hedef: " + job.HedefAnahtar() + ").");
            if (hedef.Sonuc == "basarili") return IsSonucu.Basarisiz("Satış tamamlanmış (" + "Z" + hedef.ZNo + "-F" + hedef.FisNo + "); mali fiş iptal edilemez, iade gerekir.");
            if (hedef.Sonuc == "basarisiz")
            {
                var z = new IsSonucu { Tur = SonucTuru.Basarili, Mesaj = "Satış zaten gerçekleşmemişti." };
                z.Sonuc["zaten"] = "satis_basarisiz";
                return z;
            }
            if (hedef.FisNo == 0) return IsSonucu.Belirsiz("Hedef satışın fiş numarası bilinmiyor; cihazdan elle kontrol edin.");

            if (!_c.Bagli && !_c.Baglan(TimeSpan.FromSeconds(15))) return IsSonucu.Basarisiz("Yazarkasaya bağlanılamadı.");
            int ecr, sale;
            int e = _c.EcrSatisDurum(out ecr, out sale);
            if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Yazarkasa durumu okunamadı", e));

            var hedefFis = new FisKimligi { FisNo = (uint)hedef.FisNo, ZNo = (uint)hedef.ZNo, EkuNo = (uint)hedef.EkuNo };
            if (ecr == Ecr.Sale)
            {
                var fis = new FisKimligi();
                e = _c.SatisDurum(out sale, ref fis);
                if (e != Hata.Yok) return IsSonucu.Basarisiz(_c.HataMetni("Satış durumu okunamadı", e));
                if (fis.FisNo != hedefFis.FisNo || fis.ZNo != hedefFis.ZNo)
                    return IsSonucu.Basarisiz("Cihazdaki açık satış (" + fis + ") hedef satış değil (" + hedefFis + "); dokunulmadı.");
                if (sale == Satis.WaitingForTransactionCompleted)
                    return IsSonucu.Basarisiz("Kart işlemi sürüyor; bitince tekrar deneyin.");

                FisToplam t;
                bool odemeVardi = _c.FisVerisi(ref fis, out t) != Hata.Yok || t.Odenen != 0;
                Asama("Satış iptal ediliyor" + (odemeVardi ? " (alınan ödeme iade edilecek)" : ""));
                string m;
                if (!SatisiIptalEt(out m))
                    return IsSonucu.Belirsiz("İptal başlatıldı ama tamamlandığı doğrulanamadı: " + m);
                hedefSonucu = IsSonucu.Basarisiz("Satış cihazda iptal edildi" + (odemeVardi ? "; alınan kısmi ödeme cihazca iade edildi." : "; ödeme alınmadı."));
                hedefSonucu.Fis = hedefFis;
                var r = new IsSonucu { Tur = SonucTuru.Basarili, Mesaj = "Satış iptal edildi " + hedefFis };
                r.Sonuc["iptal_edilen"] = hedefFis.ToString();
                return r;
            }

            if (ecr == Ecr.MainMenu || ecr == Ecr.Idle)
            {
                // Açık satış yok: satış tamamlanmış olabilir → kanıt ara.
                var d = Dogrula(hedef.Beklenen, (int)hedef.KalemSayisi, ref hedefFis);
                if (d.Tur == SonucTuru.Basarili && _defter.SonSatisSirasi() == hedef.SatisSirasi)
                {
                    hedefSonucu = d;
                    return IsSonucu.Basarisiz("Satış cihazda tamamlanmış (" + hedefFis + "); iptal edilemez, iade gerekir.");
                }
                return IsSonucu.Belirsiz("Cihazda açık satış yok; hedef satışın sonucu doğrulanamadı. Elle mutabakat gerekli.");
            }
            return IsSonucu.Basarisiz("Yazarkasa iptale uygun durumda değil: " + Ecr.Tr(ecr));
        }

        /// <summary>Belirsiz satış için sonradan kanıt arar (yalnız başarıyı çözer). Kanıt yoksa null.</summary>
        public IsSonucu BelirsiziCoz(DefterKaydi k)
        {
            if (k.FisNo == 0 || k.Beklenen <= 0) return null;
            // Fiş no iptal edilen satışlarda tekrar kullanılabilir: bizden sonra satış açıldıysa kanıt güvenilmez.
            if (_defter.SonSatisSirasi() != k.SatisSirasi) return null;
            if (!_c.Bagli) return null;
            int ecr, sale;
            if (_c.EcrSatisDurum(out ecr, out sale) != Hata.Yok) return null;
            if (ecr != Ecr.MainMenu && ecr != Ecr.Idle) return null;
            // EKÜ no defterde yoksa (1.1.1 ve öncesi kayıt) cihazın bilinen son EKÜ'sü kullanılır.
            long eku = k.EkuNo > 0 ? k.EkuNo : _defter.SonEkuNo();
            var fis = new FisKimligi { FisNo = (uint)k.FisNo, ZNo = (uint)k.ZNo, EkuNo = (uint)eku };
            var d = Dogrula(k.Beklenen, (int)k.KalemSayisi, ref fis);
            return d.Tur == SonucTuru.Basarili ? d : null;
        }
    }
}
