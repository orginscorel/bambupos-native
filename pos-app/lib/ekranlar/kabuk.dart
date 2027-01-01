import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app/hareket.dart';
import '../core/ajan.dart';
import '../core/api.dart';
import '../core/mali_cihaz.dart';
import '../core/mali_durum.dart';
import '../core/modeller.dart';
import '../core/online_merkezi.dart';
import 'cerceve.dart';
import 'borclar_ekrani.dart';
import 'gecmis_ekrani.dart';
import 'gorevler_ekrani.dart';
import 'fire_ekrani.dart';
import 'giderler_ekrani.dart';
import 'guncelleme.dart';
import 'gun_sonu_ekrani.dart';
import 'hizli_satis_ekrani.dart';
import 'hizli_satis/hs_listeler.dart';
import 'kasa_ekrani.dart';
import 'kasa_kapanisi.dart';
import 'kds_ekrani.dart';
import 'mali_baglar.dart';
import 'masa_panosu.dart';
import 'masalar_ekrani.dart';
import 'mesailer_ekrani.dart';
import 'mesai_qr_ekrani.dart';
import 'raporlar_ekrani.dart';
import 'self_ekrani.dart';
import 'teslimat_ekrani.dart';
import 'tezgah_ekrani.dart';
import 'usb_cihazlar.dart';
import 'musteri_monitor.dart';
import '../core/musteri_ekrani.dart';
import 'online_siparis.dart';
import 'ozel_siparis/os_ekrani.dart';
import 'muhasebe_ekrani.dart';
import 'ortak.dart';

/// Panelin OPERASYON ekranları — web resources/js/config/navigation.ts ile
/// AYNI sıra, anahtar, yol, izin, istasyon ve özellik bayrağı. Yönetim
/// ekranları (Menü, Stok, Personel, Ayarlar, Rezervasyon …) bilerek
/// yok — onlar İşletme Yönetimi'nde (kullanıcı kararı 2026-10-26).
/// Raporlar 2026-10-27'de sahip isteğiyle POS'a eklendi.
enum PosEkrani {
  /// KAFE TEZGÂHI (2026-11-29): yalnız işletme türü self servis kafe olan
  /// işletmede (isletme_turu.tezgah) — diğerlerinde hiç görünmez.
  tezgah('tezgah', 'Tezgâh', 'Kafe tezgâhı', Icons.storefront_outlined, '/panel/tezgah', izin: null),
  /// HIZLI SATIŞ (2026-11-29): market / manav / bakkal — yalnız işletme
  /// türünün akışı hizli_satis ise.
  hizliSatis('hizli-satis', 'Hızlı Satış', 'Hızlı satış', Icons.barcode_reader, '/panel/hizli-satis', izin: null),
  /// ÖZEL SİPARİŞ (2026-12-06, pastane): yalnız işletme türü yeteneği `ozel_siparis` açıkken.
  ozelSiparis('ozel-siparisler', 'Özel siparişler', 'Özel siparişler', Icons.cake_outlined, '/panel/ozel-siparisler', izin: null),
  siparis('orders', 'Siparişler', 'Sipariş girişi ekranı', Icons.content_paste_rounded, '/panel/siparisler', izin: 'orders.view'),
  gecmis('orders-gecmis', 'Önceki adisyonlar', 'Önceki adisyonlar', Icons.history_rounded, '/panel/siparisler/gecmis', izin: 'orders.view'),
  /// MARKET (2026-12-05, web usePanelNav SKT_NAV / MANAV_NAV / STOK_NAV): yalnız hızlı satış
  /// türünde, satış geçmişinin hemen altında. Sunucu kapalı türde 404 döner.
  skt('skt', 'SKT yaklaşan ürünler', 'SKT yaklaşan', Icons.calendar_today_outlined, '/panel/skt-yaklasan', izin: 'orders.view'),
  manav('manav-barkod', 'Sebze & meyve kodları', 'Sebze & meyve kodları', Icons.balance_rounded, '/panel/manav-barkodlari', izin: 'orders.view'),
  stokListesi('stok-listesi', 'Stok ve barkod listesi', 'Stok listesi', Icons.view_list_outlined, '/panel/stok-listesi', izin: 'reports.view'),
  masalar('tables', 'Masalar', 'Masalar', Icons.qr_code_2_rounded, '/panel/masalar', izin: 'tables.view'),
  kasa('cashier', 'Kasa', 'Kasa ekranı', Icons.shopping_cart_outlined, '/panel/kasa', izin: 'payments.take', para: true),
  kasaKapanis('cash-desk', 'Kasa Kapanışı', 'Kasa kapanışı', Icons.account_balance_wallet_outlined, '/panel/kasa/yonetim', izin: 'cash.view', para: true),
  mutfak('kds', 'Mutfak', 'Mutfak ekranı', Icons.soup_kitchen_outlined, '/panel/mutfak',
      izin: 'kds.view', istasyonlar: ['kitchen'], ozellik: 'hazirlik_takibi', serit: 'kitchen'),
  barista('barista', 'Barista', 'Barista ekranı', Icons.coffee_outlined, '/panel/barista',
      izin: 'kds.view', istasyonlar: ['barista'], ozellik: 'hazirlik_takibi', serit: 'barista'),
  nargile('nargile', 'Nargile', 'Nargile ekranı', Icons.local_fire_department_outlined, '/panel/nargile',
      izin: 'kds.view', istasyonlar: ['hookah'], ozellik: 'nargile', serit: 'nargile'),
  komi('runner', 'Komi', 'Servis ekranı', Icons.notifications_none_rounded, '/panel/komi', izin: 'kds.deliver', ozellik: 'hazirlik_takibi'),
  teslimat('delivery', 'Teslimat', 'Teslimat', Icons.local_shipping_outlined, '/panel/teslimat', izin: 'delivery.view', ozellik: 'delivery'),
  /// SELF SATIŞ (2026-10-30): gel-al / telefon siparişleri — yalnız eklentisi açık işletmede.
  self('self', 'Self Satış', 'Self satış', Icons.shopping_bag_outlined, '/panel/self', izin: 'orders.view', ozellik: 'self_satis'),
  gorevler('tasks', 'Görevler', 'Görevler', Icons.assignment_outlined, '/panel/gorevler', izin: 'tasks.view'),
  mesailer('mesailer', 'Mesailer', 'Mesailer', Icons.schedule_rounded, '/panel/mesai', izin: 'staff.view', ozellik: 'shifts'),
  /// Tüm personel: mesai başlatmak yetki değil zorunluluk (web ile aynı karar).
  mesaiQr('mesai-qr', 'Mesai / mola QR', 'Mesai QR', Icons.schedule_rounded, '/panel/mesai-qr', izin: null, ozellik: 'shifts'),
  borclar('receivables', 'Borçlar / Şahıslar', 'Borçlar / Şahıslar', Icons.inbox_outlined, '/panel/borclar', izin: 'receivables.view', ozellik: 'receivables', para: true),
  giderler('expenses', 'Giderler', 'Giderler', Icons.receipt_outlined, '/panel/gelir-gider', izin: 'cash.close', para: true),
  /// FİRE / ZAYİ (2026-12-11): hatalı yapılan ürün (reçete + karton bardak/kapak/tutamaç),
  /// düşen bardak. Barista/kasiyer girer (stock.waste); yalnız stok eklentisi açıkken.
  fire('fire', 'Fire / zayi', 'Fire', Icons.delete_sweep_outlined, '/panel/stok/fire', izin: 'stock.waste', ozellik: 'inventory'),
  gunSonu('eod', 'Gün Sonu', 'Gün sonu', Icons.assignment_outlined, '/panel/gun-sonu', izin: 'reports.view', para: true),
  /// MUHASEBELEŞTİRME (2026-12-09): mali fişi kesilmemiş nakit satışlar — yalnız mali cihaz kurulu
  /// işletmede (eklenti `muhasebelestirme`), kasa ve yöneticiler (payments.take).
  muhasebe('muhasebe', 'Muhasebeleştirme', 'Muhasebeleştirme', Icons.receipt_long_outlined, '/panel/muhasebelestirme', izin: 'payments.take', ozellik: 'muhasebelestirme', para: true),
  raporlar('reports', 'Raporlar', 'Raporlar', Icons.bar_chart_rounded, '/panel/raporlar', izin: 'reports.view', para: true);

  const PosEkrani(this.anahtar, this.etiket, this.rozet, this.ikon, this.yol,
      {required this.izin, this.istasyonlar = const [], this.ozellik, this.serit, this.para = false});
  final String anahtar;
  final String etiket;
  final String rozet;
  final IconData ikon;
  final String yol;
  final String? izin;
  final List<String> istasyonlar;
  final String? ozellik;

  /// KDS ekranının kulvarı (kitchen / barista / nargile).
  final String? serit;

  /// Tutar gösteren ekran: para görmeyen istasyonda (mutfak/komi) sunucu
  /// da açmaz (TerminalStation::showsMoney).
  final bool para;

  static PosEkrani? yoldan(String yol) {
    final y = yol.split('?').first.replaceAll(RegExp(r'/+$'), '');
    for (final e in values) {
      if (e.yol == y) return e;
    }
    return null;
  }
}

/// usePanelNav CEKMECE_GIZLI_ANAHTAR: "Tümü" kutusunda görünmeyenler
/// (şeritte kısayolu olan ya da yönetimde duran bölümler).
const _cekmeceGizli = {'inventory', 'wifi', 'discounts', 'catalog', 'runner', 'barista', 'kds', 'tables', 'staff', 'shifts', 'tasks', 'mesailer', 'settings', 'self'};

const _tezgahGizli = {
  PosEkrani.siparis, PosEkrani.masalar, PosEkrani.kasa, PosEkrani.hizliSatis,
  PosEkrani.self, PosEkrani.teslimat, PosEkrani.borclar, PosEkrani.komi, PosEkrani.nargile,
  // 2026-12-05: self kafede hazırlık ekranı tek — Barista; ayrı Mutfak ekranı yok.
  PosEkrani.mutfak,
};

/// PERAKENDE (hızlı satış türleri, 2026-12-06 işletme): sipariş panosu, ayrı kasa ve
/// borçlar/şahıslar yok — satış, tahsilat ve veresiye hızlı satışın içinde (web HIZLI_GIZLI_NAV).
const _hizliGizli = {PosEkrani.siparis, PosEkrani.kasa, PosEkrani.borclar, PosEkrani.masalar};

/// Cihazın istasyonu → açılışta gelen ana ekran.
PosEkrani anaEkran(Oturum o) {
  // Self kafe: sipariş/kasa cihazı tezgâhla açılır (web acilis_ekrani).
  // Yetki listesi eksik gelse bile self kafede ana ekran ASLA kasa/sipariş panosu olmaz
  // (bunlar self kafede yok); tezgâhın kendisi sunucuda yetkiyi denetler.
  if (o.tezgahTuru && !const {'kitchen', 'barista', 'nargile', 'komi'}.contains(o.istasyon)) return PosEkrani.tezgah;
  // Market / manav: satış cihazı hızlı satışla açılır (web acilis_ekrani).
  if (o.hizliSatisTuru && hizliSatisYetkisi(o) && !const {'kitchen', 'barista', 'nargile', 'komi'}.contains(o.istasyon)) return PosEkrani.hizliSatis;
  return _istasyonEkrani(o);
}

/// Özel sipariş (pastane) yeteneği: sunucu `isletme_turu.yetenekler.ozel_siparis` (yoksa kapalı).
bool ozelSiparisAcik(Oturum o) {
  final y = o.isletmeTuru['yetenekler'];
  return y is Map && y['ozel_siparis'] == true;
}

/// Web HizliSatisController::kapi ile aynı: satış yapan tahsil eder.
bool hizliSatisYetkisi(Oturum o) => o.yetki('payments.take') || o.yetki('orders.create');

/// Web TezgahController::kapi ile aynı: ödeme alan, sipariş giren ya da hazırlayan.
bool tezgahYetkisi(Oturum o) => o.yetki('payments.take') || o.yetki('orders.create') || o.yetki('kds.view');

PosEkrani _istasyonEkrani(Oturum o) => switch (o.istasyon) {
      'kasa' => PosEkrani.kasa,
      'kitchen' => PosEkrani.mutfak,
      'barista' => PosEkrani.barista,
      'nargile' => PosEkrani.nargile,
      'komi' => PosEkrani.komi,
      _ => PosEkrani.siparis,
    };

/// Ekranın işletme türüne göre adı (sunucu `etiketler`; ör. tatlıcıda manav → "Terazi ürün kodları").
String ekranAdi(Oturum o, PosEkrani e) {
  final et = o.isletmeTuru['etiketler'];
  final ozel = et is Map ? et[e.anahtar] : null;
  if (ozel is String && ozel.isNotEmpty) return ozel;
  if (e == PosEkrani.gecmis && o.hizliSatisTuru) return 'Önceki satışlar';
  return e.etiket;
}

/// usePanelNav süzgeci birebir: izin → istasyon kapsamı → özellik bayrağı.
bool ekranGorunur(Oturum o, PosEkrani e) {
  if (e == PosEkrani.ozelSiparis) return ozelSiparisAcik(o) && (o.yetki('payments.take') || o.yetki('orders.create') || o.yetki('orders.view'));
  if (e == PosEkrani.tezgah) return o.tezgahTuru && (tezgahYetkisi(o) || anaEkran(o) == PosEkrani.tezgah);
  // SELF KAFE (tezgâh): masa/adisyon yok, ödeme tezgâhta önden alınır → sipariş
  // panosu, masalar, ayrı kasa, hızlı satış kasası, self satış, teslimat, borç YOK.
  if (o.tezgahTuru && _tezgahGizli.contains(e)) return false;
  if (o.hizliSatisTuru && _hizliGizli.contains(e)) return false;
  if (e == PosEkrani.hizliSatis) return o.hizliSatisTuru && hizliSatisYetkisi(o);
  if (e == PosEkrani.skt || e == PosEkrani.manav || e == PosEkrani.stokListesi) {
    if (!o.hizliSatisTuru) return false;
    final yet = o.isletmeTuru['yetenekler'];
    if (e == PosEkrani.skt && yet is Map && yet['son_kullanma'] == false) return false;
    // Tipe özel gizli bölümler (sunucu `gizli_bolumler`; ör. tatlıcıda SKT ve sebze-meyve yok).
    final gizli = o.isletmeTuru['gizli_bolumler'];
    if (gizli is List && (gizli.contains(e.anahtar) || (e == PosEkrani.skt && gizli.contains('skt-takibi')))) return false;
    // SKT ve sebze kodları: web uç kapısı orders.view | payments.take; stok listesi yalnız reports.view.
    if (e != PosEkrani.stokListesi && (o.yetki('orders.view') || o.yetki('payments.take'))) return true;
  }
  if (e.izin != null && !o.yetki(e.izin!)) return false;
  final ist = o.istasyonlar;
  if (e.istasyonlar.isNotEmpty && ist.isNotEmpty && !e.istasyonlar.any(ist.contains)) return false;
  // Ücretli Self Satış eklentisi yalnız açıkça açıksa görünür (bilinmeyen = kapalı).
  if (e.ozellik != null && !o.eklenti(e.ozellik!, varsayilan: !const {'self_satis', 'muhasebelestirme', 'inventory'}.contains(e.ozellik))) return false;
  if (e.para && !o.paraGorur) return false;
  return true;
}

/// Açılabilir ekranlar: cihazın ana ekranı + kişinin görebildikleri.
List<PosEkrani> ekranlariHesapla(Oturum o) {
  final ana = anaEkran(o);
  return [ana, ...PosEkrani.values.where((e) => e != ana && ekranGorunur(o, e))];
}

/// "Tümü" kutusu: web çekmecesi (aynı sıra, gizli anahtarlar hariç).
/// Kasa cihazında Görevler şeritte değil (Kasa · Siparişler · Self), bu
/// yüzden "Tümü" kutusunda görünür.
List<PosEkrani> cekmeceEkranlari(Oturum o) => PosEkrani.values
    .where((e) =>
        ekranGorunur(o, e) &&
        (!_cekmeceGizli.contains(e.anahtar) || (e.anahtar == 'tasks' && o.istasyon == 'kasa')))
    .toList();

/// Online sipariş / çağrı / kurye eklentilerinden biri AÇIK mı (varsayılan
/// kapalı: liste gelmezse ya da anahtar yoksa hiçbir şey değişmez).
bool onlineAcik(Oturum o) => OnlineMerkezi.eklentiler.any((k) => o.eklenti(k, varsayilan: false));

/// Başka bir ekrandan (ör. adisyon "Kasaya git") kabuğa ekran değiştirme isteği.
final ekranIstegi = ValueNotifier<PosEkrani?>(null);

/// Web PanelSeritHost: tüm POS ekranlarında ortak alt şerit (kısayollar,
/// "Tümü" kutusu, kişi menüsü, cihaz durumu). Künye/kısayollar sunucudan.
Widget posAltSerit(BuildContext context, {required PosEkrani? secili, required void Function(PosEkrani) git}) {
  final durum = context.durum;
  final o = durum.oturum!;
  final ekranlar = ekranlariHesapla(o);
  final kim = o.seritKimlik;
  final kisi = (kim['kisi'] as String?) ?? o.operatorAd;
  final rol = (kim['rol'] as String?) ?? o.operatorRol;
  final sube = (kim['sube'] as String?) ?? o.sube;

  final kisayollar = <SeritKisayol>[];
  for (final k in o.seritKisayol) {
    // `yol` web sayfası olabilir; `panel` (ör. /panel/ozel-siparisler) yerel ekranı gösterir.
    final hedef = PosEkrani.yoldan('${k['yol'] ?? ''}') ?? PosEkrani.yoldan('${k['panel'] ?? ''}');
    if (hedef == null || !ekranlar.contains(hedef)) continue;
    kisayollar.add(SeritKisayol(
      ad: '${k['ad'] ?? ekranAdi(o, hedef)}',
      kisa: '${k['kisa'] ?? k['ad'] ?? ekranAdi(o, hedef)}',
      // Web şeridi `panelIkon` (AppIcon adı) çizer; `ikon` eski şerit SVG adıdır (odeme, adisyon…).
      // Tanınmayan ad yuvarlağa düşmesin: önce panelIkon, sonra ikon, en son ekranın kendi simgesi.
      ikon: webSimgeVeya((k['panelIkon'] ?? k['ikon']) as String?, hedef.ikon),
      renk: k['renk'] as String?,
      secili: hedef == secili,
      bas: () => git(hedef),
    ));
  }
  final cekmece = cekmeceEkranlari(o);
  final VoidCallback? tumuAc = cekmece.isEmpty
      ? null
      : () => tumBolumlerAc(
            context,
            [for (final e in cekmece) CekmeceOgesi(ad: ekranAdi(o, e), ikon: e.ikon, secili: e == secili, bas: () => git(e))],
            // Telefon tek sıra şerit: kişi bilgisi ve menüsü çekmecenin başında (web 0.40.33).
            telefonUst: KisiMenusuIci(
              ad: kisi,
              rol: rol,
              alt: [o.isletme, sube ?? ''].where((s) => s.isNotEmpty).join(' · '),
              personelDegistir: durum.kilitle,
            ),
          );
  // Tezgahın "Menü — diğer ekranlar" düğmesi (web .ub dashboard) aynı kutuyu açar.
  kabukTumuAc = tumuAc;

  return AltCubuk(
    isletme: (kim['isletme'] as String?) ?? o.isletme,
    // 2026-12-16 (web ile aynı): cihaz türü açıkça — "Tablet · Kasa Tableti · Android · Uygulama".
    cihaz: cihazKunyesi(context, (kim['cihaz'] as String?) ?? o.cihazAd),
    cihazIkon: cihazTuru(context).$2,
    kisi: kisi,
    rol: rol,
    kisiMenusu: (_) => KisiMenusuIci(
      ad: kisi,
      rol: rol,
      alt: [o.isletme, sube ?? ''].where((s) => s.isNotEmpty).join(' · '),
      personelDegistir: durum.kilitle,
    ),
    kisayollar: kisayollar,
    tumu: tumuAc,
    cihazlar: [
      _internetOgesi(),
      if (durum.ajan != null) _ajanOgesi(durum.ajan!),
      // Müşteri ekranı monitörü (Windows, ekran bir kez açılıp monitör okununca).
      if (MusteriEkrani.ornek.monitor.value != null) musteriMonitorOgesi(context)!,
      if (durum.ajan?.usbDestekli ?? false) _usbOgesi(durum.ajan!, () => usbCihazlarAc(context, durum.ajan!)),
      if (durum.maliDurum case final md? when md.aktif || (durum.ajan?.mali?.aktif ?? false))
        _maliOgesi(md, durum.ajan?.mali),
      for (final c in o.seritCihaz)
        _sunucuCihazi(c, mesaiQrAc: ekranlar.contains(PosEkrani.mesaiQr) ? () => git(PosEkrani.mesaiQr) : null),
    ],
    // Uygulamanın kendi sürümü; dokununca sürüm notları (uygulama + panel).
    surum: durum.surum,
    ek: onlineAcik(o) ? OnlineDugmesi(merkez: durum.online) : null,
  );
}

/* ───────── Alt şerit cihaz simgeleri ───────── */

String _onceSure(DateTime? t) {
  if (t == null) return '—';
  final f = DateTime.now().difference(t);
  if (f.inSeconds < 60) return '${f.inSeconds < 1 ? 1 : f.inSeconds} sn önce';
  if (f.inMinutes < 60) return '${f.inMinutes} dk önce';
  if (f.inHours < 24) return '${f.inHours} sa önce';
  return '${f.inDays} gün önce';
}

SeritCihaz _internetOgesi() {
  SeritCihaz olustur() {
    final b = sunucuBagli.value;
    return SeritCihaz(
      ad: 'İnternet',
      ikon: b ? Icons.public_rounded : Icons.public_off_rounded,
      durum: b ? 'iyi' : 'kopuk',
      balon: b ? 'Sunucuya bağlı' : 'Sunucuya ulaşılamıyor',
      aciklama: 'Uygulamanın BamBumPOS sunucusuyla bağlantısı. Siparişler, masalar ve ödemeler '
          'anında sunucuya kaydedilir ve diğer cihazlarda görünür. Bağlantı koparsa yeni işlem '
          'kaydedilemez; Wi-Fi veya mobil veriyi kontrol edin.',
      ayrintilar: [('Son yanıt', _onceSure(sunucuSonYanit))],
    );
  }

  return SeritCihaz(ad: 'İnternet', ikon: Icons.public_rounded, balon: '', dinle: sunucuBagli, canli: olustur);
}

SeritCihaz _ajanOgesi(YazdirmaAjani a) {
  SeritCihaz olustur() {
    final d = a.durum;
    final iyi = d.startsWith('Bağlı');
    final calisiyor = d.contains('taranıyor') || d == 'Bekliyor';
    return SeritCihaz(
      ad: 'Yazdırma ajanı',
      ikon: Icons.wifi_tethering_rounded,
      durum: iyi ? 'iyi' : (calisiyor ? 'uyari' : 'kopuk'),
      balon: d,
      aciklama: 'Bu cihaz, işletmenin yerel ağındaki fiş yazıcılarını ve POS / ÖKC cihazlarını '
          'bulur ve İşletme Yönetimi › Yazıcılar sayfasına bildirir. Ağ yazıcısına giden '
          'fişleri (mutfak, hesap) de bu cihaz basar.',
      ayrintilar: [
        ('Ağda bulunan yazıcı', '${a.bulunanYazicilar.length}'),
        ('Ağda bulunan POS / ÖKC', '${a.bulunanPos.length}'),
        ('Son tarama', _onceSure(a.sonTarama)),
        ('Bu açılışta basılan fiş', '${a.basilanFis}'),
        ('USB cihazlar', a.usbDestekli ? '${a.usbCihazlar.length}' : (Platform.isIOS ? 'iOS\'ta USB cihaz desteklenmez' : '—')),
      ],
      eylem: (ad: 'Ağı şimdi tara', bas: a.tara, kapat: false),
    );
  }

  return SeritCihaz(ad: 'Yazdırma ajanı', ikon: Icons.wifi_tethering_rounded, balon: '', dinle: a, canli: olustur);
}

String _tl(Object? minor) {
  final k = (minor is num ? minor.toInt() : int.tryParse('$minor') ?? 0);
  final s = (k / 100).toStringAsFixed(2).replaceAll('.', ',');
  final p = s.split(',');
  final b = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '₺$b,${p[1]}';
}

String _ecrAd(Object? e) {
  final ham = e is Map ? '${e['ad'] ?? e['name'] ?? e['kod'] ?? ''}' : '${e ?? ''}';
  return switch (ham) {
    'InposEcrMainMenu' => 'Ana menüde, satışa hazır',
    'InposEcrSale' || 'InposEcrInSale' => 'Satış sürüyor',
    'InposEcrPayment' => 'Ödeme bekleniyor',
    'InposEcrServiceMenu' => 'Servis menüsünde',
    'InposEcrLocked' => 'Kilitli',
    '' => '—',
    _ => ham,
  };
}

/// MALİ CİHAZ şerit öğesi — tüm platformlarda (sunucu durumu); Windows'ta bu
/// bilgisayardaki Connect bilgisi ve "Cihazı eşleştir" eklenir.
SeritCihaz _maliOgesi(MaliDurum md, MaliCihaz? yerel) {
  SeritCihaz olustur() {
    final c = md.cihaz;
    final cn = md.connect;
    final f = md.sonFis;
    final b = md.bugun;
    final s = yerel?.son ?? const <String, dynamic>{};
    final yerelVar = yerel != null && yerel.aktif;
    final hazir = md.hazir || (yerel?.hazir ?? false);
    final String balon;
    final String durum;
    if (!md.gonderim) {
      balon = 'Kapalı — satışlar mali cihaza gönderilmiyor';
      durum = 'uyari';
    } else if (hazir) {
      balon = 'Bağlı · ${_ecrAd(md.veri['ecr_durum'] ?? s['ecr_state'])}';
      durum = 'iyi';
    } else if (yerelVar && s['yonetmiyor'] == true) {
      // 2027-01-01: ÖKC'yi başka bilgisayar yönetiyor → bu bilgisayar beklemede (ödemeler yine alınır).
      balon = 'Beklemede — mali cihazı ${s['yoneten_bilgisayar'] ?? 'başka bilgisayar'} yönetiyor';
      durum = 'uyari';
    } else if (yerelVar) {
      balon = yerel.durum;
      durum = yerel.hata != null ? 'kopuk' : 'uyari';
    } else if (!md.connectCanli) {
      balon = 'Bağlı değil — Windows bilgisayarda BamBumPOS açık değil';
      durum = 'kopuk';
    } else {
      balon = 'Bağlı değil — ${cn['mesaj'] ?? 'Connect cihaza ulaşamıyor'}';
      durum = 'kopuk';
    }
    final kisim = md.kisimlar.map((k) => '${k['no']}: %${(k['kdv'] as num?)?.toString().replaceAll(RegExp(r'\.0+$'), '') ?? k['kdv']}${'${k['ad'] ?? ''}'.isEmpty ? '' : ' ${k['ad']}'}').join(' · ');
    final sonFisZaman = DateTime.tryParse('${f['zaman'] ?? ''}')?.toLocal();
    return SeritCihaz(
      ad: 'Mali cihaz',
      ikon: Icons.receipt_long_rounded,
      durum: durum,
      balon: balon,
      aciklama: 'İnPOS yazar kasa POS (ÖKC). Cihazı, aynı ağdaki Windows bilgisayarda çalışan '
          'BamBumPOS (Connect) yönetir. Bu cihazdan — web, Mac, iPad ya da telefon — alınan '
          'ödemelerin mali fişi o bilgisayar üzerinden kesilir; Windows kapalıysa ödemeler normal '
          'yoldan alınır. Eşleştirme bir kez, Windows uygulamasından yapılır. Cihaz bağlantısı '
          'koptuğunda ödemeler kendiliğinden normal yoldan alınır; gönderimi aşağıdaki anahtardan ya da '
          'İşletme Yönetimi › POS terminalleri\'nden açıp kapatabilirsiniz.',
      ayrintilar: [
        ('Cihaz', '${c['ad'] ?? 'İnPOS'} · ${c['seri'] ?? s['cihaz_seri'] ?? '—'}'),
        ('Durum', hazir ? _ecrAd(md.veri['ecr_durum'] ?? s['ecr_state']) : 'Bağlı değil'),
        ('Eşleme adresi', '${c['adres'] ?? (s['ip'] == null ? '—' : '${s['ip']}:${s['port'] ?? ''}')}'),
        ('Yöneten bilgisayar', [
          if (md.yonetenAdi() case final y?) y else if ('${cn['bilgisayar'] ?? ''}'.isNotEmpty) '${cn['bilgisayar']}',
          if ('${cn['ip'] ?? ''}'.isNotEmpty) '${cn['ip']}',
          md.connectCanli ? 'çevrimiçi' : 'çevrimdışı',
        ].join(' · ')),
        ('Son bildirim', _onceSure(DateTime.tryParse('${cn['son_bildirim'] ?? ''}')?.toLocal())),
        ('Satış gönderimi', md.gonderim ? 'Açık' : 'Kapalı'),
        ('Son fiş', f.isEmpty ? '—' : '${f['fis']} · ${_tl(f['tutar_minor'])} · ${_onceSure(sonFisZaman)}'),
        ('Bugün', '${b['fis'] ?? 0} fiş · ${_tl(b['tutar_minor'])}${(b['hata'] ?? 0) != 0 ? ' · ${b['hata']} hata' : ''}${(b['bekleyen'] ?? 0) != 0 ? ' · ${b['bekleyen']} bekliyor' : ''}'),
        if (kisim.isNotEmpty) ('KDV kısımları', kisim),
        if (c['sdk'] != null) ('SDK', '${c['sdk']}'),
        if (yerelVar) ('Bu bilgisayar', yerel.durum),
        if (md.yenilemeSonucu != null) ('Bağlantı yenileme', md.yenilemeSonucu!),
        if (md.gonderimSonucu != null) ('Gönderim', md.gonderimSonucu!),
        if ((md.veri['son_red'] ?? s['son_hata'] ?? c['son_hata']) case final h? when '$h'.isNotEmpty) ('Son hata', '$h'),
      ],
      // Kasadan aç/kapa (2026-12-07): cihaz kopukken İşletme Yönetimi'ne gitmeden fişsiz satışa geçilir.
      anahtar: md.gonderimYetki
          ? (
              ad: 'Satışları mali cihaza gönder',
              alt: !md.gonderim
                  ? 'Kapalı — ödemeler fişsiz alınır'
                  : hazir
                      ? 'Açık — fişler cihazdan kesilir'
                      : 'Açık — cihaz bağlanınca fişler cihazdan kesilir',
              deger: md.gonderim,
              mesgul: md.gonderimDegisiyor,
              degis: (v) => unawaited(md.gonderimAyarla(v)),
            )
          : null,
      // 2027-01-01: yöneten bilgisayar / kasa → ÖKC bağları (İşletme Yönetimi ile aynı ayar).
      ikincil: md.gonderimYetki && md.okcler.isNotEmpty
          ? (ad: 'Bilgisayar ve kasa bağları', ikon: Icons.lan_outlined, bas: (ctx) => maliBaglarPenceresi(ctx, md))
          : null,
      // Bağlı değil ama Windows (Connect) canlı → "Bağlantıyı yenile": cihazı yeniden başlatmadan SDK sıfırlanır.
      eylem: md.gonderim && !hazir && md.connectCanli
          ? (ad: md.yenileniyor ? 'Yenileniyor…' : 'Bağlantıyı yenile', bas: () => unawaited(md.baglantiyiYenile()), kapat: false)
          : yerelVar
              ? (ad: 'Cihazı eşleştir', bas: () => unawaited(yerel.eslestir()), kapat: false)
              : (ad: 'Durumu yenile', bas: () => unawaited(md.yenile()), kapat: false),
    );
  }

  return SeritCihaz(
    ad: 'Mali cihaz',
    ikon: Icons.receipt_long_rounded,
    balon: '',
    dinle: yerel == null ? md : Listenable.merge([md, yerel]),
    canli: olustur,
  );
}

SeritCihaz _usbOgesi(YazdirmaAjani a, VoidCallback ac) {
  SeritCihaz olustur() {
    final l = a.usbCihazlar;
    final izin = l.where((c) => c.izinGerekli).length;
    final yeni = l.where((c) => c.tur != 'bilinmiyor' && !a.usbBilinen(c)).length;
    return SeritCihaz(
      ad: 'USB cihazlar',
      ikon: Icons.usb_rounded,
      durum: a.usbHata != null || izin > 0 ? 'uyari' : 'iyi',
      balon: a.usbHata ??
          (l.isEmpty
              ? 'Bağlı USB yazıcı / POS yok'
              : [
                  '${l.length} USB cihaz',
                  if (izin > 0) '$izin izin bekliyor',
                  if (yeni > 0) '$yeni eklenmedi',
                ].join(' · ')),
      aciklama: 'Bu cihaza USB kablosuyla takılı fiş yazıcıları ve kart POS cihazları. Takılan cihaz '
          'kendiliğinden bulunur ve İşletme Yönetimi\'ne bildirilir; USB yazıcıya giden fişleri bu cihaz basar.',
      ayrintilar: [
        ('USB yazıcı', '${l.where((c) => c.tur == 'yazici').length}'),
        ('USB kart POS', '${l.where((c) => c.tur == 'pos').length}'),
        ('Son tarama', _onceSure(a.usbSonTarama)),
      ],
      eylem: (ad: 'USB cihazları yönet', bas: ac, kapat: true),
    );
  }

  return SeritCihaz(ad: 'USB cihazlar', ikon: Icons.usb_rounded, balon: '', dinle: a, canli: olustur);
}

SeritCihaz _sunucuCihazi(Json c, {VoidCallback? mesaiQrAc}) {
  final tur = '${c['ikon'] ?? ''}';
  final iyi = c['iyi'] != false;
  final (aciklama, eylem) = switch (tur) {
    'printer' || 'yazici' => (
        'İşletmede tanımlı fiş ve mutfak yazıcıları. Siparişler ilgili istasyonun yazıcısına, '
            'hesap fişi kasa yazıcısına gider. Sarı yanıyorsa en az bir yazıcı son işte hata '
            'verdi: kağıdı, gücü ve kabloyu / ağ bağlantısını kontrol edin.',
        null,
      ),
    'tablet' || 'terminal' => (
        'İşletmeye eşlenmiş POS uygulamaları (tablet, telefon, bilgisayar). Personel kendi '
            'PIN\'iyle girip sipariş alır; cihazlar İşletme Yönetimi › Cihazlar\'dan yönetilir.',
        null,
      ),
    'clock' || 'mesaiqr' => (
        'Personelin telefonuyla okutarak mesaiye giriş / çıkış yaptığı ve molaya çıktığı QR '
            'ekranları. Kod birkaç saniyede bir değişir, ekran fotoğrafıyla giriş yapılamaz.',
        mesaiQrAc == null ? null : (ad: 'Mesai / mola QR ekranını aç', bas: mesaiQrAc, kapat: true),
      ),
    _ => (null, null),
  };
  return SeritCihaz(
    ad: '${c['ad'] ?? ''}',
    ikon: webSimge((c['panelIkon'] ?? c['ikon']) as String?),
    balon: '${c['balon'] ?? ''}',
    durum: iyi ? 'iyi' : 'uyari',
    aciklama: aciklama,
    eylem: eylem,
  );
}

class Kabuk extends StatefulWidget {
  const Kabuk({super.key});

  @override
  State<Kabuk> createState() => _KabukState();
}

class _KabukState extends State<Kabuk> {
  PosEkrani? _secili;

  /// Sekme geçiş yönü: sağdaki sekmeye geçince yeni ekran sağdan gelir.
  int _yon = 1;

  void _git(PosEkrani e) {
    final l = ekranlariHesapla(context.durum.oturum!);
    final simdi = l.indexOf(l.contains(_secili) ? _secili! : l.first);
    final yeni = l.indexOf(e);
    if (yeni >= 0 && simdi >= 0 && yeni != simdi) _yon = yeni > simdi ? 1 : -1;
    setState(() => _secili = e);
  }

  void _istek() {
    final e = ekranIstegi.value;
    if (e == null) return;
    ekranIstegi.value = null;
    _git(e);
  }

  late final _bildirim = context.durum.bildirim;
  late final _senkron = context.durum.senkron;
  late final _online = context.durum.online;

  /// Eklentiler oturum yenilemesiyle açılıp kapanabilir: kare sonunda eşitle.
  void _onlineEsitle() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final o = mounted ? context.durum.oturum : null;
      _online.ayarla(o != null && onlineAcik(o));
    });
  }

  @override
  void initState() {
    super.initState();
    ekranIstegi.addListener(_istek);
    _bildirim
      ..adresAc = _adresAc
      ..baslat();
    _senkron.baslat();
    _onlineEsitle();
  }

  /// Bildirimin adresi bir POS ekranıysa oraya geç (açık adisyonu kapatarak).
  void _adresAc(String adres) {
    final yol = Uri.tryParse(adres)?.path ?? adres;
    final e = PosEkrani.yoldan(yol);
    if (!mounted || e == null || !ekranlariHesapla(context.durum.oturum!).contains(e)) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _git(e);
  }

  @override
  void dispose() {
    ekranIstegi.removeListener(_istek);
    _bildirim
      ..adresAc = null
      ..durdur();
    _senkron.durdur();
    _online.durdur();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final durum = context.durum;

    return ListenableBuilder(
      listenable: durum,
      builder: (context, _) {
        final o = durum.oturum!;
        final ekranlar = ekranlariHesapla(o);
        final ekran = ekranlar.contains(_secili) ? _secili! : ekranlar.first;
        final sube = (o.seritKimlik['sube'] as String?) ?? o.sube;
        final online = onlineAcik(o);
        if (online != _online.calisiyor) _onlineEsitle();
        final govde = EkranGecisi(anahtar: ekran, yon: _yon, child: _govde(ekran));

        // Web: Tezgah <PanelShell … ustsuz> — tam ekran, logo-header yok; kilit/tema/zil
        // tezgahın kendi üst barında. Ekran değiştirme alt şeritte olduğu için navigasyon korunur.
        // Geniş ekranda (POS terminal/iPad/masaüstü) tam ekran; dar ekranda header kalır
        // (tezgahın üst barı dar ekranda taşmasın, kilit/tema/zil orada erişilebilir kalsın).
        // Web tezgahı başlıksızdır; Menü/arama/Siparişler/Kilitle kendi üst çubuğunda.
    // Hızlı satış da web'de <PanelShell ustsuz>: Menü/arama/Kilitle kendi üst sırasında.
    final ustsuz = ekran == PosEkrani.tezgah || ekran == PosEkrani.hizliSatis;
        return Scaffold(
          appBar: ustsuz
              ? null
              : UstCubuk(
                  baslik: o.isletme,
                  altSatir: [sube ?? '', o.isletmeKod].where((s) => s.isNotEmpty).join(' · '),
                  rozet: ekran.rozet,
                  zil: true,
                ),
          bottomNavigationBar: posAltSerit(context, secili: ekran, git: _git),
          body: SafeArea(
            top: ustsuz,
            bottom: false,
            child: Column(children: [
              const GuncellemeSeridi(),
              if (durum.ajan?.usbDestekli ?? false) UsbBulunduSeridi(ajan: durum.ajan!),
              Expanded(child: online ? OnlineKatmani(merkez: _online, child: govde) : govde),
            ]),
          ),
        );
      },
    );
  }

  Widget _govde(PosEkrani e) => switch (e) {
        PosEkrani.tezgah => const TezgahEkrani(),
        PosEkrani.hizliSatis => const HizliSatisEkrani(),
        PosEkrani.ozelSiparis => const OzelSiparisEkrani(),
        PosEkrani.skt => const HsSktEkrani(),
        PosEkrani.manav => const HsManavKodlariEkrani(),
        PosEkrani.stokListesi => const HsStokListesiEkrani(),
        PosEkrani.siparis => const MasaPanosu(),
        PosEkrani.kasa => const KasaEkrani(),
        PosEkrani.masalar => const MasalarEkrani(),
        PosEkrani.mutfak || PosEkrani.barista || PosEkrani.nargile => KdsEkrani(kip: 'kitchen', serit: e.serit),
        PosEkrani.komi => const KdsEkrani(kip: 'runner'),
        PosEkrani.gecmis => const GecmisEkrani(),
        PosEkrani.kasaKapanis => const KasaKapanisiEkrani(),
        PosEkrani.teslimat => const TeslimatEkrani(),
        PosEkrani.self => const SelfEkrani(),
        PosEkrani.borclar => const BorclarEkrani(),
        PosEkrani.giderler => const GiderlerEkrani(),
        PosEkrani.fire => const FireEkrani(),
        PosEkrani.muhasebe => const MuhasebeEkrani(),
        PosEkrani.gunSonu => const GunSonuEkrani(),
        PosEkrani.raporlar => const RaporlarEkrani(),
        PosEkrani.mesaiQr => const MesaiQrEkrani(),
        PosEkrani.gorevler => const GorevlerEkrani(),
        PosEkrani.mesailer => const MesailerEkrani(),
      };
}
