# Add the language satellites (e.g. ja-JP) that are missing for the FoDs installed on this server.
# Source = a folder with the satellite cabs from the LOF ISO's LanguagesAndOptionalFeatures folder
#          (the mounted ISO, a copy of the folder, or only the needed cabs).
# For every "<FoD>~<arch>~ja-JP~.cab" in Source, the cab is a target only when
#   - the FoD itself is installed (checked in the CBS registry), and
#   - no ja-JP satellite of that FoD is installed yet.
# Why the registry: Get-WindowsPackage and "dism /get-packages" do not list some FoDs
# (Telnet, TFTP, SimpleTCP, WinOcr, ServerCoreFonts, ...), so they would be missed (T8).
# Why the parent check: DISM installs a satellite even when its FoD is not installed (exit 0),
# and a satellite cannot be removed afterwards (0x800f0805). See procedure.md.
# Usage (admin PowerShell):
#   .\add-lang-satellites.ps1 -Source D:\LanguagesAndOptionalFeatures            # list only (dry run)
#   .\add-lang-satellites.ps1 -Source D:\LanguagesAndOptionalFeatures -Apply     # add with DISM
# Keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param(
  [Parameter(Mandatory)] [string]$Source,
  [string]$Lang = 'ja-JP',
  [switch]$Apply
)
$root = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages'
$installed = Get-ChildItem $root | Where-Object { $_.GetValue('CurrentState') -eq 112 } | ForEach-Object PSChildName
$rows = foreach ($cab in Get-ChildItem -LiteralPath $Source -Filter "*~$Lang~.cab") {
  $base = $cab.Name -replace "~$Lang~\.cab$", ''          # Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64
  $parent = @($installed | Where-Object { $_ -like "$base~~*" }).Count -gt 0
  $have   = @($installed | Where-Object { $_ -like "$base~$Lang~*" }).Count -gt 0
  $state = if (-not $parent) { 'skip: FoD not installed' } elseif ($have) { 'skip: already installed' } else { 'ADD' }
  [pscustomobject]@{ Package = $base; State = $state; Cab = $cab.FullName }
}
$rows | Sort-Object State, Package | Format-Table Package, State -AutoSize | Out-String -Width 200
$targets = @($rows | Where-Object State -eq 'ADD')
if (-not $Apply) { "Dry run. {0} cab(s) to add. Add -Apply to install them." -f $targets.Count; return }
foreach ($t in $targets) {
  dism /online /add-package /packagepath:"$($t.Cab)" /norestart /quiet
  "{0} -> exit {1}" -f (Split-Path $t.Cab -Leaf), $LASTEXITCODE   # 0 = OK, 3010 = OK (restart required)
}
"RebootPending: " + (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
