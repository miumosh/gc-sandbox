# Run another script in C:\wsp as the domain Administrator (WinRM to localhost with explicit credentials).
# Why: an SSH public-key logon is an S4U logon; its token has no domain groups (no Domain/Enterprise Admins),
# so AD changes such as sites, OUs and GPOs are denied. Explicit credentials give a normal token.
param(
  [Parameter(Mandatory)][string]$Script,          # file name in C:\wsp
  [Parameter(Mandatory)][string]$Domain,
  [Parameter(Mandatory)][string]$AdminPassword,
  [string]$ArgList = ''                            # positional arguments, comma separated
)
$ErrorActionPreference = 'Stop'
$cred = New-Object System.Management.Automation.PSCredential("Administrator@$Domain", (ConvertTo-SecureString $AdminPassword -AsPlainText -Force))
$a = @(); if ($ArgList) { $a = $ArgList -split ',' }
Invoke-Command -ComputerName localhost -Credential $cred -FilePath "C:\wsp\$Script" -ArgumentList $a
