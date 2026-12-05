// JSON yardımcıları — NuGet yok: System.Web.Extensions (JavaScriptSerializer).
// Ayrıştırılan nesneler Dictionary<string, object> / object[] / ArrayList; sayılar int/long/decimal.

using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace BamBumPos.Connect
{
    internal static class Js
    {
        static JavaScriptSerializer Yeni()
        {
            return new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024, RecursionLimit = 64 };
        }

        public static string Yaz(object o) { return Yeni().Serialize(o); }

        public static object Oku(string s)
        {
            if (string.IsNullOrWhiteSpace(s)) return null;
            return Yeni().DeserializeObject(s);
        }

        public static T Oku<T>(string s) { return Yeni().Deserialize<T>(s); }

        public static Dictionary<string, object> Sozluk(object o)
        {
            var d = o as Dictionary<string, object>;
            if (d != null) return d;
            var id = o as IDictionary;
            if (id == null) return null;
            var r = new Dictionary<string, object>();
            foreach (DictionaryEntry e in id) r[Convert.ToString(e.Key, CultureInfo.InvariantCulture)] = e.Value;
            return r;
        }

        public static List<object> Liste(object o)
        {
            if (o == null || o is string) return new List<object>();
            var en = o as IEnumerable;
            if (en == null || o is IDictionary) return new List<object>();
            var l = new List<object>();
            foreach (var x in en) l.Add(x);
            return l;
        }

        public static object Al(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) ? v : null;
        }

        public static string Str(object o)
        {
            if (o == null) return null;
            return Convert.ToString(o, CultureInfo.InvariantCulture);
        }

        public static long? Long(object o)
        {
            if (o == null) return null;
            if (o is bool) return null;
            try
            {
                if (o is string)
                {
                    long l;
                    if (long.TryParse((string)o, NumberStyles.Integer, CultureInfo.InvariantCulture, out l)) return l;
                    decimal dd;
                    if (decimal.TryParse((string)o, NumberStyles.Number, CultureInfo.InvariantCulture, out dd)) return (long)Math.Round(dd);
                    return null;
                }
                return Convert.ToInt64(o, CultureInfo.InvariantCulture);
            }
            catch { return null; }
        }

        public static bool Bool(object o)
        {
            if (o is bool) return (bool)o;
            var l = Long(o);
            if (l.HasValue) return l.Value != 0;
            var s = Str(o);
            return s != null && (s.Equals("true", StringComparison.OrdinalIgnoreCase));
        }

        /// <summary>Atomik dosya yazımı: geçici dosya + değiştir (yarım dosya okunmaz).</summary>
        public static void DosyayaYaz(string yol, string icerik)
        {
            var tmp = yol + ".tmp";
            File.WriteAllText(tmp, icerik, new UTF8Encoding(false));
            if (File.Exists(yol))
            {
                try { File.Replace(tmp, yol, null); return; }
                catch (IOException) { /* okuyucu açıkken Replace başarısız olabilir → sil + taşı */ }
                catch (UnauthorizedAccessException) { }
                try { File.Delete(yol); } catch { }
            }
            File.Move(tmp, yol);
        }
    }
}
