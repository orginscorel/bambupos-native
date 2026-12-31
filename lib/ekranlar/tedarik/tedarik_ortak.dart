import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/ortak.dart';
import '../../ortak/ust_serit.dart' show KapakIzgarasi;
import '../kabuk.dart' show git;
import 'faturalar.dart';
import 'tedarikciler.dart' show TedarikciDetayEkrani;

/// STOK & TEDARİK — ortak durum, biçim yardımcıları ve liste satırları.
///
/// Sunucu: /api/v1/tedarik/* (stok eklentisi kapalıysa 404 → bölüm gizli).
/// Yetki: GET /tedarik/durum → {gor, yaz, odeme, okuma, turler, odeme_sekilleri}.
class TedarikDurum {
  TedarikDurum._();

  static const _yol = '/api/v1/tedarik/durum';

  /// Son bilinen yetki yanıtı; null = bölüm gizli (eklenti kapalı / gor=false / henüz bilinmiyor).
  static final durum = ValueNotifier<Map<String, dynamic>?>(_onbellekten());

  /// Fatura eklenince / ödeme değişince listeler tazelensin.
  static final tazele = ValueNotifier<int>(0);

  static Future<void>? _suren;

  static Map<String, dynamic>? _onbellekten() {
    try {
      final v = Api.sonYanit(_yol);
      return _gecerli(v);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _gecerli(Object? v) {
    if (v is! Map) return null;
    final m = Map<String, dynamic>.from(v);
    if (m['acik'] == false || !m.b('gor')) return null;
    return m;
  }

  static bool get gorunur => durum.value != null;
  static bool get yaz => durum.value?.b('yaz') ?? false;
  static bool get odeme => durum.value?.b('odeme') ?? false;
  static bool get okuma => durum.value?.b('okuma') ?? false;
  static int get enCokMb => (durum.value?.i('en_cok_mb') ?? 0) > 0 ? durum.value!.i('en_cok_mb') : 15;

  static Map<String, String> get turler {
    final t = durum.value?.m('turler') ?? const {};
    if (t.isEmpty) return const {'fatura': 'Alış faturası', 'irsaliyeli_fatura': 'İrsaliyeli fatura', 'irsaliye': 'İrsaliye'};
    return {for (final e in t.entries) e.key: e.value.toString()};
  }

  static Map<String, String> get odemeSekilleri {
    final t = durum.value?.m('odeme_sekilleri') ?? const {};
    if (t.isEmpty) return const {'cash': 'Nakit (kasadan)', 'credit_card': 'Kart', 'transfer': 'Havale/EFT', 'other': 'Diğer'};
    return {for (final e in t.entries) e.key: e.value.toString()};
  }

  /// Yetkiyi sunucudan tazeler. 404/403 → gizli; bağlantı hatasında son bilinen korunur.
  static Future<void> yukle() => _suren ??= _yukle().whenComplete(() => _suren = null);

  static Future<void> _yukle() async {
    try {
      durum.value = _gecerli(await Uyg.api.get(_yol));
    } on ApiHata catch (e) {
      if (e.kod == 404 || e.kod == 403) durum.value = null;
    } catch (_) {}
  }

  /// İşletme değişince (çoklu hesap) önce önbellekten, sonra sunucudan.
  static void sifirla() {
    durum.value = _onbellekten();
    unawaited(yukle());
  }
}

/* ───────────────────────── Biçim ───────────────────────── */

final _tlBicim = RegExp(r'^\d+$');

/// TL sayısı → "1250,50" (gruplamasız, form alanı için).
String tlAlan(num? tl) {
  if (tl == null) return '';
  return tl.toStringAsFixed(2).replaceAll('.', ',');
}

/// Miktar → "2,5" (en çok 3 ondalık, sondaki sıfırlar atılır).
String miktarAlan(num? m) {
  if (m == null) return '';
  var s = m.toStringAsFixed(3);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s.replaceAll('.', ',');
}

/// Kullanıcının yazdığı tutar/miktar: "1.250,50" · "1250,5" · "1250.50" → 1250.5
double? sayiCoz(String? metin) {
  var s = (metin ?? '').trim().replaceAll(' ', '').replaceAll('₺', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    // "1.250" → bin ayırıcı
    s = s.replaceAll('.', '');
  }
  if (_tlBicim.hasMatch(s)) return double.parse(s);
  return double.tryParse(s);
}

/// "2026-12-18" → "18 Ara 2026" (yıl bu yılsa yazılmaz).
String gunYaz(String? ymd) {
  final d = Bicim.gunCoz(ymd);
  if (d == null) return '—';
  return d.year == DateTime.now().year ? Bicim.gunAyKisa(d) : '${Bicim.gunAyKisa(d)} ${d.year}';
}

/// Vade yazısı ve tonu: "3 gün gecikti" (eksi) · "Vadesi bugün" (uyarı) · "5 gün kaldı".
({String yazi, int ton}) vadeYazisi(String? vade, {bool odendi = false}) {
  final d = Bicim.gunCoz(vade);
  if (d == null) return (yazi: 'Vade yok', ton: 0);
  if (odendi) return (yazi: 'Vade ${gunYaz(vade)}', ton: 0);
  final n = DateTime.now();
  final fark = d.difference(DateTime(n.year, n.month, n.day)).inDays;
  if (fark < 0) return (yazi: '${-fark} gün gecikti', ton: -1);
  if (fark == 0) return (yazi: 'Vadesi bugün', ton: 1);
  if (fark == 1) return (yazi: 'Vadesi yarın', ton: 1);
  return (yazi: '$fark gün kaldı', ton: fark <= 7 ? 1 : 0);
}

/* ───────────────────────── Durum rozeti ───────────────────────── */

typedef DurumGorunum = ({String ad, IconData ikon, Color renk});

DurumGorunum faturaDurumu(PaRenk r, String durum) => switch (durum) {
      'odendi' => (ad: 'Ödendi', ikon: Icons.check_circle_rounded, renk: r.arti),
      'gecikti' => (ad: 'Gecikti', ikon: Icons.error_rounded, renk: r.eksi),
      'kismi' => (ad: 'Kısmi ödendi', ikon: Icons.timelapse_rounded, renk: r.uyari),
      _ => (ad: 'Açık', ikon: Icons.schedule_rounded, renk: r.birincil),
    };

DurumGorunum stokDurumu(PaRenk r, String durum) => switch (durum) {
      'tukendi' => (ad: 'Tükendi', ikon: Icons.remove_shopping_cart_rounded, renk: r.eksi),
      'kritik' => (ad: 'Kritik', ikon: Icons.error_rounded, renk: r.eksi),
      'dusuk' => (ad: 'Düşük', ikon: Icons.trending_down_rounded, renk: r.uyari),
      _ => (ad: 'Yeterli', ikon: Icons.check_circle_rounded, renk: r.arti),
    };

/// Simge + yazı rozeti (yalnız renge dayanmaz).
class DurumRozeti extends StatelessWidget {
  const DurumRozeti(this.g, {super.key, this.kucuk = false});
  final DurumGorunum g;
  final bool kucuk;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: kucuk ? 6 : 8, vertical: kucuk ? 2 : 3),
      decoration: BoxDecoration(
        color: g.renk.withValues(alpha: r.koyu ? .2 : .1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: g.renk.withValues(alpha: r.koyu ? .35 : .22)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(g.ikon, size: kucuk ? 12 : 13, color: g.renk),
        const SizedBox(width: 4),
        Text(g.ad, style: TextStyle(color: g.renk, fontWeight: FontWeight.w700, fontSize: kucuk ? 11 : 11.5, height: 1.2)),
      ]),
    );
  }
}

/* ───────────────────────── Fatura satırı ───────────────────────── */

/// FaturaSatiri: solda durum renginde simge kapsülü (Satir ile aynı), tedarikçi,
/// no · tarih, rozetler; sağda tutar. [gruplu] = kart içinde çizgiyle ayrılmış
/// satır (Özet'teki liste kartları gibi), değilse tek başına PaKart.
class FaturaKarti extends StatelessWidget {
  const FaturaKarti(this.f, {super.key, this.tedarikciGizli = false, this.gruplu = false});
  final Map<String, dynamic> f;
  final bool tedarikciGizli;
  final bool gruplu;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final durum = f.s('durum', 'acik');
    final g = f.b('irsaliye') ? (ad: 'İrsaliye', ikon: Icons.local_shipping_rounded, renk: Marka.mavi) : faturaDurumu(r, durum);
    final odendi = durum == 'odendi';
    final v = vadeYazisi(f.s('vade'), odendi: odendi);
    final kalan = f.i('kalan_minor');
    final baslik = tedarikciGizli ? (f.s('no').isEmpty ? 'İrsaliye' : f.s('no')) : f.s('tedarikci', 'Tedarikçi');
    final alt = [
      if (!tedarikciGizli && f.s('no').isNotEmpty) f.s('no'),
      gunYaz(f.s('tarih')),
    ].join(' · ');
    final icerik = Padding(
      padding: gruplu ? const EdgeInsets.symmetric(vertical: 10) : const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: g.renk.withValues(alpha: r.koyu ? .22 : .1), borderRadius: Marka.yaricap),
          child: Icon(g.ikon, size: 20, color: g.renk),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: r.metin)),
              ),
              const SizedBox(width: 8),
              Text(Bicim.para(f.i('toplam_minor')), style: gosterim(15, renk: r.metin)),
            ]),
            const SizedBox(height: 1),
            Row(children: [
              Expanded(child: Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12))),
              if (f.b('irsaliye') && kalan <= 0)
                Text('Faturası bekleniyor', style: TextStyle(color: r.silik, fontSize: 11.5))
              else if (!odendi && kalan > 0 && kalan != f.i('toplam_minor'))
                Text('Kalan ${Bicim.para(kalan)}', style: TextStyle(color: durum == 'gecikti' ? r.eksi : r.uyari, fontSize: 11.5, fontWeight: FontWeight.w600))
              else if (odendi)
                Text('Kapandı', style: TextStyle(color: r.silik, fontSize: 11.5)),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DurumRozeti(g, kucuk: true),
              if (f.b('irsaliye') && durum != 'acik') DurumRozeti(faturaDurumu(r, durum), kucuk: true),
              if (!odendi && f.s('vade').isNotEmpty)
                Text(v.yazi,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: v.ton != 0 ? FontWeight.w600 : FontWeight.w400,
                      color: v.ton < 0 ? r.eksi : v.ton > 0 ? r.uyari : r.silik,
                    )),
            ]),
          ]),
        ),
        if (!gruplu) ...[
          const SizedBox(width: 2),
          Padding(padding: const EdgeInsets.only(top: 10), child: Icon(Icons.chevron_right_rounded, color: r.silik, size: 20)),
        ],
      ]),
    );
    final etiket = '$baslik, ${Bicim.para(f.i('toplam_minor'))}, ${g.ad}${odendi ? '' : ', ${v.yazi}'}';
    void ac() => git(context, FaturaDetayEkrani(id: f.i('id')));
    if (gruplu) return Basilir(onTap: ac, etiket: etiket, olcek: .98, child: icerik);
    return PaKart(padding: EdgeInsets.zero, etiket: etiket, onTap: ac, child: icerik);
  }
}

/* ───────────────────────── Kapak / bağlantı / sayaç ───────────────────────── */

/// Lacivert kapak kartı: Özet kapağının dili (gece degradesi + köşe ızgarası).
class TedarikKapak extends StatelessWidget {
  const TedarikKapak({super.key, required this.child, this.etiket});
  final Widget child;
  final String? etiket;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Semantics(
      container: true,
      label: etiket,
      child: Container(
        decoration: BoxDecoration(
          gradient: Marka.geceGrad,
          borderRadius: Marka.yaricap,
          border: r.koyu ? Border.all(color: r.kenar) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned(right: -20, top: 24, child: KapakIzgarasi()),
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 14), child: child),
        ]),
      ),
    );
  }
}

/// Kapaktaki küçük büyük-harf başlık ("CİRO · BUGÜN" gibi).
class KapakEtiketi extends StatelessWidget {
  const KapakEtiketi(this.yazi, {super.key});
  final String yazi;
  @override
  Widget build(BuildContext context) =>
      Text(yazi.toUpperCase(), style: TextStyle(color: Marka.gok.withValues(alpha: .95), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2));
}

/// Ekip sekmesindeki bağlantı kutusu: degrade simge kapsülü + başlık + alt yazı.
class BaglantiKutusu extends StatelessWidget {
  const BaglantiKutusu({super.key, required this.ikon, required this.ad, required this.alt, required this.renk, required this.onTap});
  final IconData ikon;
  final String ad;
  final String alt;
  final Color renk;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Basilir(
      onTap: onTap,
      etiket: '$ad. $alt',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: r.kart, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(gradient: LinearGradient(colors: [renk, Color.lerp(renk, Marka.mavi, .5)!]), borderRadius: Marka.yaricap),
            child: Icon(ikon, color: Colors.white, size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13.5)),
              Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11.5)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// İkili ızgara (Ekip bağlantıları / sayaçları gibi).
class IkiliIzgara extends StatelessWidget {
  const IkiliIzgara({super.key, required this.children, this.ara = 10});
  final List<Widget> children;
  final double ara;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, k) {
        final sutun = k.maxWidth >= 600 ? 4 : 2;
        final w = (k.maxWidth - ara * (sutun - 1)) / sutun;
        return Wrap(spacing: ara, runSpacing: ara, children: [for (final c in children) SizedBox(width: w, child: c)]);
      });
}

/* ───────────────────────── Stok satırı ───────────────────────── */

class StokSatiri extends StatelessWidget {
  const StokSatiri(this.s, {super.key, this.gruplu = false});
  final Map<String, dynamic> s;
  final bool gruplu;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final g = stokDurumu(r, s.s('durum', 'iyi'));
    final esik = s.s('kritik').isNotEmpty ? 'eşik ${s.s('kritik')}' : s.s('asgari').isNotEmpty ? 'asgari ${s.s('asgari')}' : null;
    return Semantics(
      container: true,
      label: '${s.s('ad')}, ${s.s('miktar')} ${s.s('birim')}${s.s('paket').isNotEmpty ? ', ${s.s('paket')}' : ''}, ${g.ad}',
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gruplu ? 0 : 14, vertical: gruplu ? 10 : 11),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: g.renk.withValues(alpha: r.koyu ? .22 : .1), borderRadius: Marka.yaricap),
            child: Icon(g.ikon, size: 20, color: g.renk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.s('ad'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: r.metin)),
              const SizedBox(height: 2),
              Text(
                [g.ad, ?esik, if (s.i('deger_minor') > 0) Bicim.para(s.i('deger_minor'), tam: true)].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: s.s('durum') == 'iyi' ? r.silik : g.renk, fontSize: 12),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: s.s('miktar', '0'), style: gosterim(16, renk: r.metin)),
                TextSpan(text: ' ${s.s('birim')}', style: TextStyle(color: r.silik, fontSize: 12, fontWeight: FontWeight.w500)),
              ]),
            ),
            // Paket karşılığı (2026-12-31): "≈ 7,4 şişe"
            if (s.s('paket').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(s.s('paket'), style: TextStyle(color: r.arti, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
          ]),
        ]),
      ),
    );
  }
}

/* ───────────────────────── Sayfalarda ortak parçalar ───────────────────────── */

/// Arama kutusu (gecikmeli: yazmayı bırakınca 350 ms sonra).
class AramaKutusu extends StatefulWidget {
  const AramaKutusu({super.key, required this.ipucu, required this.degisti, this.ilk = ''});
  final String ipucu;
  final String ilk;
  final ValueChanged<String> degisti;
  @override
  State<AramaKutusu> createState() => _AramaKutusuState();
}

class _AramaKutusuState extends State<AramaKutusu> {
  late final _c = TextEditingController(text: widget.ilk);
  Timer? _z;

  @override
  void dispose() {
    _z?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _yaz(String s) {
    setState(() {});
    _z?.cancel();
    _z = Timer(const Duration(milliseconds: 350), () => widget.degisti(s.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return TextField(
      controller: _c,
      onChanged: _yaz,
      textInputAction: TextInputAction.search,
      onSubmitted: (s) {
        _z?.cancel();
        widget.degisti(s.trim());
      },
      decoration: InputDecoration(
        hintText: widget.ipucu,
        prefixIcon: Icon(Icons.search_rounded, color: r.silik),
        suffixIcon: _c.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Temizle',
                onPressed: () {
                  _c.clear();
                  _yaz('');
                },
                icon: Icon(Icons.close_rounded, color: r.silik),
              ),
      ),
    );
  }
}

/// Sayaç kutusu (Ekip sekmesindeki "Mesaide / Talep" kutularıyla aynı):
/// vurgu renginde yukarıdan aşağı silik degrade, simge, Jakarta değer.
class KucukDeger extends StatelessWidget {
  const KucukDeger(this.ad, this.deger, {super.key, this.renk, this.alt, this.ikon, this.onTap});
  final String ad;
  final String deger;
  final String? alt;
  final Color? renk;
  final IconData? ikon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final c = renk ?? r.birincil;
    final kutu = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        borderRadius: Marka.yaricap,
        border: Border.all(color: r.kenar),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.alphaBlend(c.withValues(alpha: r.koyu ? .2 : .08), r.kart), r.kart],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (ikon != null) ...[Icon(ikon, size: 16, color: c), const SizedBox(width: 6)],
          Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.soluk, fontSize: 12, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(deger, style: gosterim(19, renk: renk != null && renk != r.birincil ? renk : r.metin)),
        ),
        if (alt != null) Text(alt!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11)),
      ]),
    );
    final etiket = '$ad: $deger${alt == null ? '' : ', $alt'}';
    if (onTap != null) return Basilir(onTap: onTap, etiket: etiket, child: kutu);
    return Semantics(container: true, label: etiket, excludeSemantics: true, child: kutu);
  }
}

/// Yatay kaydırılabilir filtre çipleri.
class FiltreSeridi<T> extends StatelessWidget {
  const FiltreSeridi({super.key, required this.secenekler, required this.secili, required this.degisti});
  final List<(T, String, IconData?)> secenekler;
  final T secili;
  final ValueChanged<T> degisti;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(children: [
          for (final (i, (d, ad, ikon)) in secenekler.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: SecimCipi(yazi: ad, ikon: ikon, secili: d == secili, onTap: () => degisti(d)),
            ),
          ],
        ]),
      );
}

/* ───────────────────────── Bildirim bağlantıları ───────────────────────── */

/// Bildirim `data.url` → ilgili ekran. Tanınırsa true.
///   /tedarik/fatura/123            → fatura ayrıntısı
///   /tedarik/faturalar?durum=gecikti → süzülmüş fatura listesi
bool tedarikBaglantisiAc(BuildContext context, String? url) {
  if (url == null || url.isEmpty) return false;
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final seg = u.pathSegments.where((e) => e.isNotEmpty).toList();
  final i = seg.indexOf('tedarik');
  if (i < 0 || seg.length <= i + 1) return false;
  final alt = seg[i + 1];
  if (alt == 'fatura' && seg.length > i + 2) {
    final id = int.tryParse(seg[i + 2]);
    if (id == null) return false;
    git(context, FaturaDetayEkrani(id: id));
    return true;
  }
  if (alt == 'tedarikci' && seg.length > i + 2) {
    final id = int.tryParse(seg[i + 2]);
    if (id == null) return false;
    git(context, TedarikciDetayEkrani(id: id));
    return true;
  }
  if (alt == 'faturalar') {
    git(context, FaturalarEkrani(durum: u.queryParameters['durum'] ?? ''));
    return true;
  }
  return false;
}
