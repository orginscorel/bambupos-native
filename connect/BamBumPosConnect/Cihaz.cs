// Cihaz oturumu — bağlantı, yeniden bağlanma ve durum sorguları.
// ExtTest.cs karşılıkları:
//   reconnect()               → YenidenBaglan()   (Initialize döngüsü, errorCount ≤ 10)
//   internalCheckEcrStatus()  → EcrDurum()        (EcrState; bağlantı hatası/Initialization → reconnect)
//   internalCheckSaleStatus() → SatisDurum()      (SaleState + fişNo/zNo; bağlantı hatası → reconnect)
// SDK kılavuzu "Bağlantı Kontrolü": düzenli EcrSaleState (700 ms–1 sn); zaman aşımı/bağlantı
// hatasında Close() + Initialize().
// TÜM SDK çağrıları TEK iş parçacığından (Isci) yapılır.

using System;
using System.Collections.Generic;
using System.Threading;

namespace BamBumPos.Connect
{
    internal sealed class Cihaz
    {
        // 1.1.6: 5 → 10 sn. Cofil log: m530 yoğunken (kart/banka, fiş) 5 sn'de yanıtlamıyor; zaman aşımı soketi
        // bozup 2,5 sn yeniden bağlanma + tekrar ekliyordu. Geç gelen yanıtı beklemek her zaman daha hızlı.
        // 1.1.7: 10 → 5 sn geri. Cofil 1.1.6 log'u: cihaz geç değil HİÇ yanıt vermiyor (ÖKC soketi kopmuş);
        // uzun bekleme yalnız kopmayı geç fark ettiriyordu.
        public const uint T = 5000;
        const uint InitZamanAsimi = 700;     // ExtTest: Initialize(..., 700)
        const uint KontrolZamanAsimi = 5000; // ExtTest durum sorgularında 5000 ms (1 sn m530'da yetmiyor)
        const int BostaKontrolSn = 5;        // 1.1.7: 10 → 5 sn (kopan bağlantı satış gelmeden yenilensin)       // 1.1.5: boşta bağlantı yoklaması (kılavuz: 700 ms–1 dk arası)

        readonly InposSdk _sdk;
        readonly Ayarlar _ayar;
        CihazAyari _c;
        bool _bagli;
        bool _kilitIstendi;            // BlockEcrKeys uygulandı mı (bizim kararımız)
        DateTime _sonKontrol = DateTime.MinValue;
        int _ardisikKontrolHatasi;     // tek yavaş sorgu bağlantıyı koparmasın (2026-12-06 saha)
        DateTime _kopmaBasi = DateTime.MinValue;   // bağlantısız geçen süre (kendiliğinden tam sıfırlama için)
        DateTime _sonSifirlama = DateTime.MinValue;
        DateTime _sonKisimOkuma = DateTime.MinValue;
        volatile int _cbEcr = -1, _cbSale = -1;
        readonly Dictionary<uint, byte> _kdvKisim = new Dictionary<uint, byte>(); // kdv(800 ölçeği) → kısım

        public Cihaz(InposSdk sdk, Ayarlar ayar) { _sdk = sdk; _ayar = ayar; }

        public InposSdk Sdk { get { return _sdk; } }
        public bool Bagli { get { return _bagli; } }
        public CihazAyari AyarBilgisi { get { return _c; } }

        public string HataAyrintisi() { return _sdk.ErrorDetailAd(); }

        public string HataMetni(string islem, int e)
        {
            var d = _sdk.ErrorDetailAd();
            return islem + ": " + Hata.Ad(e) + (string.IsNullOrEmpty(d) ? "" : " (" + d + ")");
        }

        /// <summary>Ayar değişti mi? Değiştiyse bağlantı kapatılır, yeni ayarla kurulur.</summary>
        public void AyarUygula(CihazAyari yeni)
        {
            if (yeni == null || !yeni.Gecerli) return;
            if (_c != null && _c.Anahtar() == yeni.Anahtar()) { _c.TerminalId = yeni.TerminalId; return; }
            if (_bagli)
            {
                Gunluk.Yaz("cihaz ayarı değişti → bağlantı kapatılıyor (" + _c.Anahtar() + " → " + yeni.Anahtar() + ")");
                try { if (_kilitIstendi) _sdk.UnblockEcrKeys(); } catch { }
                try { _sdk.Close(); } catch { }
                _bagli = false;
            }
            _c = yeni;
            _kdvKisim.Clear();
            Durum.O.Guncelle(d => { d.CihazSeri = yeni.SeriNo; d.Ip = yeni.DinlemeIp; d.Port = yeni.Port; d.AyarKaynak = yeni.Kaynak; d.AyarNot = yeni.Not; d.Bagli = false; });
        }

        /// <summary>Tek Initialize denemesi (700 ms). Demo Initialize_Click döngüsünün bir adımı.</summary>
        int InitializeBirKez()
        {
            return _sdk.Initialize(_c.UygulamaNo, _c.SeriNo.ToUpperInvariant(), _c.DinlemeIp, (ushort)_c.Port, InitZamanAsimi);
        }

        /// <summary>Bağlantıyı kurmaya çalışır (bütçe süresince). Başarılıysa kurulum sonrası adımlar.</summary>
        public bool Baglan(TimeSpan butce)
        {
            if (_c == null || !_c.Gecerli) return false;
            var bitis = DateTime.UtcNow + butce;
            do
            {
                int e = InitializeBirKez();
                if (e == Hata.Yok) { BaglandiktanSonra(); return true; }
                if (e != Hata.Baglanti)
                {
                    // ExtTest: ConnectionError dışındaki hata döngüyü bitirir (ör. port kullanımda, eşleme hatası).
                    Durum.O.Hata(HataMetni("Bağlantı kurulamadı", e) + IpucuInitialize(e));
                    return false;
                }
                if (DateTime.UtcNow >= bitis) break;
                Thread.Sleep(300);
            } while (true);
            Durum.O.Guncelle(d => { d.Bagli = false; d.Asama = "Cihaz bağlantısı bekleniyor (" + _c.DinlemeIp + ":" + _c.Port + ")"; });
            return false;
        }

        string IpucuInitialize(int e)
        {
            if (e == Hata.Gmp3Pairing) return " — GMP3 eşlemesi geçersiz/eski: inposgmp3.exe ile yeniden eşleyin.";
            if (e == Hata.InvalidArgument) return " — sicil no (12 karakter), IP veya port geçersiz.";
            return "";
        }

        void BaglandiktanSonra()
        {
            bool ilk = !_bagli;
            _bagli = true;
            _sonKontrol = DateTime.UtcNow;
            if (ilk) Gunluk.Yaz("cihaza bağlandı: " + _c.SeriNo + " @" + _c.DinlemeIp + ":" + _c.Port + " app=" + _c.UygulamaNo);
            try { _sdk.DurumGeriCagirmasiKur((e, s) => { _cbEcr = e; _cbSale = s; }); }
            catch (Exception ex) { Gunluk.Yaz("durum geri çağırması kurulamadı: " + ex.Message); }
            _kilitIstendi = false; // yeni bağlantıda kilit yeniden uygulanır
            int ecr, sale;
            int se = _sdk.EcrSaleState(KontrolZamanAsimi, out ecr, out sale);
            if (se == Hata.Yok) DurumYaz(ecr, sale);
            else
            {
                Gunluk.Yaz("bağlandı ama durum okunamadı: " + Hata.Ad(se));
                Durum.O.Hata(HataMetni("Cihaz bağlandı, durum okunamadı", se));
                _sonKontrol = DateTime.MinValue; // bir sonraki turda tekrar dene
            }
            TusPolitikasi(ecr);
            Durum.O.Guncelle(d => { d.Bagli = true; if (se == Hata.Yok) d.SonHata = null; d.Asama = null; });
            if (_kdvKisim.Count == 0 || (DateTime.UtcNow - _sonKisimOkuma).TotalSeconds >= 30) KisimlariOku();
        }

        /// <summary>ExtTest reconnect(): Initialize döngüsü (≤10 bağlantı hatası); olmazsa Close()+Initialize (kılavuz).</summary>
        public bool YenidenBaglan(TimeSpan butce)
        {
            Gunluk.Yaz("yeniden bağlanılıyor...");
            Durum.O.Guncelle(d => { d.Bagli = false; d.Asama = "Cihaza yeniden bağlanılıyor"; });
            int errorCount = 0;
            while (errorCount < 10)
            {
                int e = InitializeBirKez();
                if (e == Hata.Yok) { BaglandiktanSonra(); return true; }
                if (e != Hata.Baglanti) break;
                errorCount++;
            }
            try { _sdk.Close(); } catch { }
            _bagli = false;
            return Baglan(butce);
        }

        /// <summary>
        /// TAM SIFIRLAMA: tüm SDK oturumu kapatılır (CloseAll), kısa bekleme, yeniden Initialize.
        /// Kendiliğinden (60 sn kopukluk) ya da kasadan "Bağlantıyı yenile" (reconnect işi) ile.
        /// </summary>
        public bool TamSifirla(string neden)
        {
            if (_c == null || !_c.Gecerli) return false;
            _sonSifirlama = DateTime.UtcNow;
            Gunluk.Yaz("tam sıfırlama: " + neden);
            Durum.O.Guncelle(d => { d.Bagli = false; d.Asama = "Cihaz bağlantısı yenileniyor"; });
            try { if (_kilitIstendi) _sdk.UnblockEcrKeys(); } catch { }
            try { _sdk.CloseAll(); } catch { }
            _bagli = false;
            _kilitIstendi = false;
            Thread.Sleep(500); // 1.1.5: 1,5 sn → 0,5 sn (cihaz yeni sokete kendiliğinden bağlanır)
            bool ok = Baglan(TimeSpan.FromSeconds(20));
            if (ok) { _kopmaBasi = DateTime.MinValue; _ardisikKontrolHatasi = 0; }
            else Durum.O.Hata("Bağlantı yenilendi ama cihaz bağlanmadı. Cihazda İnPOS uygulamasının açık ve aynı ağda olduğunu kontrol edin (bilgisayar " + _c.DinlemeIp + ":" + _c.Port + ").");
            return ok;
        }

        public void Kapat()
        {
            if (!_bagli) return;
            try { if (_kilitIstendi) _sdk.UnblockEcrKeys(); } catch { }
            try { _sdk.CloseAll(); } catch { }
            _bagli = false;
            Durum.O.Guncelle(d => { d.Bagli = false; d.TuslarKilitli = null; });
        }

        void DurumYaz(int ecr, int sale)
        {
            Durum.O.Guncelle(d => { d.EcrState = ecr; d.SaleState = ecr == Ecr.Sale ? sale : -1; });
        }

        /// <summary>Boştayken düzenli bağlantı kontrolü (her 30 sn; kılavuz: dakikada bir yeterli).</summary>
        public void BaglantiKontrol()
        {
            if (_c == null) return;
            if (!_bagli)
            {
                if (_kopmaBasi == DateTime.MinValue) _kopmaBasi = DateTime.UtcNow;
                // KENDİLİĞİNDEN TOPARLANMA (2026-12-06 saha: cihaz yeniden başlatılmadan bağlanmadı):
                // 60 sn+ bağlantısızsa ve son 2 dk'da yapılmadıysa SDK tamamen sıfırlanır
                // (CloseAll + yeni dinleme soketi) — cihaz yeni sokete kendiliğinden bağlanır.
                if ((DateTime.UtcNow - _kopmaBasi).TotalSeconds >= 60 && (DateTime.UtcNow - _sonSifirlama).TotalSeconds >= 120)
                {
                    TamSifirla("60 sn bağlantı yok");
                    return;
                }
                if (Baglan(TimeSpan.FromSeconds(1))) _kopmaBasi = DateTime.MinValue;
                return;
            }
            // 1.1.5: boşta 30 sn → 10 sn: kopmuş bağlantı satış gelmeden, boşta fark edilip yenilenir.
            if ((DateTime.UtcNow - _sonKontrol).TotalSeconds < BostaKontrolSn) return;
            _sonKontrol = DateTime.UtcNow;
            int ecr, sale;
            int e = _sdk.EcrSaleState(KontrolZamanAsimi, out ecr, out sale);
            if (e == Hata.Yok)
            {
                _ardisikKontrolHatasi = 0;
                DurumYaz(ecr, sale);
                TusPolitikasi(ecr);
                TusDurumuOku();
                if ((DateTime.UtcNow - _sonKisimOkuma).TotalSeconds >= 30 && (ecr == Ecr.MainMenu || ecr == Ecr.Idle)) KisimlariOku();
                return;
            }
            if (Hata.BaglantiMi(e) && ++_ardisikKontrolHatasi < 2)
            {
                // Cihaz meşgul (fiş/menü/rapor) olabilir: çalışan bağlantıyı hemen kapatmak cihazın
                // yeniden bağlanmasını gerektirir (m530'da uzun sürebilir). 10 sn sonra tekrar sorulur.
                // 1.1.7: 3 deneme/10 sn → 2 deneme/2 sn: kopan soket satış gelmeden (boşta) yenilenir.
                Gunluk.Yaz("bağlantı kontrolü: " + Hata.Ad(e) + " (" + _ardisikKontrolHatasi + "/2) — 2 sn sonra yeniden sorulacak");
                _sonKontrol = DateTime.UtcNow.AddSeconds(-(BostaKontrolSn - 2));
                return;
            }
            if (Hata.BaglantiMi(e))
            {
                _ardisikKontrolHatasi = 0;
                Gunluk.Yaz("bağlantı kontrolü: " + Hata.Ad(e) + " → yeniden bağlanma (Initialize döngüsü, gerekirse Close)");
                Durum.O.Hata("Cihaz yanıt vermiyor (" + Hata.Ad(e) + "), yeniden bağlanılıyor. Sürerse: cihazda İnPOS uygulamasını yeniden açın; Windows ağı \"Ortak\" görünüyorsa \"Özel\" yapın.");
                // Satıcı (ExtTest) sırası: önce Initialize denemeleri, olmazsa Close + Initialize.
                // Çalışan oturumu hemen kapatmak cihazın yeniden bağlanmasını gerektiriyordu.
                if (YenidenBaglan(TimeSpan.FromSeconds(10))) _kopmaBasi = DateTime.MinValue;
                else if (_kopmaBasi == DateTime.MinValue) _kopmaBasi = DateTime.UtcNow;
            }
            else Durum.O.Hata(HataMetni("Durum sorgusu", e));
        }

        // ------------------------------------------------------------ vendor internalCheck* portları

        /// <summary>internalCheckEcrStatus: EcrState; bağlantı hatası ya da Initialization durumunda reconnect.</summary>
        public int EcrDurum(out int ecr)
        {
            int e = _sdk.EcrState(T, out ecr);
            if (e == Hata.Yok && ecr != Ecr.Initialization) { _sonKontrol = DateTime.UtcNow; GuncelleEcr(ecr); return e; }
            if (Hata.BaglantiMi(e) || (e == Hata.Yok && ecr == Ecr.Initialization))
            {
                if (YenidenBaglan(TimeSpan.FromSeconds(30)))
                {
                    e = _sdk.EcrState(T, out ecr);
                    if (e == Hata.Yok) GuncelleEcr(ecr);
                }
                else if (e == Hata.Yok) e = Hata.Baglanti;
            }
            return e;
        }

        /// <summary>EcrSaleState (tek çağrıda iki durum) + reconnect. Satış dışında sale anlamsızdır.</summary>
        public int EcrSatisDurum(out int ecr, out int sale)
        {
            int e = _sdk.EcrSaleState(T, out ecr, out sale);
            if (Hata.BaglantiMi(e) || (e == Hata.Yok && ecr == Ecr.Initialization))
            {
                if (YenidenBaglan(TimeSpan.FromSeconds(30))) e = _sdk.EcrSaleState(T, out ecr, out sale);
                else if (e == Hata.Yok) e = Hata.Baglanti;
            }
            if (e == Hata.Yok) { _sonKontrol = DateTime.UtcNow; DurumYaz(ecr, sale); TusPolitikasi(ecr); }
            return e;
        }

        /// <summary>internalCheckSaleStatus: SaleState + o anki fişNo/zNo; bağlantı hatasında reconnect (≤10).</summary>
        public int SatisDurum(out int sale, ref FisKimligi fis)
        {
            KisaToplam kt;
            int e = _sdk.SaleState(T, out sale, out kt, ref fis);
            int errorCount = 0;
            while (Hata.BaglantiMi(e) && errorCount < 10)
            {
                if (!YenidenBaglan(TimeSpan.FromSeconds(30))) break;
                e = _sdk.SaleState(T, out sale, out kt, ref fis);
                errorCount++;
            }
            if (e == Hata.Yok) { int s = sale; Durum.O.Guncelle(d => d.SaleState = s); }
            return e;
        }

        /// <summary>ReceiptData (ext) + vendor CheckPayment'taki tekrar denemeleri:
        /// bağlantı hatası → reconnect; InvalidArgument / SaleNotFinished(101) → ≤10 tekrar.</summary>
        public int FisVerisi(ref FisKimligi fis, out FisToplam toplam)
        {
            int e = _sdk.ReceiptData(T, ref fis, out toplam);
            int deneme = 0;
            while (e != Hata.Yok && deneme < 10)
            {
                if (Hata.BaglantiMi(e)) { if (!YenidenBaglan(TimeSpan.FromSeconds(30))) break; }
                else if (e == Hata.InvalidArgument || e == Hata.SaleNotFinished) Thread.Sleep(e == Hata.SaleNotFinished ? 500 : 100);
                else break;
                e = _sdk.ReceiptData(T, ref fis, out toplam);
                deneme++;
            }
            return e;
        }

        void GuncelleEcr(int ecr)
        {
            Durum.O.Guncelle(d => { d.EcrState = ecr; if (ecr != Ecr.Sale) d.SaleState = -1; });
            TusPolitikasi(ecr);
        }

        // ------------------------------------------------------------ tuş kilidi

        /// <summary>Cihaz tuşları kilitli tutulur (BENİ OKU: "kesinlikle tavsiye"). İnsan müdahalesi gereken
        /// durumlarda (Z gerekli, işyeri slibi, kart iptali, hata, yemek kartı seçimi) kilit açılır,
        /// ana menü/satışa dönünce yeniden kilitlenir.</summary>
        bool _isSuruyor;

        /// <summary>Ödeme aşaması (kart okutma / elle onay / işyeri nüshası): kasiyer cihaz
        /// tuşlarına basabilmeli — tuşlar AÇIK. (2026-12-06 saha: kilitli tuşlar yüzünden cihaz
        /// fiş sonrası onay ekranında takılı kalıyordu.)</summary>
        bool _odemeAsamasi;

        public void OdemeAsamasi()
        {
            _odemeAsamasi = true;
            TusPolitikasi(Durum.O.Oku(d => d.EcrState));
        }

        /// <summary>
        /// 1.1.5 SATIŞ ÖNCESİ YOKLAMA (salt-okur): bağlantı birkaç saniyedir sınanmadıysa önce durum sorulur.
        /// Ölü bağlantı satış komutunun ortasında (5 sn zaman aşımı + yeniden bağlanma) değil, burada yenilenir.
        /// Cihaz hiç bağlı değilse mevcut akış (satış işleyicisinin bağlantı beklemesi) aynen çalışır.
        /// </summary>
        public void IsOncesiYokla()
        {
            if (_c == null || !_bagli) return;
            if ((DateTime.UtcNow - _sonKontrol).TotalSeconds < 3) return;
            int ecr, sale;
            int e = _sdk.EcrSaleState(KontrolZamanAsimi, out ecr, out sale);
            if (e == Hata.Yok && ecr != Ecr.Initialization) { _sonKontrol = DateTime.UtcNow; DurumYaz(ecr, sale); TusPolitikasi(ecr); return; }
            Gunluk.Yaz("satış öncesi yoklama: " + (e == Hata.Yok ? "Initialization" : Hata.Ad(e)) + " → yeniden bağlanma (en çok 10 sn)");
            if (Hata.BaglantiMi(e) || e == Hata.Yok) YenidenBaglan(TimeSpan.FromSeconds(10));
        }

        public void IsBasladi()
        {
            _odemeAsamasi = false;
            _isSuruyor = true;
            int ecr = Durum.O.Oku(d => d.EcrState);
            TusPolitikasi(ecr);
        }

        public void IsBitti()
        {
            _isSuruyor = false;
            _odemeAsamasi = false;
            if (!_bagli || !_kilitIstendi) return;
            try
            {
                if (_sdk.UnblockEcrKeys() == Hata.Yok) { _kilitIstendi = false; Durum.O.Guncelle(d => d.TuslarKilitli = false); }
            }
            catch (Exception ex) { Gunluk.Yaz("tuş kilidi açılamadı: " + ex.Message); }
        }

        public void TusPolitikasi(int ecr)
        {
            if (!_ayar.TusKilidi || !_bagli) return;
            bool insanGerekli = !_isSuruyor || _odemeAsamasi || ecr == Ecr.ZReportRequired || ecr == Ecr.PrintingMerchantSlip || ecr == Ecr.Error
                || ecr == Ecr.NotUsable || ecr == Ecr.SaleWithCardPaymentCanceled || ecr == Ecr.MealcardApplicationSelection;
            try
            {
                if (insanGerekli && _kilitIstendi)
                {
                    int e = _sdk.UnblockEcrKeys();
                    if (e == Hata.Yok) { _kilitIstendi = false; Durum.O.Guncelle(d => d.TuslarKilitli = false); Gunluk.Yaz("tuş kilidi açıldı (" + Ecr.Ad(ecr) + ")"); }
                }
                else if (!insanGerekli && !_kilitIstendi && ecr != Ecr.Initialization)
                {
                    int e = _sdk.BlockEcrKeys();
                    if (e == Hata.Yok) { _kilitIstendi = true; Durum.O.Guncelle(d => d.TuslarKilitli = true); }
                    else Gunluk.Yaz(HataMetni("BlockEcrKeys", e));
                }
            }
            catch (Exception ex) { Gunluk.Yaz("tuş politikası: " + ex.Message); }
        }

        void TusDurumuOku()
        {
            int st;
            if (_sdk.EcrKeyBlockingStatus(KontrolZamanAsimi, out st) == Hata.Yok)
                Durum.O.Guncelle(d => d.TuslarKilitli = st != 0);
        }

        // ------------------------------------------------------------ kısımlar (KDV)

        /// <summary>Cihazın 8 kısmını okur (SectionData). multiplier = KDV oranı.
        /// Ölçek: sunucu %8 → 800 bekler. Değerler ≤ 20 ise yüzde kabul edilip ×100 yapılır (BELİRSİZ ölçek koruması).</summary>
        public void KisimlariOku()
        {
            _kdvKisim.Clear();
            var liste = new List<Dictionary<string, object>>();
            var ham = new List<KeyValuePair<byte, uint>>();
            var adlar = new Dictionary<byte, string>();
            for (byte s = 1; s <= 8; s++)
            {
                string ad; uint kdv;
                int e;
                try { e = _sdk.SectionData(T, s, out ad, out kdv); }
                catch (Exception ex) { Gunluk.Yaz("SectionData: " + ex.Message); return; }
                if (e != Hata.Yok) { if (Hata.BaglantiMi(e)) return; continue; }
                ham.Add(new KeyValuePair<byte, uint>(s, kdv));
                adlar[s] = (ad ?? "").Trim();
            }
            bool yuzde = ham.Count > 0 && ham.TrueForAll(x => x.Value <= 20);
            foreach (var kv in ham)
            {
                uint kdv = yuzde ? kv.Value * 100 : kv.Value;
                if (!_kdvKisim.ContainsKey(kdv)) _kdvKisim[kdv] = kv.Key; // aynı KDV'de ilk kısım
                liste.Add(new Dictionary<string, object> { { "section_no", (int)kv.Key }, { "vat_rate", (int)kdv }, { "name", adlar[kv.Key] }, { "ham", (long)kv.Value } });
            }
            _sonKisimOkuma = DateTime.UtcNow;
            Durum.O.Guncelle(d => d.Kisimlar = liste);
            Gunluk.Yaz("kısımlar okundu: " + Js.Yaz(liste));
        }

        /// <summary>KDV (800 ölçeği) → cihaz kısmı; yoksa null.</summary>
        public byte? KdvKismi(uint kdv)
        {
            byte s;
            return _kdvKisim.TryGetValue(kdv, out s) ? (byte?)s : null;
        }

        public bool KisimVar { get { return _kdvKisim.Count > 0; } }
    }
}
