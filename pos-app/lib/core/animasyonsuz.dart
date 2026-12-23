// TÜM ANİMASYONLAR KAPALI (2026-12-23, Cofil: "zayıf Windows kasasında seçenek
// penceresi, seçenek dokunuşu ve klavye açılışı hâlâ gecikmeli; efektsiz, takır takır olsun").
//
// Kişi menüsü › Akıcılık › "Tüm animasyonlar kapalı". Açıkken uygulamanın TAMAMINDA:
//   • sayfa / pencere / alt pencere geçişleri anında (süre 0, karartma bir karede);
//   • dokunma dalgası ve basılı vurgu yok (Dokun → çıplak dokunma; düğmelerde saydam);
//   • örtük animasyonlar (Hareket.sure) 0 ms, programatik kaydırma jumpTo;
//   • yazı alanı imleci yanıp sönmez, etiket sabit üstte;
//   • süs döngüleri (karşılama sahnesi, nabız) durağan.
// Fiziksel kaydırma (sürükle/fırlat) AYNEN kalır; zorunlu göstergeler (yükleniyor) döner.
//
// Kaynak sırası: cihazdaki elle seçim > işletme ayarı (oturum yanıtı ayarlar.animasyonsuz,
// konsol › Cihaz ayarları › Akıcılık) > kapalı. Sunucu değeri cihazda önbelleklenir:
// açılışta ilk kare doğru modla çizilir.
//
// MÜŞTERİ EKRANI ASLA ETKİLENMEZ: ayrı süreç/engine'de çalışır ve [kur] orada hiç
// çağrılmaz; ayrıca müşteri ekranı ağacında [AnimasyonsuzKapsami] yoktur — bileşenler
// bayrağı bu kapsamdan okur (Animasyonsuz.of → false).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class Animasyonsuz {
  /// Cihazdaki elle seçim: 'acik' | 'kapali' (yoksa işletme ayarı geçerli).
  static const elleAnahtari = 'animasyonsuz_elle';

  /// Son işletme ayarı (önbellek: ilk kare doğru modla çizilsin).
  static const sunucuAnahtari = 'animasyonsuz_sunucu';

  /// Etkin değer (uygulama kökü dinler).
  static final etkin = ValueNotifier<bool>(false);

  static bool? _elle;
  static bool _sunucu = false;

  /// Bağlamsız yardımcılar (Hareket.sure, rota süreleri) için.
  static bool get acik => etkin.value;

  /// Elle seçim (null = işletme ayarını izler).
  static bool? get elle => _elle;

  /// İşletmenin uzaktan verdiği değer.
  static bool get sunucu => _sunucu;

  /// Yalnız ana uygulamada, runApp'ten önce (müşteri ekranı süreci ÇAĞIRMAZ).
  static Future<void> kur() async {
    try {
      final p = await SharedPreferences.getInstance();
      final e = p.getString(elleAnahtari);
      _elle = e == 'acik' ? true : (e == 'kapali' ? false : null);
      _sunucu = p.getBool(sunucuAnahtari) ?? false;
    } catch (_) {}
    _uygula();
  }

  /// Akıcılık penceresi: true/false elle, null = işletme ayarına dön.
  static Future<void> elleAyarla(bool? v) async {
    _elle = v;
    _uygula();
    try {
      final p = await SharedPreferences.getInstance();
      v == null ? await p.remove(elleAnahtari) : await p.setString(elleAnahtari, v ? 'acik' : 'kapali');
    } catch (_) {}
  }

  /// Oturum yanıtı (ayarlar.animasyonsuz). Anahtar yoksa (eski sunucu) değişmez.
  static void sunucudan(Object? v) {
    if (v == null) return;
    final b = v == true || v == 1 || v == '1' || v == 'true';
    if (b == _sunucu) return;
    _sunucu = b;
    _uygula();
    SharedPreferences.getInstance().then((p) => p.setBool(sunucuAnahtari, b)).ignore();
  }

  static void _uygula() {
    final a = _elle ?? _sunucu;
    // İmleç yanıp sönmez, sabit görünür (her yanıp sönme bir kare demek).
    EditableText.debugDeterministicCursor = a;
    etkin.value = a;
  }

  /// Testler: doğrudan aç/kapa (kalıcı yazmaz).
  @visibleForTesting
  static void testIcin({bool? elle, bool sunucu = false}) {
    _elle = elle;
    _sunucu = sunucu;
    _uygula();
  }

  /// Bu ağaçta animasyonsuz mod etkin mi (kapsam yoksa — müşteri ekranı — hep false).
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AnimasyonsuzKapsami>()?.acik ?? false;

  /// Temayı animasyonsuz moda uyarlar: dalga/vurgu yok, düğme geçişi 0, etiket sabit.
  static ThemeData temaUyarla(ThemeData t) {
    const saydam = Colors.transparent;
    final ek = ButtonStyle(
      overlayColor: const WidgetStatePropertyAll<Color>(saydam),
      splashFactory: NoSplash.splashFactory,
      animationDuration: Duration.zero,
    );
    ButtonStyle birlestir(ButtonStyle? s) => s == null ? ek : ek.merge(s);
    return t.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: saydam,
      hoverColor: saydam,
      splashColor: saydam,
      focusColor: saydam,
      filledButtonTheme: FilledButtonThemeData(style: birlestir(t.filledButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: birlestir(t.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: birlestir(t.textButtonTheme.style)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: birlestir(t.elevatedButtonTheme.style)),
      iconButtonTheme: IconButtonThemeData(style: birlestir(t.iconButtonTheme.style)),
      // Yüzen etiket animasyonu yok: etiket hep üstte.
      inputDecorationTheme: t.inputDecorationTheme.copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
    );
  }
}

/// Uygulama kökü (MaterialApp.builder): animasyonsuz bayrağını ağaca verir ve
/// MediaQuery.disableAnimations'ı açar (Hareket.kapali okuyan her geçiş anında).
class AnimasyonsuzKapsami extends InheritedWidget {
  const AnimasyonsuzKapsami({super.key, required this.acik, required super.child});
  final bool acik;

  /// [acik] ise MediaQuery'de animasyonları kapatıp kapsamla sarar. Ağaç yapısı
  /// açık/kapalı AYNI (çalışırken değişince açık ekranlar korunur).
  static Widget sar(BuildContext context, {required bool acik, bool hafif = false, required Widget child}) {
    final mq = MediaQuery.of(context);
    final kapat = acik || hafif || mq.disableAnimations;
    return MediaQuery(
      data: kapat == mq.disableAnimations ? mq : mq.copyWith(disableAnimations: kapat),
      child: AnimasyonsuzKapsami(acik: acik, child: child),
    );
  }

  @override
  bool updateShouldNotify(AnimasyonsuzKapsami eski) => eski.acik != acik;
}
