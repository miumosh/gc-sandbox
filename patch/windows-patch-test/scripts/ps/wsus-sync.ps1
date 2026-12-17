# WSUS servers: set products / classifications and start a synchronization (metadata only, nothing approved).
#  1. if the product list is empty, run a category-only sync and wait (5-20 min)
#  2. product: Windows Server 2025 (= "Microsoft Server Operating System-24H2"), classifications
#  3. start the full sync (not waited for; check with wsus-status.ps1)
# No automatic sync schedule (sync manually / setup.sh sync).
param(
  [string]$ProductPattern = '^Microsoft Server Operating System-24H2$',
  [string]$Classifications = 'Critical Updates,Security Updates,Update Rollups,Updates',
  [int]$TimeoutMinutes = 75
)
$ErrorActionPreference = 'Stop'

$wsus = Get-WsusServer
$sub = $wsus.GetSubscription()

function Wait-Sync {
  $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
  while ($sub.GetSynchronizationStatus() -ne 'NotProcessing') {
    if ((Get-Date) -gt $deadline) { throw "synchronization timed out" }
    Start-Sleep -Seconds 30
  }
  $last = $sub.GetLastSynchronizationInfo()
  if ($last.Result -ne 'Succeeded') {
    throw "synchronization $($last.Result): $($last.Error) $($last.ErrorText)"
  }
}

function Get-Products {
  @($wsus.GetUpdateCategories() | Where-Object { $_.Type -eq 'Product' -and $_.Title -match $ProductPattern })
}

if ($sub.GetSynchronizationStatus() -ne 'NotProcessing') { Wait-Sync }

$products = Get-Products
if ($products.Count -eq 0) {
  Write-Output "category-only sync ..."
  $sub.StartSynchronizationForCategoryOnly()
  Start-Sleep -Seconds 10
  Wait-Sync
  $products = Get-Products
  if ($products.Count -eq 0) { throw "no product matched '$ProductPattern'" }
}

$cats = New-Object Microsoft.UpdateServices.Administration.UpdateCategoryCollection
$products | ForEach-Object { [void]$cats.Add($_) }
$sub.SetUpdateCategories($cats)

$wanted = $Classifications -split ',' | ForEach-Object { $_.Trim() }
$cls = New-Object Microsoft.UpdateServices.Administration.UpdateClassificationCollection
$wsus.GetUpdateClassifications() | Where-Object { $wanted -contains $_.Title } | ForEach-Object { [void]$cls.Add($_) }
$sub.SetUpdateClassifications($cls)

$sub.SynchronizeAutomatically = $false
$sub.Save()

$sub.StartSynchronization()
Write-Output "Products        : $(($products | ForEach-Object Title) -join ' / ')"
Write-Output "Classifications : $(($cls | ForEach-Object Title) -join ' / ')"
Write-Output "SYNC_STARTED"
