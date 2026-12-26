# ==============================================================================
# Pandota Ltd - eBay catalogue sync for pandota.co.uk (in-stock only: Qty >= 1)
#
# Primary source: the public catalogue on pandota-lon1. No eBay sign-in and no eBay calls from here, so GitHub Actions
# needs no eBay secrets.
# Fallback, on a PC only: eBay itself, if a sign-in of its own is set in EBAY_READONLY_CLIENT_ID, EBAY_READONLY_CLIENT_SECRET
# and EBAY_READONLY_REFRESH_TOKEN. It asks for a token that can only read listings. Never put the suite's main sign-in here
# or into GitHub: that one can refund orders and end listings.
#
# If neither gives a complete list with at least one item, the script stops before it writes anything, so an outage never
# empties the website. It stops too if more than 70% of the listings of the last sync are gone (see step 2).
# ==============================================================================

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$catalogUrl = if ($env:PANDOTA_CATALOG_URL) { $env:PANDOTA_CATALOG_URL } else { "https://messages-pwa.pandota.co.uk/api/public-active-catalog" }
Push-Location $scriptDir

try {
    Write-Host "====================================================="
    Write-Host "  PANDOTA LTD - WEBSITE CATALOGUE SYNC               "
    Write-Host "====================================================="

    # eBay photos as fast ~50-75KB 500px thumbnails
    function Optimize-EbayImageUrl([string]$url) {
        if (-not $url) { return "" }
        $u = $url.Trim().Replace('/thumbs/', '/')
        $u = $u -replace '\$_\d+\.JPG', '$$_12.JPG'
        $u = $u -replace 's-l\d+\.(jpg|jpeg|webp|png)', 's-l500.jpg'
        return $u.Replace('.webp', '.jpg')
    }

    function Get-ConditionLabel([string]$id, [string]$name) {
        if ($id -eq "1000" -or $name -match "Brand New|New$") { return "New" }
        if ($id -eq "1500" -or $name -match "Opened|Open Box|Never Used|New other") { return "Opened - never used" }
        if ($id -eq "7000" -or $name -match "Parts|Faulty|not working") { return "For parts or not working" }
        return "Used"
    }

    # PowerShell 7 turns dates in JSON into DateTime objects, PowerShell 5.1 leaves them as text
    function ConvertTo-IsoText($value) {
        if ($value -is [DateTime]) { return $value.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", [System.Globalization.CultureInfo]::InvariantCulture) }
        return [string]$value
    }

    # pandota-lon1 answers at once with the list it has, and only then reads eBay again. So the first answer after a quiet time
    # can be an error or a list that is some hours old, and asking again a little later gets the new one
    function Get-CloudCatalog {
        $tries = 4
        $wait = if ($env:PANDOTA_CATALOG_RETRY_SEC) { [int]$env:PANDOTA_CATALOG_RETRY_SEC } else { 25 }
        for ($try = 1; ; $try++) {
            try {
                $feed = Invoke-RestMethod -Uri $catalogUrl -Headers @{ "User-Agent" = "PandotaSync/1.0" } -TimeoutSec 30
                if (-not $feed -or -not $feed.ok) { throw "the answer was not ok" }
                $rows = @($feed.items | Where-Object { $_ })
                if ($rows.Count -ne [int]$feed.count) { throw "the list is incomplete ($($rows.Count) of $($feed.count))" }
                $made = [DateTime]::Parse((ConvertTo-IsoText $feed.updated_at), [System.Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
                $minutes = [int]([DateTime]::UtcNow - $made).TotalMinutes
                if ($minutes -le 30 -or $try -ge $tries) {
                    Write-Host "The list on pandota-lon1 is $minutes minutes old."
                    return $rows
                }
                Write-Host "The list on pandota-lon1 is $minutes minutes old. Asking for a newer one..."
            } catch {
                if ($try -ge $tries) { throw }
                Write-Host "Try $try of ${tries}: $($_.Exception.Message)"
            }
            Start-Sleep -Seconds $wait
        }
    }

    # eBay sends the fullest listings first, 200 per page
    $listingQuery = @'
query SellerListingSearch($search: SellerActiveListingSearchInput) {
  sellerListingSearch {
    __typename
    activeListings(searchInput: $search) {
      __typename
      ... on SellerListings {
        listings {
          listingId
          listing {
            __typename
            listingId
            items {
              itemTerms {
                availability { quantityAvailable }
                pricingTerms { fixedPrice { original { value } } }
              }
            }
            relistParentListingId
            listingTerms { lifecycleTerms { startAt } }
            sellerProduct {
              title
              images { ebayImageUrl order }
              itemCondition { itemConditionId displayName }
            }
          }
        }
        pagination { nextCursor }
      }
      ... on SellerListingSearchInvalidInput { errorCode errorMessage }
    }
  }
}
'@

    function Get-EbayCatalog {
        if ($env:GITHUB_ACTIONS) { throw "eBay is not asked directly from GitHub" }
        $id = $env:EBAY_READONLY_CLIENT_ID; $secret = $env:EBAY_READONLY_CLIENT_SECRET; $refresh = $env:EBAY_READONLY_REFRESH_TOKEN
        if (-not $id -or -not $secret -or -not $refresh) { throw "no read-only eBay sign-in is set on this PC" }
        $basic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("${id}:${secret}"))
        $grant = Invoke-RestMethod -Method Post -Uri "https://api.ebay.com/identity/v1/oauth2/token" -Headers @{ Authorization = "Basic $basic" } -ContentType "application/x-www-form-urlencoded" -TimeoutSec 20 -Body @{
            grant_type = "refresh_token"; refresh_token = $refresh; scope = "https://api.ebay.com/oauth/api_scope/sell.listing.read"
        }
        $headers = @{ Authorization = "Bearer $($grant.access_token)"; "X-EBAY-C-MARKETPLACE-ID" = "EBAY_GB"; Accept = "application/json" }

        $rows = [System.Collections.Generic.List[object]]::new()
        $cursor = $null
        for ($page = 0; $page -lt 50; $page++) {
            $paging = if ($cursor) { @{ pageCursor = $cursor; pageIndex = $page } } else { @{ maxPageSize = 200 } }
            $body = @{ query = $listingQuery; variables = @{ search = @{ sort = @{ field = "AVAILABLE_QUANTITY"; sortOrder = "DESC" }; pagination = $paging } } } | ConvertTo-Json -Depth 8
            $answer = Invoke-RestMethod -Method Post -Uri "https://graphqlapi.ebay.com/graphql" -Headers $headers -ContentType "application/json" -Body $body -TimeoutSec 60
            # eBay answers HTTP 200 even when it refuses, so errors have to be looked for
            if ($answer.errors) { throw "eBay refused: $($answer.errors[0].message)" }
            $result = $answer.data.sellerListingSearch.activeListings
            if (-not $result -or $result.__typename -ne "SellerListings") { throw "eBay sent no listings: $($result.errorMessage)" }

            $lastQty = $null
            foreach ($ref in @($result.listings)) {
                $l = $ref.listing
                if (-not $l) { continue }
                $qty = [int](($l.items | ForEach-Object { $_.itemTerms.availability.quantityAvailable } | Measure-Object -Sum).Sum)
                $lastQty = $qty
                if ($qty -lt 1) { continue }
                $pic = @($l.sellerProduct.images | Sort-Object order | Where-Object { $_.ebayImageUrl } | Select-Object -First 1)
                $rows.Add([PSCustomObject]@{
                    item_id = $l.listingId; title = $l.sellerProduct.title; price = @($l.items)[0].itemTerms.pricingTerms.fixedPrice.original.value; quantity = $qty
                    condition_id = $l.sellerProduct.itemCondition.itemConditionId; condition = $l.sellerProduct.itemCondition.displayName
                    photos_500 = @($pic | ForEach-Object { $_.ebayImageUrl }); start_time = $l.listingTerms.lifecycleTerms.startAt
                    relist_parent_id = $l.relistParentListingId; views_30d = $null; watchers = $null
                })
            }
            $cursor = $result.pagination.nextCursor
            if (-not $cursor -or ($null -ne $lastQty -and $lastQty -lt 1)) { return $rows.ToArray() }
        }
        throw "eBay sent more pages than expected"
    }

    # 1. Fetch the catalogue
    $source = "pandota-lon1"
    $rows = @()
    try {
        $rows = @(Get-CloudCatalog)
    } catch {
        Write-Host "Catalogue on pandota-lon1: $($_.Exception.Message)"
        try {
            $source = "eBay (read-only sign-in)"
            $rows = @(Get-EbayCatalog)
        } catch {
            Write-Host "Directly from eBay: $($_.Exception.Message)"
            $rows = @()
        }
    }

    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $allInStockItems = [System.Collections.Generic.List[object]]::new()
    $seenIds = @{}
    foreach ($r in $rows) {
        $itemId = [string]$r.item_id
        $priceNum = 0.0
        [void][double]::TryParse([System.Convert]::ToString($r.price, $culture), [System.Globalization.NumberStyles]::Any, $culture, [ref]$priceNum)
        if ($itemId -notmatch '^\d+$' -or $seenIds.ContainsKey($itemId) -or [int]$r.quantity -lt 1 -or $priceNum -le 0 -or -not $r.title) { continue }
        $seenIds[$itemId] = $true
        $allInStockItems.Add([PSCustomObject]@{
            ItemId         = $itemId
            Title          = [string]$r.title
            Price          = [string][char]0x00A3 + $priceNum.ToString("N2", [System.Globalization.CultureInfo]::GetCultureInfo("en-GB"))
            NumPrice       = $priceNum
            AvailableQty   = [int]$r.quantity
            Url            = "https://www.ebay.co.uk/itm/$itemId"
            Img            = Optimize-EbayImageUrl ([string]@($r.photos_500)[0])
            Watchers       = $r.watchers
            Condition      = Get-ConditionLabel ([string]$r.condition_id) ([string]$r.condition)
            StartTime      = ConvertTo-IsoText $r.start_time
            RelistParentID = [string]$r.relist_parent_id
            Views          = [int]$r.views_30d
            IsJustListed   = $false
        })
    }

    if ($allInStockItems.Count -eq 0) {
        Write-Error "Aborting: 0 in-stock items retrieved. Refusing to overwrite the live catalogue."
        exit 1
    }
    Write-Host "Retrieved $($allInStockItems.Count) in-stock items from $source."

    # 2. The list of the last sync
    $previous = @{}
    $previousPath = Join-Path $scriptDir "all_82_with_exact_scraped_prices.json"
    if (Test-Path -LiteralPath $previousPath) {
        try {
            $prevItems = [System.IO.File]::ReadAllText($previousPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
            foreach ($prevItem in $prevItems) { $previous[[string]$prevItem.ItemId] = $prevItem }
        } catch {}
    }

    # Losing more than 70% of the shop at once is taken for a fault on the way here
    if ($previous.Count -ge 10 -and $allInStockItems.Count -lt 0.3 * $previous.Count -and $env:PANDOTA_ALLOW_CATALOG_DROP -ne "1") {
        Write-Error "Aborting: only $($allInStockItems.Count) in-stock items, and the last sync had $($previous.Count). If that is right, run it again with PANDOTA_ALLOW_CATALOG_DROP=1, or on GitHub with 'allow_big_drop' ticked."
        exit 1
    }

    # What the source left out (views, watchers, dates) comes from the last sync
    $nonZeroViews = 0
    $condsMap = [ordered]@{}
    foreach ($it in $allInStockItems) {
        $prev = $previous[$it.ItemId]
        if ($prev) {
            if ($it.Views -lt 1 -and $prev.Views) { $it.Views = [int]$prev.Views }
            if ($null -eq $it.Watchers -and $prev.Watchers) { $it.Watchers = $prev.Watchers }
            if (-not $it.StartTime -and $prev.StartTime) { $it.StartTime = ConvertTo-IsoText $prev.StartTime }
            if (-not $it.RelistParentID -and $prev.RelistParentID) { $it.RelistParentID = [string]$prev.RelistParentID }
        }
        $it.Watchers = [int]$it.Watchers
        if ($it.Views -gt 0) { $nonZeroViews++ }
        if (-not $it.RelistParentID -and $it.StartTime) {
            try {
                $hours = ([DateTime]::UtcNow - [DateTime]::Parse($it.StartTime, $culture).ToUniversalTime()).TotalHours
                $it.IsJustListed = ($hours -ge 0 -and $hours -le 24)
            } catch {}
        }
        $condsMap[$it.ItemId] = $it.Condition
    }
    Write-Host "Views: $nonZeroViews / $($allInStockItems.Count) items > 0"

    # Sort deterministically: price desc, watchers desc
    $sortedItems = @($allInStockItems | Sort-Object -Property @{ Expression = { $_.NumPrice }; Descending = $true }, @{ Expression = { $_.Watchers }; Descending = $true })

    # Save JSONs in clean UTF-8 without BOM. -InputObject keeps a single item a list
    $json = ConvertTo-Json -InputObject $sortedItems -Depth 5
    [System.IO.File]::WriteAllText($previousPath, $json, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $scriptDir "all_store_listings.json"), $json, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $scriptDir "official_scraped_ebay_conditions.json"), ($condsMap | ConvertTo-Json -Depth 3), $utf8NoBom)

    # Update sitemap.xml lastmod dynamically
    $sitemapPath = Join-Path $scriptDir "sitemap.xml"
    if (Test-Path -LiteralPath $sitemapPath) {
        $todayIso = [DateTime]::UtcNow.ToString("yyyy-MM-dd")
        $sm = [System.IO.File]::ReadAllText($sitemapPath, [System.Text.Encoding]::UTF8)
        $sm = $sm -replace '<lastmod>[^<]+</lastmod>', "<lastmod>$todayIso</lastmod>"
        [System.IO.File]::WriteAllText($sitemapPath, $sm, $utf8NoBom)
    }

    # 3. Run Build, Feedback Sync, and Encoding Clean (same shell = PS 5.1 & pwsh 7 compatible)
    Write-Host "`nRebuilding inventory.html and refreshing index.html showcase..."
    & (Join-Path $scriptDir "build_site_from_100pct_scraped_ebay_page_conditions.ps1")

    Write-Host "`nSyncing live eBay feedback ratings..."
    & (Join-Path $scriptDir "sync_ebay_feedbacks.ps1")

    Write-Host "`nCleaning character encodings..."
    & (Join-Path $scriptDir "fix_both_encodings.ps1")

    Write-Host "`n====================================================="
    Write-Host "  IN-STOCK (QTY >= 1) SYNC COMPLETE!                 "
    Write-Host "====================================================="
} finally {
    Pop-Location
}
