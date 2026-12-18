# Add the language satellites (e.g. ja-JP) for every FoD package that is installed with an en-US satellite.
# Source = a folder that holds the cab files of the LOF ISO's LanguagesAndOptionalFeatures folder
#          (the mounted ISO, a copy of the folder, or only the needed cabs).
# Usage (admin PowerShell):
#   .\add-lang-satellites.ps1 -Source D:\LanguagesAndOptionalFeatures            # list only (dry run)
#   .\add-lang-satellites.ps1 -Source D:\LanguagesAndOptionalFeatures -Apply     # add with DISM
# Keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param(
  [Parameter(Mandatory)] [string]$Source,
  [string]$Lang = 'ja-JP',
  [switch]$Apply
)
$inst = Get-WindowsPackage -Online | Where-Object PackageState -eq 'Installed'
$names = $inst.PackageName
$targets = foreach ($p in ($inst | Where-Object PackageName -match '~(amd64|wow64)~en-US~')) {
  # Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~en-US~10.0.26100.1 -> ...~amd64
  $base = $p.PackageName -replace '~en-US~.*$', ''
  if ($base -match 'LanguagePack|Licenses-') { continue }   # the language pack itself brings these
  if ($names | Where-Object { $_ -like "$base~$Lang~*" }) { continue }
  $cab = Join-Path $Source "$base~$Lang~.cab"
  [pscustomobject]@{ Package = $base; Cab = $cab; InSource = (Test-Path -LiteralPath $cab) }
}
$targets | Format-Table Package, InSource -AutoSize | Out-String -Width 200
if (-not $Apply) { "Dry run. Add -Apply to install the {0} cab(s) found in the source." -f @($targets | Where-Object InSource).Count; return }
foreach ($t in ($targets | Where-Object InSource)) {
  dism /online /add-package /packagepath:"$($t.Cab)" /norestart /quiet
  "{0} -> exit {1}" -f (Split-Path $t.Cab -Leaf), $LASTEXITCODE   # 0 = OK, 3010 = OK (restart required)
}
"RebootPending: " + (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
