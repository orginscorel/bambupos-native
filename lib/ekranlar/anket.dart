import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';

/// OPERASYON ANKETİ (2026-12-20) — web Portal/Anket.vue karşılığı.
/// Sorular konsolda (Personel › Operasyon anketi) tanımlanır. Tür: evet/hayır,
/// puan (1–5), kısa metin. Aynı iş gününde yeniden gönderilen yanıt güncellenir.
/// Uçlar: GET/POST /api/v1/portal/anket.
class AnketEkrani extends StatefulWidget {
  const AnketEkrani({super.key});
  @override
  State<AnketEkrani> createState() => _AnketEkraniState();
}

class _Soru {
  _Soru(this.id, this.soru, this.tur);
  final int id;
  final String soru;
  final String tur;
}

class _AnketEkraniState extends State<AnketEkrani> {
  List<_Soru>? _sorular;
  ApiHata? _hata;
  bool _gonderiliyor = false;
  final Map<int, String> _deger = {};
  final Map<int, TextEditingController> _not = {};
  final Map<int, TextEditingController> _metin = {};
  Map<String, String> _hatalar = {};

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    for (final c in [..._not.values, ..._metin.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _c(Map<int, TextEditingController> m, int id) => m.putIfAbsent(id, TextEditingController.new);

  void _doldur(Map r) {
    final l = <_Soru>[
      for (final s in (r['sorular'] as List? ?? const []).whereType<Map>())
        _Soru((s['id'] as num).toInt(), '${s['soru'] ?? ''}', '${s['tur'] ?? 'evet_hayir'}'),
    ];
    final bugun = r['bugun'] is Map ? r['bugun'] as Map : const {};
    for (final s in l) {
      final y = bugun['${s.id}'];
      if (y is! Map) continue;
      var deger = '${y['deger'] ?? ''}';
      var not = '${y['not'] ?? ''}';
      // Uzun metin yanıtı: tam metin not'un ilk satırında.
      if (s.tur == 'metin' && deger.endsWith('...') && not.isNotEmpty) {
        final p = not.split('\n');
        deger = p.first;
        not = p.skip(1).join('\n');
      }
      if (s.tur == 'metin') {
        _c(_metin, s.id).text = deger;
      } else {
        _deger[s.id] = deger;
      }
      _c(_not, s.id).text = not;
    }
    _sorular = l;
  }

  Future<void> _yukle() async {
    try {
      final r = await Uyg.api.get('/api/v1/portal/anket');
      if (!mounted) return;
      setState(() {
        _doldur(r as Map);
        _hata = null;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  String _yanit(_Soru s) => s.tur == 'metin' ? _c(_metin, s.id).text.trim() : (_deger[s.id] ?? '');

  int get _yanitlanan => (_sorular ?? const []).where((s) => _yanit(s).isNotEmpty).length;

  Future<void> _gonder() async {
    final l = _sorular ?? const <_Soru>[];
    final yanitlar = [
      for (final s in l)
        if (_yanit(s).isNotEmpty)
          {'soru_id': s.id, 'deger': _yanit(s), 'not': _c(_not, s.id).text.trim().isEmpty ? null : _c(_not, s.id).text.trim()},
    ];
    if (yanitlar.isEmpty) {
      bildir('En az bir soruyu yanıtla', tur: BildirimTur.uyari);
      return;
    }
    setState(() {
      _gonderiliyor = true;
      _hatalar = {};
    });
    try {
      final r = await Uyg.api.post('/api/v1/portal/anket', {'yanitlar': yanitlar});
      if (!mounted) return;
      titret(1);
      setState(() => _doldur(r as Map));
      bildir((r as Map)['tamam'] == true ? 'Anket tamamlandı' : 'Yanıtlar kaydedildi', mesaj: 'Teşekkürler, yöneticine iletildi.');
    } on ApiHata catch (e) {
      final m = <String, String>{};
      final h = e.govde?['errors'];
      if (h is Map) {
        h.forEach((k, v) {
          final i = int.tryParse('$k'.split('.').elementAtOrNull(1) ?? '');
          if (i != null && i < yanitlar.length) m['${yanitlar[i]['soru_id']}'] = v is List && v.isNotEmpty ? '${v.first}' : '$v';
        });
      }
      if (mounted) setState(() => _hatalar = m);
      bildir('Yanıtlar kaydedilemedi', mesaj: e.mesaj, tur: BildirimTur.hata);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _sorular;
    return PaSayfa(
      baslik: 'Operasyon anketi',
      altBaslik: 'Bugünün kontrolleri — yanıtlar yöneticine gider',
      yenile: _yukle,
      govde: _hata != null && l == null
          ? Kaydir(children: [HataDurum(hata: _hata!, onTekrar: _yukle)])
          : l == null
              ? const Kaydir(children: [Iskelet(yukseklik: 90, radius: 24), SizedBox(height: 12), Iskelet(yukseklik: 260, radius: 24)])
              : l.isEmpty
                  ? const Kaydir(children: [BosDurum(ikon: Icons.fact_check_rounded, baslik: 'Anket yok', aciklama: 'İşletmen henüz anket sorusu tanımlamadı.')])
                  : Kaydir(children: [
                      _ozet(l.length),
                      const SizedBox(height: 12),
                      for (final (i, s) in l.indexed) ...[_kart(i, s), const SizedBox(height: 10)],
                      const SizedBox(height: 6),
                      GradDugme(
                        yazi: 'Yanıtları gönder',
                        ikon: Icons.check_rounded,
                        yukleniyor: _gonderiliyor,
                        onTap: _gonderiliyor || _yanitlanan == 0 ? null : _gonder,
                      ),
                      const SizedBox(height: 24),
                    ]),
    );
  }

  Widget _ozet(int toplam) {
    final y = _yanitlanan;
    return PaKart(
      gradient: const LinearGradient(colors: [Color(0xFF0C4A6E), Color(0xFF0369A1), Marka.mavi]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$y/$toplam yanıtlandı', style: gosterim(22, renk: Colors.white)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: toplam == 0 ? 0 : y / toplam,
            minHeight: 8,
            backgroundColor: Colors.white24,
            valueColor: const AlwaysStoppedAnimation(Colors.white),
          ),
        ),
        const SizedBox(height: 8),
        const Text('Gün içinde değiştirebilirsin.', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
      ]),
    );
  }

  Widget _kart(int i, _Soru s) {
    final r = context.pa;
    final hata = _hatalar['${s.id}'];
    return PaKart(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: '${i + 1}. ', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w700)),
          TextSpan(text: s.soru, style: TextStyle(color: r.metin, fontWeight: FontWeight.w700)),
        ]), style: const TextStyle(fontSize: 15)),
        const SizedBox(height: 12),
        if (s.tur == 'evet_hayir')
          Row(children: [
            Expanded(child: _secim(s, 'evet', 'Evet', Marka.zumrut)),
            const SizedBox(width: 10),
            Expanded(child: _secim(s, 'hayir', 'Hayır', Marka.gul)),
          ])
        else if (s.tur == 'puan')
          Row(children: [
            for (var n = 1; n <= 5; n++) ...[
              if (n > 1) const SizedBox(width: 8),
              Expanded(child: _secim(s, '$n', '$n', Marka.mor)),
            ],
          ])
        else
          TextField(
            controller: _c(_metin, s.id),
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Yanıtın', border: OutlineInputBorder()),
          ),
        if (s.tur != 'metin') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _c(_not, s.id),
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Not (isteğe bağlı)', border: OutlineInputBorder(), isDense: true, counterText: ''),
          ),
        ],
        if (hata != null) ...[
          const SizedBox(height: 6),
          Text(hata, style: const TextStyle(color: Marka.gul, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ]),
    );
  }

  Widget _secim(_Soru s, String k, String yazi, Color renk) {
    final r = context.pa;
    final secili = _deger[s.id] == k;
    return Basilir(
      onTap: () => setState(() => _deger[s.id] = k),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: secili ? renk : r.ic,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: secili ? renk : r.kenar),
        ),
        child: Text(yazi, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: secili ? Colors.white : r.metin)),
      ),
    );
  }
}
