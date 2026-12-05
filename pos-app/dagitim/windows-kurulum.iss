; BamBumPOS POS — Windows kurulum paketi (Inno Setup 6)
; CI: iscc /DSurum=1.0.0 /DKaynak=..\build\windows\x64\runner\Release dagitim\windows-kurulum.iss

#ifndef Surum
  #define Surum "0.0.0"
#endif
#ifndef Kaynak
  #define Kaynak "..\build\windows\x64\runner\Release"
#endif
; /DW7: Windows 7 SP1 / 8.1 paketi (windows7/yamala.py + BBW7.dll).
#ifdef W7
  #define Ek "Windows7"
  #define EnAz "6.1sp1"
#else
  #define Ek "Windows"
  #define EnAz "10.0"
#endif

[Setup]
AppId={{6B1E0C52-7A44-4C5B-9E0B-BB05B05A0001}
AppName=BamBumPOS
AppVersion={#Surum}
AppPublisher=BamBumPOS
AppPublisherURL=https://bambumpos.com
DefaultDirName={autopf}\BamBumPOS
DefaultGroupName=BamBumPOS
DisableProgramGroupPage=yes
OutputDir=..\cikti
OutputBaseFilename=BamBumPOS-POS-{#Surum}-{#Ek}-Kurulum
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\BamBumPOS.exe
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion={#EnAz}
WizardStyle=modern
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "tr"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
Name: "masaustu"; Description: "Masaüstüne kısayol oluştur"; Flags: checkedonce
Name: "baslangic"; Description: "Windows açılınca BamBumPOS'u başlat (kasa / mutfak bilgisayarı için)"; Flags: unchecked

[Files]
Source: "{#Kaynak}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifndef W7
; İnPOS mali cihaz (BamBumPOS Connect) çalışma paketleri — yalnız eksikse kurulur.
Source: "..\build\vcredist\*"; DestDir: "{tmp}\vcredist"; Flags: deleteafterinstall skipifsourcedoesntexist
#endif

[Icons]
Name: "{group}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"
Name: "{autodesktop}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"; Tasks: masaustu
Name: "{userstartup}\BamBumPOS"; Filename: "{app}\BamBumPOS.exe"; Tasks: baslangic

[Run]
#ifndef W7
Filename: "{tmp}\vcredist\vc2010_x86.exe"; Parameters: "/q /norestart"; StatusMsg: "Visual C++ 2010 (x86) kuruluyor…"; Verb: "runas"; Flags: shellexec waituntilterminated skipifdoesntexist; Check: DllEksik('msvcp100.dll')
Filename: "{tmp}\vcredist\vc2012_x86.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Visual C++ 2012 (x86) kuruluyor…"; Verb: "runas"; Flags: shellexec waituntilterminated skipifdoesntexist; Check: DllEksik('msvcp110.dll')
Filename: "{tmp}\vcredist\vc2013_x86.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Visual C++ 2013 (x86) kuruluyor…"; Verb: "runas"; Flags: shellexec waituntilterminated skipifdoesntexist; Check: DllEksik('msvcp120.dll')
Filename: "{tmp}\vcredist\vc2022_x86.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Visual C++ 2015-2022 (x86) kuruluyor…"; Verb: "runas"; Flags: shellexec waituntilterminated skipifdoesntexist; Check: DllEksik('msvcp140.dll')
Filename: "{tmp}\vcredist\ndp48-web.exe"; Parameters: "/q /norestart"; StatusMsg: ".NET Framework 4.8 kuruluyor (internet gerekir)…"; Verb: "runas"; Flags: shellexec waituntilterminated skipifdoesntexist; Check: NetEksik
#endif
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""BamBumPOS Connect (İnPOS)"""; Flags: runhidden; Check: IsAdmin
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""BamBumPOS Connect (İnPOS)"" dir=in action=allow protocol=TCP localport=59000 profile=private,domain"; StatusMsg: "Mali cihaz için güvenlik duvarı izni veriliyor…"; Flags: runhidden; Check: IsAdmin
Filename: "{app}\BamBumPOS.exe"; Description: "BamBumPOS'u başlat"; Flags: nowait postinstall skipifsilent

; BamBumPOS Connect (İnPOS mali cihaz yardımcısı) %LOCALAPPDATA%\BamBumPOS\connect
; altında çalışır; güncelleme/kaldırmada durdurulur, uygulama yeniden başlatır.
[InstallDelete]
Type: files; Name: "{app}\connect\*.pdb"

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/IM bambumpos-connect.exe /F"; Flags: runhidden; RunOnceId: "ConnectDurdur"

#ifndef W7
[Code]
// 32 bit çalışma kitaplığı SysWOW64'te yoksa paket eksiktir (kurulum yalnız x64 Windows'ta).
function DllEksik(Ad: String): Boolean;
begin
  Result := not FileExists(ExpandConstant('{syswow64}\') + Ad);
end;

// .NET Framework 4.8 = Release >= 528040.
function NetEksik: Boolean;
var Surum: Cardinal;
begin
  Result := not (RegQueryDWordValue(HKLM, 'SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full', 'Release', Surum) and (Surum >= 528040));
end;
#endif
