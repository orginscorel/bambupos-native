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
import '../tezgah_pencereleri.dart' show tezgahPencere;
import 'hs_api.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import 'hs_onay.dart';

/// Son 24 saatin hızlı satışları. Dönüş: bu pencerede yapılan iadelerin toplamı
/// (hiç iade yapılmadıysa null) — çağıran katalogu yeniler.
Future<int?> hsSonSatislarPenceresi(BuildContext context, {required HsApi api, required bool iadeYetki, required String Function(String) yontemAdi}) =>
    tezgahPencere<int>(
      context,
      baslik: 'Son satışlar',
      altBaslik: 'Son 24 saat · en çok 30 satış',
      genislik: 720,
      yukseklikDolu: true,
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

  @override
  Widget build(BuildContext context) {
    final l = _liste;
    Widget icerik;
    if (l == null && _hata.isEmpty) {
      icerik = const Center(child: CircularProgressIndicator());
    } else if (l == null) {
      icerik = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Liste alınamadı',
              style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi),
            ),
            const SizedBox(height: 4),
            Text(
              _hata,
              textAlign: TextAlign.center,
              style: TextStyle(color: Renk.ikinci),
            ),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _yukle, child: const Text('Tekrar dene')),
          ],
        ),
      );
    } else if (l.isEmpty) {
      icerik = Center(
        child: Text('Son 24 saatte satış yok.', style: TextStyle(color: Renk.ikinci)),
      );
    } else {
      icerik = RefreshIndicator(
        onRefresh: _yukle,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          itemCount: l.length,
          separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
          itemBuilder: (_, i) {
            final s = l[i];
            final id = hsI(s['id']);
            final kapali = s['kapali'] == true;
            final musteri = '${s['musteri'] ?? ''}'.trim();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '#$id',
                                style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi),
                              ),
                              TextSpan(
                                text: '  ${s['saat'] ?? ''}',
                                style: TextStyle(color: Renk.soluk, fontSize: 13),
                              ),
                              if (musteri.isNotEmpty)
                                TextSpan(
                                  text: '  · $musteri',
                                  style: TextStyle(color: Renk.ikinci, fontSize: 13),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${s['ozet'] ?? ''}${hsI(s['kalem']) > 3 ? ' …' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: Renk.ikinci),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(para(hsI(s['toplam_minor'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text(
                        '${s['durum'] ?? ''}',
                        style: TextStyle(fontSize: 11.5, color: kapali ? Renk.basari : Renk.soluk, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Fişi yeniden bas',
                    onPressed: _basiliyor == null ? () => _fis(id) : null,
                    icon: _basiliyor == id
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(Icons.receipt_long_outlined, size: 20, color: Renk.ikinci),
                  ),
                  if (kapali)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: Renk.hata, visualDensity: VisualDensity.compact),
                      onPressed: () => _iadeAc(id),
                      child: const Text('İade'),
                    ),
                ],
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.iadeYetki) Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 0), child: hsUyari('İade için yönetici PIN onayı istenir.', hata: false)),
        Expanded(child: icerik),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Renk.cizgi)),
          ),
          child: Row(
            children: [
              if (_iade > 0)
                Expanded(
                  child: Text(
                    'Bu pencerede iade: ${para(_iade)}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: Renk.hata),
                  ),
                )
              else
                const Spacer(),
              hsDugme('Kapat', () => Navigator.pop(context, _iade > 0 ? _iade : null), ikincil: true),
            ],
          ),
        ),
      ],
    );
  }
}

/* ───────── İade / değişim ───────── */

const _sebepler = ['Müşteri vazgeçti', 'Bozuk / hasarlı', 'Son kullanma tarihi geçmiş', 'Yanlış ürün', 'Değişim'];

/// Tek satışın iadesi. Dönüş: iade edilen tutar (kuruş) ya da null.
Future<int?> hsIadePenceresi(BuildContext context, {required HsApi api, required int satisId, required String Function(String) yontemAdi}) =>
    tezgahPencere<int>(
      context,
      baslik: 'İade / değişim · #$satisId',
      genislik: 680,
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

  Widget _kucukDugme(IconData i, VoidCallback? b) => SizedBox(
    width: 36,
    height: 36,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      onPressed: b,
      child: Icon(i, size: 16),
    ),
  );

  Widget _kalem(Map<String, dynamic> k) {
    final id = hsI(k['id']);
    final ok = k['iade_edilebilir'] == true;
    final gram = hsIn(k['gram']);
    final q = _secim[id] ?? 0;
    final iadeEdilen = hsI(k['iade_edilen']);
    return Opacity(
      opacity: ok ? 1 : .55,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${k['ad'] ?? ''}${(k['aciklama'] ?? '').toString().isNotEmpty ? ' (${k['aciklama']})' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${gram != null && gram > 0 ? hsKg(gram) : '${hsI(k['adet_toplam'])} adet'} · ${para(hsI(k['tutar_minor']))}${iadeEdilen > 0 ? ' · $iadeEdilen iade edildi' : ''}',
                    style: TextStyle(fontSize: 12, color: Renk.soluk),
                  ),
                ],
              ),
            ),
            if (!ok)
              Text('iade edilemez', style: TextStyle(fontSize: 12, color: Renk.soluk))
            else if (gram != null && gram > 0)
              q > 0
                  ? FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Renk.hata, visualDensity: VisualDensity.compact),
                      onPressed: () => setState(() => _secim[id] = 0),
                      child: const Text('İade edilecek'),
                    )
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => setState(() => _secim[id] = 1),
                      child: const Text('Seç'),
                    )
            else ...[
              _kucukDugme(Icons.remove_rounded, q > 0 ? () => _ayarla(k, -1) : null),
              SizedBox(
                width: 34,
                child: Text(
                  '$q',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              _kucukDugme(Icons.add_rounded, q < hsI(k['kalan']) ? () => _ayarla(k, 1) : null),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    Widget govde;
    if (_yuk) {
      govde = const Padding(
        padding: EdgeInsets.all(30),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (d == null) {
      govde = Padding(padding: const EdgeInsets.all(16), child: hsUyari(_hata.isEmpty ? 'Satış alınamadı.' : _hata));
    } else {
      final musteri = '${d['musteri'] ?? ''}'.trim();
      final oncekiIade = hsI(d['iade_toplam_minor']);
      govde = SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${d['saat'] ?? ''}', style: TextStyle(fontSize: 13, color: Renk.soluk)),
                if (musteri.isNotEmpty) Text(musteri, style: TextStyle(fontSize: 13, color: Renk.soluk)),
                Text.rich(
                  TextSpan(
                    style: TextStyle(fontSize: 13, color: Renk.soluk),
                    children: [
                      const TextSpan(text: 'Toplam '),
                      TextSpan(
                        text: para(hsI(d['toplam_minor'])),
                        style: TextStyle(fontWeight: FontWeight.w800, color: Renk.yazi),
                      ),
                    ],
                  ),
                ),
                if (oncekiIade > 0) Text('Önceki iade ${para(oncekiIade)}', style: TextStyle(fontSize: 13, color: Renk.hata)),
                TextButton(onPressed: _hepsi, child: const Text('Tümünü seç')),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Renk.cizgi),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _kalemler.length; i++) ...[if (i > 0) Divider(height: 1, color: Renk.cizgi), _kalem(_kalemler[i])],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in _sebepler) SecimHapi(etiket: s, secili: _sebep == s, vurgu: Renk.hata, bas: () => setState(() => _sebep = s))],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Müşteriye geri verilecek', style: TextStyle(fontSize: 12, color: Renk.soluk)),
                      Text(para(_tutar), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final o in hsL(d['odemeler']))
                        Text(
                          '${widget.yontemAdi('${o['method']}')}: ${para(hsI(o['iadeye_acik']))} iade edilebilir',
                          style: TextStyle(fontSize: 12, color: Renk.soluk),
                        ),
                      Text('Para, satışın alındığı yöntemden geri verilir. Ürün stoğa geri girer.', style: TextStyle(fontSize: 12, color: Renk.soluk)),
                    ],
                  ),
                ],
              ),
            ),
            if (_hata.isNotEmpty) ...[const SizedBox(height: 10), hsUyari(_hata)],
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: govde),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Renk.cizgi)),
          ),
          child: Row(
            children: [
              Expanded(child: hsDugme('Vazgeç', () => Navigator.pop(context), ikincil: true)),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: hsDugme(
                  _gonderiliyor ? 'İade ediliyor…' : 'İade et',
                  _secilen.isEmpty || _gonderiliyor ? null : () => _iadeEt(),
                  renk: Renk.hata,
                  ikon: Icons.undo_rounded,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
