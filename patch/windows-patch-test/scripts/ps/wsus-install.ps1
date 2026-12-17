# WSUS servers: install the WSUS role (WID) and do the initial configuration.
#  - data disk (device name wsus-data) -> W:, content in W:\WSUS
#  - upstream: Microsoft Update directly (through Cloud NAT, no proxy)
#  - languages: en, ja
param([string]$ContentDrive = 'W')
$ErrorActionPreference = 'Stop'

if (-not (Get-Volume -DriveLetter $ContentDrive -ErrorAction SilentlyContinue)) {
  $disk = Get-Disk | Where-Object PartitionStyle -eq 'RAW' | Select-Object -First 1
  if (-not $disk) { throw "RAW data disk not found" }
  $disk | Initialize-Disk -PartitionStyle GPT -PassThru |
    New-Partition -DriveLetter $ContentDrive -UseMaximumSize |
    Format-Volume -FileSystem NTFS -NewFileSystemLabel 'WSUS' -Confirm:$false | Out-Null
}
$content = "${ContentDrive}:\WSUS"
New-Item -ItemType Directory -Path $content -Force | Out-Null

Install-WindowsFeature UpdateServices-WidDB, UpdateServices-Services -IncludeManagementTools | Out-Null
Import-Module WebAdministration
# postinstall creates the IIS site "WSUS Administration"; use it to detect whether postinstall already ran
if (-not (Get-Website -Name 'WSUS Administration' -ErrorAction SilentlyContinue)) {
  & "$env:ProgramFiles\Update Services\Tools\wsusutil.exe" postinstall "CONTENT_DIR=$content" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "wsusutil postinstall failed ($LASTEXITCODE)" }
}

$wsus = Get-WsusServer
Set-WsusServerSynchronization -SyncFromMU | Out-Null
$c = $wsus.GetConfiguration()
$c.UseProxy = $false
$c.AllUpdateLanguagesEnabled = $false
$langs = New-Object System.Collections.Specialized.StringCollection
'en', 'ja' | ForEach-Object { [void]$langs.Add($_) }
$c.SetEnabledUpdateLanguages($langs)
$c.Save()

# common WsusPool tuning
Set-ItemProperty IIS:\AppPools\WsusPool -Name queueLength -Value 2000
Set-ItemProperty IIS:\AppPools\WsusPool -Name recycling.periodicRestart.privateMemory -Value 0

if (-not (Get-NetFirewallRule -Name 'WSUS-HTTP-8530' -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name 'WSUS-HTTP-8530' -DisplayName 'WSUS HTTP 8530' -Direction Inbound `
    -Protocol TCP -LocalPort 8530 -Action Allow -Profile Any | Out-Null
}
"ContentDir : $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Update Services\Server\Setup').ContentDir)"
"Upstream   : Microsoft Update (UseProxy=$($wsus.GetConfiguration().UseProxy))"
"DONE"
