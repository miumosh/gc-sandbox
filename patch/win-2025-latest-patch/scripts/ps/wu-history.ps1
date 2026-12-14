# Windows Update history (who installed what). Keep ASCII only.
$s = New-Object -ComObject Microsoft.Update.Session
$h = $s.CreateUpdateSearcher()
$n = $h.GetTotalHistoryCount()
$h.QueryHistory(0, [Math]::Min($n, 30)) | Where-Object { $_.Date -gt (Get-Date).AddDays(-1) } | ForEach-Object {
  "{0:yyyy-MM-dd HH:mm}Z | op={1} result={2} | client={3} | {4}" -f $_.Date.ToUniversalTime(), $_.Operation, $_.ResultCode, $_.ClientApplicationID, $_.Title
}
"--- MRT: " + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\RemovalTools\MRT' -ErrorAction SilentlyContinue).Version
"--- Build: " + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR
Get-HotFix | Where-Object { $_.InstalledOn -gt (Get-Date).AddDays(-1) } | Format-Table HotFixID, Description, InstalledOn -AutoSize | Out-String
$mp = Get-MpComputerStatus; "Defender platform={0} SecIntel={1} ({2})" -f $mp.AMProductVersion, $mp.AntivirusSignatureVersion, $mp.AntivirusSignatureLastUpdated
"SecHealth (Windows Security platform): " + (Get-AppxPackage -AllUsers Microsoft.SecHealthUI -ErrorAction SilentlyContinue).Version
Get-ChildItem C:\Patches, "$env:USERPROFILE\Downloads" -Recurse -File -ErrorAction SilentlyContinue | Format-Table FullName, Length, LastWriteTime -AutoSize | Out-String -Width 220
