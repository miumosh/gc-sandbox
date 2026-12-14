# Record OS / patch state (T0, after T4, after T8). Keep ASCII only (PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = 'Continue'
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"=== OS"
"{0} / DisplayVersion={1} / Build={2}.{3} / InstallDate(UTC)={4}" -f $cv.ProductName, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR, ([DateTimeOffset]::FromUnixTimeSeconds($cv.InstallDate).UtcDateTime)
"EditionID={0}  LastBoot={1}" -f $cv.EditionID, (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
"=== Get-HotFix"
Get-HotFix | Sort-Object InstalledOn | Format-Table HotFixID, Description, InstalledOn, InstalledBy -AutoSize | Out-String -Width 200
"=== DISM packages (RollupFix / ServicingStack / KB / DotNet)"
dism /online /get-packages /format:table /English | Select-String -Pattern 'RollupFix|ServicingStack|KB\d|DotNet|NetFx' | ForEach-Object { $_.Line.Trim() }
"=== .NET Framework"
$ndp = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue
"v4 Release={0} Version={1}" -f $ndp.Release, $ndp.Version
"mscorlib.dll(v4) FileVersion=" + (Get-Item "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\mscorlib.dll").VersionInfo.FileVersion
"NetFx3 feature: " + (Get-WindowsOptionalFeature -Online -FeatureName NetFx3 -ErrorAction SilentlyContinue).State
"=== Windows Update settings"
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue | Select-Object NoAutoUpdate, AUOptions | Format-List | Out-String
Get-Service wuauserv, TrustedInstaller, sshd | Format-Table Name, Status, StartType -AutoSize | Out-String
"=== Defender / Edge"
try { Get-MpComputerStatus | Select-Object AMProductVersion, AMEngineVersion, AntivirusSignatureVersion, AntivirusSignatureLastUpdated | Format-List | Out-String } catch { "Defender: $_" }
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (Test-Path $edge) { "Edge=" + (Get-Item $edge).VersionInfo.ProductVersion } else { "Edge: not installed" }
"=== Disk"
Get-Volume -DriveLetter C | Format-Table DriveLetter, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining/1GB,1)}} -AutoSize | Out-String
"=== Component store"
dism /online /cleanup-image /analyzecomponentstore /English | Select-String 'Actual Size|Windows Explorer Reported|Last Cleanup|Reclaimable|Recommended' | ForEach-Object { $_.Line.Trim() }
"=== Pending reboot"
"RebootPending(CBS)={0} RebootRequired(WU)={1}" -f (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'), (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
