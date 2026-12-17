# wsp-d-dc: promote as an additional DC of the existing domain, in site Osaka. Reboots by itself 30 s later.
# Works on a workgroup server (promotion joins the domain). DNS must already point to wsp-h-dc.
param(
  [Parameter(Mandatory)][string]$DomainName,
  [Parameter(Mandatory)][string]$AdminPassword,     # domain Administrator
  [Parameter(Mandatory)][string]$SafeModePassword,
  [string]$SiteName = 'Osaka'
)
$ErrorActionPreference = 'Stop'
if ((Get-CimInstance Win32_ComputerSystem).DomainRole -ge 4) { "ALREADY_DC"; return }
function Restart-AndExit([string]$why) { shutdown.exe /r /t 15 /c "$why" | Out-Null; "NEEDS_REBOOT: $why"; exit 0 }

$r = Install-WindowsFeature AD-Domain-Services, DNS, GPMC, RSAT-AD-PowerShell -IncludeManagementTools
if ($r.RestartNeeded -eq 'Yes') { Restart-AndExit 'feature install requires restart' }

$cred = New-Object System.Management.Automation.PSCredential("Administrator@$DomainName", (ConvertTo-SecureString $AdminPassword -AsPlainText -Force))
try {
  Install-ADDSDomainController -DomainName $DomainName -Credential $cred -SiteName $SiteName -InstallDns `
    -SafeModeAdministratorPassword (ConvertTo-SecureString $SafeModePassword -AsPlainText -Force) `
    -NoRebootOnCompletion -Force -WarningAction SilentlyContinue | Out-Null
} catch {
  if ("$_" -match 'restart') { Restart-AndExit 'promotion prerequisite: restart' }
  throw
}
shutdown.exe /r /t 30 /c "AD DS promotion (additional DC)" | Out-Null
"PROMOTED_REBOOTING"
