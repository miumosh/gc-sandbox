# wsp-h-dc: settings after the forest is created.
#  - DNS forwarder -> GCE metadata server (169.254.169.254)
#  - AD sites: Tokyo (h) / Osaka (d) with their subnets, so each client uses its local DC
#  - OUs for the patch targets and one WSUS GPO per OU (Prod -> h WSUS, DR -> d WSUS)
# Run as a Domain Admin (setup.sh adds wspadmin to Domain Admins in a previous session).
param(
  [Parameter(Mandatory)][string]$ProdWsusUrl,   # http://wsp-h-wsus.<domain>:8530
  [Parameter(Mandatory)][string]$DrWsusUrl,     # http://wsp-d-wsus.<domain>:8530
  [string]$ProdSubnets = '10.50.0.0/24,10.50.1.0/24',
  [string]$DrSubnets   = '10.50.10.0/24,10.50.11.0/24'
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory, GroupPolicy

# --- DNS forwarder ---
Set-DnsServerForwarder -IPAddress 169.254.169.254 -UseRootHint $false

# --- sites ---
$def = Get-ADReplicationSite -Filter "Name -eq 'Default-First-Site-Name'"
if ($def) { Rename-ADObject $def.DistinguishedName -NewName 'Tokyo' }
if (-not (Get-ADReplicationSite -Filter "Name -eq 'Osaka'")) { New-ADReplicationSite -Name 'Osaka' }
foreach ($p in @(@{Site='Tokyo'; Nets=$ProdSubnets}, @{Site='Osaka'; Nets=$DrSubnets})) {
  foreach ($n in ($p.Nets -split ',')) {
    if (-not (Get-ADReplicationSubnet -Filter "Name -eq '$n'")) { New-ADReplicationSubnet -Name $n -Site $p.Site }
  }
}
Set-ADReplicationSiteLink -Identity 'DEFAULTIPSITELINK' -SitesIncluded @{Add='Osaka'} -ReplicationFrequencyInMinutes 15

# --- OUs ---
$dn = (Get-ADDomain).DistinguishedName
$root = "OU=PatchTargets,$dn"
if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$root'")) { New-ADOrganizationalUnit -Name PatchTargets -Path $dn }
foreach ($ou in 'Prod','DR') {
  if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq 'OU=$ou,$root'")) { New-ADOrganizationalUnit -Name $ou -Path $root }
}

# --- WSUS GPOs ---
function Set-WsusGpo([string]$Name, [string]$Url, [string]$Target) {
  if (-not (Get-GPO -Name $Name -ErrorAction SilentlyContinue)) {
    New-GPO -Name $Name -Comment 'managed by windows-patch-test/scripts/ps/dc-post.ps1' | Out-Null
  }
  $wu = 'HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate'
  $au = "$wu\AU"
  $values = @(
    @{ Key=$wu; Name='WUServer';       Type='String'; Value=$Url }
    @{ Key=$wu; Name='WUStatusServer'; Type='String'; Value=$Url }
    @{ Key=$wu; Name='DoNotConnectToWindowsUpdateInternetLocations'; Type='DWord'; Value=1 }
    # Windows Server 2022/2025: take every update type from WSUS (1)
    @{ Key=$wu; Name='SetPolicyDrivenUpdateSourceForQualityUpdates'; Type='DWord'; Value=1 }
    @{ Key=$wu; Name='SetPolicyDrivenUpdateSourceForFeatureUpdates'; Type='DWord'; Value=1 }
    @{ Key=$wu; Name='SetPolicyDrivenUpdateSourceForDriverUpdates';  Type='DWord'; Value=1 }
    @{ Key=$wu; Name='SetPolicyDrivenUpdateSourceForOtherUpdates';   Type='DWord'; Value=1 }
    @{ Key=$au; Name='UseWUServer';  Type='DWord'; Value=1 }
    @{ Key=$au; Name='NoAutoUpdate'; Type='DWord'; Value=0 }
    # 2 = notify before download (nothing is installed automatically during the test)
    @{ Key=$au; Name='AUOptions';    Type='DWord'; Value=2 }
    @{ Key=$au; Name='NoAutoRebootWithLoggedOnUsers'; Type='DWord'; Value=1 }
    @{ Key=$au; Name='DetectionFrequencyEnabled'; Type='DWord'; Value=1 }
    @{ Key=$au; Name='DetectionFrequency';        Type='DWord'; Value=1 }
  )
  foreach ($v in $values) { Set-GPRegistryValue -Name $Name -Key $v.Key -ValueName $v.Name -Type $v.Type -Value $v.Value | Out-Null }
  $linked = (Get-GPInheritance -Target $Target).GpoLinks | Where-Object DisplayName -eq $Name
  if (-not $linked) { New-GPLink -Name $Name -Target $Target | Out-Null }
  "GPO '$Name' -> $Target (WUServer=$Url)"
}
Set-WsusGpo 'WSUS-Prod' $ProdWsusUrl "OU=Prod,$root"
Set-WsusGpo 'WSUS-DR'   $DrWsusUrl   "OU=DR,$root"

"Forwarder: $((Get-DnsServerForwarder).IPAddress -join ',')"
"Sites    : $((Get-ADReplicationSubnet -Filter * | ForEach-Object { $_.Name + '=' + ($_.Site -split ',')[0].Substring(3) }) -join ' ')"
"DONE"
