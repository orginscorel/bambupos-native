#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "baslangic_log.h"
#include "flutter_window.h"
#include "utils.h"

// MÜŞTERİ EKRANI (BamBum Customer Display): `--musteri-ekrani` ile açılan ikinci
// kopya, birincil OLMAYAN ilk monitörü kenarlıksız tam ekran kaplar. İkinci
// monitör yoksa birincil ekranda normal pencere kalır (deneme için).
// EnumDisplayMonitors / GetMonitorInfo: Windows 2000+ (Win7 uyumlu).
static BOOL CALLBACK MusteriMonitorBul(HMONITOR monitor, HDC, LPRECT, LPARAM veri) {
  MONITORINFO bilgi{};
  bilgi.cbSize = sizeof(bilgi);
  if (::GetMonitorInfo(monitor, &bilgi) && !(bilgi.dwFlags & MONITORINFOF_PRIMARY)) {
    *reinterpret_cast<RECT*>(veri) = bilgi.rcMonitor;
    return FALSE;  // ilk ikincil monitör yeter
  }
  return TRUE;
}

// TEK KOPYA (2026-12-21): kasada uygulama iki kez açılınca (çift tık, kurulum sonrası
// kendiliğinden açılış + kullanıcı) iki POS birden çalışıyor, ikisi de müşteri ekranı
// açıyor, yazdırma ajanı ve yoklamalar ikiye katlanıyordu (Cofil 2026-12-21 kayıtları).
// İkinci kopya: eski kopya kapanıyorsa (güncelleme) 6 sn bekler; kapanmazsa açık
// pencereyi öne getirip çıkar. Müşteri ekranı kopyası (`--musteri-ekrani`) muaf.
static HANDLE g_tek_kopya = nullptr;

static bool TekKopyaAl() {
  g_tek_kopya = ::CreateMutexW(nullptr, FALSE, L"Local\\BamBumPOS-POS-TekKopya");
  if (g_tek_kopya == nullptr) return true;  // mutex kurulamadı: engelleme
  const DWORD sonuc = ::WaitForSingleObject(g_tek_kopya, 6000);
  return sonuc == WAIT_OBJECT_0 || sonuc == WAIT_ABANDONED;
}

static void AcikKopyayiOneGetir() {
  HWND w = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"BamBumPOS");
  if (w == nullptr) return;
  if (::IsIconic(w)) ::ShowWindow(w, SW_RESTORE);
  ::SetForegroundWindow(w);
}

static bool MusteriEkraniMi(const std::vector<std::string>& args) {
  for (const auto& a : args) {
    if (a == "--musteri-ekrani") return true;
  }
  return false;
}

static void MusteriEkraniYerlestir(HWND pencere) {
  RECT alan{0, 0, 0, 0};
  ::EnumDisplayMonitors(nullptr, nullptr, MusteriMonitorBul, reinterpret_cast<LPARAM>(&alan));
  if (alan.right - alan.left <= 0) return;
  ::SetWindowLongPtr(pencere, GWL_STYLE, WS_POPUP | WS_VISIBLE);
  ::SetWindowLongPtr(pencere, GWL_EXSTYLE, WS_EX_TOOLWINDOW);  // görev çubuğunda ayrı düğme olmasın
  ::SetWindowPos(pencere, HWND_TOP, alan.left, alan.top, alan.right - alan.left,
                 alan.bottom - alan.top, SWP_FRAMECHANGED | SWP_SHOWWINDOW | SWP_NOACTIVATE);
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // pos-win7: Flutter motoru başlamadan ÖNCE günlük + çökme yakalayıcı.
  // %LOCALAPPDATA%\BamBumPOS\logs\baslangic.log
  BaslangicLogKur();
  CokusYakalayiciKur();
  BaslangicLog(L"wWinMain başladı");
  // flutter_windows.dll ve eklentiler gecikmeli yüklenir (CMakeLists
  // /DELAYLOAD): eksik DLL / Windows 8+ işlevi burada adıyla yakalanır.
  if (!BaglantilariDenetle()) {
    return EXIT_FAILURE;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  const bool musteri_ekrani = MusteriEkraniMi(command_line_arguments);
  if (!musteri_ekrani && !TekKopyaAl()) {
    AcikKopyayiOneGetir();
    return EXIT_SUCCESS;
  }
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1366, 820);
  BaslangicLog(L"Pencere ve Flutter motoru oluşturuluyor");
  // Müşteri ekranı ayrı başlık taşır: tek kopya araması ana pencereyi bulsun.
  if (!window.Create(musteri_ekrani ? L"BamBumPOS Musteri Ekrani" : L"BamBumPOS", origin, size)) {
    HataKutusu(L"BamBumPOS penceresi / Flutter motoru oluşturulamadı.\n"
               L"Ekran kartı sürücüsü ve Windows 7 Platform Update (KB2670838) "
               L"kurulu olmalı.");
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  window.SetBaslangictaBuyut(!musteri_ekrani);
  if (musteri_ekrani) {
    window.SetMonitoruKapla(true);
    MusteriEkraniYerlestir(window.GetHandle());
    MusteriEkraniYerlestir(window.GetHandle());
  }
  BaslangicLog(L"Pencere hazır; mesaj döngüsü başlıyor");

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (g_tek_kopya != nullptr) {
    ::ReleaseMutex(g_tek_kopya);
    ::CloseHandle(g_tek_kopya);
  }
  BaslangicLog(L"Uygulama kapandı (normal çıkış)");
  return EXIT_SUCCESS;
}
