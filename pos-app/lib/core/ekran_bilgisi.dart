// MÜŞTERİ EKRANI MONİTÖR BİLGİSİ + EN-BOY TELAFİSİ (2026-12-22, Cofil).
//
// Saha sorunu: 28,7 × 16,5 cm (≈16:9) müşteri monitörünü Windows 1024×768 (4:3)
// modunda sürüyordu; panel görüntüyü yatayda ~%30 gerdiği için her şey yayvan,
// logo/video basık görünüyordu. Bu dosya platformdan bağımsız hesapları tutar:
//   • EDID çözümü (fiziksel boyut cm/mm, yerel çözünürlük, monitör adı),
//   • ayar + algılanan monitörden fiziksel en-boy oranı,
//   • pencere ile fiziksel oran %3'ten fazla farklıysa mantıksal tuval boyutu
//     (içerik bu tuvalde çizilir, pencereye x/y farklı ölçekle yayılır).
// Windows'a özgü okuma/değiştirme core/monitor_windows.dart'ta.
import 'dart:ui' show Size;

/// EDID'den çıkan bilgi (yalnız ilk 128 baytlık temel blok).
class EdidBilgisi {
  const EdidBilgisi({this.mmW = 0, this.mmH = 0, this.yerelW = 0, this.yerelH = 0, this.ad = ''});
  final int mmW;
  final int mmH;
  final int yerelW;
  final int yerelH;
  final String ad;
}

/// EDID temel bloğunu çözer; geçersizse null.
/// Fiziksel boyut: ilk ayrıntılı zamanlamadaki mm (daha hassas) makulse o, yoksa bayt 21-22 (cm).
EdidBilgisi? edidCoz(List<int> b) {
  if (b.length < 128) return null;
  const baslik = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00];
  for (var i = 0; i < 8; i++) {
    if (b[i] != baslik[i]) return null;
  }
  final cmW = b[21], cmH = b[22];
  var mmW = 0, mmH = 0, yW = 0, yH = 0;
  var ad = '';
  for (final i in const [54, 72, 90, 108]) {
    final saat = b[i] | (b[i + 1] << 8);
    if (saat != 0) {
      if (yW == 0) {
        yW = b[i + 2] | ((b[i + 4] & 0xF0) << 4);
        yH = b[i + 5] | ((b[i + 7] & 0xF0) << 4);
        mmW = b[i + 12] | ((b[i + 14] & 0xF0) << 4);
        mmH = b[i + 13] | ((b[i + 14] & 0x0F) << 8);
      }
    } else if (b[i + 3] == 0xFC) {
      final s = StringBuffer();
      for (var j = i + 5; j < i + 18; j++) {
        if (b[j] == 0x0A || b[j] == 0) break;
        s.writeCharCode(b[j]);
      }
      ad = s.toString().trim();
    }
  }
  // Ayrıntılı zamanlamadaki mm bazen yalnız oran taşır (16×9 mm gibi) → en az 5 cm olmalı,
  // cm alanıyla da kabaca (±%15) uyuşmalı; değilse cm × 10 kullanılır.
  final cmGecerli = cmW > 0 && cmH > 0;
  final mmGecerli = mmW >= 50 && mmH >= 50 &&
      (!cmGecerli || ((mmW / (cmW * 10)) - 1).abs() < .15 && ((mmH / (cmH * 10)) - 1).abs() < .15);
  if (!mmGecerli) {
    mmW = cmGecerli ? cmW * 10 : 0;
    mmH = cmGecerli ? cmH * 10 : 0;
  }
  return EdidBilgisi(mmW: mmW, mmH: mmH, yerelW: yW, yerelH: yH, ad: ad);
}

/// Müşteri ekranı monitörünün algılanan bilgisi (sunucuya da bu biçimde bildirilir).
class EkranBilgisi {
  const EkranBilgisi({
    required this.pxW,
    required this.pxH,
    this.mmW = 0,
    this.mmH = 0,
    this.yerelW = 0,
    this.yerelH = 0,
    this.dpiOlcek = 1,
    this.kaynak = '',
    this.ad = '',
    this.cihaz = '',
    this.modlar = const [],
  });

  /// Windows'un şu an sürdüğü çözünürlük (piksel).
  final int pxW;
  final int pxH;

  /// Fiziksel görüntü alanı (mm); 0 = bilinmiyor.
  final int mmW;
  final int mmH;

  /// Monitörün yerel (tercih edilen) çözünürlüğü; 0 = bilinmiyor.
  final int yerelW;
  final int yerelH;
  final double dpiOlcek;

  /// 'edid' | 'gdi' | ''
  final String kaynak;
  final String ad;

  /// Windows aygıt adı (\\.\DISPLAY2) — yalnız yerelde, sunucuya gitmez.
  final String cihaz;

  /// Desteklenen modlar (genişlik, yükseklik) — yalnız yerelde.
  final List<(int, int)> modlar;

  double? get fizikselOran => mmW > 0 && mmH > 0 ? mmW / mmH : null;
  double get pikselOran => pxH == 0 ? 0 : pxW / pxH;

  /// Piksel oranı fiziksel orandan %3'ten fazla sapıyor mu (panel görüntüyü geriyor).
  bool get oranBozuk {
    final f = fizikselOran;
    return f != null && pxH > 0 && (pikselOran / f - 1).abs() > enBoyEsigi;
  }

  /// Yerel çözünürlük biliniyor ve şu ankinden farklı mı.
  bool get yerelFarkli => yerelW > 0 && yerelH > 0 && (yerelW != pxW || yerelH != pxH);

  String get cozunurluk => '$pxW×$pxH';
  String get yerel => yerelW > 0 ? '$yerelW×$yerelH' : '';

  /// "28,7 × 16,5 cm"
  String get boyutMetni => mmW > 0 ? '${_cm(mmW)} × ${_cm(mmH)} cm' : '';
  static String _cm(int mm) => (mm / 10).toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '');

  Map<String, dynamic> sunucuJson() => {
        'px_w': pxW,
        'px_h': pxH,
        'fiziksel_mm_w': mmW,
        'fiziksel_mm_h': mmH,
        'yerel_w': yerelW,
        'yerel_h': yerelH,
        'dpi_olcek': double.parse(dpiOlcek.toStringAsFixed(2)),
        'kaynak': kaynak,
        'ad': ad,
      };

  @override
  bool operator ==(Object other) =>
      other is EkranBilgisi && other.pxW == pxW && other.pxH == pxH && other.mmW == mmW && other.mmH == mmH && other.yerelW == yerelW && other.yerelH == yerelH && other.dpiOlcek == dpiOlcek && other.cihaz == cihaz;

  @override
  int get hashCode => Object.hash(pxW, pxH, mmW, mmH, yerelW, yerelH, dpiOlcek, cihaz);
}

/// Oran sapması bu eşiği aşınca telafi edilir (%3).
const enBoyEsigi = .03;

/// İşletme ayarı (İşletme yönetimi › Müşteri ekranı › Ekran en-boy oranı) + algılanan
/// monitörden fiziksel oran. 'otomatik' (varsayılan) → algılanan; algı yoksa null (telafi yok).
double? ayardanOran(Map? ayar, EkranBilgisi? m) {
  final e = '${ayar?['en_boy'] ?? 'otomatik'}';
  switch (e) {
    case '16:9':
      return 16 / 9;
    case '16:10':
      return 1.6;
    case '4:3':
      return 4 / 3;
    case 'elle':
      final cm = ayar?['en_boy_cm'];
      if (cm is Map) {
        final w = double.tryParse('${cm['w']}') ?? 0, h = double.tryParse('${cm['h']}') ?? 0;
        if (w > 0 && h > 0) return w / h;
      }
      return m?.fizikselOran;
    default:
      return m?.fizikselOran;
  }
}

/// EN-BOY TELAFİSİ: pencere [pencere] boyutunda ama monitör fiziksel olarak [oran]
/// en-boyunda ise içeriğin çizileceği mantıksal tuval (yükseklik korunur, genişlik
/// = yükseklik × oran). Fark %3'ten azsa / oran yoksa null (olduğu gibi çizilir).
/// Tuval pencereye x'te pencere.width/tuval.width, y'de 1 ölçekle yayılır; panel gerdiğinde
/// daireler yine daire görünür.
Size? enBoyTuvali(Size pencere, double? oran) {
  if (oran == null || !oran.isFinite || oran < .25 || oran > 6 || pencere.width <= 0 || pencere.height <= 0) return null;
  final a = pencere.width / pencere.height;
  if ((a / oran - 1).abs() <= enBoyEsigi) return null;
  return Size(pencere.height * oran, pencere.height);
}
