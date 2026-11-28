"""hazirla.py dönüşüm testleri:  python -m unittest discover windows_legacy/tests"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'scripts'))
import hazirla as h  # noqa: E402


class NullAware(unittest.TestCase):
    def test_liste(self):
        self.assertEqual(h.null_aware_elemanlar('[...a, ?b]'), '[...a, if (b case final bbDeger1?) bbDeger1]')

    def test_harita_degeri(self):
        self.assertEqual(h.null_aware_elemanlar("{'ok': x, 'error': ?hata}"),
                         "{'ok': x, if (hata case final bbDeger1?) 'error': bbDeger1}")

    def test_karmasik_ifade_parantez(self):
        self.assertEqual(h.null_aware_elemanlar("{'dns': ?r[0] as String?}"),
                         "{if ((r[0] as String?) case final bbDeger1?) 'dns': bbDeger1}")

    def test_ternary_dokunulmaz(self):
        s = "{'a': x ? 1 : 2, 'b': y?.z ?? 3}"
        self.assertEqual(h.null_aware_elemanlar(s), s)

    def test_dizgi_ve_yorum_dokunulmaz(self):
        s = "var a = '[?b]'; // [?c]\nvar d = \"\${e ? 1 : 2}\";"
        self.assertEqual(h.null_aware_elemanlar(s), s)

    def test_cok_satirli(self):
        s = "{\n  'a': 1,\n  'b': ?b,\n}"
        self.assertEqual(h.null_aware_elemanlar(s), "{\n  'a': 1,\n  if (b case final bbDeger1?) 'b': bbDeger1,\n}")


class Joker(unittest.TestCase):
    def test_iki(self):
        self.assertEqual(h.joker_parametreler('builder: (_, _) => x'), 'builder: (_, __) => x')

    def test_uc(self):
        self.assertEqual(h.joker_parametreler('(_, _, _) {'), '(_, __, ___) {')

    def test_tek_dokunulmaz(self):
        self.assertEqual(h.joker_parametreler('(a, _) => x'), '(a, _) => x')


class SatirSutun(unittest.TestCase):
    def test_spacing(self):
        self.assertEqual(h.satir_sutun_araligi('Row(spacing: 8, children: [Text(a)])'),
                         'BbRow(spacing: 8, children: [Text(a)])')

    def test_ic_ice_spacing_yalniz_ust(self):
        s = 'Column(children: [Wrap(spacing: 4), Row(children: [])])'
        self.assertEqual(h.satir_sutun_araligi(s), s)

    def test_tablerow_dokunulmaz(self):
        s = 'TableRow(spacing: 1)'
        self.assertEqual(h.satir_sutun_araligi(s), s)


class KucukApi(unittest.TestCase):
    def test_radio(self):
        self.assertEqual(h.kucuk_api('RadioListTile<int>(value: 1)'), 'BbRadioListTile<int>(value: 1)')

    def test_pop(self):
        self.assertEqual(h.kucuk_api('onPopInvokedWithResult: (bitti, _) {'), 'onPopInvoked: (bitti) {')

    def test_ticker(self):
        self.assertEqual(h.kucuk_api("TickerMode.getValuesNotifier(this).value.enabled; 'TickerMode.getValuesNotifier('"),
                         "BbTickerMode.getValuesNotifier(this).value.enabled; 'TickerMode.getValuesNotifier('")

    def test_dropdown(self):
        s = "DropdownButtonFormField<int>(initialValue: a, items: [TextFormField(initialValue: 'x')])"
        self.assertEqual(h.kucuk_api(s),
                         "DropdownButtonFormField<int>(value: a, items: [TextFormField(initialValue: 'x')])")


class TestBulucu(unittest.TestCase):
    def test_dugme(self):
        self.assertEqual(h.test_bulucular("find.widgetWithText(TextButton, 'Notu düzenle')"),
                         "find.ancestor(of: find.text('Notu düzenle'), matching: find.bySubtype<TextButton>())")

    def test_diger_tur_dokunulmaz(self):
        s = "find.widgetWithText(ListTile, 'x')"
        self.assertEqual(h.test_bulucular(s), s)


class Uretim(unittest.TestCase):
    def test_bb_legacy_bos_degil(self):
        h.hazirla(1, surum_esitligi_zorunlu=False)
        metin = open(os.path.join(h.YAPI, 'lib', 'bb_legacy.dart'), encoding='utf-8').read()
        self.assertIn('class BbLegacy', metin)
        self.assertNotIn('@@YAYIN@@', metin)

    def test_uyum_importu_tek_satir(self):
        h.hazirla(1, surum_esitligi_zorunlu=False)
        metin = open(os.path.join(h.YAPI, 'lib', 'ekranlar', 'guncelleme.dart'), encoding='utf-8').read()
        self.assertIn("import 'package:bambumpos_pos/bb_uyum.dart'; // ignore: unused_import", metin)
        self.assertNotIn('eski_windows', metin)


class Surum(unittest.TestCase):
    def test_import_ekle(self):
        self.assertEqual(h.import_ekle("// a\nimport 'x';\n", "import 'y';\n"), "// a\nimport 'y';\nimport 'x';\n")


if __name__ == '__main__':
    unittest.main()
