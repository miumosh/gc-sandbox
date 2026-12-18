# Language state check (input doc section 4-1, plus Notepad MUI files and missing FoD satellites).
# Usage (admin PowerShell): powershell -NoProfile -ExecutionPolicy Bypass -File C:\work\lang-check.ps1 [-Lang ja-JP]
# Keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param([string]$Lang = 'ja-JP', [string]$OutDir = 'C:\work')
New-Item -ItemType Directory -Force $OutDir | Out-Null
$out = Join-Path $OutDir ("lang-check_{0}.txt" -f (Get-Date -Format yyyyMMdd_HHmmss))
$pkgs = Get-WindowsPackage -Online
& {
  "===== 1. OS ====="
  $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
  "{0} build {1}.{2} ({3})" -f $cv.ProductName, $cv.CurrentBuild, $cv.UBR, $cv.DisplayVersion

  "===== 2. Notepad type ====="
  Get-WindowsCapability -Online -Name *Notepad* | Select-Object Name, State | Format-Table -AutoSize
  Get-AppxPackage -AllUsers *WindowsNotepad* | Select-Object Name, Version | Format-Table -AutoSize
  (Get-Command notepad.exe).Source

  "===== 3. $Lang packages ====="
  $pkgs | Where-Object PackageName -match $Lang |
    Select-Object PackageName, PackageState, InstallTime | Sort-Object InstallTime | Format-Table -AutoSize

  "===== 4. dism /get-intl ====="
  dism /online /get-intl /English

  "===== 5. Language FoD capabilities ====="
  Get-WindowsCapability -Online | Where-Object Name -match "$Lang|JPAN" | Select-Object Name, State | Format-Table -AutoSize

  "===== 6. Notepad packages ====="
  $pkgs | Where-Object PackageName -match 'Notepad' | Select-Object PackageName, PackageState | Format-Table -AutoSize

  "===== 6b. Notepad MUI files ====="
  foreach ($d in "$env:windir\System32", "$env:windir\SysWOW64") {
    foreach ($l in 'en-US', $Lang) {
      $f = Join-Path $d "$l\notepad.exe.mui"
      if (Test-Path $f) { "{0} : present  ver={1}" -f $f, (Get-Item $f).VersionInfo.FileVersion } else { "{0} : MISSING" -f $f }
    }
  }

  "===== 6c. FoDs with an en-US satellite but no $Lang satellite (CBS registry, Installed) ====="
  # Get-WindowsPackage does not list some FoDs (Telnet, TFTP, SimpleTCP, WinOcr, ServerCoreFonts...), so read the registry (T8)
  $cbs = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages'
  $regInst = Get-ChildItem $cbs | Where-Object { $_.GetValue('CurrentState') -eq 112 } | ForEach-Object PSChildName
  foreach ($p in ($regInst | Where-Object { $_ -match '~(amd64|wow64)~en-US~' })) {
    $base = $p -replace '~en-US~.*$', ''
    if ($base -notmatch 'FoD-Package|FOD-Package|MediaPlayer-Package|StepsRecorder-Package|InternetExplorer-Optional-Package|RasRip-Package') { continue }
    if ($base -match 'Wrapper') { continue }
    if (-not ($regInst | Where-Object { $_ -like "$base~$Lang~*" })) { "MISSING $Lang : $base" }
  }

  "===== 7. LXP ====="
  Get-AppxPackage -AllUsers *LanguageExperiencePack* | Select-Object Name, Version | Format-Table -AutoSize
  Get-AppxProvisionedPackage -Online | Where-Object DisplayName -match 'LanguageExperiencePack' | Select-Object DisplayName, Version | Format-Table -AutoSize

  "===== 8. User language settings ($env:USERNAME) ====="
  "UI Override : $(Get-WinUILanguageOverride)"
  Get-WinUserLanguageList | Select-Object LanguageTag | Format-Table -AutoSize
  "SystemLocale: $(Get-WinSystemLocale)"
  "Culture     : $(Get-Culture)"
  "HomeLocation: $((Get-WinHomeLocation).GeoId)"

  "===== 9. LCU ====="
  $pkgs | Where-Object PackageName -match 'RollupFix' | Select-Object PackageName, PackageState, InstallTime | Format-Table -AutoSize
  Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 5 HotFixID, InstalledOn | Format-Table -AutoSize

  "===== 10. Summary ====="
  Get-InstalledLanguage | Format-Table -AutoSize
  (Get-CimInstance Win32_OperatingSystem).MUILanguages -join ', '
} *>&1 | Out-File -FilePath $out -Encoding utf8
Get-Content $out
"OUTPUT: $out"
