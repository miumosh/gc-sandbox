# Register and start a one-shot SYSTEM scheduled task. Keep ASCII only.
param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Arguments)
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass $Arguments"
Register-ScheduledTask -TaskName $Name -Action $a -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName $Name
"started task $Name"
