import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/modeller.dart';
import 'kasa_pencereleri.dart' show paraCoz;
import 'ortak.dart';

/// SADAKAT PENCERESİ (2026-12-01) — kasanın ve adisyon ekranının ⋮ menüsünden.
///
/// Web kasadaki SadakatPaneli'nin uygulama karşılığı; uçlar aynı
/// (`/api/v1/sadakat/...`). Yalnız `loyalty` eklentisi açıkken menüde çıkar.
///  • Üye yok → telefon / kart koduyla ara; yoksa ad + telefonla oluştur → bağla.
///  • Üye bağlı → damga/puan, ödüller ("Kullan"), puanla öde, üyeyi kaldır.
/// Damga hesap ödenince sunucuda kendiliğinden yazılır (burada basılmaz).
///
/// Dönüş: adisyon tutarı değiştiyse (ödül / puan kullanıldı) true.
Future<bool> sadakatPenceresi(BuildContext context, Adisyon a) async {
  final r = await pencereAc<bool>(context: context, builder: (_) => _Sadakat(adisyon: a));
  return r ?? false;
}

/// ⋮ menüsünde gösterilsin mi: eklenti açık + adisyon açık.
bool sadakatGorunur(Oturum o, Adisyon? a) => o.eklenti('loyalty', varsayilan: false) && (a?.acik ?? false);

class _Sadakat extends StatefulWidget {
  const _Sadakat({required this.adisyon});
  final Adisyon adisyon;

  @override
  State<_Sadakat> createState() => _SadakatState();
}

class _SadakatState extends State<_Sadakat> {
  static const _kok = '/api/v1/sadakat';

  late Adisyon _a = widget.adisyon;
  Json? _uye; // bağlı üye
  Json? _bulunan; // aramada bulunan (henüz bağlanmamış)
  List<Json> _onizleme = const []; // bu adisyon ödenince kart başına damga
  bool _yukleniyor = true;
  bool _mesgul = false;
  bool _degisti = false;
  bool _bulunamadi = false;
  String? _hata;

  final _ara = TextEditingController();
  final _yeniAd = TextEditingController();
  final _yeniTel = TextEditingController();
  final _puan = TextEditingController();

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    _ara.dispose();
    _yeniAd.dispose();
    _yeniTel.dispose();
    _puan.dispose();
    super.dispose();
  }

  Json? _harita(dynamic v) => v is Map ? v.cast<String, dynamic>() : null;
  List<Json> _liste(dynamic v) => (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  Future<void> _yukle() async {
    try {
      final r = _harita(await context.api.get('$_kok/adisyon/${_a.id}/uye'));
      if (!mounted) return;
      setState(() {
        _uye = _harita(r?['uye']);
        _onizleme = _liste(r?['onizleme']);
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() {
        _yukleniyor = false;
        _hata = e.kod == 404 ? 'Sadakat programı bu işletmede kapalı.' : e.mesaj;
      });
    }
  }

  Future<T?> _istek<T>(Future<T> Function() f, {String hata = 'İşlem yapılamadı'}) async {
    if (_mesgul) return null;
    setState(() => _mesgul = true);
    try {
      return await f();
    } on ApiHata catch (e) {
      // 2026-12-19: tek üye kuralı — adisyonda başka üye varsa sunucu 409 uye_bagli der.
      final bagli = e.kod == 409 && e.govde?['kod'] == 'uye_bagli';
      if (mounted) context.bildir2(e.yetkiYok ? 'İzin verilmedi' : (bagli ? 'Adisyonda başka üye var' : hata), e.mesaj, hata: true);
      return null;
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _aramaYap() async {
    final q = _ara.text.trim();
    if (q.length < 3) {
      context.bildir2('Arama kısa', 'Telefon numarasını ya da kart kodunu yazın.', hata: true);
      return;
    }
    final r = await _istek(() => context.api.get('$_kok/uye-ara', sorgu: {'q': q}), hata: 'Aranamadı');
    if (!mounted || r == null) return;
    final u = _harita((r as Map)['uye']);
    setState(() {
      _bulunan = u;
      _bulunamadi = u == null;
      if (u == null && RegExp(r'\d{7,}').hasMatch(q.replaceAll(RegExp(r'\D'), ''))) _yeniTel.text = q;
    });
  }

  Future<void> _bagla(int uyeId) async {
    final r = await _istek(() => context.api.post('$_kok/adisyon/${_a.id}/uye', {'uye_id': uyeId}), hata: 'Bağlanamadı');
    if (!mounted || r == null) return;
    final u = _harita((r as Map)['uye']);
    setState(() {
      _uye = u;
      _onizleme = _liste(r['onizleme']);
      _bulunan = null;
      _bulunamadi = false;
      _ara.clear();
    });
    context.bildir2('Üye bağlandı', '${u?['ad'] ?? ''} · damga hesap ödenince yazılır');
  }

  Future<void> _olustur() async {
    final ad = _yeniAd.text.trim();
    final tel = _yeniTel.text.trim();
    if (ad.length < 2 || tel.replaceAll(RegExp(r'\D'), '').length < 10) {
      context.bildir2('Bilgi eksik', 'Ad ve 10 haneli telefon gerekli.', hata: true);
      return;
    }
    final r = await _istek(() => context.api.post('$_kok/uye', {'ad': ad, 'telefon': tel}), hata: 'Üye oluşturulamadı');
    if (!mounted || r == null) return;
    // 2026-12-19: bu telefonla kayıtlı üye varsa sunucu yenisini açmaz, mevcut üyeyi (kart kodu olmadan) döner.
    if ((r as Map)['mevcut'] == true) context.bildir2('Bu telefon zaten kayıtlı', 'Mevcut üyelik kullanıldı.');
    final id = tamSayi(_harita(r['uye'])?['id']);
    if (id > 0) await _bagla(id);
  }

  Future<void> _kaldir() async {
    final r = await _istek(() => context.api.delete('$_kok/adisyon/${_a.id}/uye'), hata: 'Kaldırılamadı');
    if (!mounted || r == null) return;
    setState(() => _uye = null);
    context.bildir2('Üye kaldırıldı', 'Bu adisyon damga yazmayacak.');
  }

  void _uygulandi(dynamic r, String baslik) {
    final m = _harita(r);
    if (m == null) return;
    final order = _harita(m['order']);
    setState(() {
      _uye = _harita(m['uye']) ?? _uye;
      if (order != null) _a = Adisyon(order);
      _degisti = true;
    });
    final u = _harita(m['uygulanan']);
    final t = tamSayi(u?['tutar_minor']);
    context.bildir2(baslik, u?['bicim'] == 'ikram' ? 'Ürün ikram edildi (${para(t)})' : u?['bicim'] == 'indirim' ? 'Ürünlere indirim uygulandı (${para(t)})' : '${para(t)} düşüldü');
  }

  Future<void> _odulKullan(Json o) async {
    final r = await _istek(
      () => context.api.post('$_kok/adisyon/${_a.id}/odul', {'odul_id': tamSayi(o['id']), 'expected_version': _a.surum}),
      hata: 'Ödül kullanılamadı',
    );
    if (mounted && r != null) {
      _uygulandi(r, 'Ödül kullanıldı');
      _yukle();
    }
  }

  Future<void> _puanlaOde() async {
    final t = paraCoz(_puan.text.trim());
    if (t == null || t <= 0) {
      context.bildir2('Tutar geçersiz', 'Düşülecek puan tutarını yazın.', hata: true);
      return;
    }
    final r = await _istek(
      () => context.api.post('$_kok/adisyon/${_a.id}/puan', {'tutar_minor': t, 'expected_version': _a.surum}),
      hata: 'Puanla ödenemedi',
    );
    if (mounted && r != null) {
      _puan.clear();
      _uygulandi(r, 'Puanla ödendi');
    }
  }

  /* ───────── Görünüm ───────── */

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= 560;
    Widget govde;
    if (_yukleniyor) {
      govde = const Padding(padding: EdgeInsets.symmetric(vertical: 28), child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)));
    } else if (_hata != null) {
      govde = _not(Icons.info_outline_rounded, _hata!, Renk.uyari, Renk.uyariZemin, Renk.uyariKenar);
    } else if (_uye != null) {
      govde = _uyeGovde(_uye!);
    } else {
      govde = _aramaGovde();
    }

    return AlertDialog(
      insetPadding: genis ? const EdgeInsets.symmetric(horizontal: 40, vertical: 24) : const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      contentPadding: EdgeInsets.fromLTRB(genis ? 24 : 16, 16, genis ? 24 : 16, 20),
      titlePadding: EdgeInsets.fromLTRB(genis ? 20 : 16, 16, 12, 0),
      title: Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: koseYuvarlak),
          child: Icon(Icons.loyalty_outlined, size: 18, color: Renk.marka),
        ),
        const SizedBox(width: 10),
        const Expanded(child: Text('Sadakat', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
        IconButton(tooltip: 'Kapat', onPressed: () => Navigator.pop(context, _degisti), icon: const Icon(Icons.close_rounded, size: 20)),
      ]),
      content: SizedBox(width: 500, child: SingleChildScrollView(child: govde)),
    );
  }

  Widget _not(IconData i, String m, Color renk, Color zemin, Color kenar) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: zemin, borderRadius: koseYuvarlak, border: Border.all(color: kenar)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 17, color: renk),
          const SizedBox(width: 8),
          Expanded(child: Text(m, style: const TextStyle(fontSize: 13, height: 1.4))),
        ]),
      );

  Widget _aramaGovde() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Müşterinin telefon numarasını ya da kart kodunu yazın.', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('sadakat-ara'),
            controller: _ara,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _aramaYap(),
            decoration: const InputDecoration(hintText: 'ör. 0532 111 22 33', prefixIcon: Icon(Icons.search_rounded, size: 19)),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(height: 46, child: FilledButton(onPressed: _mesgul ? null : _aramaYap, child: const Text('Ara'))),
      ]),
      if (_bulunan != null) ...[
        const SizedBox(height: 14),
        _uyeOzet(_bulunan!, kompakt: true),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('sadakat-bagla'),
          onPressed: _mesgul ? null : () => _bagla(tamSayi(_bulunan!['id'])),
          icon: const Icon(Icons.link_rounded, size: 18),
          label: const Text('Adisyona bağla'),
        ),
      ],
      if (_bulunamadi) ...[
        const SizedBox(height: 14),
        _not(Icons.person_search_outlined, 'Bu bilgiyle üye bulunamadı. Yeni üye açabilirsiniz.', Renk.bilgi, Renk.bilgiZemin, Renk.bilgiKenar),
        const SizedBox(height: 10),
        TextField(controller: _yeniAd, decoration: const InputDecoration(labelText: 'Ad soyad', hintText: 'ör. Ayşe Yılmaz')),
        const SizedBox(height: 8),
        TextField(
            controller: _yeniTel,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Telefon', hintText: 'ör. 0532 111 22 33')),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('sadakat-olustur'),
          onPressed: _mesgul ? null : _olustur,
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: const Text('Üye aç ve bağla'),
        ),
      ],
    ]);
  }

  Widget _uyeOzet(Json u, {bool kompakt = false}) {
    final damga = tamSayi(u['damga']);
    final hedef = u['damga_hedef'] == null ? 0 : tamSayi(u['damga_hedef']);
    final puanli = u['program_turu'] == 'puan';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: Renk.markaAcik,
            child: Text('${u['ad'] ?? '?'}'.trim().isEmpty ? '?' : '${u['ad']}'.trim()[0].toUpperCase(),
                style: TextStyle(color: Renk.marka, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${u['ad'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text([u['telefon'], u['program_adi']].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
            ]),
          ),
          if (puanli)
            Text('${para(tamSayi(u['puan_minor'])).replaceAll('₺', '').trim()} puan',
                style: TextStyle(fontWeight: FontWeight.w800, color: Renk.marka))
          else if (hedef > 0 && _damgaKartlari(u).length <= 1)
            Text('${damga.clamp(0, hedef)}/$hedef', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Renk.marka)),
        ]),
        // Birden çok kart (2026-12-01 sade model): her kartın damgası ayrı.
        if (!kompakt && _damgaKartlari(u).length > 1)
          for (final k in _damgaKartlari(u)) _kartSatiri(k)
        else if (!puanli && hedef > 0 && !kompakt) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < hedef; i++)
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < damga ? Renk.marka : Renk.yuzey,
                  border: Border.all(color: i < damga ? Renk.marka : Renk.cizgiKoyu),
                ),
                child: i < damga ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
              ),
          ]),
        ],
      ]),
    );
  }

  List<Json> _damgaKartlari(Json u) => (u['kartlar'] is List ? u['kartlar'] as List : const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .where((k) => k['tur'] == 'damga')
      .toList();

  Widget _kartSatiri(Json k) {
    final hedef = tamSayi(k['hedef']).clamp(1, 30);
    final damga = tamSayi(k['damga']).clamp(0, hedef);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${k['ad'] ?? 'Kart'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          ),
          Text('$damga/$hedef', style: TextStyle(fontWeight: FontWeight.w800, color: Renk.marka)),
        ]),
        if (k['kural'] != null) Text('${k['kural']}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
        const SizedBox(height: 6),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (var i = 0; i < hedef; i++)
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < damga ? Renk.marka : Renk.yuzey,
                border: Border.all(color: i < damga ? Renk.marka : Renk.cizgiKoyu),
              ),
              child: i < damga ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
            ),
        ]),
      ]),
    );
  }

  Widget _uyeGovde(Json u) {
    final oduller = (u['oduller'] is List ? u['oduller'] as List : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final puanli = u['program_turu'] == 'puan';
    final puan = tamSayi(u['puan_minor']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _uyeOzet(u),
      // Bu adisyon hangi karta? Her kart kendi kuralıyla bakar (2026-12-01).
      if (_onizleme.isNotEmpty) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: koseYuvarlak, border: Border.all(color: Renk.cizgi)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('BU ADİSYON ÖDENİNCE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Renk.soluk)),
            const SizedBox(height: 4),
            for (final k in _onizleme)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${k['kart']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      TextSpan(text: ' · ${k['neden']}', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                    ])),
                  ),
                  Text(tamSayi(k['damga']) > 0 ? '+${tamSayi(k['damga'])} damga' : 'damga yok',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: tamSayi(k['damga']) > 0 ? Renk.basari : Renk.soluk)),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Icon(Icons.card_giftcard_rounded, size: 18, color: Renk.marka),
        const SizedBox(width: 6),
        const Text('Ödüller', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      ]),
      const SizedBox(height: 8),
      if (oduller.isEmpty)
        Text('Yürürlükte ödül yok. İşletme yönetimi › Sadakat › Ödüller ekranından eklenir.', style: TextStyle(fontSize: 13, color: Renk.ikinci))
      else
        for (final o in oduller) _odulSatiri(u, o),
      if (puanli && puan > 0) ...[
        const SizedBox(height: 14),
        const Text('Puanla öde', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _puan,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(hintText: 'en çok ${para(puan < _a.kalan || _a.kalan <= 0 ? puan : _a.kalan)}'),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(height: 46, child: FilledButton(onPressed: _mesgul ? null : _puanlaOde, child: const Text('Düş'))),
        ]),
      ],
      const SizedBox(height: 14),
      _not(Icons.schedule_rounded, 'Damga/puan, adisyonun tamamı ödendiğinde bu üyeye kendiliğinden yazılır.', Renk.bilgi, Renk.bilgiZemin, Renk.bilgiKenar),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('sadakat-kaldir'),
          style: TextButton.styleFrom(foregroundColor: Renk.hata),
          onPressed: _mesgul ? null : _kaldir,
          icon: const Icon(Icons.link_off_rounded, size: 17),
          label: const Text('Üyeyi adisyondan kaldır'),
        ),
      ),
    ]);
  }

  Widget _odulSatiri(Json u, Json o) {
    final hazir = o['hazir'] == true;
    final bitti = o['hak_bitti'] == true;
    final kalan = tamSayi(o['kalan']);
    final alt = bitti
        ? 'Kullanıldı'
        : hazir
            ? (o['kural']?.toString() ?? 'Hazır')
            : (u['program_turu'] == 'damga' ? '$kalan damga kaldı' : '${para(kalan).replaceAll('₺', '').trim()} puan kaldı');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          color: hazir && !bitti ? Renk.basariZemin : Renk.yuzey,
          borderRadius: koseYuvarlak,
          border: Border.all(color: hazir && !bitti ? Renk.basariKenar : Renk.cizgi),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${o['ad'] ?? 'Ödül'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              Text(o['kart_adi'] != null && _damgaKartlari(u).length > 1 ? '${o['kart_adi']} · $alt' : alt,
                  style: TextStyle(fontSize: 12, color: hazir && !bitti ? Renk.basari : Renk.soluk)),
            ]),
          ),
          const SizedBox(width: 8),
          if (hazir && !bitti)
            FilledButton(
              key: ValueKey('sadakat-odul-${o['id']}'),
              style: FilledButton.styleFrom(backgroundColor: Renk.basari, minimumSize: const Size(0, 38)),
              onPressed: _mesgul ? null : () => _odulKullan(o),
              child: const Text('Kullan'),
            ),
        ]),
      ),
    );
  }
}
