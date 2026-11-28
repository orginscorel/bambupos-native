# BamBumPOS Windows Legacy — Windows 7 SP1 SINAMA ARACI
# PowerShell 2.0 ile çalışır (Windows 7'nin varsayılanı).
#
#   powershell -ExecutionPolicy Bypass -File win7-sinama.ps1 -Kurulum .\Windows-Legacy-x64-Setup.exe [-Dakika 60] [-Kaldir]
#
# Yapılanlar (her adım raporda GEÇTİ / KALDI / BİLGİ olarak yazılır):
#   1. Windows sürümü, SP, mimari, güncellemeler (KB2670838 vb.), ekran kartı
#   2. Kurulum dosyasının SHA-256'sı (yanındaki .sha256 ile)
#   3. Sessiz kurulum (/VERYSILENT) ve kurulum günlüğü
#   4. Uygulamayı açar; -Dakika boyunca ayakta mı, bellek ve tutamak sayısı (her dakika)
#   5. baslangic.log'da HATA satırı var mı
#   6. (-Kaldir) sessiz kaldırma; ayar klasörünün yerinde kaldığı
# Rapor: masaüstünde BamBumPOS-win7-sinama-<tarih>.txt — destek ekibine gönderin.
#
# Giriş, sipariş, yazıcı, ödeme gibi ekran işlemleri bu araçla SINANMAZ;
# onlar için WIN7-TEST.md kontrol listesi elle doldurulur.

param(
    [Parameter(Mandatory = $true)][string]$Kurulum,
    [int]$Dakika = 10,
    [switch]$Kaldir
)

$ErrorActionPreference = 'Continue'
$rapor = Join-Path ([Environment]::GetFolderPath('Desktop')) ("BamBumPOS-win7-sinama-" + (Get-Date -Format 'yyyyMMdd-HHmm') + ".txt")
$sonuc = @{ GECTI = 0; KALDI = 0 }

function Yaz([string]$s) { Write-Host $s; Add-Content -Path $rapor -Value $s -Encoding UTF8 }
function Sonuc([string]$ad, [bool]$ok, [string]$ayrinti) {
    if ($ok) { $sonuc.GECTI++; $t = 'GEÇTİ' } else { $sonuc.KALDI++; $t = 'KALDI' }
    Yaz ("[{0}] {1}  {2}" -f $t, $ad, $ayrinti)
}

Yaz "BamBumPOS Windows Legacy — Windows 7 sınaması  $(Get-Date)"
Yaz "------------------------------------------------------------"

# 1. Sistem
$os = Get-WmiObject Win32_OperatingSystem
Yaz ("[BİLGİ] Windows: {0} {1}  sürüm {2}  {3}" -f $os.Caption, $os.CSDVersion, $os.Version, $os.OSArchitecture)
Sonuc 'Windows 7 SP1 veya üstü' (([version]$os.Version -ge [version]'6.1.7601')) $os.Version
Sonuc '64 bit' ($os.OSArchitecture -match '64') $os.OSArchitecture
$kb = @(Get-WmiObject Win32_QuickFixEngineering | ForEach-Object { $_.HotFixID })
foreach ($k in @('KB2670838', 'KB2999226', 'KB2533623', 'KB4019990')) {
    Yaz ("[BİLGİ] {0}: {1}" -f $k, $(if ($kb -contains $k) { 'kurulu' } else { 'yok' }))
}
Get-WmiObject Win32_VideoController | ForEach-Object { Yaz ("[BİLGİ] Ekran kartı: {0}  sürücü {1}" -f $_.Name, $_.DriverVersion) }
$cpu = Get-WmiObject Win32_Processor | Select-Object -First 1
Yaz ("[BİLGİ] İşlemci: {0}  RAM: {1} MB" -f $cpu.Name.Trim(), [math]::Round($os.TotalVisibleMemorySize / 1024))

# 2. SHA-256
$shaDosya = "$Kurulum.sha256"
if (Test-Path $shaDosya) {
    $beklenen = ((Get-Content $shaDosya) -join ' ').Trim().Split(' ')[0].ToLower()
    $cikti = & certutil -hashfile $Kurulum SHA256
    $gercek = ($cikti[1] -replace ' ', '').ToLower()
    Sonuc 'Kurulum dosyası SHA-256' ($gercek -eq $beklenen) $gercek
} else { Yaz "[BİLGİ] $shaDosya yok; SHA-256 denetimi atlandı" }

# 3. Sessiz kurulum
$kurLog = Join-Path $env:TEMP 'bambumpos-kurulum.log'
$p = Start-Process -FilePath $Kurulum -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=`"$kurLog`"" -PassThru -Wait
Sonuc 'Sessiz kurulum' ($p.ExitCode -eq 0) ("çıkış kodu " + $p.ExitCode)
$uygDizin = $null
foreach ($d in @("$env:ProgramFiles\BamBumPOS", "${env:ProgramFiles(x86)}\BamBumPOS", "$env:LOCALAPPDATA\Programs\BamBumPOS")) {
    if ($d -and (Test-Path "$d\BamBumPOS.exe")) { $uygDizin = $d; break }
}
Sonuc 'Uygulama dosyaları yerinde' ($uygDizin -ne $null) "$uygDizin"
if (-not $uygDizin) { Yaz "Kurulum günlüğü: $kurLog"; exit 1 }

# 4. Açılış ve kararlılık
$log = Join-Path $env:LOCALAPPDATA 'BamBumPOS\logs\baslangic.log'
$logBas = 0; if (Test-Path $log) { $logBas = @(Get-Content $log).Count }
$app = Start-Process -FilePath "$uygDizin\BamBumPOS.exe" -PassThru
Start-Sleep -Seconds 20
Sonuc 'Açılış (20 sn sonra ayakta)' (-not $app.HasExited) $(if ($app.HasExited) { "çıkış kodu " + $app.ExitCode } else { '' })
$olcum = @()
for ($i = 1; $i -le $Dakika -and -not $app.HasExited; $i++) {
    Start-Sleep -Seconds 60
    $app.Refresh()
    if ($app.HasExited) { break }
    $olcum += ("{0}. dk: {1} MB, {2} tutamak, CPU {3} sn" -f $i, [math]::Round($app.WorkingSet64 / 1MB), $app.HandleCount, [math]::Round($app.TotalProcessorTime.TotalSeconds))
    Yaz ("[BİLGİ] " + $olcum[-1])
}
Sonuc ("$Dakika dakika kesintisiz çalışma") (-not $app.HasExited) ''
if (-not $app.HasExited) { $app.CloseMainWindow() | Out-Null; Start-Sleep 5; if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force } }

# 5. Günlük
if (Test-Path $log) {
    $yeni = @(Get-Content $log -Encoding UTF8 | Select-Object -Skip $logBas)
    $hata = @($yeni | Where-Object { $_ -match 'HATA' })
    Sonuc 'baslangic.log hata satırı yok' ($hata.Count -eq 0) ("{0} hata satırı" -f $hata.Count)
    Yaz '---- baslangic.log (bu sınama) ----'
    $yeni | Select-Object -Last 60 | ForEach-Object { Yaz $_ }
    Yaz '-----------------------------------'
} else { Sonuc 'baslangic.log oluştu' $false $log }

# 6. Kaldırma
if ($Kaldir) {
    $ayar = Join-Path $env:APPDATA 'BamBumPOS'
    $ayarVardi = Test-Path $ayar
    $un = Get-ChildItem "$uygDizin\unins*.exe" | Select-Object -First 1
    $u = Start-Process -FilePath $un.FullName -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
    Start-Sleep 3
    Sonuc 'Sessiz kaldırma' (($u.ExitCode -eq 0) -and -not (Test-Path "$uygDizin\BamBumPOS.exe")) ("çıkış kodu " + $u.ExitCode)
    if ($ayarVardi) { Sonuc 'Kaldırmada ayarlar korundu' (Test-Path $ayar) $ayar }
}

Yaz "------------------------------------------------------------"
Yaz ("Toplam: {0} geçti, {1} kaldı.  Rapor: {2}" -f $sonuc.GECTI, $sonuc.KALDI, $rapor)
if ($sonuc.KALDI -gt 0) { exit 1 } else { exit 0 }
