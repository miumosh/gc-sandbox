# Show install progress (processes, CPU/disk, tail of DISM/CBS logs). Keep ASCII only.
"now(UTC) " + (Get-Date).ToUniversalTime().ToString('HH:mm:ss')
Get-Process dism*, TiWorker, TrustedInstaller -ErrorAction SilentlyContinue | Format-Table Name, Id, @{n='CPUsec';e={[int]$_.CPU}}, @{n='WS_MB';e={[int]($_.WS/1MB)}}, StartTime -AutoSize | Out-String -Width 200
(Get-Counter '\Processor(_Total)\% Processor Time','\PhysicalDisk(_Total)\Disk Bytes/sec' -SampleInterval 3 -MaxSamples 1).CounterSamples | ForEach-Object { "{0} = {1:N0}" -f $_.Path, $_.CookedValue }
foreach ($f in 'C:\wpt\T4-lcu.log','C:\wpt\T4-lcu-dism.log','C:\Windows\Logs\CBS\CBS.log') {
  "--- $f"
  try {
    $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite'); $sr = New-Object IO.StreamReader($fs)
    $t = $sr.ReadToEnd(); $sr.Close()
    ($t -split "`r?`n" | Where-Object { $_ -ne '' } | Select-Object -Last 4) | ForEach-Object { $_.Substring(0, [Math]::Min(200, $_.Length)) }
  } catch { "  (read error) $_" }
}
