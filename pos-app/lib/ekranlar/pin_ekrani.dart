import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/tema.dart' show yaziTipi;
import '../core/api.dart';
import 'cerceve.dart';
import 'giris_sahnesi.dart';
import 'guncelleme.dart';
import 'ortak.dart';
import 'telefonla_giris.dart';
import '../app/dokun.dart';

/// PERSONEL GİRİŞİ — 1.2.180 onaylı tasarım (öneri 15): mor çapraz zemin; üstte
/// BamBumPOS + cihaz künyesi + yalnız tanımlı servisler; solda yuvarlak işletme
/// logosu, ad/şube, büyük saat + gün rozeti; sağda TEK beyaz panelde PIN kartı
/// (şablon ovaller, 3×4 tuş takımı Sil · 0 · Temizle, "Oturum aç") ve QR ile
/// telefonla giriş. Panelin üstünde bakım duyurusu (varsa).
/// PIN en az 2 hane; asıl denetim sunucuda.
/// Personel PIN'i en az 2 hane (2026-12-20: sunucu işletme ayarına göre 2
/// haneli PIN kabul ediyor; Cofil'de PIN'ler 2 haneli). Uzunluğu sunucu denetler.
const _enAzHane = 2;

class PinEkrani extends StatefulWidget {
  const PinEkrani({super.key});

  @override
  State<PinEkrani> createState() => _PinEkraniState();
}

class _PinEkraniState extends State<PinEkrani> with SingleTickerProviderStateMixin {
  static const _enCok = 10;

  // BAŞARIM: tuşa basınca bütün ekran (üst/alt çubuk, tuş takımı, telefon
  // kartı) yeniden kurulmasın; yalnız noktalar, hata satırı ve düğme dinler.
  final _pinN = ValueNotifier<String>('');
  final _hataN = ValueNotifier<String?>(null);
  final _bekliyorN = ValueNotifier<bool>(false);
  late final Listenable _degisim = Listenable.merge([_pinN, _hataN, _bekliyorN]);

  String get _pin => _pinN.value;
  bool get _bekliyor => _bekliyorN.value;

  late final AnimationController _salla = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  final _odak = FocusNode();

  @override
  void dispose() {
    _salla.dispose();
    _odak.dispose();
    _pinN.dispose();
    _hataN.dispose();
    _bekliyorN.dispose();
    super.dispose();
  }

  void _bas(String h) {
    if (_bekliyor || _pin.length >= _enCok) return;
    HapticFeedback.selectionClick();
    _pinN.value = _pin + h;
    _hataN.value = null;
  }

  void _sil() {
    if (_pin.isEmpty || _bekliyor) return;
    _pinN.value = _pin.substring(0, _pin.length - 1);
  }

  void _temizle() {
    if (_bekliyor) return;
    _pinN.value = '';
    _hataN.value = null;
  }

  Future<void> _gir() async {
    if (_pin.length < _enAzHane || _bekliyor) return;
    _bekliyorN.value = true;
    try {
      await context.durum.pinIleGir(_pin);
    } on ApiHata catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      _salla.forward(from: 0);
      _hataN.value = e.mesaj;
      _pinN.value = '';
    } finally {
      if (mounted) _bekliyorN.value = false;
    }
  }

  KeyEventResult _klavye(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.character;
    if (k != null && RegExp(r'^\d$').hasMatch(k)) {
      _bas(k);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _sil();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _temizle();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _gir();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final d = context.durum;
    final o = d.oturum;
    final platform = platformAdi();
    final isletme = o?.isletme ?? 'BamBumPOS';
    final sube = o?.sube ?? '';
    final ustAlt = [sube, platform].where((s) => s.trim().isNotEmpty).join(' · ');

    return Focus(
      focusNode: _odak,
      autofocus: true,
      onKeyEvent: _klavye,
      child: GirisIskeleti(
        pinTemasi: true,
        ustSerit: const GuncellemeSeridi(),
        ust: GirisUstCubuk(
          baslik: o?.cihazAd ?? 'Cihaz',
          altSatir: ustAlt,
          servisler: () => girisServisleri(context),
          dinle: girisServisDinleyici(context),
          kilit: (o?.operatorVar ?? false) ? d.kilitle : null,
        ),
        sol: (kompakt) => _kimlik(kompakt, isletme, sube, o?.isletmeLogo),
        panel: (dar) => GirisPaneli(dar: dar, sol: _kart(), sag: const TelefonlaGiris()),
        alt: GirisAltCubuk(sol: (o?.isletmeKod ?? '').isEmpty ? null : 'İşletme kodu · ${o!.isletmeKod}', solIkon: Icons.storefront_rounded, sag: 'BamBumPOS ${d.surum} · Cihaz bu işletmeye tanımlı', lisans: true),
      ),
    );
  }

  /// Sol sütun: yuvarlak logo, ad, şube, saat. Kompakt (telefon): logo + ad solda, saat sağda.
  Widget _kimlik(bool kompakt, String isletme, String sube, String? logo) {
    final api = context.api;
    if (kompakt) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [_kompaktKimlik(isletme, sube, logo, api), const GirisBildirimleri(kompakt: true)]);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        YuvarlakIsletmeLogosu(isim: isletme, yol: logo, api: api, boyut: 92),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            isletme,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -.5,
              height: 1.1,
              shadows: [Shadow(color: Color(0x400F0A3C), blurRadius: 14, offset: Offset(0, 4))],
            ),
          ),
        ),
        if (sube.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            sube,
            style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ],
        const SizedBox(height: 26),
        const GirisSaati(),
        const GirisBildirimleri(),
      ],
    );
  }

  Widget _kompaktKimlik(String isletme, String sube, String? logo, Api api) {
    return Row(
      children: [
        YuvarlakIsletmeLogosu(isim: isletme, yol: logo, api: api, boyut: 50),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isletme,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.15),
              ),
              if (sube.isNotEmpty)
                Text(
                  sube,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const GirisSaati(boyut: 40),
      ],
    );
  }

  Widget _kart() {
    final baska = context.durum.oturum?.baskaCihazdaGirdi ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PanelBasligi(ikon: Icons.shield_outlined, baslik: 'Oturum aç', not: baska ? 'Başka cihazda giriş yapıldı' : 'PIN ile', notRenk: baska ? const Color(0xFFB45309) : null),
        const SizedBox(height: 14),
        AnimatedBuilder(
          animation: _salla,
          builder: (_, child) {
            final t = _salla.value;
            final dx = t == 0 ? 0.0 : 10 * (1 - t) * ((t * 10).floor().isEven ? 1 : -1);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: RepaintBoundary(
            child: ListenableBuilder(
              listenable: _degisim,
              builder: (context, _) {
                final hata = _hataN.value != null;
                final dolu = _pin.isNotEmpty;
                final kenar = hata ? GirisRenk.kirmizi : (dolu ? GirisRenk.marka2 : Colors.transparent);
                return Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: dolu || hata ? Colors.white : GirisRenk.alan,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kenar, width: 1.5),
                    boxShadow: hata
                        ? const [BoxShadow(color: Color(0x1ADC2626), spreadRadius: 3)]
                        : dolu
                        ? [BoxShadow(color: GirisRenk.marka.withValues(alpha: .12), spreadRadius: 3)]
                        : null,
                  ),
                  child: Row(
                    children: [
                      // Şablon ovaller: en az 4, PIN uzadıkça çoğalır.
                      for (var i = 0; i < (_pin.length < 4 ? 4 : _pin.length); i++)
                        Container(
                          width: 16,
                          height: 12,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: i < _pin.length ? GirisRenk.marka : GirisRenk.ovalBos),
                        ),
                      const Spacer(),
                      Text(_pin.isEmpty ? "PIN'inizi girin" : '${_pin.length} hane', style: const TextStyle(fontSize: 12.5, color: GirisRenk.yazi3)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        ValueListenableBuilder<String?>(
          valueListenable: _hataN,
          builder: (context, hata, _) => hata == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    hata,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: GirisRenk.kirmizi, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
        ),
        const SizedBox(height: 10),
        for (final satir in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(children: [for (final h in satir) _tus(h, () => _bas(h))]),
        Row(children: [_tus('Sil', _sil, kirmizi: true), _tus('0', () => _bas('0')), _tus('Temizle', _temizle, kirmizi: true)]),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: ListenableBuilder(
            listenable: _degisim,
            builder: (context, _) {
              final etkin = _pin.length >= _enAzHane && !_bekliyor;
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: etkin ? [BoxShadow(color: GirisRenk.markaKoyu, offset: const Offset(0, 2)), BoxShadow(color: GirisRenk.marka.withValues(alpha: .22), blurRadius: 18, offset: const Offset(0, 8))] : null,
                ),
                child: FilledButton(
                  onPressed: etkin ? _gir : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: GirisRenk.marka,
                    disabledBackgroundColor: _bekliyor ? GirisRenk.marka : GirisRenk.pasif,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    textStyle: const TextStyle(fontFamily: yaziTipi, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  child: _bekliyor ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white)) : const Text('Oturum aç'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _tus(String etiket, VoidCallback bas, {bool kirmizi = false}) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          boxShadow: const [BoxShadow(color: GirisRenk.cizgi2, offset: Offset(0, 1.5))],
        ),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: const BorderSide(color: GirisRenk.tusKenar),
          ),
          child: Dokun(
            borderRadius: BorderRadius.circular(11),
            highlightColor: GirisRenk.markaAcik,
            splashColor: GirisRenk.marka.withValues(alpha: .2),
            // ANINDA TEPKİ (2026-12-16): tuş parmak DEĞDİĞİ an işler (bırakınca değil);
            // dalga efekti aynen kalır. Hızlı art arda basışta her dokunuş sayılır.
            onTapDown: (_) => bas(),
            child: SizedBox(
              height: 50,
              child: Center(
                child: Text(
                  etiket,
                  style: TextStyle(fontSize: kirmizi ? 13.5 : 21, fontWeight: kirmizi ? FontWeight.w600 : FontWeight.w500, color: kirmizi ? GirisRenk.kirmizi : GirisRenk.yazi),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
