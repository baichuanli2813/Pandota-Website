# ==============================================================================
# Pandota Ltd - Direct eBay Seller Hub Synchronizer (In-Stock Only: Qty >= 1)
# Fetches ALL active GTC pages, parallel GetItem enrichment, 3Dsellers 30d views,
# optimized 500px EPS thumbnails, feedback stats, and clean UTF-8 (no BOM) output.
# ==============================================================================

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
Push-Location $scriptDir

try {
    Write-Host "====================================================="
    Write-Host "  PANDOTA LTD - DIRECT SELLER HUB SYNCHRONIZER       "
    Write-Host "====================================================="

    # 1. Load eBay Credentials (env vars -> local json -> shared suite json)
    $appId = $env:EBAY_APP_ID
    $devId = $env:EBAY_DEV_ID
    $certId = $env:EBAY_CERT_ID
    $token = $env:EBAY_USER_TOKEN
    $creds = $null

    if (-not $token -or -not $appId) {
        $candidatePaths = @(
            (Join-Path $scriptDir "ebay_credentials.json"),
            (Join-Path $scriptDir "..\_shared\credentials\ebay_credentials.json")
        )
        foreach ($cp in $candidatePaths) {
            if (Test-Path -LiteralPath $cp) {
                $rawCred = [System.IO.File]::ReadAllText($cp, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
                $creds = $rawCred | ConvertFrom-Json
                if (-not $appId) { $appId = $creds.AppId }
                if (-not $devId) { $devId = $creds.DevId }
                if (-not $certId) { $certId = $creds.CertId }
                if (-not $token) { $token = $creds.UserToken }
                if ($token -and $appId) { break }
            }
        }
    }

    if (-not $token -or -not $appId -or -not $devId -or -not $certId) {
        Write-Error "Error: eBay API credentials not available in environment variables or ebay_credentials.json."
        exit 1
    }

    # Helper: optimize eBay image URLs to fast ~50-75KB 500px thumbnails
    function Optimize-EbayImageUrl([string]$url) {
        if (-not $url) { return "" }
        $u = $url.Trim()
        $u = $u.Replace('/thumbs/', '/')
        if ($u -match '\$_57\.JPG') {
            $u = $u.Replace('$_57.JPG', '$_12.JPG')
        }
        $u = $u -replace 's-l\d+\.(jpg|webp|png)', 's-l500.jpg'
        $u = $u.Replace('.webp', '.jpg')
        return $u
    }

    # Helper: send eBay Trading XML request via .NET HttpClient (zero temp files)
    Add-Type -AssemblyName System.Net.Http
    $httpClient = [System.Net.Http.HttpClient]::new()
    $httpClient.Timeout = [System.TimeSpan]::FromSeconds(30)

    function New-TradingRequest([string]$callName, [string]$xmlBody) {
        $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, "https://api.ebay.com/ws/api.dll")
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-COMPATIBILITY-LEVEL", "967")
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-DEV-NAME", $devId)
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-APP-NAME", $appId)
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-CERT-NAME", $certId)
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-CALL-NAME", $callName)
        [void]$req.Headers.TryAddWithoutValidation("X-EBAY-API-SITEID", "3")
        $req.Content = [System.Net.Http.StringContent]::new($xmlBody, [System.Text.Encoding]::UTF8, "text/xml")
        return $req
    }

    Write-Host "Fetching ALL active in-stock listings from eBay Seller Hub..."
    $allInStockItems = [System.Collections.Generic.List[object]]::new()
    $seenIds = @{}
    $page = 1
    $totalPages = 1

    do {
        $xmlReq = @"
<?xml version="1.0" encoding="utf-8"?>
<GetMyeBaySellingRequest xmlns="urn:ebay:apis:eBLBaseComponents">
  <RequesterCredentials>
    <eBayAuthToken>$token</eBayAuthToken>
  </RequesterCredentials>
  <ActiveList>
    <Include>true</Include>
    <Pagination>
      <EntriesPerPage>200</EntriesPerPage>
      <PageNumber>$page</PageNumber>
    </Pagination>
  </ActiveList>
  <DetailLevel>ReturnAll</DetailLevel>
</GetMyeBaySellingRequest>
"@
        $reqMsg = New-TradingRequest "GetMyeBaySelling" $xmlReq
        $respMsg = $httpClient.SendAsync($reqMsg).GetAwaiter().GetResult()
        $rawResp = $respMsg.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        $reqMsg.Dispose()
        $respMsg.Dispose()

        [xml]$doc = $rawResp
        $ack = [string]$doc.GetMyeBaySellingResponse.Ack
        if ($ack -ne "Success" -and $ack -ne "Warning") {
            Write-Host "API Notice on page ${page}: $($doc.GetMyeBaySellingResponse.Errors.LongMessage)"
            break
        }

        $activeList = $doc.GetMyeBaySellingResponse.ActiveList
        $totalPages = [int]$activeList.PaginationResult.TotalNumberOfPages
        $itemsOnPage = $activeList.ItemArray.Item
        if ($itemsOnPage) {
            if ($itemsOnPage -isnot [System.Array]) { $itemsOnPage = @($itemsOnPage) }
            foreach ($item in $itemsOnPage) {
                $qtyAvail = [int]$item.QuantityAvailable
                if ($qtyAvail -lt 1) { continue }

                $itemId = [string]$item.ItemID
                if (-not $itemId -or $seenIds.ContainsKey($itemId)) { continue }
                $seenIds[$itemId] = $true

                $title = [string]$item.Title
                $rawPrice = [string]$item.SellingStatus.CurrentPrice.'#text'
                $priceNum = 0.0
                [void][double]::TryParse($rawPrice, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$priceNum)
                $pound = [string][char]0x00A3
                $priceStr = $pound + $priceNum.ToString("N2", [System.Globalization.CultureInfo]::GetCultureInfo("en-GB"))

                $watchers = 0
                if ($item.WatchCount) { [void][int]::TryParse([string]$item.WatchCount, [ref]$watchers) }

                $img = ""
                if ($item.PictureDetails.GalleryURL) {
                    $img = Optimize-EbayImageUrl ([string]$item.PictureDetails.GalleryURL)
                } elseif ($item.PictureDetails.PictureURL) {
                    $picNode = $item.PictureDetails.PictureURL
                    $firstPic = if ($picNode -is [System.Array]) { [string]$picNode[0] } else { [string]$picNode }
                    $img = Optimize-EbayImageUrl $firstPic
                }

                $startTime = ""
                if ($item.ListingDetails -and $item.ListingDetails.StartTime) {
                    $startTime = [string]$item.ListingDetails.StartTime
                }

                $allInStockItems.Add([PSCustomObject]@{
                    ItemId         = $itemId
                    Title          = $title
                    Price          = $priceStr
                    NumPrice       = $priceNum
                    AvailableQty   = $qtyAvail
                    Url            = "https://www.ebay.co.uk/itm/$itemId"
                    Img            = $img
                    Watchers       = $watchers
                    Condition      = "Used"
                    StartTime      = $startTime
                    RelistParentID = ""
                    Views          = 0
                    IsJustListed   = $false
                })
            }
        }

        Write-Host "Page $page of $totalPages checked ($($allInStockItems.Count) in-stock items found so far)"
        $page++
    } while ($page -le $totalPages -and $page -le 50)

    if ($allInStockItems.Count -eq 0) {
        Write-Error "Aborting: 0 in-stock items retrieved from eBay Seller Hub. Refusing to overwrite live catalog."
        exit 1
    }

    Write-Host "`nRetrieved $($allInStockItems.Count) active in-stock items across $($page - 1) page(s). Enriching via parallel GetItem..."

    # 2. Parallel GetItem enrichment (batches of 10 in memory, zero temp files)
    $condsMap = [ordered]@{}
    $batchSize = 10
    for ($idx = 0; $idx -lt $allInStockItems.Count; $idx += $batchSize) {
        $endIdx = [Math]::Min($idx + $batchSize - 1, $allInStockItems.Count - 1)
        $batch = @()
        for ($j = $idx; $j -le $endIdx; $j++) {
            $it = $allInStockItems[$j]
            $xmlReq = @"
<?xml version="1.0" encoding="utf-8"?>
<GetItemRequest xmlns="urn:ebay:apis:eBLBaseComponents">
  <RequesterCredentials>
    <eBayAuthToken>$token</eBayAuthToken>
  </RequesterCredentials>
  <ItemID>$($it.ItemId)</ItemID>
  <DetailLevel>ItemReturnAttributes</DetailLevel>
</GetItemRequest>
"@
            $reqMsg = New-TradingRequest "GetItem" $xmlReq
            $task = $httpClient.SendAsync($reqMsg)
            $batch += @{ Item = $it; Req = $reqMsg; Task = $task }
        }

        foreach ($entry in $batch) {
            $it = $entry.Item
            $cond = "Used"
            try {
                $respMsg = $entry.Task.GetAwaiter().GetResult()
                $rawResp = $respMsg.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                $respMsg.Dispose()
                [xml]$doc = $rawResp
                $itemObj = $doc.GetItemResponse.Item
                if ($itemObj) {
                    $cId = [string]$itemObj.ConditionID
                    $cName = [string]$itemObj.ConditionDisplayName
                    if ($cId -eq "1000" -or $cName -match "Brand New|New$") {
                        $cond = "New"
                    } elseif ($cId -eq "1500" -or $cName -match "Opened|Open Box|Never Used|New other") {
                        $cond = "Opened - never used"
                    } elseif ($cId -eq "7000" -or $cName -match "Parts|Faulty|not working") {
                        $cond = "For parts or not working"
                    } else {
                        $cond = "Used"
                    }

                    if ($itemObj.PictureDetails -and $itemObj.PictureDetails.PictureURL) {
                        $pNode = $itemObj.PictureDetails.PictureURL
                        $livePic = if ($pNode -is [System.Array]) { [string]$pNode[0] } else { [string]$pNode }
                        if ($livePic -and $livePic.Trim() -ne "") {
                            $it.Img = Optimize-EbayImageUrl $livePic
                        }
                    }

                    if (-not $it.StartTime -and $itemObj.ListingDetails -and $itemObj.ListingDetails.StartTime) {
                        $it.StartTime = [string]$itemObj.ListingDetails.StartTime
                    }

                    if ($itemObj.RelistParentID) {
                        $it.RelistParentID = [string]$itemObj.RelistParentID
                    }
                }
            } catch {
                Write-Host "GetItem notice for $($it.ItemId): $($_.Exception.Message)"
            } finally {
                $entry.Req.Dispose()
            }
            $it.Condition = $cond
            $condsMap[$it.ItemId] = $cond
        }
    }

    Write-Host "Finished parallel GetItem enrichment for all $($allInStockItems.Count) items."

    # 3. Fetch 30-day Views (Tier 1: pandota-lon1 cached 3Dsellers endpoint; Tier 2: direct local 3Dsellers; Tier 3: EBAY_OAUTH_TOKEN)
    $viewsLookup = @{}
    $viewsSource = "none"

    try {
        $cloudReq = Invoke-RestMethod -Uri "https://messages-pwa.pandota.co.uk/api/public-storefront-stats" -Headers @{ "User-Agent" = "PandotaSync/1.0" } -TimeoutSec 20
        if ($cloudReq -and $cloudReq.ok -and $cloudReq.views_30d_by_item) {
            foreach ($prop in $cloudReq.views_30d_by_item.PSObject.Properties) {
                $viewsLookup[$prop.Name] = [int]$prop.Value
            }
            if ($viewsLookup.Count -gt 0) {
                $viewsSource = "pandota-lon1 (3Dsellers 30d)"
            }
        }
    } catch {
        Write-Host "Cloud views feed notice: $($_.Exception.Message)"
    }

    if ($viewsLookup.Count -lt 10) {
        $tdsPath = Join-Path $scriptDir "..\_shared\credentials\3dsellers_credentials.json"
        if (Test-Path -LiteralPath $tdsPath) {
            try {
                $tdsObj = [System.IO.File]::ReadAllText($tdsPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
                $tdsTok = if ($tdsObj.api_token) { $tdsObj.api_token } else { $tdsObj.THREEDSELLERS_API_KEY }
                if ($tdsTok) {
                    $sellersRes = Invoke-RestMethod -Uri "https://api.3dsellers.com/v1/sellers?channel=ebay" -Headers @{ Authorization = "Bearer $tdsTok"; Accept = "application/json" } -TimeoutSec 15
                    $sellerArr = if ($sellersRes.data) { $sellersRes.data } else { $sellersRes }
                    if ($sellerArr -and $sellerArr.Count -gt 0) {
                        $sellerId = $sellerArr[0].id
                        $toIso = [DateTime]::UtcNow.AddDays(-1).ToString("yyyy-MM-dd")
                        $fromIso = [DateTime]::UtcNow.AddDays(-30).ToString("yyyy-MM-dd")
                        $ids = @($allInStockItems | ForEach-Object { $_.ItemId })
                        for ($i = 0; $i -lt $ids.Count; $i += 200) {
                            $end = [Math]::Min($i + 199, $ids.Count - 1)
                            $csvIds = ($ids[$i..$end]) -join ","
                            $tUrl = "https://api.3dsellers.com/v1/sellers/$sellerId/listing-traffic?from=$fromIso&to=$toIso&listingIds=$csvIds"
                            $tRes = Invoke-RestMethod -Uri $tUrl -Headers @{ Authorization = "Bearer $tdsTok"; Accept = "application/json" } -TimeoutSec 20
                            $rows = if ($tRes.data) { $tRes.data } elseif ($tRes.listings) { $tRes.listings } else { @() }
                            foreach ($row in $rows) {
                                $lid = [string]$row.listingId
                                if ($lid) { $viewsLookup[$lid] = [int]$row.pageViews }
                            }
                        }
                        if ($viewsLookup.Count -gt 0) { $viewsSource = "local 3Dsellers 30d" }
                    }
                }
            } catch {
                Write-Host "Direct 3Dsellers traffic note: $($_.Exception.Message)"
            }
        }
    }

    if ($viewsLookup.Count -lt 10) {
        $oauthToken = $env:EBAY_OAUTH_TOKEN
        if ($oauthToken) {
            $oauthToken = $oauthToken.Trim()
            if ($oauthToken -match '^Bearer\s+(.*)$') { $oauthToken = $matches[1] }
        }
        if (-not $oauthToken -and $creds -and $creds.OAuthUserToken) {
            $oauthToken = ([string]$creds.OAuthUserToken).Trim()
        }
        if ($oauthToken -and $oauthToken.Length -gt 20) {
            try {
                $now = [DateTime]::UtcNow
                $startDate = $now.AddDays(-30).ToString("yyyyMMdd")
                $endDate = $now.ToString("yyyyMMdd")
                $filterParam = [System.Uri]::EscapeDataString("marketplace_ids:{EBAY_GB},date_range:[$startDate..$endDate]")
                $analyticsUrl = "https://api.ebay.com/sell/analytics/v1/traffic_report?dimension=LISTING&metric=LISTING_VIEWS_TOTAL&filter=$filterParam"
                $analyticsResp = Invoke-RestMethod -Uri $analyticsUrl -Method Get -Headers @{ Authorization = "Bearer $oauthToken"; Accept = "application/json" } -TimeoutSec 15
                if ($analyticsResp -and $analyticsResp.records) {
                    foreach ($rec in $analyticsResp.records) {
                        $viewsLookup[[string]$rec.dimensionValues[0].value] = [int]$rec.metricValues[0].value
                    }
                    if ($viewsLookup.Count -gt 0) { $viewsSource = "eBay Analytics OAuth 30d" }
                }
            } catch {
                Write-Host "Analytics OAuth note: $($_.Exception.Message)"
            }
        }
    }

    # Load prior dataset as fallback only when live views absent
    $existingViewsMap = @{}
    $existingStartTimeMap = @{}
    $existingRelistMap = @{}
    if (Test-Path -LiteralPath "all_82_with_exact_scraped_prices.json") {
        try {
            $prevRaw = [System.IO.File]::ReadAllText((Join-Path $scriptDir "all_82_with_exact_scraped_prices.json"), [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
            $prevItems = $prevRaw | ConvertFrom-Json
            foreach ($pi in $prevItems) {
                if ($pi.Views -and [int]$pi.Views -gt 0) { $existingViewsMap[[string]$pi.ItemId] = [int]$pi.Views }
                if ($pi.StartTime) { $existingStartTimeMap[[string]$pi.ItemId] = [string]$pi.StartTime }
                if ($pi.PSObject.Properties['RelistParentID'] -and $pi.RelistParentID) { $existingRelistMap[[string]$pi.ItemId] = [string]$pi.RelistParentID }
            }
        } catch {}
    }

    $nonZeroViews = 0
    foreach ($it in $allInStockItems) {
        $id = $it.ItemId
        $v = 0
        if ($viewsLookup.ContainsKey($id)) {
            $v = [int]$viewsLookup[$id]
        } elseif ($existingViewsMap.ContainsKey($id)) {
            $v = [int]$existingViewsMap[$id]
        }
        $it.Views = $v
        if ($v -gt 0) { $nonZeroViews++ }

        if (-not $it.StartTime -and $existingStartTimeMap.ContainsKey($id)) {
            $it.StartTime = $existingStartTimeMap[$id]
        }
        if (-not $it.RelistParentID -and $existingRelistMap.ContainsKey($id)) {
            $it.RelistParentID = $existingRelistMap[$id]
        }

        $isJust = $false
        if (-not $it.RelistParentID -and $it.StartTime) {
            try {
                $stDate = [DateTime]::Parse($it.StartTime).ToUniversalTime()
                $hours = ([DateTime]::UtcNow - $stDate).TotalHours
                if ($hours -ge 0 -and $hours -le 24) { $isJust = $true }
            } catch {}
        }
        $it.IsJustListed = $isJust
    }

    Write-Host "Views source: $viewsSource ($nonZeroViews / $($allInStockItems.Count) items > 0 views)"

    # Sort deterministically: price desc, watchers desc
    $sortedItems = @($allInStockItems | Sort-Object -Property @{ Expression = { $_.NumPrice }; Descending = $true }, @{ Expression = { $_.Watchers }; Descending = $true })

    # Save JSONs in clean UTF-8 without BOM
    [System.IO.File]::WriteAllText((Join-Path $scriptDir "all_82_with_exact_scraped_prices.json"), ($sortedItems | ConvertTo-Json -Depth 5), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $scriptDir "all_store_listings.json"), ($sortedItems | ConvertTo-Json -Depth 5), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $scriptDir "official_scraped_ebay_conditions.json"), ($condsMap | ConvertTo-Json -Depth 3), $utf8NoBom)

    # Update sitemap.xml lastmod dynamically
    $sitemapPath = Join-Path $scriptDir "sitemap.xml"
    if (Test-Path -LiteralPath $sitemapPath) {
        $todayIso = [DateTime]::UtcNow.ToString("yyyy-MM-dd")
        $sm = [System.IO.File]::ReadAllText($sitemapPath, [System.Text.Encoding]::UTF8)
        $sm = $sm -replace '<lastmod>[^<]+</lastmod>', "<lastmod>$todayIso</lastmod>"
        [System.IO.File]::WriteAllText($sitemapPath, $sm, $utf8NoBom)
    }

    $httpClient.Dispose()

    # 4. Run Build, Feedback Sync, and Encoding Clean (same shell = PS 5.1 & pwsh 7 compatible)
    Write-Host "`nRebuilding inventory.html and refreshing index.html showcase..."
    & (Join-Path $scriptDir "build_site_from_100pct_scraped_ebay_page_conditions.ps1")

    Write-Host "`nSyncing live eBay feedback ratings..."
    & (Join-Path $scriptDir "sync_ebay_feedbacks.ps1")

    Write-Host "`nCleaning character encodings..."
    & (Join-Path $scriptDir "fix_both_encodings.ps1")

    Write-Host "`n====================================================="
    Write-Host "  IN-STOCK (QTY >= 1) EXACT SYNC COMPLETE!           "
    Write-Host "====================================================="
} finally {
    Pop-Location
}
