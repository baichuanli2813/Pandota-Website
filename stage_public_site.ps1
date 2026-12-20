# ==============================================================================
# Pandota Ltd - Clean Public GitHub Pages Artifact Stager (`_site/`)
# Copies strictly public storefront assets so zero scripts, cookies, scratch dumps,
# or internal docs are ever deployed to https://pandota.co.uk.
# ==============================================================================

$ErrorActionPreference = "Stop"
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$siteDir = Join-Path $scriptDir "_site"

if (Test-Path -LiteralPath $siteDir) {
    Remove-Item -LiteralPath $siteDir -Recurse -Force
}
New-Item -ItemType Directory -Path $siteDir -Force | Out-Null

$rootFiles = @(
    "index.html",
    "inventory.html",
    "sell.html",
    "privacy.html",
    "style.css",
    "script.js",
    "CNAME",
    "robots.txt",
    "sitemap.xml",
    "site.webmanifest",
    "favicon.ico",
    "favicon-16x16.png",
    "favicon-32x32.png",
    "favicon-48x48.png",
    "apple-touch-icon.png",
    "android-chrome-192x192.png",
    "android-chrome-512x512.png",
    "live_store_stats.json",
    "all_82_with_exact_scraped_prices.json",
    "all_store_listings.json"
)

foreach ($f in $rootFiles) {
    $src = Join-Path $scriptDir $f
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $siteDir $f) -Force
    }
}

foreach ($sub in @("inventory", "sell", "privacy")) {
    $srcHtml = Join-Path $scriptDir "$sub\index.html"
    if (Test-Path -LiteralPath $srcHtml) {
        $dstSub = Join-Path $siteDir $sub
        New-Item -ItemType Directory -Path $dstSub -Force | Out-Null
        Copy-Item -LiteralPath $srcHtml -Destination (Join-Path $dstSub "index.html") -Force
    }
}

$logoSrc = Join-Path $scriptDir "images\panda_logo.png"
if (Test-Path -LiteralPath $logoSrc) {
    $imgDst = Join-Path $siteDir "images"
    New-Item -ItemType Directory -Path $imgDst -Force | Out-Null
    Copy-Item -LiteralPath $logoSrc -Destination (Join-Path $imgDst "panda_logo.png") -Force
}

# Hard verification gates
foreach ($req in @("CNAME", "index.html", "inventory\index.html", "sell\index.html", "privacy\index.html", "images\panda_logo.png")) {
    if (-not (Test-Path -LiteralPath (Join-Path $siteDir $req))) {
        throw "Staging assertion failed: missing required public file _site\$req"
    }
}

$forbidden = @(Get-ChildItem -Path $siteDir -Recurse -File | Where-Object {
    $_.Extension -in @(".ps1", ".bat", ".py", ".sh", ".env", ".secret") -or
    $_.Name -in @("cookies.txt", "ARCHITECTURE.md") -or
    $_.Name -like "*credentials*"
})
if ($forbidden.Count -gt 0) {
    $names = ($forbidden | ForEach-Object { $_.FullName }) -join ", "
    throw "Staging assertion failed: forbidden private/script file(s) found in _site: $names"
}

$count = (Get-ChildItem -Path $siteDir -Recurse -File).Count
Write-Host "Successfully staged $count clean public storefront files into _site\."
