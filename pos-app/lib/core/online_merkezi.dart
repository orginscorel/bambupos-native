import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'ses.dart';

/// ONLINE SİPARİŞ / ÇAĞRI / KURYE (web OnlineSiparisHost.vue ile aynı uçlar).
///
/// Yalnız işletmede `online_siparis`, `cagri_karsilama` ya da `kurye_takip`
/// eklentisi AÇIKSA çalışır; kapalıyken hiçbir istek atılmaz, şeritte düğme
/// çıkmaz, ses çalmaz (bugünkü davranış aynen). Uç: GET /api/v1/online/durum,
/// öndeyken 5 sn, arka planda 15 sn.
class OnlineMerkezi extends ChangeNotifier {
  OnlineMerkezi(this._api, this._tercih);

  final Api _api;
  final SharedPreferences _tercih;

  static const eklentiler = ['online_siparis', 'cagri_karsilama', 'kurye_takip'];
  static const aktifDurumlar = {'kabul', 'hazir', 'yolda'};
  static const bitenDurumlar = {'teslim', 'iptal', 'red'};

  /// GEÇİCİ ayıklama kancası (testler).
  static void Function(String)? izle;

  Map<String, dynamic>? veri;
  Timer? _zaman;
  Timer? _sesZaman;
  bool _yukleniyor = false;
  bool _calisiyor = false;

  /// Yeni sipariş penceresi: "Sonra" denince 60 sn susar.
  final Map<int, DateTime> ertelenen = {};

  /// Bu oturumda pencereyi açılmış/kapatılmış siparişler (yeniden açılmaz).
  final Set<int> kapatilan = {};

  /// Ekranda gösterilmiş kurye bildirimleri.
  final Set<int> gorulenKuryeBildirimi = {};
  final Set<int> _calinanKuryeBildirimi = {};

  bool get calisiyor => _calisiyor;

  Map<String, dynamic> _j(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
  List<Map<String, dynamic>> _l(Object? v) =>
      (v as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  Map<String, dynamic> get ozellik => _j(veri?['ozellik']);
  bool get online => ozellik['online'] == true;
  bool get cagri => ozellik['cagri'] == true;
  bool get kurye => ozellik['kurye'] == true;
  bool get gorunur => veri != null && (online || cagri || kurye);

  Map<String, dynamic> get yetki => _j(veri?['yetki']);
  bool get islem => yetki['islem'] == true;
  bool get kuryeAtar => yetki['kurye_ata'] == true;

  List<Map<String, dynamic>> get siparisler => _l(veri?['siparisler']);
  List<Map<String, dynamic>> get yeniler => siparisler.where((s) => s['durum'] == 'yeni').toList();
  List<Map<String, dynamic>> get aktifler => siparisler.where((s) => aktifDurumlar.contains(s['durum'])).toList();
  List<Map<String, dynamic>> get bitenler => siparisler.where((s) => bitenDurumlar.contains(s['durum'])).toList();
  List<Map<String, dynamic>> get kuryeler => _l(veri?['kuryeler']);
  List<Map<String, dynamic>> get kuryeBildirimleri =>
      _l(veri?['kurye_bildirimleri']).where((b) => !gorulenKuryeBildirimi.contains(_id(b))).toList();

  int _id(Map<String, dynamic> m) => (m['id'] as num?)?.toInt() ?? int.tryParse('${m['id']}') ?? 0;

  bool get sessiz => _tercih.getString('bbp-online-sessiz') == '1';
  set sessiz(bool v) {
    _tercih.setString('bbp-online-sessiz', v ? '1' : '0');
    notifyListeners();
  }

  bool get _onde {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Kabuk açılınca / eklentiler değişince çağrılır. [acik] = işletmede üç
  /// eklentiden biri açık mı (oturumdan).
  void ayarla(bool acik) {
    izle?.call('ayarla $acik calisiyor=$_calisiyor');
    if (acik == _calisiyor) return;
    acik ? _baslat() : durdur();
  }

  void _baslat() {
    _calisiyor = true;
    yokla();
    _zamanla();
    _sesZaman?.cancel();
    _sesZaman = Timer.periodic(const Duration(milliseconds: 3200), (_) => _sesDongusu());
  }

  int _tur = 0;

  /// Öndeyken 5 sn, arka plandayken her 3. tur (15 sn).
  void _zamanla() {
    _zaman?.cancel();
    _zaman = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_onde || ++_tur % 3 == 0) yokla();
    });
  }

  void durdur() {
    _calisiyor = false;
    _zaman?.cancel();
    _sesZaman?.cancel();
    _zaman = null;
    _sesZaman = null;
    if (veri != null) {
      veri = null;
      notifyListeners();
    }
  }

  Future<void> yokla() async {
    if (!_calisiyor || _yukleniyor) return;
    _yukleniyor = true;
    izle?.call('yokla basla');
    try {
      final r = await _api.get('/api/v1/online/durum');
      izle?.call('yokla cevap');
      if (r is Map && _calisiyor) {
        veri = r.cast<String, dynamic>();
        // Kuryeden gelen yeni bildirim: bir kez çal.
        final yeniKb = kuryeBildirimleri.where((b) => !_calinanKuryeBildirimi.contains(_id(b))).toList();
        if (yeniKb.isNotEmpty) {
          _calinanKuryeBildirimi.addAll(yeniKb.map(_id));
          _bip();
        }
        izle?.call('yokla bildir');
        notifyListeners();
        izle?.call('yokla bildirildi');
      }
    } catch (_) {
      // Sessiz: bir sonraki turda yeniden denenir.
    } finally {
      _yukleniyor = false;
    }
  }

  void _sesDongusu() {
    if (!_calisiyor || veri == null) return;
    final simdi = DateTime.now();
    final calan = yeniler.any((s) => !(ertelenen[_id(s)]?.isAfter(simdi) ?? false));
    if (calan && _j(veri?['ayar'])['ses'] != false) _bip();
  }

  static bool sesDene = true;
  static bool widgetDene = true;
  static bool baslatDene = true;

  void _bip() {
    izle?.call('bip');
    if (!sesDene) return;
    if (sessiz) return;
    if (Platform.isWindows) {
      BildirimSesi.bip();
      BildirimSesi.dikkatCek();
    } else {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
  }

  void sonra(int id) {
    kapatilan.add(id);
    ertelenen[id] = DateTime.now().add(const Duration(seconds: 60));
    notifyListeners();
  }

  /* ───────── eylemler (hata ApiHata olarak çağırana gider) ───────── */

  Future<List<Map<String, dynamic>>> urunler() async {
    final r = await _api.get('/api/v1/online/urunler');
    return _l(_j(r)['urunler']);
  }

  Future<void> kabul(int id, int dk, List<Map<String, dynamic>> eslesme) async {
    await _api.post('/api/v1/online/siparis/$id/kabul', {'hazirlik_dk': dk, 'eslesme': eslesme});
    kapatilan.add(id);
    await yokla();
  }

  Future<void> reddet(int id, String neden) async {
    await _api.post('/api/v1/online/siparis/$id/reddet', {'neden': neden});
    kapatilan.add(id);
    await yokla();
  }

  Future<void> ilerlet(int id, String hedef, {String? tahsil}) async {
    await _api.post('/api/v1/online/siparis/$id/ilerlet', {'hedef': hedef, 'tahsil': ?tahsil});
    await yokla();
  }

  Future<void> iptal(int id, String neden) async {
    await _api.post('/api/v1/online/siparis/$id/iptal', {'neden': neden});
    await yokla();
  }

  Future<void> kuryeAta(int id, int kuryeId) async {
    await _api.post('/api/v1/online/siparis/$id/kurye', {'courier_id': kuryeId});
    await yokla();
  }

  Future<void> kuryeBildirimiTamam(int id) async {
    gorulenKuryeBildirimi.add(id);
    notifyListeners();
    try {
      await _api.post('/api/v1/online/kurye-bildirim/$id/goruldu', {});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> kuryeKasasi() async => _j(await _api.get('/api/v1/online/kurye-kasa'));

  Future<void> kuryeKasasiTeslimAl(int kuryeId) => _api.post('/api/v1/online/kurye-kasa/$kuryeId/teslim-al', {});

  @override
  void dispose() {
    durdur();
    super.dispose();
  }
}
