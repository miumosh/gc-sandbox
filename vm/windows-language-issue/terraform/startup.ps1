# Runs at every boot (GCE windows-startup-script-ps1). Output goes to the serial port.
# NOTE: keep this file ASCII only. Windows PowerShell 5.1 reads BOM-less files as ANSI, so UTF-8 Japanese breaks parsing.
# Windows Server 2025 ships OpenSSH Server as an OS capability but it is stopped by default.
# The GCE agent (enable-windows-ssh=TRUE) could not detect its version and did not start it, so start it here.
$ErrorActionPreference = 'Continue'
"--- wli startup: sshd check"
Get-WindowsCapability -Online -Name 'OpenSSH.Server*' | Select-Object Name, State | Format-Table -AutoSize | Out-String
$svc = Get-Service sshd -ErrorAction SilentlyContinue
if ($svc) {
  "sshd: Status={0} StartType={1} ImagePath={2}" -f $svc.Status, $svc.StartType, (Get-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Services\sshd).ImagePath
  if ($svc.StartType -ne 'Automatic') { Set-Service sshd -StartupType Automatic }
  if ($svc.Status -ne 'Running') { Start-Service sshd }
} else {
  "sshd service not found -> Add-WindowsCapability OpenSSH.Server"
  Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
  Set-Service sshd -StartupType Automatic; Start-Service sshd
}
# The built-in rule is Private profile only; the GCE NIC is not Private, so port 22 was blocked. Allow on any profile.
Get-NetConnectionProfile | Select-Object InterfaceAlias, NetworkCategory | Format-Table -AutoSize | Out-String
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Set-NetFirewallRule -Profile Any -Enabled True
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Select-Object Name, Enabled, Profile | Format-Table -AutoSize | Out-String
# The GCE agent also skipped metadata ssh-keys (same version check), so register the key ourselves:
#   local admin user + C:\ProgramData\ssh\administrators_authorized_keys (used by sshd for Administrators)
$md = @{ 'Metadata-Flavor' = 'Google' }
$line = (Invoke-RestMethod -Headers $md 'http://metadata.google.internal/computeMetadata/v1/instance/attributes/ssh-keys') -split "`n" | Where-Object { $_ -match '^[^:]+:ssh-' } | Select-Object -First 1
if ($line) {
  $user, $key = $line -split ':', 2
  if (-not (Get-LocalUser -Name $user -ErrorAction SilentlyContinue)) {
    $pw = ConvertTo-SecureString ([guid]::NewGuid().ToString() + 'Aa1!') -AsPlainText -Force
    New-LocalUser -Name $user -Password $pw -PasswordNeverExpires | Out-Null
    Add-LocalGroupMember -Group Administrators -Member $user
    "created local admin user: $user"
  }
  $ak = 'C:\ProgramData\ssh\administrators_authorized_keys'
  Set-Content -Path $ak -Value $key.Trim() -Encoding ascii
  icacls.exe $ak /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
  "authorized key for: $user"
}
"sshd: " + (Get-Service sshd).Status
"listen 22: " + ((Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction SilentlyContinue | Measure-Object).Count)
"--- wli startup: end"
