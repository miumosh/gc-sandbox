# RDP to wpt-win through an IAP tunnel (for Windows PowerShell with gcloud installed on Windows).
# Keep this file ASCII only: Windows PowerShell 5.1 reads BOM-less files as ANSI.
#
#   .\rdp.ps1                   open tunnel and start mstsc
#   .\rdp.ps1 -ResetPassword    reset the Windows password first (shown and copied to clipboard)
#   .\rdp.ps1 -NoMstsc          open tunnel only
#   .\rdp.ps1 -Port 23389       change local port (default 13389)
# Close with Ctrl+C (closes the tunnel).
param(
  [switch]$ResetPassword,
  [switch]$NoMstsc,
  [int]$Port = 13389,
  [string]$Vm = 'wpt-win',
  [string]$Zone = 'asia-northeast1-a',
  [string]$User = 'wptadmin'
)
$ErrorActionPreference = 'Stop'

$status = gcloud compute instances describe $Vm --zone=$Zone --format='value(status)'
if ($status -ne 'RUNNING') { throw "VM $Vm is $status. Start it first." }

if ($ResetPassword) {
  Write-Host ">> Resetting password for $User"
  $pw = gcloud compute reset-windows-password $Vm --zone=$Zone --user=$User --quiet --format='value(password)'
  Write-Host "   user: $User"
  Write-Host "   password: $pw"
  Set-Clipboard -Value $pw
  Write-Host "   (copied to clipboard)"
}

if (Test-NetConnection -ComputerName 127.0.0.1 -Port $Port -InformationLevel Quiet -WarningAction SilentlyContinue) {
  throw "Local port $Port is in use. Use -Port."
}

Write-Host ">> Opening IAP tunnel: localhost:$Port -> ${Vm}:3389"
$tunnel = Start-Process -FilePath 'gcloud' -ArgumentList @('compute','start-iap-tunnel',$Vm,'3389',"--local-host-port=localhost:$Port","--zone=$Zone",'--verbosity=warning') -NoNewWindow -PassThru
try {
  $ok = $false
  for ($i = 0; $i -lt 30; $i++) {
    if (Test-NetConnection -ComputerName 127.0.0.1 -Port $Port -InformationLevel Quiet -WarningAction SilentlyContinue) { $ok = $true; break }
    Start-Sleep -Seconds 1
  }
  if (-not $ok) { throw 'Tunnel did not start.' }
  Write-Host '   ready'

  if (-not $NoMstsc) {
    $rdp = Join-Path $env:TEMP "$Vm.rdp"
    # redirectclipboard must be explicit (copy/paste did not work without it)
    "full address:s:localhost:$Port`r`nusername:s:$User`r`nprompt for credentials:i:1`r`nauthentication level:i:0`r`nredirectclipboard:i:1" | Set-Content -Path $rdp -Encoding ascii
    Write-Host ">> Starting Remote Desktop (user $User prefilled)"
    Start-Process mstsc.exe -ArgumentList "`"$rdp`""
  } else {
    Write-Host ">> Connect your RDP client to localhost:$Port (user $User)"
  }
  Write-Host '>> Press Ctrl+C to close the tunnel'
  Wait-Process -Id $tunnel.Id
} finally {
  if (-not $tunnel.HasExited) { Stop-Process -Id $tunnel.Id -Force -ErrorAction SilentlyContinue }
  Write-Host '>> Tunnel closed'
}
