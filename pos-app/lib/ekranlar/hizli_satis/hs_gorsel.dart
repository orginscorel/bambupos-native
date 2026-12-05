import 'package:flutter/widgets.dart';

import '../urun_gorseli.dart';

/// Hızlı satış ürün / kategori görseli. Ekran görüntüsü testleri ağsız
/// çizebilsin diye değiştirilebilir (test: dosyadan çözülmüş görüntü).
Widget Function(String url, {BoxFit fit, Widget? yedek}) hsGorselCiz = _varsayilan;

Widget _varsayilan(String url, {BoxFit fit = BoxFit.cover, Widget? yedek}) => UrunGorseli(url, fit: fit, yedek: yedek);
