# Runs once at first boot (GCE sysprep-specialize-script-ps1).
# NOTE: keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = 'Continue'
Start-Transcript -Path C:\specialize-wsp.log -Append

# Disable automatic updates until the WSUS GPO is applied (WSUS servers can reach Windows Update via NAT).
# Manual scans/installs still work. On clients, the WSUS GPO overwrites these values.
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
New-Item -Path $au -Force | Out-Null
Set-ItemProperty -Path $au -Name NoAutoUpdate -Value 1 -Type DWord

Stop-Transcript
