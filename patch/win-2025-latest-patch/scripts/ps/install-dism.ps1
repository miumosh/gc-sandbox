# T4: install an MSU with DISM as SYSTEM (run via scheduled task so the SSH/IAP session can drop safely). Keep ASCII only.
param([Parameter(Mandatory)][string]$PackagePath, [Parameter(Mandatory)][string]$Tag)
$log = "C:\wpt\$Tag.log"
"start  $(Get-Date -Format o)  $PackagePath" | Out-File $log -Encoding ascii
& dism.exe /Online /Add-Package "/PackagePath:$PackagePath" /NoRestart /English /LogPath:"C:\wpt\$Tag-dism.log" *>> $log
"exit   $LASTEXITCODE  $(Get-Date -Format o)" | Out-File $log -Append -Encoding ascii
