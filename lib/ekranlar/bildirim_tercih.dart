import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/form.dart';
import '../ortak/ortak.dart';

/// BİLDİRİM TERCİHLERİ (2026-12-19, 6.2): sahip hangi olaylardan haber alacağını
/// seçer. Sunucu: GET/PUT /api/v1/notifications/preferences (Personel'deki ile
/// aynı uç). Tek anahtar hem uygulama içi hem telefon bildirimini açar/kapatır.
/// Yalnız kişiye özel (görev atandı, vardiya hatırlatması…) türler listelenmez:
/// onlar sahibe hiç gönderilmez.
class BildirimTercihEkrani extends StatefulWidget {
  const BildirimTercihEkrani({super.key});
  @override
  State<BildirimTercihEkrani> createState() => _BildirimTercihEkraniState();
}

class _BildirimTercihEkraniState extends State<BildirimTercihEkrani> {
  static const _yol = '/api/v1/notifications/preferences';
  static const _gizli = {'task_assigned', 'shift_reminder', 'leave_decided', 'delivery_assigned', 'isletme_icgorusu'};

  /// Kategorilerin sahip için anlamlı sırası.
  static const _sira = ['stock', 'staff', 'orders', 'isletme', 'reservations', 'service', 'kitchen'];

  List<Map<String, dynamic>>? _turler;
  ApiHata? _hata;
  final _mesgul = <String>{};

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await Uyg.api.get(_yol);
      if (!mounted) return;
      setState(() {
        _turler = [for (final t in (r is Map ? r.l('types') : const <Map<String, dynamic>>[])) if (!_gizli.contains(t.s('key'))) t];
        _hata = null;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  bool _acik(Map<String, dynamic> t) => t.b('in_app') || t.b('push');

  Future<void> _degistir(Map<String, dynamic> t, bool acik) async {
    final k = t.s('key');
    setState(() {
      _mesgul.add(k);
      t['in_app'] = acik;
      t['push'] = acik;
    });
    try {
      await Uyg.api.put(_yol, {
        'preferences': [
          {'type': k, 'in_app': acik, 'push': acik},
        ],
      });
    } on ApiHata catch (e) {
      if (mounted) {
        setState(() {
          t['in_app'] = !acik;
          t['push'] = !acik;
        });
        hataBildir(e);
      }
    } finally {
      if (mounted) setState(() => _mesgul.remove(k));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final turler = _turler;
    final gruplar = <String, List<Map<String, dynamic>>>{};
    for (final t in turler ?? const <Map<String, dynamic>>[]) {
      gruplar.putIfAbsent(t.s('category'), () => []).add(t);
    }
    final anahtarlar = gruplar.keys.toList()
      ..sort((a, b) {
        final ia = _sira.indexOf(a), ib = _sira.indexOf(b);
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });

    return PaSayfa(
      baslik: 'Bildirim tercihleri',
      alt: 'Hangi olaylardan haber almak istediğinizi seçin',
      geri: true,
      yenile: _yukle,
      children: [
        if (_hata != null && turler == null)
          PaKart(child: BosDurum(baslik: 'Tercihler yüklenemedi', mesaj: _hata!.mesaj, ikon: Icons.wifi_off_rounded))
        else if (turler == null)
          const Column(children: [Iskelet(yukseklik: 120), SizedBox(height: 12), Iskelet(yukseklik: 120)])
        else ...[
          PaKart(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, color: r.silik, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Mutfak bildirimleri (yeni sipariş, ürün hazır, ürün taşındı) mutfak ve servis ekibine gider; '
                  'size varsayılan olarak kapalıdır. Açarsanız her siparişte bildirim alırsınız.',
                  style: TextStyle(color: r.soluk, fontSize: 12.5, height: 1.45),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          for (final g in anahtarlar) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(gruplar[g]!.first.s('category_label', g).toUpperCase(),
                  style: TextStyle(color: r.silik, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: .6)),
            ),
            SatirGrubu([
              for (final t in gruplar[g]!)
                Satir(
                  baslik: t.s('label'),
                  alt: t.s('description'),
                  sag: Switch.adaptive(
                    value: _acik(t),
                    onChanged: _mesgul.contains(t.s('key')) ? null : (v) => _degistir(t, v),
                  ),
                  onTap: _mesgul.contains(t.s('key')) ? null : () => _degistir(t, !_acik(t)),
                ),
            ]),
            const SizedBox(height: 16),
          ],
        ],
      ],
    );
  }
}
