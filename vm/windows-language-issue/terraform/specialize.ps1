# Runs once at sysprep specialize (GCE sysprep-specialize-script-ps1). Keep ASCII only.
$ErrorActionPreference = 'Continue'
Start-Transcript -Path C:\specialize-wli.log -Append
# Disable automatic updates (same registry as the group policy). The subnet is closed anyway; match production settings.
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
New-Item -Path $au -Force | Out-Null
Set-ItemProperty -Path $au -Name NoAutoUpdate -Value 1 -Type DWord
New-Item -ItemType Directory -Force C:\work | Out-Null
Stop-Transcript
