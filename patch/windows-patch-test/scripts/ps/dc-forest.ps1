# wsp-h-dc: install AD DS and create a new forest (first DC). Reboots by itself 30 s later.
# The local Administrator becomes the domain Administrator, so set its password first and enable it.
# Other local users (wspadmin) are migrated into the domain as well.
param(
  [Parameter(Mandatory)][string]$DomainName,
  [Parameter(Mandatory)][string]$NetbiosName,
  [Parameter(Mandatory)][string]$AdminPassword,
  [Parameter(Mandatory)][string]$SafeModePassword
)
$ErrorActionPreference = 'Stop'
if ((Get-CimInstance Win32_ComputerSystem).DomainRole -ge 4) { "ALREADY_DC"; return }

function Restart-AndExit([string]$why) { shutdown.exe /r /t 15 /c "$why" | Out-Null; "NEEDS_REBOOT: $why"; exit 0 }

$r = Install-WindowsFeature AD-Domain-Services, DNS, GPMC, RSAT-AD-PowerShell -IncludeManagementTools
if ($r.RestartNeeded -eq 'Yes') { Restart-AndExit 'feature install requires restart' }

$pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
           (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
if ($pending) { Restart-AndExit 'pending reboot before promotion' }

net.exe user Administrator $AdminPassword /active:yes | Out-Null

try {
  Install-ADDSForest -DomainName $DomainName -DomainNetbiosName $NetbiosName `
    -SafeModeAdministratorPassword (ConvertTo-SecureString $SafeModePassword -AsPlainText -Force) `
    -InstallDns -ForestMode WinThreshold -DomainMode WinThreshold `
    -NoRebootOnCompletion -Force -WarningAction SilentlyContinue | Out-Null
} catch {
  if ("$_" -match 'restart') { Restart-AndExit 'promotion prerequisite: restart' }
  throw
}
shutdown.exe /r /t 30 /c "AD DS promotion" | Out-Null
"PROMOTED_REBOOTING"
