import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import 'tedarik/belge.dart' show belgeAc;

/// PATRON ASİSTANI (2026-12-01) — analiz tabanlı, salt-okur.
///
/// İki parça:
///   1) BRİFİNG — açılışta /api/v1/boss/asistan/brifing: ana göstergeler
///      (bugün · 7 gün · ay sonu tahmini) + çok boyutlu içgörüler. Her kart
///      dokununca ilgili derin soruyu sorar.
///   2) SOHBET — serbest Türkçe soru /api/v1/boss/asistan/sor: kural tabanlı
///      yanıt (metin, bölümler, tablo, kartlar, öneriler). Hiçbir değişiklik
///      yapmaz; sunucu yalnız okur.
class AsistanEkrani extends StatefulWidget {
  const AsistanEkrani({super.key});

  @override
  State<AsistanEkrani> createState() => _AsistanEkraniState();
}

class _Mesaj {
  _Mesaj.ben(this.soru)
      : yanit = null,
        benMi = true;
  _Mesaj.asistan(this.yanit)
      : soru = '',
        benMi = false;
  final String soru;
  final Map<String, dynamic>? yanit;
  final bool benMi;
}

class _AsistanEkraniState extends State<AsistanEkrani> {
  final _kutu = TextEditingController();
  final _kaydirma = ScrollController();
  final _odak = FocusNode();

  Map<String, dynamic>? _brifing;
  List<Map<String, dynamic>> _komutlar = const [];
  List<String> _ornekler = const [];
  final List<_Mesaj> _sohbet = [];
  Object? _hata;
  bool _yukleniyor = true;
  bool _soruluyor = false;

  @override
  void initState() {
    super.initState();
    _brifingYukle();
  }

  @override
  void dispose() {
    _kutu.dispose();
    _kaydirma.dispose();
    _odak.dispose();
    super.dispose();
  }

  Future<void> _brifingYukle() async {
    setState(() {
      _yukleniyor = true;
      _hata = null;
    });
    try {
      final r = await Uyg.api.get('/api/v1/boss/asistan/brifing', zamanAsimi: const Duration(seconds: 60));
      if (!mounted) return;
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      setState(() {
        _brifing = m.m('brifing');
        _komutlar = m.l('komutlar');
        _ornekler = (m['ornekler'] is List) ? (m['ornekler'] as List).map((e) => e.toString()).toList() : const [];
        _yukleniyor = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hata = e;
        _yukleniyor = false;
      });
    }
  }

  Future<void> _sor(String soru) async {
    soru = soru.trim();
    if (soru.isEmpty || _soruluyor) {
      // Boş gönderimde de klavye kapanır (önceden açık kalıyordu).
      _odak.unfocus();
      return;
    }
    _kutu.clear();
    _odak.unfocus();
    setState(() {
      _sohbet.add(_Mesaj.ben(soru));
      _soruluyor = true;
    });
    _dibeKay();
    try {
      final r = await Uyg.api.post('/api/v1/boss/asistan/sor', {'soru': soru});
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      if (!mounted) return;
      setState(() => _sohbet.add(_Mesaj.asistan(m)));
    } catch (e) {
      if (!mounted) return;
      final kod = e is ApiHata ? e.kod : 0;
      setState(() => _sohbet.add(_Mesaj.asistan({
            'cevap': kod == 429
                ? 'Çok sık soru soruldu; biraz sonra tekrar deneyin.'
                : 'Yanıt alınamadı. Bağlantınızı kontrol edip tekrar deneyin.',
            'anlasildi': false,
          })));
    } finally {
      if (mounted) setState(() => _soruluyor = false);
      _dibeKay();
    }
  }

  void _dibeKay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_kaydirma.hasClients) {
        _kaydirma.animateTo(_kaydirma.position.maxScrollExtent, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ust = MediaQuery.paddingOf(context).top;
    final altGuvenli = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Column(
        children: [
          // Başlık şeridi
          Container(
            padding: EdgeInsets.fromLTRB(16, ust + 10, 16, 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(gradient: Marka.grad, borderRadius: Marka.yaricap),
                child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(header: true, child: Text('Asistan', style: gosterim(22, renk: r.metin))),
                  Text('İşletmeni tanıyan analiz · yalnız okur', style: TextStyle(color: r.silik, fontSize: 12.5)),
                ]),
              ),
              if (_sohbet.isNotEmpty)
                IconButton(
                  tooltip: 'Sohbeti temizle',
                  onPressed: () => setState(_sohbet.clear),
                  icon: Icon(Icons.restart_alt_rounded, color: r.silik),
                ),
            ]),
          ),
          Expanded(
            child: _yukleniyor
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _brifingYukle,
                    child: ListView(
                      controller: _kaydirma,
                      // Klavye: listeyi kaydırınca kapanır (iOS'ta çok satırlı kutuda kapatma tuşu yok).
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _govde(r)),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          _giris(r, altGuvenli),
        ],
      ),
    );
  }

  List<Widget> _govde(PaRenk r) {
    final b = <Widget>[];
    if (_hata != null && _brifing == null) {
      b.add(PaKart(
        renk: r.eksi.withValues(alpha: .08),
        child: Row(children: [
          Icon(Icons.wifi_off_rounded, color: r.eksi),
          const SizedBox(width: 10),
          Expanded(child: Text('Analiz yüklenemedi: ${_hata is ApiHata ? (_hata as ApiHata).mesaj : _hata}', style: TextStyle(fontSize: 13, color: r.metin))),
        ]),
      ));
    }

    final br = _brifing;
    if (br != null && _sohbet.isEmpty) {
      final gostergeler = br.l('gostergeler');
      final icgoruler = br.l('icgoruler');
      if (gostergeler.isNotEmpty) {
        b.add(const BolumBasligi('Bir bakışta', alt: 'Dokununca derinine inerim', ikon: Icons.insights_rounded));
        b.add(_GostergeIzgara(gostergeler: gostergeler, sor: _sor));
        b.add(const SizedBox(height: 16));
      }
      if (icgoruler.isNotEmpty) {
        b.add(const BolumBasligi('İçgörüler', alt: 'Verinin söyledikleri', ikon: Icons.lightbulb_rounded));
        for (final ic in icgoruler) {
          b.add(Padding(padding: const EdgeInsets.only(bottom: 10), child: _IcgoruKarti(ic: ic, sor: _sor)));
        }
      }
      if (br.s('kaynak').isNotEmpty) {
        b.add(const SizedBox(height: 4));
        b.add(Text(br.s('kaynak'), style: TextStyle(fontSize: 11.5, color: r.silik, height: 1.4)));
      }
      b.add(const SizedBox(height: 16));
      b.add(_SoruOnerileri(ornekler: _ornekler, sor: _sor));
    }

    // Sohbet geçmişi
    for (final m in _sohbet) {
      b.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: m.benMi ? _BenBalonu(soru: m.soru) : _YanitKarti(yanit: m.yanit!, sor: _sor),
      ));
    }
    if (_soruluyor) {
      b.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          const SizedBox(width: 4),
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: context.pa.birincil)),
          const SizedBox(width: 10),
          Text('Analiz ediliyor…', style: TextStyle(color: context.pa.silik, fontSize: 13)),
        ]),
      ));
    }
    return b;
  }

  Widget _giris(PaRenk r, double altGuvenli) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + (altGuvenli > 0 ? altGuvenli : 4)),
      decoration: BoxDecoration(
        color: r.kart,
        border: Border(top: BorderSide(color: r.kenar)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_komutlar.isNotEmpty)
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _komutlar.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final k = _komutlar[i];
                return _Cip(ad: k.s('ad'), onTap: _soruluyor ? null : () => _sor(k.s('soru')));
              },
            ),
          ),
        if (_komutlar.isNotEmpty) const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _kutu,
              focusNode: _odak,
              textInputAction: TextInputAction.send,
              minLines: 1,
              maxLines: 4,
              onSubmitted: _sor,
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              decoration: InputDecoration(
                hintText: 'Bir şey sor — "dün ciro ne kadardı?"',
                filled: true,
                fillColor: r.zemin,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: Marka.yaricap, borderSide: BorderSide(color: r.kenar)),
                enabledBorder: OutlineInputBorder(borderRadius: Marka.yaricap, borderSide: BorderSide(color: r.kenar)),
                focusedBorder: OutlineInputBorder(borderRadius: Marka.yaricap, borderSide: BorderSide(color: r.birincil, width: 1.5)),
              ),
            ),
          ),
          // Klavye açıkken görünür "klavyeyi kapat" (iOS çok satırlı kutuda tuş yok).
          ListenableBuilder(
            listenable: _odak,
            builder: (_, _) => _odak.hasFocus
                ? IconButton(
                    tooltip: 'Klavyeyi kapat',
                    onPressed: _odak.unfocus,
                    icon: Icon(Icons.keyboard_hide_rounded, color: r.soluk),
                  )
                : const SizedBox(width: 8),
          ),
          Material(
            color: r.birincil,
            borderRadius: Marka.yaricap,
            child: InkWell(
              borderRadius: Marka.yaricap,
              onTap: _soruluyor ? null : () => _sor(_kutu.text),
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

/* ============================ Parçalar ============================ */

Color _tonRenk(BuildContext c, String ton) => switch (ton) {
      'iyi' => c.pa.arti,
      'kotu' => c.pa.eksi,
      _ => c.pa.silik,
    };

class _GostergeIzgara extends StatelessWidget {
  const _GostergeIzgara({required this.gostergeler, required this.sor});
  final List<Map<String, dynamic>> gostergeler;
  final void Function(String) sor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, k) {
      final sutun = k.maxWidth > 520 ? 3 : 2;
      final g = (k.maxWidth - (sutun - 1) * 10) / sutun;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final m in gostergeler) SizedBox(width: g, child: _GostergeKutu(m: m, sor: sor)),
        ],
      );
    });
  }
}

class _GostergeKutu extends StatelessWidget {
  const _GostergeKutu({required this.m, required this.sor});
  final Map<String, dynamic> m;
  final void Function(String) sor;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ton = m.s('ton', 'notr');
    final deg = m.s('degisim');
    final derin = m.s('derin');
    return PaKart(
      padding: const EdgeInsets.all(13),
      onTap: derin.isEmpty ? null : () => sor(derin),
      etiket: m.s('baslik'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(m.s('baslik'), style: TextStyle(fontSize: 11.5, color: r.silik, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 6),
        Text(m.s('deger'), style: gosterim(18, renk: r.metin)),
        const SizedBox(height: 4),
        Row(children: [
          if (deg.isNotEmpty) ...[
            Icon(ton == 'iyi' ? Icons.trending_up_rounded : ton == 'kotu' ? Icons.trending_down_rounded : Icons.trending_flat_rounded,
                size: 14, color: _tonRenk(context, ton)),
            const SizedBox(width: 3),
            Text(deg, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _tonRenk(context, ton))),
          ],
        ]),
        if (m.s('alt').isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(m.s('alt'), style: TextStyle(fontSize: 10.5, color: r.silik), maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }
}

class _IcgoruKarti extends StatelessWidget {
  const _IcgoruKarti({required this.ic, required this.sor});
  final Map<String, dynamic> ic;
  final void Function(String) sor;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final ton = ic.s('ton', 'notr');
    final renk = _tonRenk(context, ton);
    final derin = ic.s('derin');
    return PaKart(
      onTap: derin.isEmpty ? null : () => sor(derin),
      etiket: ic.s('baslik'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 8, height: 8, margin: const EdgeInsets.only(top: 5, right: 9), decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
          Expanded(child: Text(ic.s('baslik'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: r.metin))),
          if (derin.isNotEmpty) Icon(Icons.chevron_right_rounded, color: r.silik, size: 20),
        ]),
        if (ic.s('metin').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(ic.s('metin'), style: TextStyle(fontSize: 13, color: r.metin.withValues(alpha: .85), height: 1.45)),
        ],
      ]),
    );
  }
}

class _SoruOnerileri extends StatelessWidget {
  const _SoruOnerileri({required this.ornekler, required this.sor});
  final List<String> ornekler;
  final void Function(String) sor;

  @override
  Widget build(BuildContext context) {
    if (ornekler.isEmpty) return const SizedBox.shrink();
    final r = context.pa;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Şunları sorabilirsin', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: r.silik)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in ornekler.take(8)) _Cip(ad: o, onTap: () => sor(o), dolu: false),
      ]),
    ]);
  }
}

class _BenBalonu extends StatelessWidget {
  const _BenBalonu({required this.soru});
  final String soru;
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(gradient: Marka.grad, borderRadius: BorderRadius.circular(Marka.kose)),
        child: Text(soru, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35)),
      ),
    );
  }
}

class _YanitKarti extends StatelessWidget {
  const _YanitKarti({required this.yanit, required this.sor});
  final Map<String, dynamic> yanit;
  final void Function(String) sor;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final parcalar = <Widget>[];

    final cevap = yanit.s('cevap');
    if (cevap.isNotEmpty) {
      parcalar.add(Text(cevap, style: TextStyle(fontSize: 14, color: r.metin, height: 1.45, fontWeight: FontWeight.w600)));
    }

    // Maddeler (ton'lu)
    for (final md in yanit.l('maddeler')) {
      parcalar.add(_madde(context, md));
    }

    // Bölümler
    for (final bl in yanit.l('bolumler')) {
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(Text(bl.s('baslik'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: r.metin)));
      for (final md in bl.l('maddeler')) {
        parcalar.add(_madde(context, md));
      }
    }

    // Tavsiyeler
    for (final tv in yanit.l('tavsiyeler')) {
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(_tavsiye(context, tv));
    }

    // Kartlar (adisyon/ürün özetleri)
    for (final kt in yanit.l('kartlar').take(4)) {
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(_kart(context, kt));
    }

    // Tablo
    final tablo = yanit.m('tablo');
    if (tablo.isNotEmpty && tablo['satirlar'] is List && (tablo['satirlar'] as List).isNotEmpty) {
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(_tablo(context, tablo));
    }

    // Grafik — basit yatay çubuk
    final grafik = yanit.m('grafik');
    if (grafik.isNotEmpty && grafik['seri'] is List && (grafik['seri'] as List).isNotEmpty) {
      parcalar.add(const SizedBox(height: 10));
      parcalar.add(_grafik(context, grafik));
    }

    // Adımlar (nasıl hesaplandı)
    final adimlar = (yanit['adimlar'] is List) ? (yanit['adimlar'] as List).map((e) => e.toString()).toList() : const <String>[];
    if (adimlar.isNotEmpty) {
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(_adimlar(context, adimlar));
    }

    // Kaynak
    final kaynak = yanit.m('kaynak');
    if (kaynak.isNotEmpty && kaynak.s('neye').isNotEmpty) {
      final donem = kaynak.s('donem');
      final kaynakMetin = donem.isEmpty ? kaynak.s('neye') : '${kaynak.s('neye')} · $donem';
      parcalar.add(const SizedBox(height: 8));
      parcalar.add(Text(kaynakMetin, style: TextStyle(fontSize: 11, color: r.silik, height: 1.4)));
    }

    // İndirme düğmeleri (malzeme tüketimi PDF / Excel): oturum çereziyle
    // indirilir, cihazın görüntüleyicisinde açılır.
    final indirmeler = yanit.l('indirmeler');
    if (indirmeler.isNotEmpty) {
      parcalar.add(const SizedBox(height: 10));
      parcalar.add(Wrap(spacing: 8, runSpacing: 8, children: [
        for (final d in indirmeler.take(3)) _IndirDugme(d: d),
      ]));
    }

    // Öneriler (takip)
    final oneriler = (yanit['oneriler'] is List) ? (yanit['oneriler'] as List).map((e) => e.toString()).toList() : const <String>[];
    if (oneriler.isNotEmpty) {
      parcalar.add(const SizedBox(height: 10));
      parcalar.add(Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in oneriler.take(6)) _Cip(ad: o, onTap: () => sor(o), dolu: false),
      ]));
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .95),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: r.kart, borderRadius: BorderRadius.circular(Marka.kose), border: Border.all(color: r.kenar)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: parcalar),
      ),
    );
  }

  Widget _madde(BuildContext c, Map<String, dynamic> md) {
    final r = c.pa;
    final renk = _tonRenk(c, md.s('ton', 'notr'));
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 6, height: 6, margin: const EdgeInsets.only(top: 6, right: 8), decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
        Expanded(child: Text(md.s('t'), style: TextStyle(fontSize: 13, color: r.metin, height: 1.4))),
      ]),
    );
  }

  Widget _tavsiye(BuildContext c, Map<String, dynamic> tv) {
    final r = c.pa;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(color: r.birincilYumusak, borderRadius: Marka.yaricap, border: Border.all(color: r.birincil.withValues(alpha: .25))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.tips_and_updates_rounded, size: 16, color: r.birincil),
          const SizedBox(width: 6),
          Expanded(child: Text(tv.s('baslik'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: r.metin))),
          if (tv.s('etki').isNotEmpty)
            Text(tv.s('etki'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: r.birincil)),
        ]),
        if (tv.s('neden').isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(tv.s('neden'), style: TextStyle(fontSize: 12, color: r.metin.withValues(alpha: .8), height: 1.4)),
        ],
        if (tv.s('yap').isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('→ ${tv.s('yap')}', style: TextStyle(fontSize: 12, color: r.metin, height: 1.4, fontWeight: FontWeight.w600)),
        ],
      ]),
    );
  }

  Widget _kart(BuildContext c, Map<String, dynamic> kt) {
    final r = c.pa;
    final satirlar = kt.l('satirlar');
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(color: r.zemin, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(kt.s('baslik'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: r.metin))),
          if (kt.s('tutar').isNotEmpty) Text(kt.s('tutar'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: r.metin)),
        ]),
        if (kt.s('alt').isNotEmpty) Text(kt.s('alt'), style: TextStyle(fontSize: 11.5, color: r.silik)),
        for (final s in satirlar.take(8))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              Text('${s.i('adet')}× ', style: TextStyle(fontSize: 12, color: r.silik)),
              Expanded(child: Text(s.s('ad'), style: TextStyle(fontSize: 12.5, color: r.metin))),
              if (s.s('tutar').isNotEmpty) Text(s.s('tutar'), style: TextStyle(fontSize: 12.5, color: r.silik)),
            ]),
          ),
      ]),
    );
  }

  Widget _tablo(BuildContext c, Map<String, dynamic> tablo) {
    final r = c.pa;
    final basliklar = (tablo['basliklar'] is List) ? (tablo['basliklar'] as List).map((e) => e.toString()).toList() : const <String>[];
    final satirlar = (tablo['satirlar'] as List).whereType<List>().toList();
    return Container(
      decoration: BoxDecoration(color: r.zemin, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        if (tablo['baslik'] != null && tablo.s('baslik').isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text(tablo.s('baslik'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: r.metin))),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 44,
            columnSpacing: 20,
            horizontalMargin: 12,
            columns: [for (final b in basliklar) DataColumn(label: Text(b, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: r.silik)))],
            rows: [
              for (final sat in satirlar.take(30))
                DataRow(cells: [
                  for (var i = 0; i < basliklar.length; i++)
                    DataCell(Text(i < sat.length ? sat[i].toString() : '', style: TextStyle(fontSize: 12.5, color: r.metin))),
                ]),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _grafik(BuildContext c, Map<String, dynamic> grafik) {
    final r = c.pa;
    final seri = (grafik['seri'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final enb = seri.fold<double>(0, (p, e) => (e.d('deger') ?? 0) > p ? (e.d('deger') ?? 0) : p);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (grafik.s('baslik').isNotEmpty) Text(grafik.s('baslik'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: r.silik)),
      const SizedBox(height: 6),
      for (final e in seri.take(8))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(e.s('etiket'), style: TextStyle(fontSize: 12, color: r.metin), maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text(e.s('metin'), style: TextStyle(fontSize: 11.5, color: r.silik)),
            ]),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: enb > 0 ? ((e.d('deger') ?? 0) / enb).clamp(0.0, 1.0) : 0,
                minHeight: 7,
                backgroundColor: r.kenar,
                valueColor: AlwaysStoppedAnimation(r.birincil),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _adimlar(BuildContext c, List<String> adimlar) {
    final r = c.pa;
    return Theme(
      data: Theme.of(c).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 4, bottom: 4),
        dense: true,
        title: Text('Nasıl hesaplandı', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: r.silik)),
        children: [
          for (final a in adimlar)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('• ', style: TextStyle(color: r.silik, fontSize: 12.5)),
                Expanded(child: Text(a, style: TextStyle(fontSize: 12.5, color: r.metin.withValues(alpha: .8), height: 1.4))),
              ]),
            ),
        ],
      ),
    );
  }
}

class _Cip extends StatelessWidget {
  const _Cip({required this.ad, required this.onTap, this.dolu = true});
  final String ad;
  final VoidCallback? onTap;
  final bool dolu;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Material(
      color: dolu ? r.birincilYumusak : r.zemin,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: dolu ? Colors.transparent : r.kenar)),
          child: Text(ad, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: dolu ? r.birincil : r.metin)),
        ),
      ),
    );
  }
}

/// Asistan yanıtındaki dosya indirme düğmesi (PDF / Excel).
class _IndirDugme extends StatefulWidget {
  const _IndirDugme({required this.d});
  final Map<String, dynamic> d;
  @override
  State<_IndirDugme> createState() => _IndirDugmeState();
}

class _IndirDugmeState extends State<_IndirDugme> {
  bool _mesgul = false;

  Future<void> _ac() async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    try {
      await belgeAc({
        'url': widget.d.s('url'),
        'ad': widget.d.s('dosya', widget.d.s('bicim') == 'pdf' ? 'malzeme-tuketimi.pdf' : 'malzeme-tuketimi.xlsx'),
        'mime': widget.d.s('mime'),
        'id': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      });
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final pdf = widget.d.s('bicim') == 'pdf';
    return Material(
      color: r.birincilYumusak,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: _mesgul ? null : _ac,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (_mesgul)
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: r.birincil))
            else
              Icon(pdf ? Icons.picture_as_pdf_rounded : Icons.table_chart_rounded, size: 17, color: r.birincil),
            const SizedBox(width: 6),
            Text(widget.d.s('ad', pdf ? 'PDF indir' : 'Excel indir'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: r.birincil)),
          ]),
        ),
      ),
    );
  }
}
