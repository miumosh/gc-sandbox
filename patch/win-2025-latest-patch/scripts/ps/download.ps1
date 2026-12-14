# T3: download MSUs from the Microsoft Update Catalog with curl.exe and verify SHA1 (= the 40 hex chars after "_" in the file name).
# Keep ASCII only.
$ErrorActionPreference = 'Stop'
$base = 'https://catalog.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files'
$items = @(
  @{ dir='C:\Patches\LCU'; url="$base/14a355fc-81e3-421e-8c24-4a900824512a/public/windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu" },
  @{ dir='C:\Patches\LCU'; url="$base/d8b7f92b-bd35-4b4c-96e5-46ce984b31e0/public/windows11.0-kb5043080-x64_953449672073f8fb99badb4cc6d5d7849b9c83e8.msu" },
  @{ dir='C:\Patches\NET'; url="$base/940be41d-b818-4d89-8567-4d27a94b54c4/public/windows11.0-kb5137282-x64-ndp481_bbcebf76a7279994641423104869a95bfff81be6.msu" }
)
foreach ($i in $items) {
  New-Item -ItemType Directory -Force -Path $i.dir | Out-Null
  $name = Split-Path $i.url -Leaf
  $out  = Join-Path $i.dir $name
  $t0 = Get-Date
  & curl.exe -sS -L --fail -o $out $i.url
  if ($LASTEXITCODE -ne 0) { throw "curl failed: $name" }
  $sec = ((Get-Date) - $t0).TotalSeconds
  $sha = (Get-FileHash -Algorithm SHA1 $out).Hash.ToLower()
  $exp = ($name -replace '^.*_([0-9a-f]{40})\.msu$', '$1')
  $sig = Get-AuthenticodeSignature $out
  "{0}`n  size={1:N1}MB  time={2:N0}s  sha1={3}  match={4}  signature={5} ({6})" -f $out, ((Get-Item $out).Length/1MB), $sec, $sha, ($sha -eq $exp), $sig.Status, $sig.SignerCertificate.Subject
}
Get-ChildItem C:\Patches -Recurse -File | Format-Table FullName, Length -AutoSize | Out-String -Width 200
