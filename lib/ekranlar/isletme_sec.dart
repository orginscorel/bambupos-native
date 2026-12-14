import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/canli.dart' show basHarf;
import '../core/hesaplar.dart';
import '../core/tema.dart';
import '../ortak/ortak.dart';
import 'eslesme.dart';
import 'kabuk.dart';

/// ÇOKLU İŞLETME (2026-12-14): kayıtlı işletmelerden birini seç / yeni ekle.
///
/// Açılışta 2+ işletme varsa bu ekran gelir (uygulama son işletmeyi kendiliğinden
/// açmaz). Daha fazla › İşletme değiştir de buraya [geri] ile açılır.
class IsletmeSecEkrani extends StatefulWidget {
  const IsletmeSecEkrani({super.key, this.geri = false});

  final bool geri;

  @override
  State<IsletmeSecEkrani> createState() => _IsletmeSecEkraniState();
}

class _IsletmeSecEkraniState extends State<IsletmeSecEkrani> {
  String? _aciliyor;

  Future<void> _ac(Hesap h) async {
    if (_aciliyor != null) return;
    if (widget.geri && h.id == Hesaplar.aktifId) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _aciliyor = h.id);
    HapticFeedback.selectionClick();
    await Hesaplar.gec(h.id);
    if (!mounted) return;
    kabugaGec(context);
  }

  Future<void> _ekle() async {
    if (_aciliyor != null) return;
    await Hesaplar.yeniBaslat();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const EslesmeEkrani()), (_) => false);
  }

  Future<void> _kaldir(Hesap h) async {
    final evet = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${h.gorunenAd} kaldırılsın mı?'),
        content: const Text(
          'İşletme yalnız bu telefonun listesinden çıkar. Tekrar eklemek için yeni eşleme kodu gerekir. '
          'Sunucudaki eşlemeyi işletme sahibi panelde Cihazlar bölümünden kaldırabilir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Marka.gul),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (evet != true || !mounted) return;
    final aktifti = h.id == Hesaplar.aktifId;
    await Hesaplar.kaldir(h.id);
    if (!mounted) return;
    bildir('${h.gorunenAd} kaldırıldı', tur: BildirimTur.bilgi);
    if (Hesaplar.liste.isEmpty) {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const EslesmeEkrani()), (_) => false);
      return;
    }
    if (aktifti && widget.geri) {
      // Açık işletme kaldırıldı: arkadaki kabuk eski işletmeye ait → seçime yeniden gir.
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const IsletmeSecEkrani()), (_) => false);
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final liste = [...Hesaplar.liste]..sort((a, b) => (b.son ?? DateTime(2000)).compareTo(a.son ?? DateTime(2000)));
    return PopScope(
      canPop: widget.geri,
      child: PaSayfa(
        baslik: widget.geri ? 'İşletme değiştir' : 'İşletme seçin',
        alt: 'Bu telefona eklenmiş ${liste.length} işletme',
        geri: widget.geri,
        children: [
          SatirGrubu([
            for (final h in liste)
              Semantics(
                button: true,
                selected: widget.geri && h.id == Hesaplar.aktifId,
                child: InkWell(
                  onTap: () => _ac(h),
                  onLongPress: () => _kaldir(h),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                    child: Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: Marka.geceGrad),
                        child: Text(basHarf(h.gorunenAd), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(h.gorunenAd, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 15.5)),
                          if (h.kisi.isNotEmpty)
                            Text(h.kisi, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12.5)),
                        ]),
                      ),
                      if (widget.geri && h.id == Hesaplar.aktifId)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: r.birincil.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                          child: Text('Açık', style: TextStyle(color: r.birincil, fontSize: 11.5, fontWeight: FontWeight.w700)),
                        ),
                      if (_aciliyor == h.id)
                        const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)))
                      else
                        PopupMenuButton<String>(
                          tooltip: 'Seçenekler',
                          icon: Icon(Icons.more_vert_rounded, color: r.silik),
                          onSelected: (_) => _kaldir(h),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'kaldir', child: Text('Bu telefondan kaldır')),
                          ],
                        ),
                    ]),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          SatirGrubu([
            Satir(
              baslik: 'Yeni işletme ekle',
              alt: 'Eşleme koduyla başka bir işletmeye bağlanın',
              ikon: Icons.add_business_rounded,
              onTap: _ekle,
            ),
          ]),
          const SizedBox(height: 14),
          Text(
            'Her işletmenin eşlemesi ayrıdır; birine geçmek ötekinin oturumunu kapatmaz. '
            'Zaten ekli bir işletme yeniden eklenemez.',
            style: TextStyle(color: r.soluk, fontSize: 12.5, height: 1.45),
          ),
        ],
      ),
    );
  }
}
