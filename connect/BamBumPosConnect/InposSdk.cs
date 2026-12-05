// =============================================================================
// İnPOS SDK ADAPTÖRÜ — InposExt.Net.dll'e YALNIZ bu dosya dokunur.
// Derleme anında referans YOK (lisanslı dosya CI'da yok): DLL çalışma anında
// Assembly.LoadFrom ile yüklenir; tipler/metotlar ADLA çözülür (reflection).
// İmzalar ExtTest.cs (0.19.2) kullanımı + InposExt.Net.dll metadata'sı ile birebir:
//   out parametreler IL'de ByRef'tir → MakeByRefType() ile çözülür, değer args[]'tan okunur.
// Dönüş değerleri (InposExtError) int'e çevrilir; sabitler Hata/Ecr/Satis sınıflarında.
// =============================================================================

using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;

namespace BamBumPos.Connect
{
    /// <summary>InposExtError değerleri (InposExt.Net.dll ile aynı).</summary>
    internal static class Hata
    {
        public const int Yok = 0;                 // InposNoError
        public const int NotInitialized = 1;      // InposNotInitializedError
        public const int Baglanti = 2;            // InposConnectionError
        public const int NullArgument = 3;
        public const int InvalidArgument = 4;     // InposInvalidArgumentError
        public const int InvalidEcrState = 6;
        public const int InvalidSaleState = 7;
        public const int InvalidOperation = 8;
        public const int KagitYok = 9;            // InposNoPrinterPaperError
        public const int Gmp3Pairing = 10;
        public const int OperationTimeout = 100;  // InposOperationTimeoutError (wrapper)
        public const int SaleNotFinished = 101;   // InposSaleNotFinishedError

        /// <summary>Bağlantı kopması sayılan hatalar (yeniden bağlan).</summary>
        public static bool BaglantiMi(int e) { return e == Baglanti || e == OperationTimeout || e == NotInitialized; }

        public static string Ad(int e)
        {
            switch (e)
            {
                case 0: return "InposNoError";
                case 1: return "InposNotInitializedError";
                case 2: return "InposConnectionError";
                case 3: return "InposNullArgumentError";
                case 4: return "InposInvalidArgumentError";
                case 5: return "InposMessageParsingError";
                case 6: return "InposInvalidEcrStateError";
                case 7: return "InposInvalidSaleStateError";
                case 8: return "InposInvalidOperationError";
                case 9: return "InposNoPrinterPaperError";
                case 10: return "InposGmp3PairingError";
                case 11: return "InposGmp3EncryptionError";
                case 12: return "InposGmp3PacketError";
                case 13: return "InposGmp3ApplicationHashError";
                case 14: return "InposExternalPrinterError";
                case 15: return "InposReportPrintingError";
                case 16: return "InposPayloadSizeError";
                case 17: return "InposTsmConnectionError";
                case 100: return "InposOperationTimeoutError";
                case 101: return "InposSaleNotFinishedError";
                default: return "Hata" + e;
            }
        }
    }

    /// <summary>InposEcrState değerleri.</summary>
    internal static class Ecr
    {
        public const int Initialization = 0, Idle = 1, NotUsable = 2, Error = 3, Login = 4, Sale = 5,
            SaleWithInvoice = 6, MainMenu = 7, Reports = 8, ZReportRequired = 9, PrintingMerchantSlip = 10,
            InsertedCardCheck = 11, PaymentApplicationActive = 12, SaleWithCardPaymentCanceled = 13,
            MealcardApplicationSelection = 14;

        static readonly string[] Adlar = {
            "InposEcrInitialization", "InposEcrIdle", "InposEcrNotUsable", "InposEcrError", "InposEcrLogin",
            "InposEcrSale", "InposEcrSaleWithInvoice", "InposEcrMainMenu", "InposEcrReports",
            "InposEcrZReportRequired", "InposEcrPrintingMerchantSlip", "InposEcrInsertedCardCheck",
            "InposEcrPaymentApplicationActive", "InposEcrSaleWithCardPaymentCanceled",
            "InposEcrMealcardApplicationSelection" };

        static readonly string[] Aciklama = {
            "Bağlantı kurulmadı", "Boşta (satışa hazır)", "Cihaz mali işlem yapamayacağı bir menüde (ör. servis)",
            "Cihazda hata (ör. yazıcı)", "Kasiyer girişi ekranı", "Satışta", "Faturalı satışta", "Ana menü",
            "Raporlar menüsü", "Z raporu alınması gerekiyor", "İşyeri slibi basılıyor (cihazda Giriş tuşu)",
            "Kart kontrolü", "Ödeme uygulaması açık", "Kartlı ödeme iptali için kart bekleniyor",
            "Yemek kartı uygulaması seçimi" };

        public static string Ad(int s) { return s >= 0 && s < Adlar.Length ? Adlar[s] : "Ecr" + s; }
        public static string Tr(int s) { return s >= 0 && s < Aciklama.Length ? Aciklama[s] : "Bilinmeyen durum " + s; }
    }

    /// <summary>InposEcrSaleState değerleri.</summary>
    internal static class Satis
    {
        public const int Idle = 0, WaitingForInput = 1, WaitingForTransactionCompleted = 6, DataFinalized = 15;

        static readonly string[] Adlar = {
            "InposSaleIdle", "InposSaleWaitingForInput", "InposSaleWaitingCancelLastItemResponse",
            "InposSaleWaitingCancelSaleResponse", "InposSaleWaitingForSection", "InposSaleWaitingForCustomerId",
            "InposSaleWaitingForTransactionCompleted", "InposSaleLimitReachedWithLastItem",
            "InposSaleLimitReachedWithAddedAmount", "InposSaleUndefinedPluItem", "InposSaleInvalidSectionOfPluItem",
            "InposSaleInvalidVatRateOfPluItem", "InposSaleUndefinedSection", "InposSaleUndefinedVatRate",
            "InposSaleInvalidAmount", "InposSaleDataFinalized" };

        public static string Ad(int s) { return s >= 0 && s < Adlar.Length ? Adlar[s] : "Sale" + s; }
    }

    /// <summary>InposExt.Net PaymentType değerleri.</summary>
    internal static class OdemeTipi
    {
        public const int KrediKarti = 0, Nakit = 1, YemekKarti = 2;
        public static string Ad(int t)
        {
            switch (t)
            {
                case 0: return "Banka/Kredi Kartı";
                case 1: return "Nakit";
                case 2: return "Yemek Kartı";
                case 3: return "Kredili";
                case 4: return "Veresiye";
                case 5: return "Açık Hesap";
                case 6: return "Havale/EFT";
                default: return "Tip" + t;
            }
        }
    }

    /// <summary>InposSaleReceipt karşılığı (fiş kimliği).</summary>
    internal struct FisKimligi
    {
        public uint FisNo, ZNo, EkuNo, Zaman;
        public bool Var { get { return FisNo != 0 || ZNo != 0; } }
        public override string ToString() { return "Z" + ZNo + "-F" + FisNo; }
    }

    /// <summary>InposEcrSaleTotalsExt karşılığı (ödeme dökümlü fiş toplamı).</summary>
    internal sealed class FisToplam
    {
        public uint KalemSayisi;
        public ulong Toplam, Kdv, OdenecekTutar, Nakit, Kart, Yemek, Diger;
        public uint KartAdet, YemekAdet;
        public object Ham;   // kutulu InposEcrSaleTotalsExt (vendor op_Equality için)

        /// <summary>Alınmış toplam ödeme (nakit + kart + yemek + diğer).</summary>
        public ulong Odenen { get { return Nakit + Kart + Yemek + Diger; } }

        public override string ToString()
        {
            return "kalem=" + KalemSayisi + " toplam=" + Toplam + " kdv=" + Kdv + " odenecek=" + OdenecekTutar +
                   " nakit=" + Nakit + " kart=" + Kart + "(" + KartAdet + ") yemek=" + Yemek + "(" + YemekAdet + ") diger=" + Diger;
        }
    }

    /// <summary>InposEcrSaleTotals karşılığı (kısa toplam).</summary>
    internal struct KisaToplam
    {
        public ulong Toplam, Kdv, OdenecekTutar, Nakit, Kart;
        public uint KalemSayisi;
    }

    /// <summary>SDK yüklenemedi (dosya eksik / 32-bit değil / VC++ eksik).</summary>
    internal sealed class SdkYuklenemedi : Exception
    {
        public SdkYuklenemedi(string m, Exception ic) : base(m, ic) { }
    }

    internal sealed class InposSdk
    {
        public const string DotNetDll = "InposExt.Net.dll";
        public static readonly string[] YerelDosyalar = { "inposext.dll", "libeay32.dll", "QtCore4.dll", "QtNetwork4.dll" };

        const BindingFlags SB = BindingFlags.Public | BindingFlags.Static;
        const BindingFlags IB = BindingFlags.Public | BindingFlags.Instance;

        readonly Assembly _asm;
        Type _ext, _tErr, _tDetail, _tEcr, _tSale, _tPay, _tAcq, _tUnit, _tItem, _tTotals, _tTotalsExt, _tReceipt,
             _tPayment, _tOther, _tCallback;
        MethodInfo _mVersion, _mInitialize, _mClose, _mCloseAll, _mLogin, _mSetCashier, _mEcrState, _mEcrSaleState,
                   _mSaleState, _mStartSale, _mAddItem, _mEndSale, _mAddPay2, _mAddPay4, _mReceiptExt, _mCancel,
                   _mSection, _mPaper, _mBlock, _mUnblock, _mKeyStatus, _mSaleLimit, _mEruCopyText, _mErrDetail,
                   _mSetCallback, _mTotalsEq, _mOtherCount;
        readonly Dictionary<string, FieldInfo> _f = new Dictionary<string, FieldInfo>();
        readonly List<KeyValuePair<string, bool>> _cozum = new List<KeyValuePair<string, bool>>();
        Delegate _geriCagirmaTutucu; // GC toplamasın diye (yerel taraf çağırır)

        public string Dizin { get; private set; }

        InposSdk(Assembly asm, string dizin) { _asm = asm; Dizin = dizin; }

        // ------------------------------------------------------------------ yükleme

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool SetDllDirectory(string lpPathName);

        /// <summary>Eksik yan dosyaları listeler (exe/sdk dizininde).</summary>
        public static List<string> EksikDosyalar(string dizin)
        {
            var eksik = new List<string>();
            if (!File.Exists(Path.Combine(dizin, DotNetDll))) eksik.Add(DotNetDll);
            foreach (var d in YerelDosyalar)
                if (!File.Exists(Path.Combine(dizin, d))) eksik.Add(d);
            return eksik;
        }

        /// <summary>DLL'i yükler, her şeyi adla çözer. Eksik üye varsa kendiCozum listesinde false görünür.</summary>
        public static InposSdk Yukle(string dizin, bool eksikteHataVer)
        {
            if (Environment.Is64BitProcess)
                throw new SdkYuklenemedi("Uygulama 64 bit çalışıyor; İnPOS dosyaları 32 bit (x86) ister.", null);

            var eksik = EksikDosyalar(dizin);
            if (eksik.Count > 0)
                throw new SdkYuklenemedi("İnPOS dosyaları eksik: " + string.Join(", ", eksik.ToArray()) + " (" + dizin + ")", null);

            try { SetDllDirectory(dizin); } catch { /* yerel DLL arama dizini — exe dizini zaten aranır */ }

            Assembly asm;
            try { asm = Assembly.LoadFrom(Path.Combine(dizin, DotNetDll)); }
            catch (BadImageFormatException ex) { throw new SdkYuklenemedi("InposExt.Net.dll bozuk ya da uyumsuz (32 bit beklenir).", ex); }
            catch (Exception ex) { throw new SdkYuklenemedi("InposExt.Net.dll yüklenemedi: " + ex.Message, ex); }

            var sdk = new InposSdk(asm, dizin);
            sdk.Coz();
            if (eksikteHataVer && sdk.EksikUyeler().Count > 0)
                throw new SdkYuklenemedi("InposExt.Net.dll sürümü uyumsuz; eksik üyeler: " + string.Join(", ", sdk.EksikUyeler().ToArray()), null);
            return sdk;
        }

        public List<KeyValuePair<string, bool>> CozumListesi { get { return _cozum; } }

        public List<string> EksikUyeler()
        {
            var l = new List<string>();
            foreach (var kv in _cozum) if (!kv.Value) l.Add(kv.Key);
            return l;
        }

        Type T(string ad)
        {
            var t = _asm.GetType(ad, false);
            _cozum.Add(new KeyValuePair<string, bool>("tip " + ad, t != null));
            return t;
        }

        Type Nested(Type dis, string ad)
        {
            var t = dis == null ? null : dis.GetNestedType(ad, BindingFlags.Public);
            _cozum.Add(new KeyValuePair<string, bool>("tip " + (dis != null ? dis.FullName : "?") + "+" + ad, t != null));
            return t;
        }

        static Type R(Type t) { return t == null ? null : t.MakeByRefType(); }

        MethodInfo M(Type sahip, string ad, string imza, params Type[] p)
        {
            MethodInfo m = null;
            bool tamam = sahip != null && Array.TrueForAll(p, x => x != null);
            if (tamam) m = sahip.GetMethod(ad, SB, null, p, null);
            _cozum.Add(new KeyValuePair<string, bool>("metot " + (sahip != null ? sahip.Name : "?") + "." + ad + imza, m != null));
            return m;
        }

        void F(Type t, params string[] adlar)
        {
            foreach (var ad in adlar)
            {
                var fi = t == null ? null : t.GetField(ad, IB);
                _f[(t != null ? t.Name : "?") + "." + ad] = fi;
                _cozum.Add(new KeyValuePair<string, bool>("alan " + (t != null ? t.Name : "?") + "." + ad, fi != null));
            }
        }

        void Coz()
        {
            _ext = T("Inpos.InposExt");
            _tErr = T("Inpos.InposExtError");
            _tDetail = T("Inpos.InposExtErrorDetail");
            _tEcr = T("Inpos.InposEcrState");
            _tSale = T("Inpos.InposEcrSaleState");
            _tPay = T("Inpos.PaymentType");
            _tAcq = T("Inpos.Acquirer");
            _tUnit = T("Inpos.Unit");
            _tItem = T("Inpos.InposEcrSaleItem");
            _tTotals = T("Inpos.InposEcrSaleTotals");
            _tTotalsExt = T("Inpos.InposEcrSaleTotalsExt");
            _tReceipt = T("Inpos.InposSaleReceipt");
            _tPayment = T("Inpos.InposEcrPayment");
            _tOther = T("Inpos.InposEcrPaymentOther");
            _tCallback = Nested(_ext, "EcrStateChangeCallback");

            var u = typeof(uint);
            // ExtTest.cs çağrılarıyla birebir:
            _mVersion = M(_ext, "Version", "()");                                                         // InposExt.Version()
            _mInitialize = M(_ext, "Initialize", "(uint, string, string, ushort, uint)", u, typeof(string), typeof(string), typeof(ushort), u);
            _mClose = M(_ext, "Close", "()");
            _mCloseAll = M(_ext, "CloseAll", "()");
            _mLogin = M(_ext, "Login", "(uint)", u);
            _mSetCashier = M(_ext, "SetCashierName", "(uint, string)", u, typeof(string));
            _mEcrState = M(_ext, "EcrState", "(uint, out InposEcrState)", u, R(_tEcr));
            _mEcrSaleState = M(_ext, "EcrSaleState", "(uint, out InposEcrState, out InposEcrSaleState)", u, R(_tEcr), R(_tSale));
            _mSaleState = M(_ext, "SaleState", "(uint, out InposEcrSaleState, ref InposEcrSaleTotals, ref InposSaleReceipt)", u, R(_tSale), R(_tTotals), R(_tReceipt));
            _mStartSale = M(_ext, "StartSale", "(uint)", u);
            _mAddItem = M(_ext, "AddSaleItem", "(uint, ref InposEcrSaleItem, ref InposEcrSaleTotals)", u, R(_tItem), R(_tTotals));
            _mEndSale = M(_ext, "EndSale", "(PaymentType)", _tPay);
            _mAddPay2 = M(_ext, "AddPayment", "(PaymentType, ulong)", _tPay, typeof(ulong));
            _mAddPay4 = M(_ext, "AddPayment", "(PaymentType, ulong, Acquirer, Acquirer issuer=0)", _tPay, typeof(ulong), _tAcq, _tAcq);
            _mReceiptExt = M(_ext, "ReceiptData", "(uint, ref InposSaleReceipt, ref InposEcrSaleTotalsExt)", u, R(_tReceipt), R(_tTotalsExt));
            _mCancel = M(_ext, "CancelSale", "(uint)", u);
            _mSection = M(_ext, "SectionData", "(uint, ref InposEcrSaleItem)", u, R(_tItem));
            _mPaper = M(_ext, "CheckPrinterPaper", "(uint)", u);
            _mBlock = M(_ext, "BlockEcrKeys", "()");
            _mUnblock = M(_ext, "UnblockEcrKeys", "()");
            _mKeyStatus = M(_ext, "EcrKeyBlockingStatus", "(uint, ref int)", u, R(typeof(int)));
            _mSaleLimit = M(_ext, "SaleLimit", "(uint, ref ulong)", u, R(typeof(ulong)));
            _mEruCopyText = M(_ext, "PrintERUCopy", "(uint, ushort, ushort, ushort, out string, ref int)", u, typeof(ushort), typeof(ushort), typeof(ushort), R(typeof(string)), R(typeof(int)));
            _mErrDetail = M(_ext, "ErrorDetail", "()");
            _mSetCallback = M(_ext, "SetEcrStateCallback", "(EcrStateChangeCallback)", _tCallback);
            _mTotalsEq = M(_tTotalsExt, "op_Equality", "(InposEcrSaleTotalsExt, InposEcrSaleTotalsExt)", _tTotalsExt, _tTotalsExt);
            _mOtherCount = M(_tOther, "Count", "(InposEcrPaymentOther[])", _tOther != null ? _tOther.MakeArrayType() : null);

            F(_tItem, "name", "unitPrice", "multiplier", "discountRate", "discountAmount", "section", "unit");
            F(_tTotals, "totalAmount", "totalVat", "amountToPay", "cashPaymentAmount", "creditCardPaymentAmount", "itemCount");
            F(_tTotalsExt, "itemCount", "totalAmount", "totalVat", "amountToPay", "cashPaymentAmount", "creditCardPayment", "mealCardPayment", "others");
            F(_tReceipt, "receiptNo", "zNo", "eruNo", "dateTime");
            F(_tPayment, "totalAmount", "totalCount");
            F(_tOther, "type", "totalAmount", "totalCount");
        }

        // ------------------------------------------------------------------ çağrı yardımcıları

        object Cagir(MethodInfo m, object[] a)
        {
            if (m == null) throw new MissingMethodException("İnPOS SDK üyesi çözülemedi (sürüm uyumsuz).");
            try { return m.Invoke(null, a); }
            catch (TargetInvocationException ex)
            {
                // DllNotFoundException (VC++/Qt eksik), BadImageFormatException vb. → içteki hata
                if (ex.InnerException != null) throw ex.InnerException;
                throw;
            }
        }

        int E(MethodInfo m, object[] a) { return Convert.ToInt32(Cagir(m, a)); }

        object Fd(object kutu, string tip, string alan) { return _f[tip + "." + alan].GetValue(kutu); }
        void Fs(object kutu, string tip, string alan, object v) { _f[tip + "." + alan].SetValue(kutu, v); }
        ulong U64(object kutu, string tip, string alan) { return Convert.ToUInt64(Fd(kutu, tip, alan)); }
        uint U32(object kutu, string tip, string alan) { return Convert.ToUInt32(Fd(kutu, tip, alan)); }

        object Enm(Type t, int v) { return Enum.ToObject(t, v); }

        object FisKutu(FisKimligi f)
        {
            var k = Activator.CreateInstance(_tReceipt);
            Fs(k, "InposSaleReceipt", "receiptNo", f.FisNo);
            Fs(k, "InposSaleReceipt", "zNo", f.ZNo);
            Fs(k, "InposSaleReceipt", "eruNo", f.EkuNo);
            Fs(k, "InposSaleReceipt", "dateTime", f.Zaman);
            return k;
        }

        FisKimligi FisOku(object k)
        {
            return new FisKimligi
            {
                FisNo = U32(k, "InposSaleReceipt", "receiptNo"),
                ZNo = U32(k, "InposSaleReceipt", "zNo"),
                EkuNo = U32(k, "InposSaleReceipt", "eruNo"),
                Zaman = U32(k, "InposSaleReceipt", "dateTime"),
            };
        }

        KisaToplam KisaOku(object k)
        {
            return new KisaToplam
            {
                Toplam = U64(k, "InposEcrSaleTotals", "totalAmount"),
                Kdv = U64(k, "InposEcrSaleTotals", "totalVat"),
                OdenecekTutar = U64(k, "InposEcrSaleTotals", "amountToPay"),
                Nakit = U64(k, "InposEcrSaleTotals", "cashPaymentAmount"),
                Kart = U64(k, "InposEcrSaleTotals", "creditCardPaymentAmount"),
                KalemSayisi = U32(k, "InposEcrSaleTotals", "itemCount"),
            };
        }

        FisToplam ExtOku(object k)
        {
            var t = new FisToplam
            {
                Ham = k,
                KalemSayisi = U32(k, "InposEcrSaleTotalsExt", "itemCount"),
                Toplam = U64(k, "InposEcrSaleTotalsExt", "totalAmount"),
                Kdv = U64(k, "InposEcrSaleTotalsExt", "totalVat"),
                OdenecekTutar = U64(k, "InposEcrSaleTotalsExt", "amountToPay"),
                Nakit = U64(k, "InposEcrSaleTotalsExt", "cashPaymentAmount"),
            };
            var kk = Fd(k, "InposEcrSaleTotalsExt", "creditCardPayment");
            if (kk != null) { t.Kart = U64(kk, "InposEcrPayment", "totalAmount"); t.KartAdet = U32(kk, "InposEcrPayment", "totalCount"); }
            var yk = Fd(k, "InposEcrSaleTotalsExt", "mealCardPayment");
            if (yk != null) { t.Yemek = U64(yk, "InposEcrPayment", "totalAmount"); t.YemekAdet = U32(yk, "InposEcrPayment", "totalCount"); }

            // Diğer ödeme tipleri (Kredili/Açık hesap/Havale...). Demo: InposEcrPaymentOther.Count(totals.others).
            var others = Fd(k, "InposEcrSaleTotalsExt", "others") as Array;
            if (others != null && _mOtherCount != null)
            {
                uint n = Convert.ToUInt32(Cagir(_mOtherCount, new object[] { others }));
                for (int i = 0; i < n && i < others.Length; i++)
                {
                    var o = others.GetValue(i);
                    int tip = Convert.ToInt32(Fd(o, "InposEcrPaymentOther", "type"));
                    // Nakit/kart/yemek ayrı alanlarda sayıldı; çift sayımı önle.
                    if (tip == OdemeTipi.Nakit || tip == OdemeTipi.KrediKarti || tip == OdemeTipi.YemekKarti) continue;
                    t.Diger += U64(o, "InposEcrPaymentOther", "totalAmount");
                }
            }
            return t;
        }

        // ------------------------------------------------------------------ SDK işlevleri

        public string Version() { return Convert.ToString(Cagir(_mVersion, new object[0])); }

        public int Initialize(uint uygulamaNo, string seri, string ip, ushort port, uint zamanAsimiMs)
        {
            return E(_mInitialize, new object[] { uygulamaNo, seri, ip, port, zamanAsimiMs });
        }

        public void Close() { Cagir(_mClose, new object[0]); }
        public void CloseAll() { Cagir(_mCloseAll, new object[0]); }
        public int Login(uint t) { return E(_mLogin, new object[] { t }); }
        public int SetCashierName(uint t, string ad) { return E(_mSetCashier, new object[] { t, ad }); }

        public int EcrState(uint t, out int ecr)
        {
            var a = new object[] { t, Enm(_tEcr, 0) };
            int e = E(_mEcrState, a);
            ecr = Convert.ToInt32(a[1]);
            return e;
        }

        public int EcrSaleState(uint t, out int ecr, out int satis)
        {
            var a = new object[] { t, Enm(_tEcr, 0), Enm(_tSale, 0) };
            int e = E(_mEcrSaleState, a);
            ecr = Convert.ToInt32(a[1]);
            satis = Convert.ToInt32(a[2]);
            return e;
        }

        /// <summary>SaleState: satış durumu + o anki fişNo/zNo (demo internalCheckSaleStatus).</summary>
        public int SaleState(uint t, out int satis, out KisaToplam toplam, ref FisKimligi fis)
        {
            var a = new object[] { t, Enm(_tSale, 0), Activator.CreateInstance(_tTotals), FisKutu(fis) };
            int e = E(_mSaleState, a);
            satis = Convert.ToInt32(a[1]);
            toplam = KisaOku(a[2]);
            if (e == Hata.Yok) fis = FisOku(a[3]);
            return e;
        }

        public int StartSale(uint t) { return E(_mStartSale, new object[] { t }); }

        public int AddSaleItem(uint t, string ad, ulong birimFiyat, uint carpan, ulong indirimTutari, byte kisim, out KisaToplam toplam)
        {
            var item = Activator.CreateInstance(_tItem);
            Fs(item, "InposEcrSaleItem", "name", ad);
            Fs(item, "InposEcrSaleItem", "unitPrice", birimFiyat);
            Fs(item, "InposEcrSaleItem", "multiplier", carpan);
            Fs(item, "InposEcrSaleItem", "discountRate", 0);            // oran 0 → discountAmount kullanılır
            Fs(item, "InposEcrSaleItem", "discountAmount", indirimTutari);
            Fs(item, "InposEcrSaleItem", "section", kisim);
            Fs(item, "InposEcrSaleItem", "unit", Enm(_tUnit, 0));       // Unit.Quantity (adet)
            var a = new object[] { t, item, Activator.CreateInstance(_tTotals) };
            int e = E(_mAddItem, a);
            toplam = KisaOku(a[2]);
            return e;
        }

        public int EndSale(int odemeTipi) { return E(_mEndSale, new object[] { Enm(_tPay, odemeTipi) }); }

        public int AddPayment(int odemeTipi, ulong tutar)
        {
            return E(_mAddPay2, new object[] { Enm(_tPay, odemeTipi), tutar });
        }

        /// <summary>Kuruluş (acquirer) belirterek ödeme — demo AddPayment(type, amount, acquirer); issuer varsayılan 0.</summary>
        public int AddPayment(int odemeTipi, ulong tutar, int kurulus)
        {
            return E(_mAddPay4, new object[] { Enm(_tPay, odemeTipi), tutar, Enm(_tAcq, kurulus), Enm(_tAcq, 0) });
        }

        /// <summary>ReceiptData (ext): fiş verisi + ödeme dökümü. fis ref: cihaz eruNo/dateTime doldurabilir.</summary>
        public int ReceiptData(uint t, ref FisKimligi fis, out FisToplam toplam)
        {
            var a = new object[] { t, FisKutu(fis), Activator.CreateInstance(_tTotalsExt) };
            int e = E(_mReceiptExt, a);
            toplam = ExtOku(a[2]);
            if (e == Hata.Yok)
            {
                var yeni = FisOku(a[1]);
                if (yeni.Var) fis = yeni;
            }
            return e;
        }

        /// <summary>Vendor CompareTotals: first == second (InposEcrSaleTotalsExt.op_Equality).</summary>
        public bool ToplamlarEsit(FisToplam a, FisToplam b)
        {
            if (a == null || b == null || a.Ham == null || b.Ham == null) return false;
            return (bool)Cagir(_mTotalsEq, new object[] { a.Ham, b.Ham });
        }

        public int CancelSale(uint t) { return E(_mCancel, new object[] { t }); }

        /// <summary>SectionData: kısım adı + KDV (demo: item.multiplier = KDV oranı).</summary>
        public int SectionData(uint t, byte kisim, out string ad, out uint kdv)
        {
            var item = Activator.CreateInstance(_tItem);
            Fs(item, "InposEcrSaleItem", "name", "");
            Fs(item, "InposEcrSaleItem", "section", kisim);
            var a = new object[] { t, item };
            int e = E(_mSection, a);
            ad = Convert.ToString(Fd(a[1], "InposEcrSaleItem", "name"));
            kdv = Convert.ToUInt32(Fd(a[1], "InposEcrSaleItem", "multiplier"));
            return e;
        }

        public int CheckPrinterPaper(uint t) { return E(_mPaper, new object[] { t }); }
        public int BlockEcrKeys() { return E(_mBlock, new object[0]); }
        public int UnblockEcrKeys() { return E(_mUnblock, new object[0]); }

        public int EcrKeyBlockingStatus(uint t, out int durum)
        {
            var a = new object[] { t, 0 };
            int e = E(_mKeyStatus, a);
            durum = Convert.ToInt32(a[1]);
            return e;
        }

        public int SaleLimit(uint t, out ulong limit)
        {
            var a = new object[] { t, 0UL };
            int e = E(_mSaleLimit, a);
            limit = Convert.ToUInt64(a[1]);
            return e;
        }

        /// <summary>EKÜ fiş kopyası METİN olarak (yazdırmaz) — demo checkSaleEnd: PrintERUCopy(timeout, 1, z, fis, out buffer, ref size).</summary>
        public int EkuKopyaMetni(uint t, ushort ekuNo, ushort zNo, ushort fisNo, out string metin)
        {
            var a = new object[] { t, ekuNo, zNo, fisNo, null, 4 * 1024 };
            int e = E(_mEruCopyText, a);
            metin = a[4] as string;
            return e;
        }

        public int ErrorDetail() { return E(_mErrDetail, new object[0]); }

        public string ErrorDetailAd()
        {
            try
            {
                int d = ErrorDetail();
                if (d == 0) return "";
                return _tDetail != null ? Enum.GetName(_tDetail, d) ?? d.ToString() : d.ToString();
            }
            catch { return ""; }
        }

        /// <summary>Durum değişim geri çağrısı (yerel iş parçacığından çağrılır; yalnız değişken günceller).</summary>
        public void DurumGeriCagirmasiKur(Action<int, int> hedef)
        {
            if (_tCallback == null || _mSetCallback == null) return;
            var tasiyici = new GeriCagirmaTasiyici(hedef);
            var mi = typeof(GeriCagirmaTasiyici).GetMethod("Cagir");
            _geriCagirmaTutucu = Delegate.CreateDelegate(_tCallback, tasiyici, mi);
            Cagir(_mSetCallback, new object[] { _geriCagirmaTutucu });
        }

        public sealed class GeriCagirmaTasiyici
        {
            readonly Action<int, int> _h;
            public GeriCagirmaTasiyici(Action<int, int> h) { _h = h; }
            public void Cagir(int ecrState, int saleState) { try { _h(ecrState, saleState); } catch { } }
        }

        /// <summary>Yükleme hatasını kullanıcıya gösterilecek Türkçe mesaja çevirir.</summary>
        public static string YuklemeHatasiMesaji(Exception ex)
        {
            if (ex is SdkYuklenemedi) return ex.Message;
            if (ex is DllNotFoundException)
                return "İnPOS dosyaları eksik / 32 bit Visual C++ paketleri kurulu değil (inposext.dll yüklenemedi: VC++ 2010/2012/2013/2015-2022 x86 kurun). " + ex.Message;
            if (ex is BadImageFormatException)
                return "İnPOS dosyaları 32 bit değil ya da bozuk (BadImageFormat). " + ex.Message;
            if (ex is EntryPointNotFoundException || ex is MissingMethodException || ex is TypeLoadException)
                return "İnPOS dosya sürümleri uyumsuz (inposext.dll / InposExt.Net.dll). " + ex.Message;
            if (ex is FileNotFoundException || ex is FileLoadException)
                return "İnPOS dosyaları eksik. " + ex.Message;
            return "İnPOS SDK hatası: " + ex.GetType().Name + ": " + ex.Message;
        }

        /// <summary>SDK'nın kalıcı olarak kullanılamaz olduğunu gösteren istisna mı?</summary>
        public static bool KaliciMi(Exception ex)
        {
            return ex is DllNotFoundException || ex is BadImageFormatException || ex is EntryPointNotFoundException
                || ex is MissingMethodException || ex is TypeLoadException || ex is FileNotFoundException
                || ex is FileLoadException || ex is SdkYuklenemedi;
        }
    }
}
