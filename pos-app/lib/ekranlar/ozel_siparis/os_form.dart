// ÖZEL SİPARİŞ — yeni / düzenle formu (hsPencere kabuğu; telefonda alttan sayfa).
// v2 (web OzelSiparisFormu.vue ile aynı, 2026-12-06): geniş ekranda iki sütun,
// kaydırmasız sığar (1280×720'de bile). Teslim günü 7 günlük ızgara + "Başka gün",
// saat 09–22 ızgarası + dakika segmenti; kişi sayısı hızlı düğmeler; hazır ürün çipleri.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../hizli_satis/hs_form.dart';
import '../hizli_satis/hs_modeller.dart' show hsKurusOku, hsTutarYaz;
import '../hizli_satis/hs_ortak.dart';
import 'os_api.dart';
import '../../app/dokun.dart';

typedef OsFormSonuc = ({OzelSiparis siparis, int kapora});

/// İki sütun eşiği (ekran genişliği; web `@media (min-width: 820px)`).
const osFormIkiSutun = 820.0;

/// Yeni ([siparis] null) ya da düzenleme. [kaporaAlani]: hızlı satıştan açıldıysa
/// "Kapora" girişi de gösterilir (kaydedince kapora satırı sepete eklenir).
Future<OsFormSonuc?> osFormPenceresi(BuildContext context, {required OsApi api, OzelSiparis? siparis, bool kaporaAlani = false}) =>
    hsPencere<OsFormSonuc>(
      context,
      baslik: siparis == null ? 'Yeni özel sipariş' : 'Özel sipariş #${siparis.no}',
      genislik: 960,
      ust: true,
      govde: (_) => _OsForm(api: api, siparis: siparis, kaporaAlani: kaporaAlani),
    );

const _hazirUrun = ['Doğum günü pastası', 'Çikolatalı yaş pasta', 'Meyveli yaş pasta', 'Nişan / söz pastası', 'Butik pasta'];
const _saatler = ['09', '10', '11', '12', '13', '14', '15', '16', '17', '18', '19', '20', '21', '22'];
const _dakikalar = ['00', '15', '30', '45'];
const _kisiler = [4, 6, 8, 10, 12, 15, 20, 30];
const _gunKisa = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _ayKisa = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
const _tabular = [FontFeature.tabularFigures()];

class _OsForm extends StatefulWidget {
  const _OsForm({required this.api, required this.siparis, required this.kaporaAlani});
  final OsApi api;
  final OzelSiparis? siparis;
  final bool kaporaAlani;

  @override
  State<_OsForm> createState() => _OsFormState();
}

class _OsFormState extends State<_OsForm> {
  OzelSiparis? get _s => widget.siparis;

  late final _ad = TextEditingController(text: _s?.musteriAd ?? '');
  late final _tel = TextEditingController(text: _s?.telefon ?? '');
  late final _kisi = TextEditingController(text: _s?.kisiSayisi?.toString() ?? '');
  late final _urun = TextEditingController(text: _s?.urun ?? '');
  late final _yazi = TextEditingController(text: _s?.pastaYazisi ?? '');
  late final _not = TextEditingController(text: _s?.not ?? '');
  late final _adres = TextEditingController(text: _s?.adres ?? '');
  late final _tutar = TextEditingController(text: _s == null || _s!.tutar <= 0 ? '' : hsTutarYaz(_s!.tutar));
  final _kapora = TextEditingController();

  /// Yeni siparişte varsayılan: yarın 16:00 (web ile aynı).
  late String _tarih = _s?.teslimTarih ?? _gunYaz(1);
  late String _saat = _s?.teslimSaat ?? '16:00';
  late String _sekil = _s?.teslimSekli ?? 'gel_al';
  bool _kaydediliyor = false;
  Map<String, String> _hatalar = {};

  @override
  void initState() {
    super.initState();
    // Tutar/kapora/kişi/ürün yazıldıkça özet ve seçili düğmeler tazelensin.
    for (final c in [_tutar, _kapora, _kisi, _urun]) {
      c.addListener(_tazele);
    }
  }

  void _tazele() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_ad, _tel, _kisi, _urun, _yazi, _not, _adres, _tutar, _kapora]) {
      c.dispose();
    }
    super.dispose();
  }

  static DateTime get _bugun {
    final s = DateTime.now();
    return DateTime(s.year, s.month, s.day);
  }

  static String _gunYaz(int fark) {
    final b = _bugun;
    return osTarihYaz(DateTime(b.year, b.month, b.day + fark));
  }

  /// Önümüzdeki 7 gün (bugün dahil).
  List<DateTime> get _gunler {
    final b = _bugun;
    return [for (var i = 0; i < 7; i++) DateTime(b.year, b.month, b.day + i)];
  }

  bool get _ileriGun => _tarih.isNotEmpty && !_gunler.any((g) => osTarihYaz(g) == _tarih);
  String get _saatH => _saat.length >= 2 ? _saat.substring(0, 2) : '';
  String get _dakika => _saat.length >= 5 ? _saat.substring(3, 5) : '';

  void _saatSec(String h) => setState(() => _saat = '$h:${_dakikalar.contains(_dakika) ? _dakika : '00'}');
  void _dakikaSec(String m) => setState(() => _saat = '${_saatH.isEmpty ? '16' : _saatH}:$m');

  Future<void> _tarihSec() async {
    final bugun = _bugun;
    final ilk = osTarihOku(_tarih) ?? bugun.add(const Duration(days: 7));
    final t = await showDatePicker(
      context: context,
      initialDate: ilk,
      firstDate: ilk.isBefore(bugun) ? ilk : bugun,
      lastDate: bugun.add(const Duration(days: 365)),
      locale: const Locale('tr', 'TR'),
      helpText: 'Teslim günü',
      cancelText: 'Vazgeç',
      confirmText: 'Seç',
    );
    if (t != null && mounted) setState(() => _tarih = osTarihYaz(t));
  }

  /// Alt çubuk özeti: "Yarın, 7 Aralık Pazartesi · 16:00".
  String get _teslimYazi {
    if (_tarih.isEmpty) return 'Teslim günü seçin';
    final on = _tarih == _gunYaz(0) ? 'Bugün, ' : (_tarih == _gunYaz(1) ? 'Yarın, ' : '');
    return '$on${osTarihGoster(_tarih)}${_saat.isEmpty ? '' : ' · $_saat'}';
  }

  Future<void> _kaydet() async {
    final h = <String, String>{};
    final tutar = hsKurusOku(_tutar.text);
    final kapora = _kapora.text.trim().isEmpty ? 0 : hsKurusOku(_kapora.text);
    final kisi = _kisi.text.trim().isEmpty ? null : int.tryParse(_kisi.text.trim());
    if (_ad.text.trim().isEmpty) h['musteri_ad'] = 'Müşteri adını yazın.';
    if (_tarih.isEmpty) h['teslim_tarih'] = 'Teslim tarihini seçin.';
    if (_saat.isEmpty) h['teslim_saat'] = 'Teslim saatini seçin.';
    if (_urun.text.trim().isEmpty) h['urun'] = 'Ürünü yazın (ör. Çikolatalı yaş pasta).';
    if (_kisi.text.trim().isNotEmpty && (kisi == null || kisi <= 0)) h['kisi_sayisi'] = 'Kişi sayısı sayı olmalı.';
    if (_sekil == 'adres' && _adres.text.trim().isEmpty) h['adres'] = 'Teslim adresini yazın.';
    if (tutar == null || tutar <= 0) h['tutar_minor'] = 'Tutarı yazın.';
    if (kapora == null) {
      h['kapora'] = 'Kapora sayı olmalı.';
    } else if (tutar != null && kapora > tutar) {
      h['kapora'] = 'Kapora tutardan büyük olamaz.';
    }
    setState(() => _hatalar = h);
    if (h.isNotEmpty) return;
    final f = OsForm(
      musteriAd: _ad.text.trim(),
      telefon: _tel.text.trim(),
      teslimTarih: _tarih,
      teslimSaat: _saat,
      kisiSayisi: kisi,
      urun: _urun.text.trim(),
      pastaYazisi: _yazi.text.trim(),
      not: _not.text.trim(),
      teslimSekli: _sekil,
      adres: _adres.text.trim(),
      tutar: tutar!,
    );
    setState(() => _kaydediliyor = true);
    try {
      final s = await widget.api.kaydet(f, id: _s?.id);
      if (mounted) Navigator.pop(context, (siparis: s, kapora: widget.kaporaAlani ? (kapora ?? 0) : 0));
    } on ApiHata catch (e) {
      if (!mounted) return;
      final a = osAlanHatalari(e);
      setState(() {
        _kaydediliyor = false;
        _hatalar = a.isEmpty ? {'genel': osHataMetni(e)} : {...a, if (!a.keys.any(_bilinen.contains)) 'genel': osHataMetni(e)};
      });
    }
  }

  static const _bilinen = {'musteri_ad', 'telefon', 'teslim_tarih', 'teslim_saat', 'kisi_sayisi', 'urun', 'pasta_yazisi', 'not', 'teslim_sekli', 'adres', 'tutar_minor'};

  /* ───────── parçalar ───────── */

  Widget _hata(String k) => _hatalar[k] == null ? const SizedBox.shrink() : hsHataYazi(_hatalar[k]!);

  Widget _alan(String baslik, Widget w, {String? ek, bool zorunlu = false, List<String> hata = const []}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hsAlanBasligi(baslik, ek: ek, zorunlu: zorunlu), w, for (final k in hata) _hata(k)],
      );

  /// Web .osf button: 1 px kenar, seçiliyken marka kenarı + açık marka zemin.
  Widget _dugme({required bool secili, required VoidCallback bas, required Widget child, double yukseklik = 38, double kose = 10, EdgeInsets dolgu = EdgeInsets.zero, String? anahtar}) {
    final r = BorderRadius.circular(kose);
    return SizedBox(
      key: anahtar == null ? null : ValueKey(anahtar),
      height: yukseklik,
      child: Material(
        color: secili ? Renk.markaAcik : Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: secili ? Renk.marka : Renk.cizgi, width: secili ? 1.5 : 1)),
        child: Dokun(
          borderRadius: r,
          onTap: bas,
          child: Padding(
            padding: dolgu,
            child: Center(
              widthFactor: 1,
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: secili ? Renk.marka : Renk.yazi, fontFeatures: _tabular),
                child: IconTheme.merge(data: IconThemeData(color: secili ? Renk.marka : Renk.ikinci), child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cokSatir(TextEditingController c, String ipucu, {int satir = 2}) => TextField(
        controller: c,
        minLines: satir,
        maxLines: satir,
        maxLength: 1000,
        style: TextStyle(fontSize: 14.5, color: Renk.yazi),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          counterText: '',
          hintText: ipucu,
          hintStyle: TextStyle(fontSize: 14.5, color: Renk.soluk.withValues(alpha: .75)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
        ),
      );

  Widget _ikili(Widget a, Widget b) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);

  Widget _tlKutu(TextEditingController c, {String? ipucu}) => hsGiris(
        c,
        yukseklik: 42,
        yaziBoyu: 15,
        kalinlik: FontWeight.w700,
        hiza: TextAlign.right,
        ipucu: ipucu ?? '0,00',
        tur: const TextInputType.numberWithOptions(decimal: true),
        bicim: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        enCok: 10,
        sonEk: Padding(padding: const EdgeInsets.only(right: 14), child: Text('₺', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.soluk))),
      );

  /// Teslim günü: 7 gün (4 sütun) + "Başka gün" (takvim).
  Widget _gunIzgarasi() {
    TextStyle kucuk(bool sec) => TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, height: 1.15, color: sec ? Renk.marka : Renk.soluk);
    final gunler = _gunler;
    return hsIzgara(sutun: 4, cocuklar: [
      for (final (i, g) in gunler.indexed)
        Builder(builder: (_) {
          final t = osTarihYaz(g);
          final sec = _tarih == t;
          return _dugme(
            anahtar: 'os-gun-$i',
            secili: sec,
            yukseklik: 54,
            kose: 12,
            bas: () => setState(() => _tarih = t),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(i == 0 ? 'Bugün' : (i == 1 ? 'Yarın' : _gunKisa[g.weekday - 1]), style: kucuk(sec)),
              Text('${g.day}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.15)),
              Text(_ayKisa[g.month - 1], style: kucuk(sec)),
            ]),
          );
        }),
      _dugme(
        secili: _ileriGun,
        yukseklik: 54,
        kose: 12,
        bas: _tarihSec,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.calendar_month_outlined, size: 17),
          const SizedBox(height: 3),
          Text(_ileriGun ? '${_tarih.substring(8, 10)}.${_tarih.substring(5, 7)}' : 'Başka gün',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _ileriGun ? Renk.marka : Renk.soluk)),
        ]),
      ),
    ]);
  }

  /// Teslim saati: 09–22 (7 sütun, 2 satır) + dakika segmenti.
  Widget _saatIzgarasi() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        hsIzgara(sutun: 7, cocuklar: [
          for (final h in _saatler) _dugme(anahtar: 'os-saat-$h', secili: _saatH == h, bas: () => _saatSec(h), child: Text(h)),
        ]),
        const SizedBox(height: 6),
        hsIzgara(sutun: 4, cocuklar: [
          for (final m in _dakikalar)
            _dugme(secili: _dakika == m, yukseklik: 32, bas: () => _dakikaSec(m), child: Text(':$m', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      ]);

  /// Hazır ürün çipleri: tek satır, yatay kayar.
  Widget _urunCipleri() => SizedBox(
        height: 32,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, u) in _hazirUrun.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              _dugme(
                secili: _urun.text.trim() == u,
                yukseklik: 30,
                kose: 999,
                dolgu: const EdgeInsets.symmetric(horizontal: 11),
                bas: () => _urun.text = u,
                child: Text(u, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            ],
          ]),
        ),
      );

  /// Kaç kişilik: hızlı düğmeler + "Diğer" sayı kutusu (telefonda 4 sütun + tam satır kutu).
  Widget _kisiSecimi(bool dar) {
    final dugmeler = [
      for (final k in _kisiler) _dugme(anahtar: 'os-kisi-$k', secili: _kisi.text.trim() == '$k', bas: () => _kisi.text = '$k', child: Text('$k')),
    ];
    final kutu = SizedBox(
      height: 38,
      child: TextField(
        controller: _kisi,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: _tabular),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          hintText: 'Diğer',
          hintStyle: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Renk.soluk.withValues(alpha: .8)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Renk.cizgi)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
        ),
      ),
    );
    if (dar) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        hsIzgara(sutun: 4, cocuklar: dugmeler),
        const SizedBox(height: 6),
        kutu,
      ]);
    }
    return Row(children: [
      for (final d in dugmeler) ...[Expanded(flex: 10, child: d), const SizedBox(width: 6)],
      Expanded(flex: 16, child: kutu),
    ]);
  }

  Widget _teslimSekli() => Row(children: [
        for (final (i, s) in const [('gel_al', Icons.storefront_outlined, 'Gelip alacak'), ('adres', Icons.local_shipping_outlined, 'Adrese teslim')].indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _dugme(
              secili: _sekil == s.$1,
              yukseklik: 40,
              bas: () => setState(() => _sekil = s.$1),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(s.$2, size: 16),
                const SizedBox(width: 6),
                Flexible(child: Text(s.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ],
      ]);

  /// Alt çubuk: teslim özeti + Vazgeç + Siparişi al.
  Widget _altCubuk(bool dar) {
    final kapora = widget.kaporaAlani ? (hsKurusOku(_kapora.text) ?? 0) : 0;
    final ozet = Row(children: [
      Icon(Icons.schedule_rounded, size: 16, color: Renk.marka),
      const SizedBox(width: 8),
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: _teslimYazi, style: TextStyle(fontWeight: FontWeight.w700, color: _tarih.isEmpty ? Renk.soluk : Renk.marka)),
            if (kapora > 0) TextSpan(text: ' · ${para(kapora)} kapora sepete eklenir'),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13.5, color: Renk.yazi),
        ),
      ),
    ]);
    final vazgec = hsAltDugme('Vazgeç', _kaydediliyor ? null : () => Navigator.pop(context), birincil: false, buyuk: true);
    final kaydet = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180),
      child: hsAltDugme(_kaydediliyor ? 'Kaydediliyor…' : (_s == null ? 'Siparişi al' : 'Kaydet'), _kaydediliyor ? null : _kaydet, buyuk: true),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
      child: dar
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ozet,
              const SizedBox(height: 10),
              Row(children: [Expanded(child: vazgec), const SizedBox(width: 8), Expanded(flex: 2, child: kaydet)]),
            ])
          : Row(children: [Expanded(child: ozet), const SizedBox(width: 12), vazgec, const SizedBox(width: 8), kaydet]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= osFormIkiSutun;
    final dar = hsDar(context);
    const ara = SizedBox(height: 12);

    // SOL: kim, ne zaman, nasıl teslim.
    final sol = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ikili(
        _alan('Müşteri adı', hsGiris(_ad, yukseklik: 42, ipucu: 'Ad soyad', enCok: 120, odak: _s == null), zorunlu: true, hata: const ['musteri_ad']),
        _alan('Telefon', hsGiris(_tel, yukseklik: 42, ipucu: '05xx xxx xx xx', tur: TextInputType.phone, enCok: 30), hata: const ['telefon']),
      ),
      ara,
      _alan('Teslim günü', _gunIzgarasi(), zorunlu: true, hata: const ['teslim_tarih']),
      ara,
      _alan('Teslim saati', _saatIzgarasi(), zorunlu: true, hata: const ['teslim_saat']),
      ara,
      _teslimSekli(),
      _hata('teslim_sekli'),
      _sekil == 'adres'
          ? Padding(
              padding: const EdgeInsets.only(top: 6),
              child: hsGiris(_adres, yukseklik: 42, ipucu: 'Teslim adresi (mahalle, sokak, no, daire)', enCok: 255),
            )
          : const SizedBox.shrink(),
      _hata('adres'),
    ]);

    // SAĞ: ne hazırlanacak, not, para.
    final sag = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _alan(
        'Ne hazırlanacak',
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          hsGiris(_urun, yukseklik: 42, ipucu: 'ör. Çikolatalı yaş pasta, frambuazlı', enCok: 200),
          const SizedBox(height: 6),
          _urunCipleri(),
        ]),
        zorunlu: true,
        hata: const ['urun'],
      ),
      ara,
      _alan('Kaç kişilik', _kisiSecimi(dar), hata: const ['kisi_sayisi']),
      ara,
      _alan('Pasta üstü yazı', hsGiris(_yazi, yukseklik: 42, ipucu: 'ör. İyi ki doğdun Elif', enCok: 200), ek: '(isteğe bağlı)', hata: const ['pasta_yazisi']),
      ara,
      _alan('Not', _cokSatir(_not, 'Süsleme, alerji, mum, kutu…'), ek: '(isteğe bağlı)', hata: const ['not']),
      ara,
      _ikili(
        _alan('Toplam tutar', _tlKutu(_tutar), zorunlu: true, hata: const ['tutar_minor']),
        widget.kaporaAlani
            ? _alan('Kapora şimdi', _tlKutu(_kapora, ipucu: 'alınmadı'), hata: const ['kapora'])
            : (_s != null
                ? _alan(
                    'Alınan ödeme',
                    Container(
                      height: 42,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
                      child: Text(para(_s!.odenen), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _s!.odenen > 0 ? Renk.basari : Renk.soluk)),
                    ),
                  )
                : const SizedBox.shrink()),
      ),
    ]);

    final icerik = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      genis
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 105, child: sol), const SizedBox(width: 22), Expanded(flex: 100, child: sag)])
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 16), sag]),
      _hata('genel'),
    ]);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(child: SingleChildScrollView(key: const ValueKey('os-form-kaydir'), padding: const EdgeInsets.fromLTRB(20, 14, 20, 14), child: icerik)),
      _altCubuk(dar),
    ]);
  }
}
