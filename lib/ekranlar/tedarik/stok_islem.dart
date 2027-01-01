import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import 'tedarik_ortak.dart';

/// STOK İŞLEMLERİ (2027-01-01) — faturasız stok hareketi.
///   GET  /api/v1/tedarik/kalem/{id}  → kalem, depo bakiyeleri, son 30 hareket
///   POST /api/v1/tedarik/hareket     → islem: giris | dusur | sayim | fire
/// Konsol "Stok durumu" ile aynı kurallar: gerekçe zorunlu (ekle/düş), düşürme ve fire
/// depodakini aşamaz, her işlem defterde yeni satır olur (silinmez, kim yaptı görünür).
enum StokIslem {
  giris('giris', 'Ekle', Icons.add_circle_outline_rounded, 'Stoğa ekle'),
  dusur('dusur', 'Düş', Icons.remove_circle_outline_rounded, 'Stoktan düş'),
  sayim('sayim', 'Say', Icons.fact_check_outlined, 'Sayımı kaydet'),
  fire('fire', 'Fire', Icons.delete_sweep_outlined, 'Fireyi kaydet');

  const StokIslem(this.kod, this.ad, this.ikon, this.kaydet);
  final String kod;
  final String ad;
  final IconData ikon;
  final String kaydet;
}

/// Kalemi açar; işlem yapıldıysa true döner (liste tazelensin).
Future<bool> stokKalemAc(BuildContext context, Map<String, dynamic> s, {StokIslem? ilk}) async {
  final sonuc = await altSayfaAc<bool>(context, (_) => _StokKalem(ozet: s, ilk: ilk));
  return sonuc ?? false;
}

class _StokKalem extends StatefulWidget {
  const _StokKalem({required this.ozet, this.ilk});
  final Map<String, dynamic> ozet;
  final StokIslem? ilk;
  @override
  State<_StokKalem> createState() => _StokKalemState();
}

class _StokKalemState extends State<_StokKalem> {
  Map<String, dynamic>? _v;
  Object? _hata;
  StokIslem? _islem;
  final _miktar = TextEditingController();
  final _aciklama = TextEditingController();
  bool _paket = false;
  int? _depo;
  String _sebep = 'dokuldu';
  bool _mesgul = false;
  bool _degisti = false;
  String? _alanHata;

  int get _id => widget.ozet.i('id');
  Map<String, dynamic> get _kalem => _v?.m('kalem') ?? widget.ozet;
  bool get _islemYetki => TedarikDurum.durum.value?.b('islem') ?? TedarikDurum.yaz;
  bool get _fireYetki => TedarikDurum.durum.value?.b('fire') ?? TedarikDurum.yaz;

  List<StokIslem> get _izinli => [
        if (_islemYetki) ...[StokIslem.giris, StokIslem.dusur, StokIslem.sayim],
        if (_fireYetki) StokIslem.fire,
      ];

  Map<String, String> get _sebepler {
    final t = TedarikDurum.durum.value?.m('fire_sebepleri') ?? const {};
    if (t.isEmpty) return const {'dokuldu': 'Döküldü / düştü', 'bozuldu': 'Bozuldu', 'skt': 'Son kullanma tarihi geçti', 'kirildi': 'Kırıldı / hasar', 'diger': 'Diğer'};
    return {for (final e in t.entries) e.key: e.value.toString()};
  }

  @override
  void initState() {
    super.initState();
    _islem = widget.ilk != null && _izinli.contains(widget.ilk) ? widget.ilk : null;
    _yukle();
  }

  @override
  void dispose() {
    _miktar.dispose();
    _aciklama.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final r = await Uyg.api.get('/api/v1/tedarik/kalem/$_id');
      if (!mounted) return;
      setState(() {
        _v = r is Map ? Map<String, dynamic>.from(r) : {};
        _hata = null;
        final depolar = _v!.l('depolar');
        _depo ??= depolar.isEmpty ? null : (depolar.firstWhere((d) => d.b('varsayilan'), orElse: () => depolar.first)).i('id');
      });
    } catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  String get _birim => _kalem.s('birim');
  String get _paketAdi => _kalem.s('paket_adi');

  String? get _aciklamaIpucu => switch (_islem) {
        StokIslem.giris => 'Neden? örn. marketten alındı, devir',
        StokIslem.dusur => 'Neden? örn. şubeye verildi, personel',
        StokIslem.sayim => 'Not (isteğe bağlı)',
        StokIslem.fire => 'Not (isteğe bağlı)',
        null => null,
      };

  String get _miktarEtiketi => switch (_islem) {
        StokIslem.sayim => 'Saydığınız gerçek miktar',
        StokIslem.giris => 'Eklenecek miktar',
        StokIslem.dusur => 'Düşülecek miktar',
        _ => 'Fire miktarı',
      };

  Future<void> _kaydet() async {
    final islem = _islem;
    if (islem == null) return;
    final m = _miktar.text.trim();
    final a = _aciklama.text.trim();
    if (m.isEmpty) {
      setState(() => _alanHata = 'Miktarı yazın');
      return;
    }
    if ((islem == StokIslem.giris || islem == StokIslem.dusur) && a.isEmpty) {
      setState(() => _alanHata = 'Nedenini kısaca yazın');
      return;
    }
    setState(() {
      _mesgul = true;
      _alanHata = null;
    });
    try {
      final r = await Uyg.api.post('/api/v1/tedarik/hareket', {
        'islem': islem.kod,
        'item_id': _id,
        'miktar': m,
        if (_paket) 'paket': true,
        if (a.isNotEmpty) 'aciklama': a,
        if (islem != StokIslem.fire && _depo != null) 'warehouse_id': _depo,
        if (islem == StokIslem.fire) 'sebep': _sebep,
      });
      HapticFeedback.mediumImpact();
      final mesaj = r is Map ? Map<String, dynamic>.from(r).s('mesaj') : '';
      bildir('${islem.ad} kaydedildi', mesaj: mesaj.isEmpty ? null : mesaj);
      _degisti = true;
      TedarikDurum.tazele.value++;
      if (!mounted) return;
      setState(() {
        _mesgul = false;
        _islem = null;
        _miktar.clear();
        _aciklama.clear();
        _paket = false;
      });
      _yukle();
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _mesgul = false;
        _alanHata = e.yetkiYok ? 'Bu işlem için yetkiniz yok.' : e.mesaj;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _mesgul = false);
      hataBildir(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final k = _kalem;
    final depolar = _v?.l('depolar') ?? const <Map<String, dynamic>>[];
    final hareketler = _v?.l('hareketler') ?? const <Map<String, dynamic>>[];
    final islem = _islem;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (pop, _) {
        if (!pop) Navigator.of(context).pop(_degisti);
      },
      child: AltSayfa(
        baslik: k.s('ad'),
        alt: [
          '${k.s('miktar', '0')} ${k.s('birim')}',
          if (k.s('paket').isNotEmpty) k.s('paket'),
        ].join(' · '),
        ikon: Icons.inventory_2_rounded,
        dugmeler: islem == null
            ? null
            : KaydetDugmesi(yazi: islem.kaydet, ikon: islem.ikon, mesgul: _mesgul, onPressed: _mesgul ? null : _kaydet),
        children: [
          if (depolar.length > 1) ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in depolar)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: r.ic, borderRadius: BorderRadius.circular(10), border: Border.all(color: r.kenar)),
                  child: Text('${d.s('ad')}: ${d.s('miktar', '0')} ${k.s('birim')}', style: TextStyle(fontSize: 12.5, color: r.soluk, fontWeight: FontWeight.w600)),
                ),
            ]),
            const SizedBox(height: 14),
          ],
          if (_izinli.isNotEmpty) ...[
            const AlanBasligi('Ne yapmak istiyorsunuz?'),
            Row(children: [
              for (final (i, t) in _izinli.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _IslemDugmesi(t, secili: islem == t, onTap: () => setState(() {
                  _islem = islem == t ? null : t;
                  _alanHata = null;
                }))),
              ],
            ]),
            const SizedBox(height: 14),
          ] else
            const Padding(padding: EdgeInsets.only(bottom: 12), child: BilgiNotu('Stok işlemi için stok düzeltme yetkisi gerekir.', ikon: Icons.lock_outline_rounded)),
          if (islem != null) ..._form(r, islem, depolar),
          const SizedBox(height: 6),
          const AlanBasligi('Son hareketler'),
          if (_v == null && _hata != null)
            HataDurum(hata: _hata!, yenile: _yukle)
          else if (_v == null)
            const Column(children: [Iskelet(yukseklik: 48), SizedBox(height: 8), Iskelet(yukseklik: 48)])
          else if (hareketler.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Bu kalemde hareket yok.', style: TextStyle(color: r.silik, fontSize: 13)))
          else
            for (final (i, h) in hareketler.indexed) ...[if (i > 0) Divider(height: 1, color: r.kenar), _HareketSatiri(h)],
        ],
      ),
    );
  }

  List<Widget> _form(PaRenk r, StokIslem islem, List<Map<String, dynamic>> depolar) => [
        if (islem == StokIslem.sayim)
          const Padding(padding: EdgeInsets.only(bottom: 10), child: BilgiNotu('Rafta saydığınız miktarı yazın; aradaki fark düzeltme olarak işlenir.', ikon: Icons.info_outline_rounded)),
        if (islem != StokIslem.fire && depolar.length > 1) ...[
          const AlanBasligi('Depo'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in depolar)
              SecimCipi(yazi: d.s('ad'), secili: _depo == d.i('id'), onTap: () => setState(() => _depo = d.i('id'))),
          ]),
          const SizedBox(height: 12),
        ],
        if (islem == StokIslem.fire) ...[
          const AlanBasligi('Sebep'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _sebepler.entries) SecimCipi(yazi: e.value, secili: _sebep == e.key, onTap: () => setState(() => _sebep = e.key)),
          ]),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _miktar,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          onChanged: (_) {
            if (_alanHata != null) setState(() => _alanHata = null);
          },
          decoration: InputDecoration(
            labelText: _miktarEtiketi,
            suffixText: _paket ? _paketAdi : _birim,
            prefixIcon: Icon(islem.ikon),
          ),
        ),
        if (_paketAdi.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            SecimCipi(yazi: _birim, secili: !_paket, onTap: () => setState(() => _paket = false)),
            SecimCipi(yazi: '$_paketAdi (${_kalem.s('paket_miktar')} $_birim)', secili: _paket, onTap: () => setState(() => _paket = true)),
          ]),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _aciklama,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_alanHata != null) setState(() => _alanHata = null);
          },
          decoration: InputDecoration(labelText: _aciklamaIpucu, counterText: ''),
        ),
        if (_alanHata != null) ...[
          const SizedBox(height: 8),
          Text(_alanHata!, style: TextStyle(color: r.eksi, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
      ];
}

class _IslemDugmesi extends StatelessWidget {
  const _IslemDugmesi(this.t, {required this.secili, required this.onTap});
  final StokIslem t;
  final bool secili;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final renk = switch (t) {
      StokIslem.giris => r.arti,
      StokIslem.dusur => r.uyari,
      StokIslem.sayim => r.birincil,
      StokIslem.fire => r.eksi,
    };
    return Semantics(
      button: true,
      selected: secili,
      label: t.ad,
      excludeSemantics: true,
      child: Material(
        color: secili ? renk.withValues(alpha: r.koyu ? .28 : .14) : r.ic,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            height: 64,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: secili ? renk : r.kenar, width: secili ? 1.5 : 1)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(t.ikon, color: renk, size: 22),
              const SizedBox(height: 4),
              Text(t.ad, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: secili ? renk : r.metin)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _HareketSatiri extends StatelessWidget {
  const _HareketSatiri(this.h);
  final Map<String, dynamic> h;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final arti = h.i('yon') >= 0;
    final alt = [h.s('zaman'), if (h.s('kim').isNotEmpty) h.s('kim'), if (h.s('depo').isNotEmpty) h.s('depo')].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(h.s('tur'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: r.metin)),
            const SizedBox(height: 2),
            Text(alt, style: TextStyle(color: r.silik, fontSize: 12)),
            if (h.s('aciklama').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(h.s('aciklama'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.soluk, fontSize: 12)),
              ),
          ]),
        ),
        const SizedBox(width: 10),
        Text(h.s('miktar'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: arti ? r.arti : r.eksi)),
      ]),
    );
  }
}
