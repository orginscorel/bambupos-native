// İŞ DEFTERİ (<data-dir>\defter.json) — yeniden başlatmaya dayanıklı.
// Kural: bir iş (id ya da idempotency_key) defterde varsa cihazda ASLA tekrar çalıştırılmaz.
// Durumlar:
//   basladi   → cihaza dokunuldu, sonuç yok (çökme/kapanma → açılışta belirsiz sayılır)
//   sonuc     → sonuç hazır, ack sunucuya henüz ulaşmadı (her turda tekrar denenir)
//   bitti     → ack ulaştı (başarılı/başarısız kesin)
//   belirsiz  → kanıt yok; ack (destekleniyorsa) gönderildi; cihazdan kanıt aranır (izleme)
//   kapandi   → izleme süresi doldu / elle mutabakat

using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace BamBumPos.Connect
{
    public sealed class DefterKaydi
    {
        public long Id { get; set; }
        public string Anahtar { get; set; }          // idempotency_key
        public string Komut { get; set; }            // sale | cancel | ...
        public string Durum { get; set; }
        public string Sonuc { get; set; }            // basarili | basarisiz | belirsiz
        public string Mesaj { get; set; }
        public long FisNo { get; set; }
        public long ZNo { get; set; }
        public long EkuNo { get; set; }
        public long Beklenen { get; set; }           // beklenen fiş toplamı (kuruş)
        public long KalemSayisi { get; set; }
        public bool AckGonderildi { get; set; }
        public Dictionary<string, object> AckGovdesi { get; set; }
        public string Olusma { get; set; }           // ISO UTC
        public string Guncelleme { get; set; }
        public long SatisSirasi { get; set; }        // bu ajanın başlattığı satışların sırası (fiş no tekrar kullanımı kontrolü)
    }

    internal sealed class Defter
    {
        readonly string _yol;
        readonly object _k = new object();
        List<DefterKaydi> _kayitlar = new List<DefterKaydi>();

        public Defter(string veriDizini)
        {
            _yol = Path.Combine(veriDizini, "defter.json");
            try
            {
                if (File.Exists(_yol))
                    _kayitlar = Js.Oku<List<DefterKaydi>>(File.ReadAllText(_yol)) ?? new List<DefterKaydi>();
            }
            catch (Exception ex)
            {
                // Bozuk defter: yedekle, boş başla (çalışan işler yine claimed kalır → sunucuda PENDING).
                Gunluk.Hata("defter okunamadı, yedeklendi", ex);
                try { File.Copy(_yol, _yol + ".bozuk-" + DateTime.UtcNow.ToString("yyyyMMddHHmmss"), true); } catch { }
            }
        }

        static string Simdi() { return DateTime.UtcNow.ToString("o"); }

        void Kaydet()
        {
            // 30 günden eski, kapanmış kayıtlar budanır.
            var sinir = DateTime.UtcNow.AddDays(-30);
            _kayitlar = _kayitlar.Where(k =>
            {
                DateTime t;
                if (k.Durum != "bitti" && k.Durum != "kapandi") return true;
                return !DateTime.TryParse(k.Guncelleme, null, System.Globalization.DateTimeStyles.RoundtripKind, out t) || t > sinir;
            }).ToList();
            Js.DosyayaYaz(_yol, Js.Yaz(_kayitlar));
        }

        public DefterKaydi Bul(long id, string anahtar)
        {
            lock (_k)
            {
                var k = _kayitlar.FirstOrDefault(x => x.Id == id);
                if (k == null && !string.IsNullOrEmpty(anahtar))
                    k = _kayitlar.FirstOrDefault(x => x.Anahtar == anahtar);
                return k;
            }
        }

        public DefterKaydi AnahtarlaBul(string anahtar)
        {
            lock (_k) return string.IsNullOrEmpty(anahtar) ? null : _kayitlar.LastOrDefault(x => x.Anahtar == anahtar);
        }

        public DefterKaydi Baslat(long id, string anahtar, string komut)
        {
            lock (_k)
            {
                var k = new DefterKaydi { Id = id, Anahtar = anahtar, Komut = komut, Durum = "basladi", Olusma = Simdi(), Guncelleme = Simdi() };
                _kayitlar.Add(k);
                Kaydet();
                return k;
            }
        }

        public void Guncelle(DefterKaydi k, Action<DefterKaydi> a)
        {
            lock (_k)
            {
                a(k);
                k.Guncelleme = Simdi();
                Kaydet();
            }
        }

        /// <summary>Defterdeki en son bilinen EKÜ no (yoksa 0).</summary>
        public long SonEkuNo()
        {
            lock (_k) return _kayitlar.Where(x => x.EkuNo > 0).OrderByDescending(x => x.Id).Select(x => x.EkuNo).FirstOrDefault();
        }

        public long SonSatisSirasi()
        {
            lock (_k) return _kayitlar.Count == 0 ? 0 : _kayitlar.Max(x => x.SatisSirasi);
        }

        public List<DefterKaydi> Durumda(params string[] durumlar)
        {
            lock (_k) return _kayitlar.Where(x => durumlar.Contains(x.Durum)).ToList();
        }

        /// <summary>Son N iş kimliği — heartbeat'le bildirilir; sunucu teslimi kaybolmuş işi yeniden kuyruğa alır.</summary>
        public long[] SonIdler(int n)
        {
            lock (_k) return _kayitlar.Select(x => x.Id).Where(x => x > 0).Distinct().OrderByDescending(x => x).Take(n).ToArray();
        }

        public List<DefterKaydi> AckBekleyenler()
        {
            lock (_k) return _kayitlar.Where(x => !x.AckGonderildi && x.AckGovdesi != null && x.Durum != "kapandi").ToList();
        }
    }
}
