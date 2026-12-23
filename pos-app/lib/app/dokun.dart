import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/animasyonsuz.dart';

/// DOKUN (2026-12-23): uygulamadaki bütün InkWell'lerin yerine.
///
/// Normalde InkWell'in AYNISI. "Tüm animasyonlar kapalı" açıkken çıplak dokunma
/// (GestureDetector + imleç): InkWell'in basılı vurgusu (InkHighlight) vurgu rengi
/// saydam olsa bile basışta ~13, bırakınca ~13 kare çizdiriyordu — zayıf Windows'ta
/// her kare bütün pencereyi yeniden rasterlar. Animasyonsuz modda 0 ek kare.
/// Odak denetimi isteyen (focusNode / autofocus / onFocusChange / statesController)
/// kullanım her modda InkWell kalır.
class Dokun extends InkWell {
  const Dokun({
    super.key,
    super.child,
    super.onTap,
    super.onDoubleTap,
    super.onLongPress,
    super.onTapDown,
    super.onTapUp,
    super.onTapCancel,
    super.onSecondaryTap,
    super.onSecondaryTapUp,
    super.onSecondaryTapDown,
    super.onSecondaryTapCancel,
    super.onHighlightChanged,
    super.onHover,
    super.mouseCursor,
    super.focusColor,
    super.hoverColor,
    super.highlightColor,
    super.overlayColor,
    super.splashColor,
    super.splashFactory,
    super.radius,
    super.borderRadius,
    super.customBorder,
    super.enableFeedback,
    super.excludeFromSemantics,
    super.focusNode,
    super.canRequestFocus,
    super.onFocusChange,
    super.autofocus,
    super.statesController,
    super.hoverDuration,
  });

  bool get _odakli => focusNode != null || autofocus || onFocusChange != null || statesController != null;

  @override
  Widget build(BuildContext context) {
    if (_odakli || !Animasyonsuz.of(context)) return super.build(context);
    final etkin = onTap != null || onDoubleTap != null || onLongPress != null || onTapDown != null || onTapUp != null || onSecondaryTap != null || onSecondaryTapDown != null || onSecondaryTapUp != null;
    final vurgu = onHighlightChanged;
    final geri = enableFeedback;
    Widget w = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: excludeFromSemantics,
      onTapDown: !etkin
          ? null
          : (d) {
              vurgu?.call(true);
              onTapDown?.call(d);
            },
      onTapUp: !etkin
          ? null
          : (d) {
              vurgu?.call(false);
              onTapUp?.call(d);
            },
      onTapCancel: !etkin
          ? null
          : () {
              vurgu?.call(false);
              onTapCancel?.call();
            },
      onTap: onTap == null
          ? null
          : () {
              if (geri) Feedback.forTap(context);
              onTap!();
            },
      onDoubleTap: onDoubleTap,
      onLongPress: onLongPress == null
          ? null
          : () {
              if (geri) Feedback.forLongPress(context);
              onLongPress!();
            },
      onSecondaryTap: onSecondaryTap,
      onSecondaryTapUp: onSecondaryTapUp,
      onSecondaryTapDown: onSecondaryTapDown,
      onSecondaryTapCancel: onSecondaryTapCancel,
      child: child,
    );
    final imlec = mouseCursor ?? (etkin ? SystemMouseCursors.click : MouseCursor.defer);
    return MouseRegion(
      cursor: imlec,
      onEnter: onHover == null ? null : (PointerEnterEvent _) => onHover!(true),
      onExit: onHover == null ? null : (PointerExitEvent _) => onHover!(false),
      child: w,
    );
  }
}
