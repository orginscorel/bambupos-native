// Sunucudan gelen mali iş (fiscal_jobs satırı) + sonuç modeli.
// payload (FiscalPaymentManager::kuyrukla):
//   { payment_type_code:int, amount_minor:int, tip_minor:int,
//     items:[{name, qty, unit_price_minor, vat_rate(800=%8), section|null, line_total_minor}],
//     vat:{vat_total_minor},
//     (isteğe bağlı, ileriye uyumlu) payments:[{payment_type_code, amount_minor, acquirer?}], acquirer?, cashier_name? }
// cancel payload: { target_key: <satış işinin idempotency_key'i> }

using System;
using System.Collections.Generic;

namespace BamBumPos.Connect
{
    internal sealed class IsKalemi
    {
        public string Ad;
        public long Adet;
        public long BirimFiyat;        // kuruş (birim + seçenekler)
        public long KdvOrani;          // 800 = %8
        public int? Kisim;
        public long? SatirToplami;     // indirim sonrası satır toplamı
    }

    internal sealed class IsOdemesi
    {
        public int Tip;                // İnPOS PaymentType
        public long Tutar;             // kuruş
        public int? Kurulus;           // Acquirer (ör. yemek kartı firması)
    }

    internal sealed class MaliIs
    {
        public long Id;
        public string Uuid;
        public string Anahtar;         // idempotency_key
        public string Komut;           // sale | cancel | x_report | z_report
        public long? TerminalId;
        public long? Tutar;            // amount_minor
        public string OdemeYontemi;    // payment_type (BamBumPOS yöntemi)
        public Dictionary<string, object> Payload;

        public static MaliIs Coz(Dictionary<string, object> d)
        {
            var p = Js.Sozluk(Js.Al(d, "payload"));
            return new MaliIs
            {
                Id = Js.Long(Js.Al(d, "id")) ?? 0,
                Uuid = Js.Str(Js.Al(d, "uuid")),
                Anahtar = Js.Str(Js.Al(d, "idempotency_key")),
                Komut = (Js.Str(Js.Al(d, "command")) ?? "sale").Trim().ToLowerInvariant(),
                TerminalId = Js.Long(Js.Al(d, "terminal_id")),
                Tutar = Js.Long(Js.Al(d, "amount_minor")),
                OdemeYontemi = Js.Str(Js.Al(d, "payment_type")),
                Payload = p ?? new Dictionary<string, object>(),
            };
        }

        public List<IsKalemi> Kalemler()
        {
            var l = new List<IsKalemi>();
            foreach (var o in Js.Liste(Js.Al(Payload, "items")))
            {
                var d = Js.Sozluk(o);
                if (d == null) continue;
                var s = Js.Long(Js.Al(d, "section"));
                l.Add(new IsKalemi
                {
                    Ad = Js.Str(Js.Al(d, "name")) ?? "",
                    Adet = Js.Long(Js.Al(d, "qty")) ?? 1,
                    BirimFiyat = Js.Long(Js.Al(d, "unit_price_minor")) ?? 0,
                    KdvOrani = Js.Long(Js.Al(d, "vat_rate")) ?? 0,
                    Kisim = s.HasValue ? (int?)s.Value : null,
                    SatirToplami = Js.Long(Js.Al(d, "line_total_minor")),
                });
            }
            return l;
        }

        /// <summary>Ödemeler: payload.payments varsa o; yoksa tek ödeme (payment_type_code + amount_minor).</summary>
        public List<IsOdemesi> Odemeler()
        {
            var l = new List<IsOdemesi>();
            foreach (var o in Js.Liste(Js.Al(Payload, "payments")))
            {
                var d = Js.Sozluk(o);
                if (d == null) continue;
                var tip = Js.Long(Js.Al(d, "payment_type_code"));
                var tutar = Js.Long(Js.Al(d, "amount_minor"));
                if (!tip.HasValue || !tutar.HasValue) continue;
                var k = Js.Long(Js.Al(d, "acquirer"));
                l.Add(new IsOdemesi { Tip = (int)tip.Value, Tutar = tutar.Value, Kurulus = k.HasValue ? (int?)k.Value : null });
            }
            if (l.Count > 0) return l;

            var t = Js.Long(Js.Al(Payload, "payment_type_code"));
            var a = Js.Long(Js.Al(Payload, "amount_minor")) ?? Tutar;
            if (t.HasValue && a.HasValue)
            {
                var k = Js.Long(Js.Al(Payload, "acquirer"));
                l.Add(new IsOdemesi { Tip = (int)t.Value, Tutar = a.Value, Kurulus = k.HasValue ? (int?)k.Value : null });
            }
            return l;
        }

        public string KasiyerNotu()
        {
            return Js.Str(Js.Al(Payload, "cashier_name")) ?? Js.Str(Js.Al(Payload, "receipt_note"));
        }

        public string HedefAnahtar() { return Js.Str(Js.Al(Payload, "target_key")); }
    }

    internal enum SonucTuru { Basarili, Basarisiz, Belirsiz }

    internal sealed class IsSonucu
    {
        public SonucTuru Tur;
        public string Mesaj;
        public Dictionary<string, object> Sonuc = new Dictionary<string, object>();
        public FisKimligi Fis;

        public static IsSonucu Basarisiz(string m) { return new IsSonucu { Tur = SonucTuru.Basarisiz, Mesaj = m }; }
        public static IsSonucu Belirsiz(string m) { return new IsSonucu { Tur = SonucTuru.Belirsiz, Mesaj = m }; }

        public string TurAdi
        {
            get { return Tur == SonucTuru.Basarili ? "basarili" : Tur == SonucTuru.Basarisiz ? "basarisiz" : "belirsiz"; }
        }
    }
}
