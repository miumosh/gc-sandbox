# sysprep specialize で 1 回だけ実行される（GCE の sysprep-specialize-script-ps1）
$ErrorActionPreference = 'Continue'
Start-Transcript -Path C:\specialize-wpt.log -Append

# 1) 自動更新を無効化（グループポリシーと同じレジストリ）。手動のスキャンとインストールはできる
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
New-Item -Path $au -Force | Out-Null
Set-ItemProperty -Path $au -Name NoAutoUpdate -Value 1 -Type DWord

# 2) SSH サーバ（GCE の Windows SSH パッケージ）
if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
  & googet -noconfirm=true install google-compute-engine-ssh
}

Stop-Transcript
