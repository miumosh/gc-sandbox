# Member servers (WSUS, clients): wait for the domain, join it (optionally into an OU) and reboot 30 s later.
# The computer GPO (WSUS settings) is applied at the next startup, so gpupdate /force is not needed.
param(
  [Parameter(Mandatory)][string]$DomainName,
  [Parameter(Mandatory)][string]$AdminPassword,   # domain Administrator
  [string]$OUPath = ''
)
$ErrorActionPreference = 'Stop'
$cs = Get-CimInstance Win32_ComputerSystem
if ($cs.PartOfDomain -and $cs.Domain -ieq $DomainName) { "ALREADY_JOINED $($cs.Domain)"; return }

$deadline = (Get-Date).AddMinutes(20)
while ($true) {
  try {
    $dc = Resolve-DnsName -Name "_ldap._tcp.dc._msdcs.$DomainName" -Type SRV -DnsOnly -ErrorAction Stop | Where-Object Type -eq 'SRV' | Select-Object -First 1
    if ($dc -and (Test-NetConnection $dc.NameTarget -Port 389 -WarningAction SilentlyContinue).TcpTestSucceeded) { break }
  } catch { }
  if ((Get-Date) -gt $deadline) { throw "domain $DomainName not reachable" }
  Start-Sleep -Seconds 15
}
$cred = New-Object System.Management.Automation.PSCredential("Administrator@$DomainName", (ConvertTo-SecureString $AdminPassword -AsPlainText -Force))
$p = @{ DomainName = $DomainName; Credential = $cred; Force = $true }
if ($OUPath) { $p.OUPath = $OUPath }
Add-Computer @p
shutdown.exe /r /t 30 /c "domain join" | Out-Null
"JOINED_REBOOTING"
