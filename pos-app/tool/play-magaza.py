#!/usr/bin/env python3
"""Google Play mağaza girişi yükleyici (CI): metinler + görseller + iletişim bilgisi.

  python3 play-magaza.py <dizin> [paket ...]
<dizin> içinde magaza.json ({paket: {dizin,title,shortDescription,fullDescription}}) ve
her paket için <alt>/simge-512.png, tanitim-1024x500.png, telefon/*.png, tablet-7/*.png, tablet-10/*.png.
Tek edit: details → listings/tr-TR → görselleri sil+yükle → commit. Sürüm/kanal değiştirmez.
"""
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))

import importlib.util
_sp = importlib.util.spec_from_file_location("py", os.path.join(os.path.dirname(__file__), "play-yukle.py"))
py = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(py)

DIL = "tr-TR"
TUR = [("icon", "simge-512.png"), ("featureGraphic", "tanitim-1024x500.png"),
       ("phoneScreenshots", "telefon/*.png"), ("sevenInchScreenshots", "tablet-7/*.png"),
       ("tenInchScreenshots", "tablet-10/*.png")]


def yukle(s, kok, paket, v):
    d = os.path.join(kok, v["dizin"])
    e = py.iste(s, "POST", f"{py.KOK}/{paket}/edits", json={})["id"]
    b = f"{py.KOK}/{paket}/edits/{e}"
    try:
        py.iste(s, "PATCH", f"{b}/details", json={"defaultLanguage": DIL, "contactEmail": "info@bambumpos.com",
                                                   "contactWebsite": "https://bambumpos.com"})
        py.iste(s, "PUT", f"{b}/listings/{DIL}", json={"language": DIL, "title": v["title"],
                "shortDescription": v["shortDescription"], "fullDescription": v["fullDescription"]})
        for tur, desen in TUR:
            dosyalar = sorted(glob.glob(os.path.join(d, desen)))[:8]
            if not dosyalar:
                continue
            py.iste(s, "DELETE", f"{b}/listings/{DIL}/{tur}")
            for f in dosyalar:
                with open(f, "rb") as fh:
                    py.iste(s, "POST", f"{py.YUKLE}/{paket}/edits/{e}/listings/{DIL}/{tur}?uploadType=media",
                            data=fh.read(), headers={"Content-Type": "image/png"})
            print(f"  {tur}: {len(dosyalar)}")
        py.iste(s, "POST", f"{b}:commit")
        print(f"TAMAM {paket}: mağaza girişi kaydedildi")
        return 0
    except Exception as x:  # noqa: BLE001
        print(f"::error::{paket}: {x}")
        try:
            py.iste(s, "DELETE", b)
        except Exception:  # noqa: BLE001
            pass
        return 1


if __name__ == "__main__":
    kok = sys.argv[1]
    m = json.load(open(os.path.join(kok, "magaza.json"), encoding="utf-8"))
    s = py.oturum()
    sys.exit(max([yukle(s, kok, p, m[p]) for p in (sys.argv[2:] or m)] or [0]))
