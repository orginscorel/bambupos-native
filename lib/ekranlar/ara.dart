import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bicim.dart';
import '../core/canli.dart';
import '../core/durum.dart';
import '../core/raporlar.dart';
import '../core/tema.dart';
import '../ortak/donem.dart';
import '../ortak/form.dart';
import '../ortak/ortak.dart';
import 'analiz.dart';
import 'asistan.dart';
import 'bildirim_tercih.dart';
import 'bildirimler.dart';
import 'borclar.dart';
import 'ekip.dart';
import 'gorevler.dart';
import 'kabuk.dart';
import 'mesai.dart';
import 'rapor.dart';
import 'tedarik/fatura_ekle.dart' show faturaEkleBaslat;
import 'tedarik/faturalar.dart';
import 'tedarik/stok.dart';
import 'tedarik/stok_islem.dart';
import 'tedarik/tedarik_merkez.dart';
import 'tedarik/tedarik_ortak.dart';
import 'tedarik/tedarikciler.dart';
import 'vardiya.dart';

/// HIZLI ARAMA (2027-01-01): "aradığımızı bulalım" — ekran/işlem, rapor, personel ve stok
/// kalemi tek kutudan. Sonuca dokununca doğrudan ilgili yer açılır.
Future<void> aramaAc(BuildContext context) {
  TedarikDurum.yukle();
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AramaEkrani()));
}

class _Hedef {
  const _Hedef(this.ad, this.alt, this.ikon, this.anahtar, this.ac);
  final String ad;
  final String alt;
  final IconData ikon;
  final String anahtar;
  final void Function(BuildContext c) ac;
}

/// Türkçe büyük/küçük harf ve aksan farkını yok sayan sade biçim.
String _sade(String s) {
  const h = {'ı': 'i', 'İ': 'i', 'I': 'i', 'ş': 's', 'Ş': 's', 'ğ': 'g', 'Ğ': 'g', 'ü': 'u', 'Ü': 'u', 'ö': 'o', 'Ö': 'o', 'ç': 'c', 'Ç': 'c', 'â': 'a', 'î': 'i', 'û': 'u'};
  final b = StringBuffer();
  for (final ch in s.split('')) {
    b.write(h[ch] ?? ch.toLowerCase());
  }
  return b.toString();
}

class AramaEkrani extends StatefulWidget {
  const AramaEkrani({super.key});
  @override
  State<AramaEkrani> createState() => _AramaEkraniState();
}

class _AramaEkraniState extends State<AramaEkrani> {
  final _c = TextEditingController();
  String _q = '';
  Timer? _gecikme;
  List<Map<String, dynamic>> _stok = const [];
  bool _stokAraniyor = false;
  int _istek = 0;

  @override
  void dispose() {
    _gecikme?.cancel();
    _c.dispose();
    super.dispose();
  }

  List<_Hedef> get _hedefler {
    void git_(BuildContext c, Widget w) => git(c, w);
    final tedarik = TedarikDurum.gorunur;
    final islem = TedarikDurum.durum.value?.b('islem') ?? false;
    return [
      _Hedef('Analiz panosu', 'Grafikli satış, gider, kâr-zarar', Icons.insights_rounded, 'analiz grafik kar zarar gider trend', (c) => git_(c, const AnalizEkrani())),
      _Hedef('Raporlar', 'Tüm raporlar ve dönem seçimi', Icons.bar_chart_rounded, 'rapor liste', (c) {
        Navigator.of(c).pop();
        Kabuk.sekme.value = 1;
      }),
      _Hedef('Asistan', 'Sorun, veriden yanıtlasın', Icons.auto_awesome_rounded, 'asistan yapay zeka soru', (c) => git_(c, const AsistanEkrani())),
      _Hedef('Ekip', 'Kadro, izin ve takas talepleri', Icons.groups_rounded, 'ekip personel kadro calisan', (c) => git_(c, const EkipEkrani())),
      _Hedef('Vardiya planı', 'Haftalık takvim', Icons.calendar_view_week_rounded, 'vardiya shift plan takvim hafta', (c) => git_(c, const VardiyaEkrani())),
      _Hedef('Vardiya planla', 'Bir ya da birkaç kişiye, birkaç güne', Icons.more_time_rounded, 'vardiya ekle shift gir planla', (c) => vardiyaFormuAc(c)),
      _Hedef('Mesai ve devam', 'Giriş/çıkış, geç kalan, düzeltme', Icons.fact_check_rounded, 'mesai devam giris cikis puantaj gec', (c) => git_(c, const MesaiEkrani())),
      _Hedef('İzin / rapor gir', 'Personel adına', Icons.beach_access_rounded, 'izin rapor tatil', (c) => izinFormuAc(c)),
      _Hedef('Talepler', 'İzin ve vardiya değişimi onayı', Icons.inbox_rounded, 'talep onay takas degisim izin', (c) => git_(c, const MesaiEkrani(sekme: 1))),
      _Hedef('Görevler', 'Ekibe verilen işler', Icons.checklist_rounded, 'gorev is yapilacak', (c) => git_(c, const GorevlerEkrani())),
      _Hedef('Görev ver', 'Bir ya da birkaç kişiye', Icons.add_task_rounded, 'gorev ver ata olustur is', (c) => git_(c, const GorevFormu())),
      if (tedarik) ...[
        _Hedef('Stok & Tedarik', 'Faturalar, tedarikçi borcu, stok', Icons.inventory_2_rounded, 'stok tedarik depo', (c) => git_(c, const TedarikMerkezi())),
        _Hedef('Stok listesi', islem ? 'Ekle, düş, say, fire' : 'Kalemler ve uyarılar', Icons.playlist_add_check_rounded, 'stok liste ekle dus sayim say fire duzelt', (c) => git_(c, const StokEkrani())),
        _Hedef('Kritik stok', 'Azalan ve biten kalemler', Icons.warning_amber_rounded, 'kritik stok azalan biten uyari', (c) => git_(c, const StokEkrani(uyari: true))),
        _Hedef('Faturalar', 'Alış faturaları', Icons.receipt_long_rounded, 'fatura alis irsaliye', (c) => git_(c, const FaturalarEkrani())),
        _Hedef('Tedarikçiler', 'Cari ve borç', Icons.storefront_rounded, 'tedarikci cari borc', (c) => git_(c, const TedarikcilerEkrani())),
        _Hedef('Transferler', 'Depolar arası', Icons.swap_horiz_rounded, 'transfer depo', (c) => git_(c, const TransferlerEkrani())),
        if (TedarikDurum.yaz)
          _Hedef('Fatura ekle', 'Fotoğraf, PDF ya da elle', Icons.document_scanner_rounded, 'fatura ekle tara fotograf', (c) => faturaEkleBaslat(c)),
      ],
      if (isletmeVeresiye) _Hedef('Borca yazılanlar', 'Kim, ne zaman, ne kadar', Icons.receipt_long_rounded, 'borc veresiye cari', (c) => git_(c, const BorclarEkrani())),
      _Hedef('Bildirimler', 'Son bildirimler', Icons.notifications_rounded, 'bildirim', (c) => git_(c, const BildirimlerEkrani())),
      _Hedef('Bildirim tercihleri', 'Hangi bildirimler gelsin', Icons.tune_rounded, 'bildirim tercih ayar ses', (c) => git_(c, const BildirimTercihEkrani())),
    ];
  }

  bool _eslesir(String metin) {
    final q = _sade(_q.trim());
    if (q.isEmpty) return true;
    final m = _sade(metin);
    return q.split(RegExp(r'\s+')).every(m.contains);
  }

  void _degisti(String v) {
    setState(() => _q = v);
    _gecikme?.cancel();
    if (!TedarikDurum.gorunur || v.trim().length < 2) {
      setState(() => _stok = const []);
      return;
    }
    _gecikme = Timer(const Duration(milliseconds: 350), () => _stokAra(v.trim()));
  }

  Future<void> _stokAra(String q) async {
    final no = ++_istek;
    setState(() => _stokAraniyor = true);
    try {
      final r = await Uyg.api.get('/api/v1/tedarik/stok', sorgu: {'ara': q});
      if (!mounted || no != _istek) return;
      setState(() {
        _stok = r is Map ? Map<String, dynamic>.from(r).l('veri').take(8).toList() : const [];
        _stokAraniyor = false;
      });
    } catch (_) {
      if (mounted && no == _istek) setState(() => _stokAraniyor = false);
    }
  }

  void _kisiAc(Map<String, dynamic> p) {
    final id = p.i('id');
    altSayfaAc<void>(
      context,
      (c) => AltSayfa(
        baslik: p.s('name'),
        alt: p.s('position').isEmpty ? null : p.s('position'),
        ikon: Icons.person_rounded,
        children: [
          SatirGrubu([
            Satir(baslik: 'Görev ver', ikon: Icons.add_task_rounded, onTap: () {
              Navigator.of(c).pop();
              git(context, GorevFormu(kisi: id));
            }),
            Satir(baslik: 'Vardiya planla', ikon: Icons.more_time_rounded, onTap: () {
              Navigator.of(c).pop();
              vardiyaFormuAc(context, kisi: id);
            }),
            Satir(baslik: 'İzin / rapor gir', ikon: Icons.beach_access_rounded, onTap: () {
              Navigator.of(c).pop();
              izinFormuAc(context, kisi: id);
            }),
          ]),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final hedef = _hedefler.where((h) => _eslesir('${h.ad} ${h.alt} ${h.anahtar}')).toList();
    final rapor = _q.trim().isEmpty ? const <RaporTanim>[] : gorunenRaporlar.where((t) => _eslesir('${t.baslik} ${t.grup.ad} ${t.aciklama ?? ''}')).take(8).toList();
    final kisi = _q.trim().isEmpty ? const <Map<String, dynamic>>[] : Canli.personel.where((p) => _eslesir('${p.s('name')} ${p.s('position')}')).take(6).toList();
    final bos = hedef.isEmpty && rapor.isEmpty && kisi.isEmpty && _stok.isEmpty && !_stokAraniyor;

    Widget grup(String baslik, List<Widget> satirlar) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Text(baslik.toUpperCase(), style: TextStyle(color: r.silik, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: .6)),
            ),
            SatirGrubu(satirlar),
          ]),
        );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _c,
          autofocus: true,
          onChanged: _degisti,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Ekran, rapor, personel ya da stok ara',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: _q.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Temizle',
                    onPressed: () {
                      _c.clear();
                      _degisti('');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              if (bos)
                PaKart(child: BosDurum(baslik: '“${_q.trim()}” bulunamadı', mesaj: 'Başka bir sözcükle deneyin: örn. vardiya, stok, kâr, personel adı.', ikon: Icons.search_off_rounded)),
              if (hedef.isNotEmpty)
                grup(_q.trim().isEmpty ? 'Sık kullanılanlar' : 'Ekranlar ve işlemler', [
                  for (final h in hedef) Satir(baslik: h.ad, alt: h.alt, ikon: h.ikon, onTap: () => h.ac(context)),
                ]),
              if (kisi.isNotEmpty)
                grup('Personel', [
                  for (final p in kisi)
                    Satir(baslik: p.s('name'), alt: p.s('position').isEmpty ? 'Görev, vardiya, izin' : p.s('position'), ikon: Icons.person_rounded, onTap: () => _kisiAc(p)),
                ]),
              if (_stok.isNotEmpty || _stokAraniyor)
                grup('Stok', [
                  if (_stokAraniyor && _stok.isEmpty) const Padding(padding: EdgeInsets.all(14), child: Iskelet(yukseklik: 40)),
                  for (final s in _stok)
                    Satir(
                      baslik: s.s('ad'),
                      alt: '${s.s('miktar', '0')} ${s.s('birim')}${s.s('paket').isNotEmpty ? ' · ${s.s('paket')}' : ''}',
                      ikon: Icons.inventory_2_rounded,
                      ikonRenk: stokDurumu(r, s.s('durum', 'iyi')).renk,
                      onTap: () => stokKalemAc(context, s),
                    ),
                ]),
              if (rapor.isNotEmpty)
                grup('Raporlar', [
                  for (final t in rapor)
                    Satir(baslik: t.baslik, alt: t.grup.ad, ikon: t.grup.ikon, onTap: () => git(context, RaporEkrani(tanim: t, donem: Donem.hazir(DonemTur.bugun)))),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}
