// BamBumPOS Windows Legacy — Flutter 3.19 / Dart 3.3 UYUMLULUK KATMANI.
//
// Ana uygulama (pos-app/) güncel Flutter ile yazılır. Bu dosya, kaynak kodu
// DEĞİŞTİRMEDEN Flutter 3.19'da derlenebilmesi için eksik API'leri birebir
// aynı adla sağlar. `scripts/hazirla.py` her .dart dosyasına bu dosyanın
// import'unu ekler.
//
// Kural: burada yalnız 3.19'da OLMAYAN üyeler tanımlanır. Extension'lar,
// sınıfın kendi üyesi yoksa devreye girer; böylece 3.19'da var olan bir şey
// asla gölgelenmez.
//
// Bu dosya yalnız windows_legacy/ içindedir; ana uygulamaya kopyalanmaz.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Flutter 3.27: Color.withValues / a / r / g / b / toARGB32.
extension BbRenk on Color {
  Color withValues({double? alpha, double? red, double? green, double? blue}) {
    int kanal(double? d, int eski) => d == null ? eski : (d.clamp(0.0, 1.0) * 255).round();
    return Color.fromARGB(kanal(alpha, this.alpha), kanal(red, this.red), kanal(green, this.green),
        kanal(blue, this.blue));
  }

  double get a => alpha / 255.0;
  double get r => red / 255.0;
  double get g => green / 255.0;
  double get b => blue / 255.0;
  int toARGB32() => value;
}

/// Flutter 3.22: MaterialState* → WidgetState* yeniden adlandırması.
typedef WidgetState = MaterialState;
typedef WidgetStateProperty<T> = MaterialStateProperty<T>;
typedef WidgetStatePropertyAll<T> = MaterialStatePropertyAll<T>;
typedef WidgetStateColor = MaterialStateColor;
typedef WidgetStateBorderSide = MaterialStateBorderSide;
typedef WidgetStateOutlinedBorder = MaterialStateOutlinedBorder;
typedef WidgetStateMouseCursor = MaterialStateMouseCursor;
typedef WidgetStateTextStyle = MaterialStateTextStyle;

/// Flutter 3.27-3.32: *ThemeData adları (3.19'da *Theme).
typedef CardThemeData = CardTheme;
typedef DialogThemeData = DialogTheme;
typedef TabBarThemeData = TabBarTheme;
typedef AppBarThemeData = AppBarTheme;
typedef BottomAppBarThemeData = BottomAppBarTheme;

/// Flutter 3.27: Row/Column `spacing:`. hazirla.py yalnız `spacing:` verilen
/// Row/Column çağrılarını BbRow/BbColumn'a çevirir; diğerleri asıl widget'tır.
List<Widget> _arali(List<Widget> c, double bosluk, Axis yon) {
  if (bosluk <= 0 || c.length < 2) return c;
  final out = <Widget>[];
  for (var i = 0; i < c.length; i++) {
    if (i > 0) out.add(yon == Axis.horizontal ? SizedBox(width: bosluk) : SizedBox(height: bosluk));
    out.add(c[i]);
  }
  return out;
}

class BbRow extends StatelessWidget {
  const BbRow({
    super.key,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.max,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.textDirection,
    this.verticalDirection = VerticalDirection.down,
    this.textBaseline,
    this.spacing = 0.0,
    this.children = const <Widget>[],
  });

  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final CrossAxisAlignment crossAxisAlignment;
  final TextDirection? textDirection;
  final VerticalDirection verticalDirection;
  final TextBaseline? textBaseline;
  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: mainAxisAlignment,
        mainAxisSize: mainAxisSize,
        crossAxisAlignment: crossAxisAlignment,
        textDirection: textDirection,
        verticalDirection: verticalDirection,
        textBaseline: textBaseline,
        children: _arali(children, spacing, Axis.horizontal),
      );
}

class BbColumn extends StatelessWidget {
  const BbColumn({
    super.key,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.max,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.textDirection,
    this.verticalDirection = VerticalDirection.down,
    this.textBaseline,
    this.spacing = 0.0,
    this.children = const <Widget>[],
  });

  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final CrossAxisAlignment crossAxisAlignment;
  final TextDirection? textDirection;
  final VerticalDirection verticalDirection;
  final TextBaseline? textBaseline;
  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: mainAxisAlignment,
        mainAxisSize: mainAxisSize,
        crossAxisAlignment: crossAxisAlignment,
        textDirection: textDirection,
        verticalDirection: verticalDirection,
        textBaseline: textBaseline,
        children: _arali(children, spacing, Axis.vertical),
      );
}

/// Flutter 3.35: RadioGroup. Altındaki BbRadioListTile'lar groupValue ve
/// onChanged'i buradan alır (hazirla.py RadioListTile → BbRadioListTile).
class RadioGroup<T> extends InheritedWidget {
  const RadioGroup({super.key, required this.groupValue, required this.onChanged, required super.child});

  final T? groupValue;
  final ValueChanged<T?> onChanged;

  static RadioGroup<T>? maybeOf<T>(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RadioGroup<T>>();

  @override
  bool updateShouldNotify(RadioGroup<T> old) => old.groupValue != groupValue || old.onChanged != onChanged;
}

class BbRadioListTile<T> extends StatelessWidget {
  const BbRadioListTile({
    super.key,
    required this.value,
    this.groupValue,
    this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
    this.dense,
    this.contentPadding,
    this.activeColor,
    this.selected = false,
    this.enabled,
    this.visualDensity,
    this.controlAffinity = ListTileControlAffinity.platform,
  });

  final T value;
  final T? groupValue;
  final ValueChanged<T?>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;
  final Color? activeColor;
  final bool selected;
  final bool? enabled;
  final VisualDensity? visualDensity;
  final ListTileControlAffinity controlAffinity;

  @override
  Widget build(BuildContext context) {
    final grup = RadioGroup.maybeOf<T>(context);
    final kapali = enabled == false;
    return RadioListTile<T>(
      value: value,
      groupValue: grup != null ? grup.groupValue : groupValue,
      onChanged: kapali ? null : (grup != null ? grup.onChanged : onChanged),
      title: title,
      subtitle: subtitle,
      secondary: secondary,
      dense: dense,
      contentPadding: contentPadding,
      activeColor: activeColor,
      selected: selected,
      visualDensity: visualDensity,
      controlAffinity: controlAffinity,
    );
  }
}

/// Flutter 3.22: TickerMode.getValuesNotifier(context).value.enabled.
/// 3.19'da karşılığı TickerMode.getNotifier(context) (ValueListenable<bool>).
/// hazirla.py `TickerMode.getValuesNotifier(` → `BbTickerMode.getValuesNotifier(`.
class BbTickerModeData {
  const BbTickerModeData(this.enabled);
  final bool enabled;
}

abstract final class BbTickerMode {
  static ValueListenable<BbTickerModeData> getValuesNotifier(BuildContext context) =>
      _BbTickerDinleyici(TickerMode.getNotifier(context));
}

class _BbTickerDinleyici implements ValueListenable<BbTickerModeData> {
  _BbTickerDinleyici(this._asil);
  final ValueListenable<bool> _asil;

  @override
  BbTickerModeData get value => BbTickerModeData(_asil.value);

  @override
  void addListener(VoidCallback listener) => _asil.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _asil.removeListener(listener);
}
