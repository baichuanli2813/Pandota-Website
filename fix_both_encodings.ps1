# Safe UTF-8 (no BOM) mojibake cleaner for Pandota storefront files.
# Intentionally avoids replacing generic U+FFFD with £ to prevent data corruption.

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

$targetFiles = @(
    "index.html",
    "inventory.html",
    "sell.html",
    "privacy.html",
    "inventory\index.html",
    "sell\index.html",
    "privacy\index.html",
    "script.js",
    "all_82_with_exact_scraped_prices.json",
    "all_store_listings.json",
    "live_store_stats.json"
)

$pound = [string][char]0x00A3
$emDash = [string][char]0x2014

$badPound1 = "$([char]0x252C)$([char]0x00FA)"
$badPound2 = "$([char]0x00C2)$([char]0x00A3)"
$badPound3 = "$([char]0x00C3)$([char]0x201A)$([char]0x00C2)$([char]0x00A3)"
$badDash1 = "$([char]0x0393)$([char]0x00C7)$([char]0x00F6)" # CP437 mojibake for em-dash
$badDash2 = "$([char]0x00E2)$([char]0x20AC)$([char]0x201D)" # Windows-1252 mojibake for em-dash

foreach ($rel in $targetFiles) {
    $full = Join-Path $scriptDir $rel
    if (Test-Path -LiteralPath $full) {
        $content = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
        $orig = $content
        $content = $content.Replace($badPound1, $pound).Replace($badPound2, $pound).Replace($badPound3, $pound)
        $content = $content.Replace("$pound$pound", $pound)
        $content = $content.Replace($badDash1, $emDash).Replace($badDash2, $emDash)
        if ($content -ne $orig) {
            [System.IO.File]::WriteAllText($full, $content, $utf8NoBom)
            Write-Host "Cleaned encoding in $rel (UTF-8 no BOM)"
        }
    }
}
Write-Host "Encoding hygiene pass complete."
