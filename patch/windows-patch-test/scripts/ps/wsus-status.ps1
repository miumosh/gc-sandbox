# WSUS servers: sync state, registered computers, approval / content summary.
$ErrorActionPreference = 'Continue'
$w = Get-WsusServer; $s = $w.GetSubscription()
$last = $s.GetLastSynchronizationInfo()
"Server      : $($w.Name)"
"SyncStatus  : $($s.GetSynchronizationStatus())"
"LastSync    : $($last.StartTime) -> $($last.EndTime) $($last.Result) $($last.Error)"
"Products    : $(($s.GetUpdateCategories() | ForEach-Object Title) -join ' / ')"
"Updates     : $((Get-WsusUpdate -Approval AnyExceptDeclined -Status Any -Classification All | Measure-Object).Count)"
"Approved    : $((Get-WsusUpdate -Approval Approved -Status Any -Classification All | Measure-Object).Count)"
"Needed      : $((Get-WsusUpdate -Approval AnyExceptDeclined -Status FailedOrNeeded -Classification All | Measure-Object).Count)"
$p = $w.GetContentDownloadProgress()
"Content     : $($p.DownloadedBytes) / $($p.TotalBytesToDownload) bytes"
"Files       : $((Get-ChildItem 'W:\WSUS\WsusContent' -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count)"
"Computers   :"
Get-WsusComputer -All | Select-Object FullDomainName, IPAddress, LastReportedStatusTime, LastSyncTime | Format-Table -AutoSize | Out-String
