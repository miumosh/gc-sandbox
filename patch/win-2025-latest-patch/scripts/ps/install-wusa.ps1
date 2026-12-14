# T6: install a single MSU with WUSA (same engine as double-click in GUI) as SYSTEM. Keep ASCII only.
param([Parameter(Mandatory)][string]$PackagePath, [Parameter(Mandatory)][string]$Tag)
$log = "C:\wpt\$Tag.log"
"start  $(Get-Date -Format o)  $PackagePath" | Out-File $log -Encoding ascii
$p = Start-Process -FilePath wusa.exe -ArgumentList "`"$PackagePath`" /quiet /norestart /log:C:\wpt\$Tag-wusa.evtx" -Wait -PassThru
"exit   $($p.ExitCode)  $(Get-Date -Format o)" | Out-File $log -Append -Encoding ascii
