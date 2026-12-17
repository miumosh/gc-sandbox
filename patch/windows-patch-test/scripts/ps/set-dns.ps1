# Point the NIC's DNS to the domain controllers (local site first).
# GCE gives 169.254.169.254 via DHCP; a static DNS list overrides it while the IP stays DHCP.
# NOTE: ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param([Parameter(Mandatory)][string]$Servers)   # e.g. "10.50.1.10,10.50.11.10"
$ErrorActionPreference = 'Stop'
$list = $Servers -split ',' | ForEach-Object { $_.Trim() }
$nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $list
Clear-DnsClientCache
"DNS($($nic.Name)): " + ((Get-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4).ServerAddresses -join ',')
"DONE"
