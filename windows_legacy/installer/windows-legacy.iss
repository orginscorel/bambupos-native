; BamBumPOS POS — WINDOWS LEGACY kurulumu (Windows 7 SP1 x64 / 8.1 x64).
; Inno Setup 6.2.2 ile derlenir (kurulum programının kendisi de Windows 7'de çalışır).
;
;   iscc /DSurum=1.2.53.1 /DKaynak=..\yapi\paket\BamBumPOS windows-legacy.iss
;
; AppId ana Windows paketiyle AYNI: bu bilgisayarda daha önce kurulmuş BamBumPOS
; (ör. eski "Windows7" yamalı paket) tanınır ve aynı klasörde yükseltilir.
; Kullanıcı verisi (%APPDATA%\BamBumPOS\…, %LOCALAPPDATA%\BamBumPOS\…)
; kurulum klasöründe DEĞİLDİR: yükseltme ve kaldırma ona dokunmaz.

#ifndef Surum
  #define Surum "0.0.0.0"
#endif
#ifndef Kaynak
  #define Kaynak "..\yapi\paket\BamBumPOS"
#endif

[Setup]
AppId={{6B1E0C52-7A44-4C5B-9E0B-BB05B05A0001}
AppName=BamBumPOS
AppVersion={#Surum}
AppVerName=BamBumPOS {#Surum} (Windows 7)
VersionInfoVersion={#Surum}
AppPublisher=BamBumPOS
AppPublisherURL=https://bambumpos.com
DefaultDirName={autopf}\BamBumPOS
DefaultGroupName=BamBumPOS
DisableProgramGroupPage=yes
DisableDirPage=auto
UsePreviousAppDir=yes
OutputDir=..\yapi\cikti
OutputBaseFilename=Windows-Legacy-x64-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\BamBumPOS.exe
UninstallDisplayName=BamBumPOS (Windows 7)
Compression=lzma2/max
SolidCompression=yes
; 6.2.2'de "x64" (x64compatible 6.3+).
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
MinVersion=6.1sp1
WizardStyle=modern
PrivilegesRequiredOverridesAllowed=dialog
; Çalışan uygulama kapatılmadan dosyalar değiştirilmez.
CloseApplications=yes
CloseApplicationsFilter=BamBumPOS.exe
RestartApplications=no

[Languages]
Name: "tr"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
Name: "masaustu"; Description: "Masaüstüne kısayol oluştur"; Flags: checkedonce
Name: "baslangic"; Description: "Windows açılınca BamBumPOS'u başlat (kasa / mutfak bilgisayarı için)"; Flags: unchecked

[Files]
Source: "{#Kaynak}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Eski yamalı Windows 7 paketinden kalan uyumluluk DLL'i (bu sürüm kullanmaz).
Type: files; Name: "{app}\BBW7.dll"

[Icons]
Name: "{group}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"
Name: "{group}\BamBumPOS — açılış denetimi"; Filename: "{app}\baslat.bat"
Name: "{group}\BamBumPOS'u kaldır"; Filename: "{uninstallexe}"
Name: "{autodesktop}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"; Tasks: masaustu
Name: "{userstartup}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"; Tasks: baslangic

[Run]
Filename: "{app}\BamBumPOS.exe"; Description: "BamBumPOS'u başlat"; Flags: nowait postinstall skipifsilent

[Code]
{ Windows 7 Platform Update (KB2670838) d3d11.dll'i 6.2.x'e yükseltir. Yoksa
  Flutter çizimi yazılıma (WARP) düşer: uygulama çalışır ama yavaştır. }
function PlatformUpdateVar(): Boolean;
var
  Ms, Ls: Cardinal;
begin
  Result := True;
  if not GetVersionNumbers(ExpandConstant('{sys}\d3d11.dll'), Ms, Ls) then
  begin
    Result := False;
    exit;
  end;
  { Windows 7'de d3d11.dll 6.1.x ise Platform Update yok. }
  if (Ms shr 16 = 6) and ((Ms and $FFFF) < 2) then
    Result := False;
end;

function InitializeSetup(): Boolean;
var
  V: TWindowsVersion;
begin
  Result := True;
  GetWindowsVersionEx(V);
  if (V.Major >= 10) then
  begin
    if SuppressibleMsgBox(
      'Bu bilgisayarda Windows 10 veya üstü var.' + #13#10 + #13#10 +
      'Bu paket Windows 7 / 8.1 içindir. Windows 10 ve 11 için bambumpos.com/indir ' +
      'adresindeki normal Windows paketini kullanın (sistem bildirimleri vb. yalnız onda var).' + #13#10 + #13#10 +
      'Yine de bu paketi kurmak istiyor musunuz?',
      mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDNO then
    begin
      Result := False;
      exit;
    end;
  end;
  if (V.Major = 6) and (V.Minor = 1) and not PlatformUpdateVar() then
    SuppressibleMsgBox(
      'Windows 7 Platform Update (KB2670838) kurulu görünmüyor.' + #13#10 + #13#10 +
      'BamBumPOS açılır ancak ekran çizimi yazılımla yapılacağı için yavaş olabilir. ' +
      'Windows Update''ten KB2670838''i kurmanız önerilir.',
      mbInformation, MB_OK, IDOK);
end;

// ── ÖNCEKİ SÜRÜME DÖNÜŞ ──
// Inno Setup yarıda kalan kurulumda yalnız YENİ eklediği dosyaları siler;
// üzerine yazdığı eski sürümü geri getirmez. Bu yüzden dosyalar değişmeden önce
// mevcut kurulum <kurulum klasörü>.onceki klasörüne kopyalanır; kurulum
// tamamlanmazsa (hata / iptal) geri yüklenir, tamamlanırsa yedek silinir.
var
  KurulumBitti: Boolean;
  YedekAlindi: Boolean;

function Robocopy(Kaynak, Hedef: String): Boolean;
var
  Kod: Integer;
begin
  Exec(ExpandConstant('{sys}\robocopy.exe'),
    '"' + Kaynak + '" "' + Hedef + '" /MIR /R:1 /W:1 /NFL /NDL /NJH /NJS /NP',
    '', SW_HIDE, ewWaitUntilTerminated, Kod);
  // robocopy: 0-7 başarı, 8+ hata
  Result := (Kod >= 0) and (Kod < 8);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Uyg: String;
begin
  Uyg := ExpandConstant('{app}');
  if (CurStep = ssInstall) and FileExists(Uyg + '\BamBumPOS.exe') then
    YedekAlindi := Robocopy(Uyg, Uyg + '.onceki');
  if CurStep = ssPostInstall then
    KurulumBitti := True;
end;

procedure DeinitializeSetup();
var
  Uyg: String;
begin
  if not YedekAlindi then
    exit;
  Uyg := ExpandConstant('{app}');
  if not KurulumBitti then
    Robocopy(Uyg + '.onceki', Uyg);
  DelTree(Uyg + '.onceki', True, True, True);
end;
