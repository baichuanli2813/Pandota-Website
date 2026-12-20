# ==============================================================================
# Pandota Ltd - Official Catalog, Inventory & Homepage Showcase Builder
# Clean UTF-8 (no BOM), optimized 500px eBay CDN images, accurate 30d views,
# dynamic categories (>= 2 threshold), live in-stock Hero & Sofa Collage.
# ==============================================================================

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
Push-Location $scriptDir

try {
    function Read-Utf8Text([string]$path) {
        return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
    }

    function Format-FaIconClass([string]$icon) {
        $s = if ($icon) { $icon.Trim() } else { "fa-boxes-stacked" }
        if ($s -match '\b(fa-brands|fa-regular|fa-solid)\b') { return $s }
        return "fa-solid $s"
    }

    function Optimize-EbayImg([string]$url) {
        if (-not $url) { return "/images/panda_logo.png" }
        $u = $url.Trim().Replace('/thumbs/', '/')
        if ($u -match '\$_57\.JPG') {
            $u = $u.Replace('$_57.JPG', '$_12.JPG')
        }
        $u = $u -replace 's-l\d+\.(jpg|webp|png)', 's-l500.jpg'
        $u = $u.Replace('.webp', '.jpg')
        return $u
    }

    $items = Read-Utf8Text (Join-Path $scriptDir "all_82_with_exact_scraped_prices.json") | ConvertFrom-Json
    $storeListings = Read-Utf8Text (Join-Path $scriptDir "all_store_listings.json") | ConvertFrom-Json
    $cdnMap = @{}
    foreach ($sl in $storeListings) {
        if ($sl.ItemId -and $sl.Img) { $cdnMap[[string]$sl.ItemId] = [string]$sl.Img }
        elseif ($sl.ItemId -and $sl.ImageUrl) { $cdnMap[[string]$sl.ItemId] = [string]$sl.ImageUrl }
    }

    $totalCount = $items.Count
    Write-Host "Building inventory.html & updating index.html showcase across $totalCount active listings..."

    $brandDefinitions = @(
        @{ Name = "Alienware";     Icon = "fa-gamepad";              Pattern = '(?i)\bAlienware\b' },
        @{ Name = "Dell";          Icon = "fa-desktop";              Pattern = '(?i)\b(Dell|XPS|Precision|Latitude|Inspiron)\b' },
        @{ Name = "Lenovo";        Icon = "fa-laptop";               Pattern = '(?i)\b(Lenovo|Legion|ThinkPad|LOQ|Yoga|IdeaPad)\b' },
        @{ Name = "ASUS";          Icon = "fa-microchip";            Pattern = '(?i)\b(ASUS|ROG|Zephyrus|Strix|SCAR|TUF|ZenBook|Flow|ProArt)\b' },
        @{ Name = "HP";            Icon = "fa-bolt";                 Pattern = '(?i)\b(HP|Omen|Victus|ZBook|EliteBook|Envy|Pavilion|Spectre)\b' },
        @{ Name = "Sony";          Icon = "fa-camera";               Pattern = '(?i)\b(Sony|Alpha\s*A\d+|SEL\d+|ILCE)\b' },
        @{ Name = "Microsoft";     Icon = "fa-tablet-screen-button"; Pattern = '(?i)\b(Surface|Microsoft)\b' },
        @{ Name = "MacBook";       Icon = "fa-brands fa-apple";      Pattern = '(?i)\b(MacBook|Apple|iMac|Mac\s*Mini)\b' },
        @{ Name = "Razer";         Icon = "fa-shield-halved";        Pattern = '(?i)\b(Razer|Blade)\b' },
        @{ Name = "MSI";           Icon = "fa-dragon";               Pattern = '(?i)\b(MSI|Titan|Raider|Stealth|Vector|Katana|Pulse|Creator)\b' },
        @{ Name = "Acer";          Icon = "fa-display";              Pattern = '(?i)\b(Acer|Predator|Helios|Nitro|Swift|Triton)\b' },
        @{ Name = "PC Specialist"; Icon = "fa-gears";                Pattern = '(?i)\b(PC\s*Specialist|Defiance|Recoil|Elimina)\b' },
        @{ Name = "Samsung";       Icon = "fa-mobile-screen";        Pattern = '(?i)\b(Samsung|Galaxy\s*Book)\b' },
        @{ Name = "Gigabyte";      Icon = "fa-server";               Pattern = '(?i)\b(Gigabyte|AORUS|Aero)\b' },
        @{ Name = "Framework";     Icon = "fa-screwdriver-wrench";   Pattern = '(?i)\bFramework\b' }
    )

    function Detect-BrandName([string]$title) {
        foreach ($b in $brandDefinitions) {
            if ($title -match $b.Pattern) { return $b.Name }
        }
        return "Other"
    }

    function Get-BrandIcon([string]$brandName) {
        foreach ($b in $brandDefinitions) {
            if ($b.Name -eq $brandName) { return $b.Icon }
        }
        return "fa-boxes-stacked"
    }

    $rawBrandCounts = @{}
    foreach ($it in $items) {
        $bName = Detect-BrandName ([string]$it.Title)
        if (-not $rawBrandCounts.ContainsKey($bName)) { $rawBrandCounts[$bName] = 0 }
        $rawBrandCounts[$bName]++
    }

    $qualifyingCategories = [System.Collections.Generic.List[string]]::new()
    $otherCount = 0
    foreach ($b in $brandDefinitions) {
        $bName = $b.Name
        if ($rawBrandCounts.ContainsKey($bName)) {
            if ($rawBrandCounts[$bName] -ge 2) { $qualifyingCategories.Add($bName) }
            else { $otherCount += $rawBrandCounts[$bName] }
        }
    }
    if ($rawBrandCounts.ContainsKey("Other")) { $otherCount += $rawBrandCounts["Other"] }
    $sortedQualifying = @($qualifyingCategories | Sort-Object { $rawBrandCounts[$_] } -Descending)

    $categoryPillsHtml = @"
            <button class="category-pill-btn active" data-category="all">
              <i class="fa-solid fa-border-all"></i> All ($totalCount)
            </button>
"@
    foreach ($qc in $sortedQualifying) {
        $cIconCls = Format-FaIconClass (Get-BrandIcon $qc)
        $cCount = $rawBrandCounts[$qc]
        $categoryPillsHtml += @"

            <button class="category-pill-btn" data-category="$qc">
              <i class="$cIconCls"></i> $qc ($cCount)
            </button>
"@
    }
    if ($otherCount -gt 0) {
        $categoryPillsHtml += @"

            <button class="category-pill-btn" data-category="Other">
              <i class="fa-solid fa-boxes-stacked"></i> Other ($otherCount)
            </button>
"@
    }

    $officialConds = $null
    $condFile = Join-Path $scriptDir "official_scraped_ebay_conditions.json"
    if (Test-Path -LiteralPath $condFile) {
        $officialConds = Read-Utf8Text $condFile | ConvertFrom-Json
    }

    $countNew = 0; $countOpened = 0; $countUsed = 0; $countParts = 0; $countCoupons = 0
    foreach ($it in $items) {
        if ($it.PSObject.Properties['Coupon'] -and $it.Coupon -and $it.Coupon.ToString().Trim() -ne "") { $countCoupons++ }
    }

    $cardsSb = [System.Text.StringBuilder]::new()
    foreach ($it in $items) {
        $itemId = [string]$it.ItemId
        $titleRaw = [string]$it.Title
        $title = [System.Net.WebUtility]::HtmlEncode($titleRaw)

        $numVal = 0.0
        if ($it.PSObject.Properties['NumPrice'] -and $null -ne $it.NumPrice -and [double]$it.NumPrice -gt 0) {
            $numVal = [double]$it.NumPrice
        } else {
            $cleanedStr = ($it.Price -replace '[^\d.]', '').Trim()
            [void][double]::TryParse($cleanedStr, [ref]$numVal)
        }
        $numPrice = $numVal.ToString("F2", [System.Globalization.CultureInfo]::InvariantCulture)
        $price = "&pound;" + $numVal.ToString("N2", [System.Globalization.CultureInfo]::GetCultureInfo("en-GB"))
        $url = [string]$it.Url

        $rawImg = if ($cdnMap.ContainsKey($itemId) -and $cdnMap[$itemId]) { $cdnMap[$itemId] } else { [string]$it.Img }
        $cdnImg = Optimize-EbayImg $rawImg

        $detectedBrand = Detect-BrandName $titleRaw
        $assignedCategory = if ($qualifyingCategories.Contains($detectedBrand)) { $detectedBrand } else { "Other" }

        $cond = if ($it.PSObject.Properties['Condition'] -and $it.Condition) {
            [string]$it.Condition
        } elseif ($officialConds -and $officialConds.PSObject.Properties[$itemId]) {
            [string]$officialConds.$itemId
        } else {
            "Used"
        }

        if ($cond -eq "New") { $countNew++ }
        elseif ($cond -eq "Opened - never used") { $countOpened++ }
        elseif ($cond -eq "For parts or not working") { $countParts++ }
        else { $countUsed++ }

        $cpu = ""
        if ($titleRaw -match '(Ultra\s*\d\s*[\d\w]+)') { $cpu = $matches[1] }
        elseif ($titleRaw -match '(Ryzen\s*(?:AI)?\s*\d\s*[\d\w]+)') { $cpu = $matches[1] }
        elseif ($titleRaw -match '(i\d\s*\d+[\d\w]*)') { $cpu = $matches[1] }
        elseif ($titleRaw -match '(Snapdragon\s*X\s*[\w\d]+)') { $cpu = $matches[1] }
        elseif ($titleRaw -match '(M\d\s*(?:Pro|Max)?)') { $cpu = $matches[1] }

        $gpu = ""
        if ($titleRaw -match '(RTX\s*(?:PRO\s*)?\d{4}(?:\s*Ti|\s*Ada|\s*Blackwell)?)') { $gpu = $matches[1] }
        elseif ($titleRaw -match '(RTX\s*A\d{4})') { $gpu = $matches[1] }
        elseif ($titleRaw -match '(Radeon\s*[\d\w]+)') { $gpu = $matches[1] }

        $ramStr = ""; $storageStr = ""
        if ($titleRaw -match '(\d+GB\s*RAM|\b(?:16|32|64|128)GB\b)') { $ramStr = $matches[1] -replace '\s*RAM', '' }
        if ($titleRaw -match '(\d+(?:\.\d+)?TB|\b512GB\b|\b256GB\b)') { $storageStr = $matches[1] }

        $cardIconCls = Format-FaIconClass (Get-BrandIcon $detectedBrand)
        $displayBadge = if ($detectedBrand -ne "Other") { $detectedBrand } else { "Specialty" }

        $pills = @()
        $pills += "<span class=`"inv-card-pill category-pill`"><i class=`"$cardIconCls`"></i> $displayBadge</span>"
        if ($cond -eq "New") { $pills += '<span><i class="fa-solid fa-sparkles"></i> New</span>' }
        elseif ($cond -eq "Opened - never used") { $pills += '<span><i class="fa-solid fa-box-open"></i> Opened - never used</span>' }
        elseif ($cond -eq "For parts or not working") { $pills += '<span><i class="fa-solid fa-wrench"></i> For Parts</span>' }
        else { $pills += '<span><i class="fa-solid fa-rotate-left"></i> Used</span>' }
        if ($cpu) { $pills += '<span><i class="fa-solid fa-microchip"></i> ' + [System.Net.WebUtility]::HtmlEncode($cpu) + '</span>' }
        if ($gpu) { $pills += '<span><i class="fa-solid fa-compact-disc"></i> ' + [System.Net.WebUtility]::HtmlEncode($gpu) + '</span>' }
        if ($ramStr -and $storageStr) { $pills += '<span><i class="fa-solid fa-memory"></i> ' + $ramStr + ' &bull; ' + $storageStr + '</span>' }
        elseif ($ramStr) { $pills += '<span><i class="fa-solid fa-memory"></i> ' + $ramStr + '</span>' }
        $pillsHtml = $pills -join "`n                "

        $viewsCount = if ($it.PSObject.Properties['Views'] -and $null -ne $it.Views) { [int]$it.Views } else { 0 }
        $watchCount = if ($it.PSObject.Properties['Watchers'] -and $null -ne $it.Watchers) { [int]$it.Watchers } else { 0 }
        $startTimeStr = if ($it.PSObject.Properties['StartTime'] -and $it.StartTime) { [string]$it.StartTime } else { "" }
        $relistParent = if ($it.PSObject.Properties['RelistParentID'] -and $it.RelistParentID) { [string]$it.RelistParentID } else { "" }

        $isJustListed = $false
        if (-not $relistParent) {
            if ($it.PSObject.Properties['IsJustListed'] -and $null -ne $it.IsJustListed) {
                $isJustListed = [bool]$it.IsJustListed
            } elseif ($startTimeStr) {
                try {
                    $stDate = [DateTime]::Parse($startTimeStr).ToUniversalTime()
                    $hours = ([DateTime]::UtcNow - $stDate).TotalHours
                    if ($hours -ge 0 -and $hours -le 24) { $isJustListed = $true }
                } catch {}
            }
        }

        $couponBadgeHtml = ""
        $couponAttr = ""
        if ($it.PSObject.Properties['Coupon'] -and $it.Coupon -and $it.Coupon.ToString().Trim() -ne "") {
            $couponCode = [System.Net.WebUtility]::HtmlEncode($it.Coupon.ToString().Trim())
            $couponAttr = 'data-coupon="true"'
            $couponBadgeHtml = @"
                <div class="inv-card-coupon-badge" title="eBay Promo Code: $couponCode">
                  <i class="fa-solid fa-ticket"></i>
                  <span>$couponCode</span>
                </div>
"@
        }

        $viewsBadgeHtml = if ($isJustListed) {
            @"
                <div class="inv-card-views-prominent-badge new-listing-views-badge" title="Listed on eBay within the last 24 hours">
                  <i class="fa-solid fa-bolt"></i>
                  <span class="views-count">Just Listed</span>
                </div>
"@
        } elseif ($viewsCount -gt 0) {
            @"
                <div class="inv-card-views-prominent-badge" title="$viewsCount views in the last 30 days on eBay">
                  <i class="fa-solid fa-eye"></i>
                  <span class="views-count">$($viewsCount.ToString("N0")) views (30d)</span>
                </div>
"@
        } else {
            ""
        }

        $watchOverlayHtml = if ($watchCount -gt 0) {
            @"
              <div class="inv-card-photo-watcher-badge" title="$watchCount buyers watching on eBay">
                <i class="fa-solid fa-heart"></i>
                <span class="watcher-count" data-item-id="$itemId">$watchCount watching</span>
              </div>
"@
        } else {
            @"
              <div class="inv-card-photo-watcher-badge" title="Active listing on eBay">
                <i class="fa-regular fa-heart" style="color: #94a3b8;"></i>
                <span class="watcher-count" data-item-id="$itemId">Active</span>
              </div>
"@
        }

        $onErrAttr = 'if(!this.dataset.triedFull && this.src.indexOf(''$_12.JPG'')!==-1){this.dataset.triedFull=''1'';this.src=this.src.replace(''$_12.JPG'',''$_57.JPG'');}else if(!this.dataset.triedLogo){this.dataset.triedLogo=''1'';this.src=''/images/panda_logo.png'';}'

        [void]$cardsSb.AppendLine(@"
          <!-- Item $itemId -->
          <div class="inventory-card" data-item-id="$itemId" data-brand="$detectedBrand" data-category="$assignedCategory" data-price="$numPrice" data-condition="$cond" data-watchers="$watchCount" data-views="$viewsCount" data-start-time="$startTimeStr" data-just-listed="$($isJustListed.ToString().ToLower())" $couponAttr>
            <div class="inv-card-img-wrap">
              <img src="$cdnImg" alt="$title" loading="lazy" referrerpolicy="no-referrer" onerror="$onErrAttr">
$watchOverlayHtml
            </div>
            <div class="inv-card-body">
              <div class="inv-card-price-row">
                <div class="inv-card-price">$price</div>
$couponBadgeHtml
$viewsBadgeHtml
              </div>
              <h3 class="inv-card-title">$title</h3>
              <div class="inv-card-features">
                $pillsHtml
              </div>
              <a href="$url" target="_blank" rel="noopener" class="btn btn-ebay" style="width: 100%; margin-top: auto;">
                <span>View Listing on eBay</span>
                <i class="fa-solid fa-arrow-up-right-from-square"></i>
              </a>
            </div>
          </div>
"@)
    }

    $conditionPillsList = @()
    $conditionPillsList += @"
            <button class="condition-pill-btn active" data-condition="all">
              <i class="fa-solid fa-border-all"></i> All Conditions ($totalCount)
            </button>
"@
    if ($countNew -gt 0) {
        $conditionPillsList += "            <button class=`"condition-pill-btn`" data-condition=`"New`"><i class=`"fa-solid fa-sparkles`"></i> New ($countNew)</button>"
    }
    if ($countOpened -gt 0) {
        $conditionPillsList += "            <button class=`"condition-pill-btn`" data-condition=`"Opened - never used`"><i class=`"fa-solid fa-box-open`"></i> Opened - never used ($countOpened)</button>"
    }
    if ($countUsed -gt 0) {
        $conditionPillsList += "            <button class=`"condition-pill-btn`" data-condition=`"Used`"><i class=`"fa-solid fa-rotate-left`"></i> Used ($countUsed)</button>"
    }
    if ($countParts -gt 0) {
        $conditionPillsList += "            <button class=`"condition-pill-btn`" data-condition=`"For parts or not working`"><i class=`"fa-solid fa-wrench`"></i> For Parts ($countParts)</button>"
    }
    if ($countCoupons -gt 0) {
        $conditionPillsList += "            <button class=`"condition-pill-btn coupon-pill-btn`" data-condition=`"coupon`" id=`"couponFilterPill`"><i class=`"fa-solid fa-tag`"></i> eBay Coupons ($countCoupons)</button>"
    }
    $conditionPillsHtml = $conditionPillsList -join "`n"
    $cardsHtml = $cardsSb.ToString()

    $fullHtml = @"
<!DOCTYPE html>
<html lang="en" data-theme="light">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>All Active Inventory ($totalCount Listings) - Pandota Ltd Official eBay Store</title>
  <meta name="description" content="Browse all $totalCount active listings live from Pandota's official eBay store (geoffscuriosities). High-performance laptops, gaming rigs, workstations, and electronics.">
  <meta name="keywords" content="Pandota inventory, Pandota laptops, Pandota eBay listings, Lenovo Legion, Alienware, ASUS ROG, HP Omen, eBay UK seller">
  <link rel="canonical" href="https://pandota.co.uk/inventory">

  <!-- Favicon & Touch Icons -->
  <link rel="icon" type="image/x-icon" href="/favicon.ico">
  <link rel="icon" type="image/png" sizes="32x32" href="/favicon-32x32.png">
  <link rel="icon" type="image/png" sizes="16x16" href="/favicon-16x16.png">
  <link rel="icon" type="image/png" sizes="48x48" href="/favicon-48x48.png">
  <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png">
  <link rel="manifest" href="/site.webmanifest">

  <!-- Google Consent Mode v2 & Google tag (gtag.js) -->
  <script async src="https://www.googletagmanager.com/gtag/js?id=G-SJXRYQ5DQT"></script>
  <script>
    window.dataLayer = window.dataLayer || [];
    function gtag(){dataLayer.push(arguments);}
    var savedConsent = localStorage.getItem('pandota_cookie_consent');
    gtag('consent', 'default', {
      'analytics_storage': savedConsent === 'granted' ? 'granted' : 'denied',
      'ad_storage': 'denied',
      'ad_user_data': 'denied',
      'ad_personalization': 'denied'
    });
    gtag('js', new Date());
    gtag('config', 'G-SJXRYQ5DQT');
  </script>

  <!-- OpenGraph Brand Identity -->
  <meta property="og:site_name" content="Pandota">
  <meta property="og:title" content="All Active Inventory ($totalCount Listings) - Pandota Ltd">
  <meta property="og:description" content="Browse active gaming laptops, ultrabooks, and workstations from Pandota Ltd.">
  <meta property="og:url" content="https://pandota.co.uk/inventory">
  <meta property="og:type" content="website">
  <meta property="og:image" content="https://pandota.co.uk/images/panda_logo.png">

  <!-- Schema.org Knowledge Graph Structured Data -->
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "Organization",
        "@id": "https://pandota.co.uk/#organization",
        "name": "Pandota",
        "legalName": "Pandota Ltd",
        "alternateName": ["Pandota UK", "Pandota Store", "Pandota Laptops", "geoffscuriosities"],
        "url": "https://pandota.co.uk",
        "logo": "https://pandota.co.uk/images/panda_logo.png",
        "email": "purchasing@pandota.co.uk",
        "identifier": "14961273",
        "sameAs": [
          "https://www.ebay.co.uk/str/geoffscuriosities",
          "https://www.ebay.co.uk/usr/geoff_lee367",
          "https://find-and-update.company-information.service.gov.uk/company/14961273"
        ],
        "address": {
          "@type": "PostalAddress",
          "streetAddress": "24 Groveley Lane",
          "addressLocality": "Birmingham",
          "postalCode": "B31 4QH",
          "addressCountry": "GB"
        }
      },
      {
        "@type": "CollectionPage",
        "@id": "https://pandota.co.uk/inventory#webpage",
        "url": "https://pandota.co.uk/inventory",
        "name": "Complete Store Inventory - Pandota Ltd",
        "isPartOf": { "@id": "https://pandota.co.uk/#website" },
        "about": { "@id": "https://pandota.co.uk/#organization" }
      }
    ]
  }
  </script>

  <!-- Immediate Theme Init (default: light) -->
  <script>
    (function() {
      var saved = 'light';
      try { saved = localStorage.getItem('pandota_theme') || 'light'; } catch(e) {}
      document.documentElement.setAttribute('data-theme', saved === 'dark' ? 'dark' : 'light');
    })();
  </script>

  <!-- FontAwesome Icons & Google Fonts -->
  <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@400;500;600;700;800&family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap" rel="stylesheet">

  <!-- Stylesheets -->
  <link rel="stylesheet" href="/style.css">
</head>
<body>

  <!-- Header & Navigation -->
  <header class="header">
    <div class="container header-container">
      <a href="/" class="logo-brand" aria-label="Pandota Home">
        <img src="/images/panda_logo.png" alt="Pandota Panda Logo" class="brand-panda-img">
        <span>PANDOTA</span>
      </a>

      <nav>
        <ul class="nav-links" id="navLinks">
          <li><a href="/#about">About Pandota</a></li>
          <li><a href="/#features">What We Do</a></li>
          <li><a href="/inventory" class="active-nav">All Inventory</a></li>
          <li><a href="/sell" class="nav-sell-highlight"><i class="fa-solid fa-money-bill-wave"></i> Sell to Us</a></li>
          <li><a href="/#contact">Contact Us</a></li>
        </ul>
      </nav>

      <div class="nav-actions">
        <button class="theme-toggle-btn" id="themeToggleBtn" onclick="togglePandotaTheme()" aria-label="Toggle Light/Dark Theme" title="Toggle Light/Dark Theme">
          <i class="fa-solid fa-moon"></i>
        </button>
        <button class="mobile-toggle" id="mobileToggle" onclick="togglePandotaMobileMenu()" aria-label="Toggle mobile menu">
          <i class="fa-solid fa-bars"></i>
        </button>
      </div>
    </div>
  </header>

  <main>
    <section class="inventory-hero">
      <div class="container">
        <div class="section-title-area" style="margin-bottom: 24px;">
          <div class="pill-badge" style="margin-bottom: 14px;">
            <span class="live-pulse-dot"></span>
            <span>Live Sync with eBay Store</span>
          </div>
          <h1 class="section-heading inventory-main-heading">Complete Store Inventory (<span id="inventoryHeaderCount">$totalCount</span> Listings)</h1>
          <p class="section-desc">
            Filter by category, condition, or search below!
          </p>
        </div>

        <div class="inventory-controls-bar" style="flex-direction: column; align-items: stretch; gap: 14px;">
          <div class="category-filter-row" id="categoryFilterRow">
            <div class="filter-group-label"><i class="fa-solid fa-layer-group"></i> Category:</div>
$categoryPillsHtml
          </div>

          <div class="condition-filter-row" id="conditionFilterRow">
            <div class="filter-group-label"><i class="fa-solid fa-filter"></i> Condition:</div>
$conditionPillsHtml
          </div>

          <div style="display: flex; gap: 16px; flex-wrap: wrap; width: 100%; align-items: center;">
            <div class="search-filter-input-wrap" style="flex: 1; min-width: 280px;">
              <i class="fa-solid fa-magnifying-glass search-icon"></i>
              <input type="text" id="inventorySearchInput" placeholder="e.g. Legion Pro 7i, RTX 5080, Alienware, Omen..." class="inventory-search-input">
            </div>

            <div class="sort-select-wrap">
              <label for="inventorySortSelect" style="font-size: 0.875rem; color: var(--text-muted);">Sort:</label>
              <select id="inventorySortSelect" class="inventory-sort-select">
                <option value="price-desc" selected>Price: High to Low</option>
                <option value="price-asc">Price: Low to High</option>
                <option value="watchers-desc">Most Watchers</option>
                <option value="views-desc">Most Viewed (30d)</option>
                <option value="watchers-asc">Fewest Watchers</option>
              </select>
            </div>
          </div>
        </div>
      </div>
    </section>

    <section class="inventory-grid-section">
      <div class="container">
        <div class="filtered-results-count" id="filteredResultsCount" style="margin-bottom: 24px;">
          Showing <span id="visibleCount" style="font-weight: 700; color: var(--text-main);">$totalCount</span> of $totalCount items in stock
        </div>

        <div class="full-inventory-grid" id="inventoryGrid">
$cardsHtml
        </div>
      </div>
    </section>
  </main>

  <footer class="footer">
    <div class="container">
      <div class="footer-top-grid">
        <div class="footer-brand-col">
          <a href="/" class="logo-brand">
            <img src="/images/panda_logo.png" alt="Pandota Logo" class="brand-panda-img">
            <span>PANDOTA</span>
          </a>
          <p class="footer-tagline">
            Specialist UK retailer of high-performance laptops, mobile workstations, and gaming rigs on eBay since 2013.
          </p>
        </div>

        <div class="footer-info-col">
          <h4>Company Details</h4>
          <ul class="footer-company-details">
            <li><i class="fa-solid fa-building"></i> <span><strong>Pandota Ltd</strong> (Registered in England &amp; Wales)</span></li>
            <li><i class="fa-solid fa-hashtag"></i> <span>Company Number: <strong>14961273</strong></span></li>
            <li><i class="fa-solid fa-receipt"></i> <span>VAT: <strong>446298658</strong> (GB 446 2986 58)</span></li>
            <li><i class="fa-solid fa-location-dot"></i> <span>Registered Address: <strong>24 Groveley Lane, Birmingham, England, B31 4QH</strong></span></li>
          </ul>
        </div>

        <div class="footer-nav-col">
          <h4>Quick Links</h4>
          <ul>
            <li><a href="/">Home</a></li>
            <li><a href="/inventory">All Inventory</a></li>
            <li><a href="/sell">Sell to Us</a></li>
            <li><a href="/privacy">Privacy &amp; Cookie Policy</a></li>
            <li><a href="https://www.ebay.co.uk/str/geoffscuriosities" target="_blank" rel="noopener">eBay Store</a></li>
            <li><a href="https://www.ebay.co.uk/cnt/InterMessageWithSeller?requested=geoff_lee367" target="_blank" rel="noopener">Contact via eBay</a></li>
          </ul>
        </div>
      </div>

      <div class="footer-bottom">
        <p>&copy; <span id="currentYear">2026</span> Pandota Ltd. All rights reserved. &bull; <a href="/privacy" style="color: var(--text-muted); text-decoration: underline;">Privacy &amp; Cookies</a></p>
        <p>Official eBay Store: <a href="https://www.ebay.co.uk/str/geoffscuriosities" target="_blank" rel="noopener">geoffscuriosities</a> &bull; VAT: 446298658</p>
      </div>
    </div>
  </footer>

  <div class="cookie-consent-banner" id="cookieConsentBanner" role="dialog" aria-live="polite" aria-label="Cookie consent banner">
    <div class="cookie-banner-header">
      <i class="fa-solid fa-cookie-bite"></i>
      <h4>We Value Your Privacy</h4>
    </div>
    <p class="cookie-banner-text">
      We use cookies and Google Analytics to analyze site traffic and enhance your browsing experience. Read our <a href="/privacy">Privacy &amp; Cookie Policy</a>.
    </p>
    <div class="cookie-banner-actions">
      <button type="button" class="btn-cookie-accept" onclick="acceptAllCookies()">Accept All</button>
      <button type="button" class="btn-cookie-decline" onclick="declineNonEssentialCookies()">Essential Only</button>
    </div>
  </div>

  <script src="/script.js?v=4.0"></script>
</body>
</html>
"@

    [System.IO.File]::WriteAllText((Join-Path $scriptDir "inventory.html"), $fullHtml, $utf8NoBom)

    # Refresh index.html: count, initial Hero card, and live 5-item sofa collage
    $indexPath = Join-Path $scriptDir "index.html"
    if (Test-Path -LiteralPath $indexPath) {
        $indexHtml = Read-Utf8Text $indexPath
        $indexHtml = $indexHtml -replace 'View All \(\d+\)', "View All ($totalCount)"
        $indexHtml = $indexHtml -replace '\b\d+\+\s*Laptops\b', "$totalCount+ Laptops"

        # Choose top 5 visually distinct in-stock items (prefer distinct brands with valid eBay CDN images)
        $withCdn = @($items | Where-Object { $_.Img -and ($_.Img -match '^https://i\.ebayimg\.com/') })
        if ($withCdn.Count -lt 5) { $withCdn = @($items) }

        $pickedCollage = [System.Collections.Generic.List[object]]::new()
        $usedBrands = @{}
        $usedIds = @{}
        foreach ($cand in ($withCdn | Sort-Object -Property @{ Expression = { $_.NumPrice }; Descending = $true }, @{ Expression = { $_.Watchers }; Descending = $true })) {
            if ($pickedCollage.Count -ge 5) { break }
            $b = Detect-BrandName ([string]$cand.Title)
            if ($b -ne "Other" -and -not $usedBrands.ContainsKey($b)) {
                $usedBrands[$b] = $true
                $usedIds[[string]$cand.ItemId] = $true
                $pickedCollage.Add($cand)
            }
        }
        foreach ($cand in ($withCdn | Sort-Object -Property @{ Expression = { $_.NumPrice }; Descending = $true })) {
            if ($pickedCollage.Count -ge 5) { break }
            if (-not $usedIds.ContainsKey([string]$cand.ItemId)) {
                $usedIds[[string]$cand.ItemId] = $true
                $pickedCollage.Add($cand)
            }
        }

        if ($pickedCollage.Count -gt 0) {
            $heroIt = $pickedCollage[0]
            $heroImg = Optimize-EbayImg ([string]$heroIt.Img)
            $heroPrice = "&pound;" + ([double]$heroIt.NumPrice).ToString("N2", [System.Globalization.CultureInfo]::GetCultureInfo("en-GB"))
            $heroTitle = [System.Net.WebUtility]::HtmlEncode([string]$heroIt.Title)
            $heroUrl = [string]$heroIt.Url
            $heroWatchTxt = if ([int]$heroIt.Watchers -gt 0) { "$($heroIt.Watchers) watching" } else { "Active" }

            $indexHtml = [regex]::Replace($indexHtml, 'id="heroStockImg"\s+src="[^"]*"\s+alt="[^"]*"', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) "id=`"heroStockImg`" src=`"$heroImg`" alt=`"$heroTitle`"" })
            $indexHtml = [regex]::Replace($indexHtml, 'id="heroStockWatcherText">[^<]*<', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) "id=`"heroStockWatcherText`">$heroWatchTxt<" })
            $indexHtml = [regex]::Replace($indexHtml, 'id="heroStockPrice">[^<]*<', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) "id=`"heroStockPrice`">$heroPrice<" })
            $indexHtml = [regex]::Replace($indexHtml, 'id="heroStockTitle">[^<]*<', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) "id=`"heroStockTitle`">$heroTitle<" })
            $indexHtml = [regex]::Replace($indexHtml, 'id="heroStockLink"\s+href="[^"]*"', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) "id=`"heroStockLink`" href=`"$heroUrl`"" })
        }

        if ($pickedCollage.Count -ge 5) {
            $collageSb = [System.Text.StringBuilder]::new()
            for ($ci = 0; $ci -lt 5; $ci++) {
                $cit = $pickedCollage[$ci]
                $cls = if ($ci -lt 2) { "collage-item collage-item-large" } else { "collage-item collage-item-medium" }
                $cImg = Optimize-EbayImg ([string]$cit.Img)
                $cPrice = "&pound;" + ([double]$cit.NumPrice).ToString("N2", [System.Globalization.CultureInfo]::GetCultureInfo("en-GB"))
                $cTitle = [System.Net.WebUtility]::HtmlEncode([string]$cit.Title)
                $cUrl = [string]$cit.Url
                [void]$collageSb.AppendLine(@"
          <!-- Item $($cit.ItemId) -->
          <a href="$cUrl" target="_blank" rel="noopener" class="$cls">
            <img src="$cImg" alt="$cTitle" loading="lazy" referrerpolicy="no-referrer">
            <div class="collage-overlay">
              <span class="collage-price-tag">$cPrice</span>
              <h3 class="collage-title">$cTitle</h3>
              <span class="collage-link-text">View Listing on eBay <i class="fa-solid fa-arrow-right"></i></span>
            </div>
          </a>
"@)
            }
            $collagePattern = '(?s)(<div class="collage-grid" id="homeCollageGrid">).*?(</div>\s*\r?\n\s*<div style="text-align: center; margin-top: 36px;">)'
            $collageInner = $collageSb.ToString()
            $indexHtml = [regex]::Replace($indexHtml, $collagePattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Groups[1].Value + "`n" + $collageInner + "        " + $m.Groups[2].Value })
        }

        [System.IO.File]::WriteAllText($indexPath, $indexHtml, $utf8NoBom)
    }

    # Mirror clean URL directories (inventory/, sell/, privacy/)
    foreach ($d in @("inventory", "sell", "privacy")) {
        $dp = Join-Path $scriptDir $d
        if (-not (Test-Path -LiteralPath $dp)) { New-Item -ItemType Directory -Path $dp -Force | Out-Null }
    }
    Copy-Item -LiteralPath (Join-Path $scriptDir "inventory.html") -Destination (Join-Path $scriptDir "inventory\index.html") -Force
    if (Test-Path -LiteralPath (Join-Path $scriptDir "sell.html")) {
        Copy-Item -LiteralPath (Join-Path $scriptDir "sell.html") -Destination (Join-Path $scriptDir "sell\index.html") -Force
    }
    if (Test-Path -LiteralPath (Join-Path $scriptDir "privacy.html")) {
        Copy-Item -LiteralPath (Join-Path $scriptDir "privacy.html") -Destination (Join-Path $scriptDir "privacy\index.html") -Force
    }

    Write-Host "Successfully built inventory.html, refreshed index.html Hero & 5-item Collage, and mirrored clean routes!"
} finally {
    Pop-Location
}
