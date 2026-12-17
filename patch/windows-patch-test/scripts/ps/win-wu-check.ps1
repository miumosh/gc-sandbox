# Clients: show which WSUS the GPO points to and run a Windows Update scan against it (no download, no install).
# The scan also registers / reports the computer to WSUS.
$ErrorActionPreference = 'Continue'
"--- GPO"
(gpresult /r /scope computer) -match 'WSUS-|Domain Policy' | ForEach-Object { $_.Trim() }
"--- policy registry"
$wu = Get-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate -ErrorAction SilentlyContinue
$au = Get-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU -ErrorAction SilentlyContinue
"WUServer=$($wu.WUServer) WUStatusServer=$($wu.WUStatusServer) UseWUServer=$($au.UseWUServer) AUOptions=$($au.AUOptions) NoAutoUpdate=$($au.NoAutoUpdate)"
"--- reachability"
if ($wu.WUServer) {
  $u = [uri]$wu.WUServer
  "TCP $($u.Host):$($u.Port) = " + (Test-NetConnection $u.Host -Port $u.Port -WarningAction SilentlyContinue).TcpTestSucceeded
  # WSUS on Windows Server 2025 has no /selfupdate (404), so check the client web service instead
  try { "client.asmx = " + (Invoke-WebRequest "$($wu.WUServer)/ClientWebService/client.asmx" -UseBasicParsing -TimeoutSec 20).StatusCode } catch { "client.asmx = ERROR $_" }
}
"Direct internet (fe2.update.microsoft.com:443) = " + (Test-NetConnection fe2.update.microsoft.com -Port 443 -WarningAction SilentlyContinue).TcpTestSucceeded
"--- default AU service"
(New-Object -ComObject Microsoft.Update.ServiceManager).Services | Where-Object IsDefaultAUService | ForEach-Object { "$($_.Name) ($($_.ServiceID))" }
"--- scan (IsInstalled=0)"
try {
  $r = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0 and Type='Software'")
  "ResultCode=$($r.ResultCode) Count=$($r.Updates.Count)"
  $r.Updates | ForEach-Object { "  KB$($_.KBArticleIDs[0])  $($_.Title)" }
} catch { "SCAN ERROR: $_" }
"DONE"
