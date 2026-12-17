# Re-register the inbox AppX packages for the current user, then start explorer.
# Use when explorer.exe crashes (0xc0000409) on the first logon because the per-user
# package registration did not finish (seen on wsp-d-cli, 2026-12-16).
# Must run in the user's interactive session (setup via schtasks /it).
$log = "C:\wsp\fix-shell-$env:USERNAME.log"
"start $(Get-Date -Format u) user=$env:USERDOMAIN\$env:USERNAME" | Out-File $log
$names = 'MicrosoftWindows.Client.CBS','Microsoft.UI.Xaml.CBS','MicrosoftWindows.Client.Core','Microsoft.WindowsAppRuntime.CBS*'
foreach ($n in $names) {
  foreach ($m in (Get-ChildItem C:\Windows\SystemApps -Directory -Filter "$($n.TrimEnd('*'))*" -EA SilentlyContinue)) {
    $x = Join-Path $m.FullName 'appxmanifest.xml'
    if (Test-Path $x) { try { Add-AppxPackage -Register $x -DisableDevelopmentMode -EA Stop; "OK  $x" } catch { "NG  $x : $_" } }
  } 
}
foreach ($p in (Get-AppxPackage -AllUsers -PackageTypeFilter Main,Framework)) {
  $x = Join-Path $p.InstallLocation 'AppxManifest.xml'
  if ($p.InstallLocation -and (Test-Path $x) -and -not (Get-AppxPackage -Name $p.Name)) {
    try { Add-AppxPackage -Register $x -DisableDevelopmentMode -EA Stop; "OK  $($p.Name)" } catch { "NG  $($p.Name) : $($_.Exception.Message)" }
  }
}
"pkgs=$(@(Get-AppxPackage).Count)"
Start-Process explorer.exe
"end $(Get-Date -Format u)"
