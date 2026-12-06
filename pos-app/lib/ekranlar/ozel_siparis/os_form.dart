// ÖZEL SİPARİŞ — yeni / düzenle formu (hsPencere kabuğu; telefonda alttan sayfa).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../hizli_satis/hs_form.dart';
import '../hizli_satis/hs_modeller.dart' show hsKurusOku, hsTutarYaz;
import '../hizli_satis/hs_ortak.dart';
import 'os_api.dart';

typedef OsFormSonuc = ({OzelSiparis siparis, int kapora});

/// Yeni ([siparis] null) ya da düzenleme. [kaporaAlani]: hızlı satıştan açıldıysa
/// "Kapora" girişi de gösterilir (kaydedince kapora satırı sepete eklenir).
Future<OsFormSonuc?> osFormPenceresi(BuildContext context, {required OsApi api, OzelSiparis? siparis, bool kaporaAlani = false}) =>
    hsPencere<OsFormSonuc>(
      context,
      baslik: siparis == null ? 'Yeni özel sipariş' : 'Özel sipariş #${siparis.no}',
      genislik: HsBoy.xl,
      ust: true,
      govde: (_) => _OsForm(api: api, siparis: siparis, kaporaAlani: kaporaAlani),
    );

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

  late String _tarih = _s?.teslimTarih ?? '';
  late String _saat = _s?.teslimSaat ?? '';
  late String _sekil = _s?.teslimSekli ?? 'gel_al';
  bool _kaydediliyor = false;
  Map<String, String> _hatalar = {};

  @override
  void initState() {
    super.initState();
    // Tutar/kapora yazıldıkça alttaki özet satırı tazelensin.
    _tutar.addListener(_tazele);
    _kapora.addListener(_tazele);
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

  Future<void> _tarihSec() async {
    final simdi = DateTime.now();
    final bugun = DateTime(simdi.year, simdi.month, simdi.day);
    final ilk = osTarihOku(_tarih) ?? bugun;
    final t = await showDatePicker(
      context: context,
      initialDate: ilk,
      firstDate: ilk.isBefore(bugun) ? ilk : bugun.subtract(const Duration(days: 30)),
      lastDate: bugun.add(const Duration(days: 365)),
      locale: const Locale('tr', 'TR'),
      helpText: 'Teslim tarihi',
      cancelText: 'Vazgeç',
      confirmText: 'Seç',
    );
    if (t != null && mounted) setState(() => _tarih = osTarihYaz(t));
  }

  Future<void> _saatSec() async {
    final p = _saat.split(':');
    final ilk = p.length >= 2 ? TimeOfDay(hour: int.tryParse(p[0]) ?? 12, minute: int.tryParse(p[1]) ?? 0) : const TimeOfDay(hour: 12, minute: 0);
    final t = await showTimePicker(
      context: context,
      initialTime: ilk,
      helpText: 'Teslim saati',
      cancelText: 'Vazgeç',
      confirmText: 'Seç',
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
    );
    if (t != null && mounted) setState(() => _saat = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  void _gunSec(int fark) {
    final s = DateTime.now();
    setState(() => _tarih = osTarihYaz(DateTime(s.year, s.month, s.day + fark)));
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

  Widget _hata(String k) => _hatalar[k] == null ? const SizedBox.shrink() : hsHataYazi(_hatalar[k]!);

  Widget _alan(String baslik, Widget w, {String? ek, bool zorunlu = false, String? hata}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hsAlanBasligi(baslik, ek: ek, zorunlu: zorunlu), w, hata == null ? const SizedBox.shrink() : _hata(hata)],
      );

  Widget _secDugme(String yazi, IconData ikon, VoidCallback bas, {bool bos = false}) => SizedBox(
        height: 46,
        child: OutlinedButton(
          onPressed: bas,
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            backgroundColor: Renk.yuzey,
            side: BorderSide(color: Renk.cizgi),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Row(children: [
            Icon(ikon, size: 17, color: Renk.marka),
            const SizedBox(width: 10),
            Expanded(
              child: Text(yazi,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: bos ? FontWeight.w400 : FontWeight.w600, color: bos ? Renk.soluk : Renk.yazi)),
            ),
          ]),
        ),
      );

  Widget _cokSatir(TextEditingController c, String ipucu, {int satir = 3}) => TextField(
        controller: c,
        minLines: satir,
        maxLines: satir + 2,
        maxLength: 1000,
        style: TextStyle(fontSize: 14.5, color: Renk.yazi),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          counterText: '',
          hintText: ipucu,
          hintStyle: TextStyle(fontSize: 14.5, color: Renk.soluk.withValues(alpha: .75)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 1.5)),
        ),
      );

  Widget _ikili(Widget a, Widget b, bool dar) => dar
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 14), b])
      : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: b)]);

  Widget _tlKutu(TextEditingController c, {String? ipucu}) => hsGiris(
        c,
        yukseklik: 46,
        yaziBoyu: 15,
        kalinlik: FontWeight.w700,
        hiza: TextAlign.right,
        ipucu: ipucu ?? '0,00',
        tur: const TextInputType.numberWithOptions(decimal: true),
        bicim: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        enCok: 10,
        sonEk: Padding(padding: const EdgeInsets.only(right: 14), child: Text('₺', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.soluk))),
      );

  @override
  Widget build(BuildContext context) {
    final dar = hsDar(context);
    const ara = SizedBox(height: 14);
    final tutar = hsKurusOku(_tutar.text) ?? 0;
    final kapora = hsKurusOku(_kapora.text) ?? 0;
    final icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ikili(
        _alan('Müşteri adı', hsGiris(_ad, ipucu: 'Ad soyad', enCok: 120, odak: _s == null), zorunlu: true, hata: 'musteri_ad'),
        _alan('Telefon', hsGiris(_tel, ipucu: '05xx xxx xx xx', tur: TextInputType.phone, enCok: 30), hata: 'telefon'),
        dar,
      ),
      ara,
      _ikili(
        _alan(
          'Teslim tarihi',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _secDugme(_tarih.isEmpty ? 'Tarih seçin' : osTarihGoster(_tarih), Icons.event_outlined, _tarihSec, bos: _tarih.isEmpty),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: hsSecCip(secili: _tarih == _gunYaz(0), bas: () => _gunSec(0), yukseklik: 34, child: const Text('Bugün'))),
              const SizedBox(width: 6),
              Expanded(child: hsSecCip(secili: _tarih == _gunYaz(1), bas: () => _gunSec(1), yukseklik: 34, child: const Text('Yarın'))),
              const SizedBox(width: 6),
              Expanded(child: hsSecCip(secili: _tarih == _gunYaz(2), bas: () => _gunSec(2), yukseklik: 34, child: const Text('2 gün sonra', maxLines: 1, overflow: TextOverflow.ellipsis))),
            ]),
          ]),
          zorunlu: true,
          hata: 'teslim_tarih',
        ),
        _ikili(
          _alan('Saat', _secDugme(_saat.isEmpty ? 'Saat' : _saat, Icons.schedule_rounded, _saatSec, bos: _saat.isEmpty), zorunlu: true, hata: 'teslim_saat'),
          _alan(
            'Kişi sayısı',
            hsGiris(_kisi, ipucu: 'ör. 12', tur: TextInputType.number, bicim: [FilteringTextInputFormatter.digitsOnly], enCok: 4),
            hata: 'kisi_sayisi',
          ),
          false,
        ),
        dar,
      ),
      ara,
      _alan('Ürün', hsGiris(_urun, ipucu: 'ör. Çikolatalı yaş pasta, 2 kat', enCok: 200), zorunlu: true, hata: 'urun'),
      ara,
      _alan('Pasta yazısı', hsGiris(_yazi, ipucu: 'ör. İyi ki doğdun Elif', enCok: 200), ek: '(isteğe bağlı)', hata: 'pasta_yazisi'),
      ara,
      _alan(
        'Teslim şekli',
        Row(children: [
          Expanded(
            child: hsSecim(
              secili: _sekil == 'gel_al',
              bas: () => setState(() => _sekil = 'gel_al'),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.storefront_outlined, size: 16), SizedBox(width: 6), Text('Gel-al')]),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: hsSecim(
              secili: _sekil == 'adres',
              bas: () => setState(() => _sekil = 'adres'),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.local_shipping_outlined, size: 16), SizedBox(width: 6), Text('Adrese teslim')]),
            ),
          ),
        ]),
        hata: 'teslim_sekli',
      ),
      if (_sekil == 'adres') ...[
        ara,
        _alan('Adres', _cokSatir(_adres, 'Mahalle, sokak, no, daire…', satir: 2), zorunlu: true, hata: 'adres'),
      ],
      ara,
      _ikili(
        _alan('Tutar', _tlKutu(_tutar), zorunlu: true, hata: 'tutar_minor'),
        widget.kaporaAlani
            ? _alan('Kapora', _tlKutu(_kapora, ipucu: 'alınmadı'), ek: '(şimdi alınan)', hata: 'kapora')
            : (_s != null && _s!.odenen > 0
                ? _alan('Ödenen', Container(
                    height: 46,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
                    child: Text(para(_s!.odenen), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.basari)),
                  ))
                : const SizedBox.shrink()),
        dar,
      ),
      if (widget.kaporaAlani && kapora > 0 && tutar > 0) ...[
        const SizedBox(height: 8),
        Text('Kaydedince ${para(kapora)} kapora sepete eklenir · kalan ${para(tutar - kapora)} teslimde alınır.',
            style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
      ],
      ara,
      _alan('Not', _cokSatir(_not, 'Alerji, süsleme, mum, renk…'), ek: '(isteğe bağlı)', hata: 'not'),
      if (_hatalar['genel'] != null) hsHataYazi(_hatalar['genel']!),
    ]);
    return hsGovde(
      icerik: icerik,
      alt: [
        hsAltDugme('Vazgeç', _kaydediliyor ? null : () => Navigator.pop(context), birincil: false, buyuk: true),
        hsAltDugme(_kaydediliyor ? 'Kaydediliyor…' : (_s == null ? 'Siparişi kaydet' : 'Kaydet'), _kaydediliyor ? null : _kaydet, buyuk: true),
      ],
    );
  }

  String _gunYaz(int fark) {
    final s = DateTime.now();
    return osTarihYaz(DateTime(s.year, s.month, s.day + fark));
  }
}
