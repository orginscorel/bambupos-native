// SON SATIŞLAR + İADE / DEĞİŞİM (web Index.vue sonP + IadePenceresi.vue).
// Tamamlanmış satıştan kalem seçilir; para ödemenin kendi yönteminden geri
// verilir, ürün stoğa geri girer. Yetkisi olmayan kasiyerde yönetici PIN'i istenir.
// Web'deki "Fiş" bağlantısı (/panel/siparisler/gecmis) yerine uygulamada fiş
// yeniden basılır (POST /api/v1/orders/gecmis/{id}/fis — Geçmiş ekranıyla aynı uç).
import 'package:flutter/material.dart';

import '../../app/tema.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../ortak.dart';
import 'hs_api.dart';
import 'hs_form.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import 'hs_onay.dart';
import '../../app/dokun.dart';

/// Son 24 saatin hızlı satışları (web "Son satışlar (24 saat)", md). Dönüş: bu
/// pencerede yapılan iadelerin toplamı (hiç iade yapılmadıysa null) — çağıran
/// katalogu yeniler.
Future<int?> hsSonSatislarPenceresi(BuildContext context, {required HsApi api, required bool iadeYetki, required String Function(String) yontemAdi}) =>
    hsPencere<int>(
      context,
      baslik: 'Son satışlar (24 saat)',
      genislik: HsBoy.md,
      ust: true,
      govde: (_) => _SonSatislar(api: api, iadeYetki: iadeYetki, yontemAdi: yontemAdi),
    );

class _SonSatislar extends StatefulWidget {
  const _SonSatislar({required this.api, required this.iadeYetki, required this.yontemAdi});
  final HsApi api;
  final bool iadeYetki;
  final String Function(String) yontemAdi;

  @override
  State<_SonSatislar> createState() => _SonSatislarState();
}

class _SonSatislarState extends State<_SonSatislar> {
  List<Map<String, dynamic>>? _liste;
  String _hata = '';
  int _iade = 0;
  int? _basiliyor;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    setState(() => _hata = '');
    try {
      final l = await widget.api.son();
      if (mounted) setState(() => _liste = l);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    }
  }

  Future<void> _iadeAc(int id) async {
    final t = await hsIadePenceresi(context, api: widget.api, satisId: id, yontemAdi: widget.yontemAdi);
    if (t == null || !mounted) return;
    _iade += t;
    context.bildir2('İade tamamlandı', '${para(t)} müşteriye geri verilecek.');
    await _yukle();
  }

  /// Web "Fiş" bağlantısı geçmiş ekranını açar; uygulamada fiş yeniden basılır.
  Future<void> _fis(int id) async {
    if (_basiliyor != null) return;
    setState(() => _basiliyor = id);
    try {
      final r = await widget.api.api.post('/api/v1/orders/gecmis/$id/fis');
      if (mounted) context.bildir2('Fiş gönderildi', r is Map ? '${r['mesaj'] ?? ''}' : '');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Fiş basılamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _basiliyor = null);
    }
  }

  Widget _satir(Map<String, dynamic> s, bool son) {
    final id = hsI(s['id']);
    final kapali = s['kapali'] == true;
    final musteri = '${s['musteri'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: son ? null : Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(
        children: [
          SizedBox(
            width: 51,
            child: Text('${s['saat'] ?? ''}', style: TextStyle(fontSize: 11.5, color: Renk.ikinci, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '#$id${musteri.isNotEmpty ? ' · $musteri' : ''}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi),
                ),
                Text(
                  '${s['ozet'] ?? ''}${hsI(s['kalem']) > 3 ? ' …' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: Renk.ikinci),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                para(hsI(s['toplam_minor'])),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              Text('${s['durum'] ?? ''}', style: TextStyle(fontSize: 11, color: kapali ? Renk.basari : Renk.uyari)),
            ],
          ),
          if (kapali) ...[
            const SizedBox(width: 10),
            Tooltip(
              message: widget.iadeYetki ? 'İade / değişim' : 'İade / değişim — yönetici onayı istenir',
              child: hsKenarliDugme(
                bas: () => _iadeAc(id),
                yukseklik: 32,
                kose: 8,
                child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.undo_rounded, size: 13), SizedBox(width: 4), Text('İade')]),
              ),
            ),
          ],
          const SizedBox(width: 10),
          Tooltip(
            message: 'Fişi yeniden bas',
            child: hsKenarliDugme(
              bas: _basiliyor == null ? () => _fis(id) : null,
              yukseklik: 32,
              kose: 8,
              child: _basiliyor == id ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Fiş'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _liste;
    final yazi = TextStyle(fontSize: 13, color: Renk.ikinci);
    Widget icerik;
    if (l == null && _hata.isEmpty) {
      icerik = Text('Yükleniyor…', style: yazi);
    } else if (l == null) {
      icerik = Row(
        children: [
          Expanded(child: Text(_hata, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.hata))),
          TextButton(onPressed: _yukle, child: const Text('Tekrar dene')),
        ],
      );
    } else if (l.isEmpty) {
      icerik = Text('Henüz satış yok.', style: yazi);
    } else {
      icerik = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < l.length; i++) _satir(l[i], i == l.length - 1)],
      );
    }
    return hsGovde(
      icerik: icerik,
      alt: [
        if (_iade > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10, right: 6),
            child: Text('Bu pencerede iade: ${para(_iade)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.hata)),
          ),
        hsAltDugme('Kapat', () => Navigator.pop(context, _iade > 0 ? _iade : null), birincil: false),
      ],
    );
  }
}

/* ───────── İade / değişim ───────── */

const _sebepler = ['Müşteri vazgeçti', 'Bozuk / hasarlı', 'Son kullanma tarihi geçmiş', 'Yanlış ürün', 'Değişim'];

/// Tek satışın iadesi. Dönüş: iade edilen tutar (kuruş) ya da null.
Future<int?> hsIadePenceresi(BuildContext context, {required HsApi api, required int satisId, required String Function(String) yontemAdi}) =>
    hsPencere<int>(
      context,
      baslik: 'İade / değişim · #$satisId',
      genislik: HsBoy.lg,
      ust: true,
      govde: (_) => _Iade(api: api, satisId: satisId, yontemAdi: yontemAdi),
    );

class _Iade extends StatefulWidget {
  const _Iade({required this.api, required this.satisId, required this.yontemAdi});
  final HsApi api;
  final int satisId;
  final String Function(String) yontemAdi;

  @override
  State<_Iade> createState() => _IadeState();
}

class _IadeState extends State<_Iade> {
  Map<String, dynamic>? _d;
  bool _yuk = true;
  final _secim = <int, int>{};
  String _sebep = _sebepler.first;
  String _hata = '';
  bool _gonderiliyor = false;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final d = await widget.api.satis(widget.satisId);
      if (mounted) setState(() => _d = d);
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _yuk = false);
    }
  }

  List<Map<String, dynamic>> get _kalemler => hsL(_d?['kalemler']);

  void _ayarla(Map<String, dynamic> k, int d) => setState(() {
    final id = hsI(k['id']);
    _secim[id] = ((_secim[id] ?? 0) + d).clamp(0, hsI(k['kalan']));
  });

  void _hepsi() => setState(() {
    for (final k in _kalemler) {
      if (k['iade_edilebilir'] == true) _secim[hsI(k['id'])] = hsI(k['kalan']);
    }
  });

  int get _tutar {
    var t = 0;
    for (final k in _kalemler) {
      final q = _secim[hsI(k['id'])] ?? 0;
      if (q <= 0) continue;
      final birim = k['birim_net_minor'] is num ? k['birim_net_minor'] as num : 0;
      t += q == hsI(k['kalan']) ? hsI(k['kalan_tutar_minor']) : (birim * q).round();
    }
    return t;
  }

  List<({int itemId, int qty})> get _secilen => [
    for (final e in _secim.entries)
      if (e.value > 0) (itemId: e.key, qty: e.value),
  ];

  Future<void> _iadeEt([String? pin]) async {
    if (_d == null || _secilen.isEmpty || _gonderiliyor) return;
    setState(() {
      _gonderiliyor = true;
      _hata = '';
    });
    try {
      final t = await widget.api.iade(widget.satisId, _secilen, _sebep, onayPin: pin);
      if (mounted) Navigator.pop(context, t);
    } on HsOnayGerekli catch (e) {
      if (!mounted) return;
      setState(() => _gonderiliyor = false);
      final p = await hsOnayPenceresi(context, api: widget.api, mesaj: e.mesaj, islem: 'iade');
      if (p != null && mounted) await _iadeEt(p);
      return;
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = hsHataMetni(e));
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  Widget _kucukDugme(IconData i, VoidCallback? b) => hsKenarliDugme(bas: b, yukseklik: 34, genislik: 34, child: Icon(i, size: 14));

  /// web .ia-tek button / .ia-sebep: seçiliyken kırmızı kenar + açık kırmızı zemin.
  Widget _secDugme(String t, bool sec, VoidCallback b) => hsKenarliDugme(
    bas: b,
    yukseklik: 34,
    dolgu: const EdgeInsets.symmetric(horizontal: 12),
    renk: sec ? Renk.hata : Renk.yazi,
    zemin: sec ? Renk.hataZemin : Renk.yuzey,
    kenar: sec ? Renk.hata : Renk.cizgi,
    child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
  );

  Widget _kalem(Map<String, dynamic> k, bool son) {
    final id = hsI(k['id']);
    final ok = k['iade_edilebilir'] == true;
    final gram = hsIn(k['gram']);
    final q = _secim[id] ?? 0;
    final iadeEdilen = hsI(k['iade_edilen']);
    return Opacity(
      opacity: ok ? 1 : .55,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: son ? null : Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${k['ad'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi),
                  ),
                  Text(
                    '${gram != null && gram > 0 ? hsKg(gram) : '${hsI(k['adet_toplam'])} adet'} · ${para(hsI(k['tutar_minor']))}${iadeEdilen > 0 ? ' · $iadeEdilen iade edildi' : ''}',
                    style: TextStyle(fontSize: 11.5, color: Renk.ikinci),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (!ok)
              Text('iade edilemez', style: TextStyle(fontSize: 11.5, color: Renk.ikinci))
            else if (gram != null && gram > 0)
              _secDugme(q > 0 ? 'İade edilecek' : 'Seç', q > 0, () => setState(() => _secim[id] = q > 0 ? 0 : 1))
            else ...[
              _kucukDugme(Icons.remove_rounded, () => _ayarla(k, -1)),
              SizedBox(
                width: 42,
                child: Text(
                  '$q',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              _kucukDugme(Icons.add_rounded, () => _ayarla(k, 1)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final soluk = TextStyle(fontSize: 13, color: Renk.ikinci);
    Widget govde;
    if (_yuk) {
      govde = Text('Yükleniyor…', style: soluk);
    } else if (d == null) {
      govde = const SizedBox.shrink();
    } else {
      final musteri = '${d['musteri'] ?? ''}'.trim();
      final oncekiIade = hsI(d['iade_toplam_minor']);
      final h = MediaQuery.sizeOf(context).height;
      govde = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    Text('${d['saat'] ?? ''}', style: soluk),
                    if (musteri.isNotEmpty) Text(musteri, style: soluk),
                    Text.rich(
                      TextSpan(
                        style: soluk,
                        children: [
                          const TextSpan(text: 'Toplam '),
                          TextSpan(
                            text: para(hsI(d['toplam_minor'])),
                            style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi),
                          ),
                        ],
                      ),
                    ),
                    if (oncekiIade > 0) Text('Önceki iade ${para(oncekiIade)}', style: TextStyle(fontSize: 13, color: Renk.hata)),
                  ],
                ),
              ),
              Dokun(
                onTap: _hepsi,
                child: Text('Tümünü seç', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            constraints: BoxConstraints(maxHeight: h * .44),
            decoration: BoxDecoration(
              border: Border.all(color: Renk.cizgi),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var i = 0; i < _kalemler.length; i++) _kalem(_kalemler[i], i == _kalemler.length - 1)],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final s in _sebepler) _secDugme(s, _sebep == s, () => setState(() => _sebep = s))],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Müşteriye geri verilecek', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
                    Text(
                      para(_tutar),
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final o in hsL(d['odemeler']))
                        Text(
                          '${widget.yontemAdi('${o['method']}')}: ${para(hsI(o['iadeye_acik']))} iade edilebilir',
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 11, color: Renk.ikinci),
                        ),
                      Text(
                        'Para, satışın alındığı yöntemden geri verilir. Ürün stoğa geri girer.',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 11, color: Renk.ikinci),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return hsGovde(
      icerik: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [govde, if (_hata.isNotEmpty) hsHataYazi(_hata)],
      ),
      alt: [
        hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false),
        hsAltDugme(_gonderiliyor ? 'İade ediliyor…' : 'İade et', _secilen.isEmpty || _gonderiliyor ? null : () => _iadeEt(), renk: Renk.hata),
      ],
    );
  }
}
