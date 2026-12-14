# Scan only with the Windows Update Agent (no download / no install). Keep ASCII only.
#   -MicrosoftUpdate: also scan Microsoft Update (other Microsoft products). This registers the MU service (persists).
param([switch]$MicrosoftUpdate)
$ErrorActionPreference = 'Stop'
$session  = New-Object -ComObject Microsoft.Update.Session
$searcher = $session.CreateUpdateSearcher()
if ($MicrosoftUpdate) {
  $mu = '7971f918-a847-4430-9279-4a52d1efe18d'
  $sm = New-Object -ComObject Microsoft.Update.ServiceManager
  if (-not ($sm.Services | Where-Object ServiceID -eq $mu)) { $null = $sm.AddService2($mu, 7, '') }
  $searcher.ServerSelection = 3; $searcher.ServiceID = $mu
  "Target: Microsoft Update"
} else { "Target: default (Windows Update)" }
$t0 = Get-Date
$r = $searcher.Search("IsInstalled=0 and IsHidden=0")
"ScanSec={0:N0} / ResultCode={1} / Count={2}" -f ((Get-Date)-$t0).TotalSeconds, $r.ResultCode, $r.Updates.Count
$i = 0
foreach ($u in $r.Updates) {
  $i++
  $kb  = ($u.KBArticleIDs | ForEach-Object { "KB$_" }) -join ','
  $cat = ($u.Categories | ForEach-Object { $_.Name }) -join ' / '
  "[{0}] {1}`n     KB={2} | Category={3} | Severity={4} | BrowseOnly={5} | Type={6} | MaxSize={7:N1}MB | Date={8:yyyy-MM-dd}" -f $i, $u.Title, $kb, $cat, $u.MsrcSeverity, $u.BrowseOnly, $u.Type, ($u.MaxDownloadSize/1MB), $u.LastDeploymentChangeTime
}
