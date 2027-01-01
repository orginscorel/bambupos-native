#!/usr/bin/env python3
"""Google Play Developer API — AAB yükleme / erişim testi (CI'da çalışır).

Kimlik: PLAY_SERVICE_ACCOUNT_JSON ortam değişkeni (hizmet hesabı JSON'u). Loglara
basılmaz. Gerekenler: pip install google-auth requests

  python3 play-yukle.py yukle <paket> <dosya.aab> [kanal=internal] [not]
      edits.insert → bundles.upload → tracks.update (status=draft) → edits.commit
      Yalnız iç test / kapalı test kanalları kabul edilir; production ASLA.
  python3 play-yukle.py ic-yayinla <paket> [<paket> ...]
      İç test (internal) kanalındaki EN YENİ sürümü taslaktan yayına alır (status=completed).
      Yalnız internal; kapalı test/production'a dokunmaz.
  python3 play-yukle.py gorsel <klasör>
      <klasör>/<paket>/{icon,featureGraphic}.png → tüm mağaza dillerinde o görsel türünü değiştirir.
  python3 play-yukle.py test <paket> [<paket> ...]
      edits.insert → tracks.list → edits.delete (hiçbir şey kaydedilmez).

Çıkış: 0 başarı, 1 hata (CI adımı continue-on-error ile çalışır).
"""
import json
import os
import sys

import requests
from google.auth.transport.requests import Request
from google.oauth2 import service_account

KOK = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications"
YUKLE = "https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications"
IZINLI_KANAL = {"internal", "alpha", "beta"}  # production yok


def oturum():
    ham = os.environ.get("PLAY_SERVICE_ACCOUNT_JSON", "").strip()
    if not ham:
        print("::warning::PLAY_SERVICE_ACCOUNT_JSON yok — Play adımı atlandı")
        sys.exit(0)
    k = service_account.Credentials.from_service_account_info(
        json.loads(ham), scopes=["https://www.googleapis.com/auth/androidpublisher"])
    k.refresh(Request())
    s = requests.Session()
    s.headers["Authorization"] = f"Bearer {k.token}"
    return s


def iste(s, yontem, url, **kw):
    r = s.request(yontem, url, timeout=kw.pop("timeout", 120), **kw)
    if r.status_code >= 300:
        try:
            m = r.json().get("error", {}).get("message", r.text[:400])
        except ValueError:
            m = r.text[:400]
        raise RuntimeError(f"{yontem} {url.split('/applications/')[-1]} → HTTP {r.status_code}: {m}")
    return r.json() if r.content else {}


def test(s, paketler):
    hata = 0
    for p in paketler:
        try:
            e = iste(s, "POST", f"{KOK}/{p}/edits", json={})["id"]
            t = iste(s, "GET", f"{KOK}/{p}/edits/{e}/tracks").get("tracks", [])
            ozet = ", ".join(
                f"{x['track']}:" + "/".join(
                    f"{r.get('status')}{r.get('versionCodes', [])}" for r in x.get("releases", [])) for x in t) or "kanal yok"
            iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
            print(f"TAMAM {p}: erişim var — {ozet}")
        except Exception as ex:  # noqa: BLE001
            hata = 1
            print(f"::warning::{p}: {ex}")
    return hata


def yukle(s, paket, aab, kanal="internal", notu=""):
    if kanal not in IZINLI_KANAL:
        raise SystemExit(f"kanal reddedildi: {kanal} (production'a yükleme yapılmaz)")
    e = iste(s, "POST", f"{KOK}/{paket}/edits", json={})["id"]
    try:
        with open(aab, "rb") as f:
            b = iste(s, "POST", f"{YUKLE}/{paket}/edits/{e}/bundles?uploadType=media",
                     data=f, headers={"Content-Type": "application/octet-stream"}, timeout=900)
        vc = int(b["versionCode"])
        print(f"yüklendi: {paket} versionCode={vc} sha256={b.get('sha256', '')[:16]}…")
        surum = {"versionCodes": [str(vc)], "status": "draft", "name": os.path.basename(aab)[:50]}
        if notu:
            surum["releaseNotes"] = [{"language": "tr-TR", "text": notu[:500]}]
        iste(s, "PUT", f"{KOK}/{paket}/edits/{e}/tracks/{kanal}", json={"track": kanal, "releases": [surum]})
        iste(s, "POST", f"{KOK}/{paket}/edits/{e}:commit")
        print(f"TAMAM {paket}: {kanal} kanalında taslak sürüm (versionCode {vc})")
    except Exception:
        try:
            iste(s, "DELETE", f"{KOK}/{paket}/edits/{e}")
        except Exception:  # noqa: BLE001
            pass
        raise


def ic_yayinla(s, paketler):
    hata = 0
    for p in paketler:
        e = None
        try:
            e = iste(s, "POST", f"{KOK}/{p}/edits", json={})["id"]
            t = iste(s, "GET", f"{KOK}/{p}/edits/{e}/tracks/internal")
            surumler = t.get("releases", [])
            if not surumler:
                raise RuntimeError("internal kanalında sürüm yok")
            en = max(surumler, key=lambda r: max(int(v) for v in r.get("versionCodes", ["0"])))
            if en.get("status") == "completed":
                iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
                print(f"TAMAM {p}: internal zaten yayında {en.get('versionCodes')}")
                continue
            yeni = {k: v for k, v in en.items() if k in ("versionCodes", "name", "releaseNotes")}
            yeni["status"] = "completed"
            iste(s, "PUT", f"{KOK}/{p}/edits/{e}/tracks/internal", json={"track": "internal", "releases": [yeni]})
            iste(s, "POST", f"{KOK}/{p}/edits/{e}:commit")
            print(f"TAMAM {p}: internal yayına alındı {yeni.get('versionCodes')}")
        except Exception as ex:  # noqa: BLE001
            hata = 1
            print(f"::warning::{p}: {ex}")
            if e:
                try:
                    iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
                except Exception:  # noqa: BLE001
                    pass
    return hata


def gorsel(s, kok):
    hata = 0
    for p in sorted(os.listdir(kok)):
        d = os.path.join(kok, p)
        if not os.path.isdir(d):
            continue
        e = None
        try:
            e = iste(s, "POST", f"{KOK}/{p}/edits", json={})["id"]
            diller = [x["language"] for x in iste(s, "GET", f"{KOK}/{p}/edits/{e}/listings").get("listings", [])] or ["tr-TR"]
            for f in sorted(os.listdir(d)):
                tur = os.path.splitext(f)[0]
                if tur not in ("icon", "featureGraphic"):
                    continue
                for dil in diller:
                    iste(s, "DELETE", f"{KOK}/{p}/edits/{e}/listings/{dil}/{tur}")
                    with open(os.path.join(d, f), "rb") as fh:
                        iste(s, "POST", f"{YUKLE}/{p}/edits/{e}/listings/{dil}/{tur}?uploadType=media",
                             data=fh, headers={"Content-Type": "image/png"})
                    print(f"yüklendi: {p} {dil} {tur}")
            iste(s, "POST", f"{KOK}/{p}/edits/{e}:commit")
            print(f"TAMAM {p}: görseller kaydedildi ({', '.join(diller)})")
        except Exception as ex:  # noqa: BLE001
            hata = 1
            print(f"::warning::{p}: {ex}")
            if e:
                try:
                    iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
                except Exception:  # noqa: BLE001
                    pass
    return hata


def durum(s, paketler):
    """Salt okur: mağaza kaydı, iletişim, görsel sayıları, kanallar (edit silinir)."""
    for p in paketler:
        e = None
        try:
            e = iste(s, "POST", f"{KOK}/{p}/edits", json={})["id"]
            det = iste(s, "GET", f"{KOK}/{p}/edits/{e}/details")
            print(f"== {p} details: dil={det.get('defaultLanguage')} eposta={'var' if det.get('contactEmail') else 'YOK'} site={det.get('contactWebsite') or 'YOK'} tel={'var' if det.get('contactPhone') else 'yok'}")
            for l in iste(s, "GET", f"{KOK}/{p}/edits/{e}/listings").get("listings", []):
                dil = l["language"]
                print(f"   listing {dil}: baslik={l.get('title')!r} kisa={len(l.get('shortDescription') or '')} tam={len(l.get('fullDescription') or '')}")
                for tur in ("icon", "featureGraphic", "phoneScreenshots", "sevenInchScreenshots", "tenInchScreenshots"):
                    n = len(iste(s, "GET", f"{KOK}/{p}/edits/{e}/listings/{dil}/{tur}").get("images", []))
                    print(f"     {tur}: {n}")
            for t in iste(s, "GET", f"{KOK}/{p}/edits/{e}/tracks").get("tracks", []):
                print("   kanal", t["track"], [(r.get("status"), r.get("versionCodes"), r.get("name"), bool(r.get("releaseNotes"))) for r in t.get("releases", [])])
        except Exception as ex:  # noqa: BLE001
            print(f"::warning::{p}: {ex}")
        finally:
            if e:
                try:
                    iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
                except Exception:  # noqa: BLE001
                    pass
    return 0


def kapali(s, paketler):
    """İç testteki en yeni sürümü kapalı test (alpha) kanalına koyar ve yayına alır (Google incelemesine gider)."""
    hata = 0
    for p in paketler:
        e = None
        try:
            e = iste(s, "POST", f"{KOK}/{p}/edits", json={})["id"]
            ic = iste(s, "GET", f"{KOK}/{p}/edits/{e}/tracks/internal").get("releases", [])
            if not ic:
                raise RuntimeError("internal kanalında sürüm yok")
            en = max(ic, key=lambda r: max(int(v) for v in r.get("versionCodes", ["0"])))
            yeni = {k: v for k, v in en.items() if k in ("versionCodes", "name", "releaseNotes")}
            yeni["status"] = "draft"  # taslak uygulamada yalnız draft; Console'dan "İncelemeye gönder"
            iste(s, "PUT", f"{KOK}/{p}/edits/{e}/tracks/alpha", json={"track": "alpha", "releases": [yeni]})
            iste(s, "POST", f"{KOK}/{p}/edits/{e}:commit")
            e = None
            print(f"TAMAM {p}: kapalı test (alpha) {yeni.get('versionCodes')} taslak olarak kondu")
        except Exception as ex:  # noqa: BLE001
            hata = 1
            print(f"::warning::{p}: {ex}")
        finally:
            if e:
                try:
                    iste(s, "DELETE", f"{KOK}/{p}/edits/{e}")
                except Exception:  # noqa: BLE001
                    pass
    return hata


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("yukle", "test", "ic-yayinla", "gorsel", "durum", "kapali", "hepsi"):
        raise SystemExit(__doc__)
    s = oturum()
    if sys.argv[1] == "test":
        return test(s, sys.argv[2:])
    if sys.argv[1] == "kapali":
        return kapali(s, sys.argv[2:])
    if sys.argv[1] == "hepsi":  # görsel → iç test → kapalı test, sırayla
        g = gorsel(s, sys.argv[2])
        i = ic_yayinla(s, sys.argv[3:])
        k = kapali(s, sys.argv[3:])
        return g or i or k
    if sys.argv[1] == "durum":
        return durum(s, sys.argv[2:])
    if sys.argv[1] == "gorsel":
        return gorsel(s, sys.argv[2])
    if sys.argv[1] == "ic-yayinla":
        return ic_yayinla(s, sys.argv[2:])
    try:
        yukle(s, sys.argv[2], sys.argv[3], *(sys.argv[4:6]))
        return 0
    except Exception as ex:  # noqa: BLE001
        print(f"::warning::Play yüklemesi başarısız: {ex}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
