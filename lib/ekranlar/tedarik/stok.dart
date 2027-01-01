import 'package:flutter/material.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import 'stok_islem.dart';
import 'tedarik_ortak.dart';

/// STOK: GET /api/v1/tedarik/stok?depo=&durum=(''|uyari)&ara=
class StokEkrani extends StatefulWidget {
  const StokEkrani({super.key, this.uyari = false, this.depo});
  final bool uyari;
  final int? depo;
  @override
  State<StokEkrani> createState() => _StokEkraniState();
}

class _StokEkraniState extends State<StokEkrani> {
  static const _yol = '/api/v1/tedarik/stok';
  Map<String, dynamic>? _v;
  Object? _hata;
  late bool _uyari = widget.uyari;
  late int? _depo = widget.depo;
  String _ara = '';
  int _istek = 0;
  bool _yukleniyor = false;

  Map<String, dynamic> get _sorgu => {
        if (_depo != null) 'depo': _depo,
        if (_uyari) 'durum': 'uyari',
        if (_ara.isNotEmpty) 'ara': _ara,
      };

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit(_yol, sorgu: _sorgu.isEmpty ? null : _sorgu);
    if (o is Map) _v = Map<String, dynamic>.from(o);
    _yukle();
  }

  Future<void> _yukle() async {
    final no = ++_istek;
    setState(() {
      _hata = null;
      _yukleniyor = true;
    });
    try {
      final r = await Uyg.api.get(_yol, sorgu: _sorgu.isEmpty ? null : _sorgu);
      if (!mounted || no != _istek) return;
      setState(() {
        _v = r is Map ? Map<String, dynamic>.from(r) : {};
        _yukleniyor = false;
      });
    } catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final v = _v;
    final depolar = v?.l('depolar') ?? const <Map<String, dynamic>>[];
    final sayim = v?.m('sayim') ?? const <String, dynamic>{};
    final liste = v?.l('veri') ?? const <Map<String, dynamic>>[];
    return PaSayfa(
      baslik: 'Stok',
      alt: v == null ? null : '${Bicim.sayi(sayim.i('toplam'))} kalem · ${Bicim.para(sayim.i('deger_minor'), tam: true)}',
      geri: true,
      yenile: _yukle,
      children: [
        if (depolar.length > 1) ...[
          FiltreSeridi<int?>(
            secenekler: [(null, 'Tüm depolar', Icons.warehouse_rounded), for (final d in depolar) (d.i('id'), d.s('ad'), null)],
            secili: _depo,
            degisti: (d) {
              setState(() => _depo = d);
              _yukle();
            },
          ),
          const SizedBox(height: 10),
        ],
        if (v != null)
          Row(children: [
            Expanded(child: KucukDeger('Kritik', Bicim.sayi(sayim.i('kritik')), ikon: Icons.error_rounded, renk: sayim.i('kritik') > 0 ? r.eksi : null)),
            const SizedBox(width: 8),
            Expanded(child: KucukDeger('Düşük', Bicim.sayi(sayim.i('dusuk')), ikon: Icons.trending_down_rounded, renk: sayim.i('dusuk') > 0 ? r.uyari : null)),
            const SizedBox(width: 8),
            Expanded(child: KucukDeger('Değer', Bicim.paraKisa(sayim.i('deger_minor')), ikon: Icons.savings_rounded, renk: r.arti)),
          ]),
        if (v != null) const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: AramaKutusu(
              ipucu: 'Kalem ara',
              degisti: (s) {
                if (s == _ara) return;
                _ara = s;
                _yukle();
              },
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: SecimCipi(
            yazi: 'Uyarılar',
            ikon: Icons.warning_amber_rounded,
            secili: _uyari,
            renk: r.uyari,
            onTap: () {
              setState(() => _uyari = !_uyari);
              _yukle();
            },
          ),
          ),
        ]),
        if (v != null && (TedarikDurum.durum.value?.b('islem') ?? false)) ...[
          const SizedBox(height: 10),
          const BilgiNotu('Stok eklemek, düşmek, saymak ya da fire yazmak için kaleme dokunun.', ikon: Icons.touch_app_outlined),
        ],
        const SizedBox(height: 12),
        if (v == null && _hata != null)
          PaKart(child: HataDurum(hata: _hata!, yenile: _yukle))
        else if (v == null)
          const Column(children: [Iskelet(yukseklik: 56), SizedBox(height: 8), Iskelet(yukseklik: 56), SizedBox(height: 8), Iskelet(yukseklik: 56)])
        else if (liste.isEmpty)
          PaKart(
            child: BosDurum(
              baslik: _uyari ? 'Uyarı yok' : (_ara.isEmpty ? 'Stok kalemi yok' : '“$_ara” bulunamadı'),
              mesaj: _uyari ? 'Bütün kalemler yeterli seviyede.' : null,
              ikon: _uyari ? Icons.check_circle_outline_rounded : Icons.inventory_2_rounded,
            ),
          )
        else
          AnimatedOpacity(
            opacity: _yukleniyor ? .55 : 1,
            duration: Hareket.kisa,
            child: SatirGrubu([
              for (final s in liste)
                InkWell(
                  onTap: () async {
                    if (await stokKalemAc(context, s)) _yukle();
                  },
                  child: StokSatiri(s),
                ),
            ]),
          ),
        if (liste.length >= 500)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('İlk 500 kalem gösteriliyor · aramayla daraltın', textAlign: TextAlign.center, style: TextStyle(color: r.silik, fontSize: 12)),
          ),
      ],
    );
  }
}

/* ═════════════════════════ Transferler ═════════════════════════ */

/// DEPO TRANSFERLERİ: GET /api/v1/tedarik/transferler (son 60).
class TransferlerEkrani extends StatefulWidget {
  const TransferlerEkrani({super.key});
  @override
  State<TransferlerEkrani> createState() => _TransferlerEkraniState();
}

class _TransferlerEkraniState extends State<TransferlerEkrani> {
  static const _yol = '/api/v1/tedarik/transferler';
  Map<String, dynamic>? _v;
  Object? _hata;

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit(_yol);
    if (o is Map) _v = Map<String, dynamic>.from(o);
    _yukle();
  }

  Future<void> _yukle() async {
    setState(() => _hata = null);
    try {
      final r = await Uyg.api.get(_yol);
      if (!mounted) return;
      setState(() => _v = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final v = _v;
    final liste = v?.l('veri') ?? const <Map<String, dynamic>>[];
    return PaSayfa(
      baslik: 'Depo transferleri',
      alt: v == null ? null : 'Son ${liste.length} hareket',
      geri: true,
      yenile: _yukle,
      children: [
        if (v == null && _hata != null)
          PaKart(child: HataDurum(hata: _hata!, yenile: _yukle))
        else if (v == null)
          const Column(children: [Iskelet(yukseklik: 84), SizedBox(height: 8), Iskelet(yukseklik: 84)])
        else if (liste.isEmpty)
          const PaKart(child: BosDurum(baslik: 'Transfer yok', mesaj: 'Depolar arası aktarımlar burada görünür.', ikon: Icons.swap_horiz_rounded))
        else
          for (final (i, t) in liste.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Belirme(
                sira: i,
                child: PaKart(
                  padding: const EdgeInsets.all(12),
                  etiket: '${t.s('kalem')}, ${t.s('miktar')}, ${t.s('kaynak')} deposundan ${t.s('hedef')} deposuna',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text(t.s('kalem'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: r.metin))),
                      Text(t.s('miktar'), style: gosterim(15, renk: r.metin)),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Flexible(child: _DepoEtiketi(t.s('kaynak', '—'))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 16, color: r.birincil)),
                      Flexible(child: _DepoEtiketi(t.s('hedef', '—'), hedef: true)),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (DateTime.tryParse(t.s('zaman')) != null) Bicim.tarihSaat(DateTime.parse(t.s('zaman'))),
                        if (t.s('kim').isNotEmpty) t.s('kim'),
                        if (t.i('deger_minor') > 0) Bicim.para(t.i('deger_minor')),
                      ].join(' · '),
                      style: TextStyle(color: r.silik, fontSize: 12),
                    ),
                    if (t.s('aciklama').isNotEmpty) Text(t.s('aciklama'), style: TextStyle(color: r.soluk, fontSize: 12.5)),
                  ]),
                ),
              ),
            ),
      ],
    );
  }
}

class _DepoEtiketi extends StatelessWidget {
  const _DepoEtiketi(this.ad, {this.hedef = false});
  final String ad;
  final bool hedef;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: hedef ? r.birincilYumusak : r.ic, borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.warehouse_rounded, size: 13, color: hedef ? r.birincil : r.soluk),
        const SizedBox(width: 4),
        Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: hedef ? r.birincil : r.soluk, fontSize: 12, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}
