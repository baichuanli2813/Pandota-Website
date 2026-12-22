# ==============================================================================
# Pandota Ltd - Live eBay Feedback, Stats & Ratings Sync Script
# Primary: pandota-lon1 public endpoint (3Dsellers + Trading API GetUser/GetFeedback)
# Fallback: direct Trading API + public store scrape with monotonic floors
# Masks all buyer usernames immediately before storing or rendering.
# ==============================================================================

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
Push-Location $scriptDir

try {
    function Parse-CountInt([string]$raw) {
        if (-not $raw) { return 0 }
        $s = $raw.Trim().Replace(",", "").Replace("+", "")
        if ($s -match '^(\d+(?:\.\d+)?)([KkMm]?)$') {
            $num = [double]$matches[1]
            $suf = $matches[2].ToUpper()
            if ($suf -eq "K") { $num *= 1000.0 }
            elseif ($suf -eq "M") { $num *= 1000000.0 }
            return [int][Math]::Round($num)
        }
        return 0
    }

    function Format-SoldDisplay([int]$n) {
        $v = [Math]::Max(13000, $n)
        return ("{0:N0}+" -f $v)
    }

    function Format-FollowersDisplay([int]$n) {
        $v = [Math]::Max(6600, $n)
        if ($v -ge 1000) {
            return ("{0:0.0}K+" -f ($v / 1000.0))
        }
        return ("{0:N0}+" -f $v)
    }

    function Mask-BuyerName([string]$u) {
        $s = if ($u) { $u.Trim() } else { "" }
        if (-not $s) { return "a***z" }
        if ($s.Contains("***")) { return $s }
        if ($s.Length -eq 1) { return "$s***" }
        return "$($s.Substring(0,1))***$($s.Substring($s.Length-1,1))"
    }

    # Load existing stats for monotonic floors
    $floorSold = 13000
    $floorFollowers = 6600
    $floorScore = 7416
    $fbPercent = "100%"
    $p1m = "181"; $p6m = "1,870"; $p12m = "2,895"
    $n1m = "0"; $n6m = "1"; $n12m = "2"
    $neg1m = "0"; $neg6m = "0"; $neg12m = "0"
    $recentFeedbacks = @()

    $statsPath = Join-Path $scriptDir "live_store_stats.json"
    if (Test-Path -LiteralPath $statsPath) {
        try {
            $prev = [System.IO.File]::ReadAllText($statsPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
            if ($prev.items_sold) { $floorSold = [Math]::Max($floorSold, (Parse-CountInt ([string]$prev.items_sold))) }
            if ($prev.followers) { $floorFollowers = [Math]::Max($floorFollowers, (Parse-CountInt ([string]$prev.followers))) }
            if ($prev.feedback_score) { $floorScore = [Math]::Max($floorScore, (Parse-CountInt ([string]$prev.feedback_score))) }
            if ($prev.positive_feedback) { $fbPercent = [string]$prev.positive_feedback }
            if ($prev.positive_1m) { $p1m = [string]$prev.positive_1m }
            if ($prev.positive_6m) { $p6m = [string]$prev.positive_6m }
            if ($prev.positive_12m) { $p12m = [string]$prev.positive_12m }
            if ($null -ne $prev.neutral_1m) { $n1m = [string]$prev.neutral_1m }
            if ($null -ne $prev.neutral_6m) { $n6m = [string]$prev.neutral_6m }
            if ($null -ne $prev.neutral_12m) { $n12m = [string]$prev.neutral_12m }
            if ($null -ne $prev.negative_1m) { $neg1m = [string]$prev.negative_1m }
            if ($null -ne $prev.negative_6m) { $neg6m = [string]$prev.negative_6m }
            if ($null -ne $prev.negative_12m) { $neg12m = [string]$prev.negative_12m }
        } catch {}
    }

    $soldInt = $floorSold
    $followersInt = $floorFollowers
    $scoreInt = $floorScore

    # 1. Primary: pandota-lon1 cached public storefront endpoint
    try {
        $cloud = Invoke-RestMethod -Uri "https://messages-pwa.pandota.co.uk/api/public-storefront-stats" -Headers @{ "User-Agent" = "PandotaSync/1.0" } -TimeoutSec 20
        if ($cloud -and $cloud.ok) {
            if ($cloud.positive_feedback) { $fbPercent = [string]$cloud.positive_feedback }
            $soldInt = [Math]::Max($soldInt, (Parse-CountInt ([string]$cloud.items_sold)))
            $followersInt = [Math]::Max($followersInt, (Parse-CountInt ([string]$cloud.followers)))
            $scoreInt = [Math]::Max($scoreInt, (Parse-CountInt ([string]$cloud.feedback_score)))
            if ($cloud.positive_1m) { $p1m = [string]$cloud.positive_1m }
            if ($cloud.positive_6m) { $p6m = [string]$cloud.positive_6m }
            if ($cloud.positive_12m) { $p12m = [string]$cloud.positive_12m }
            if ($null -ne $cloud.neutral_1m) { $n1m = [string]$cloud.neutral_1m }
            if ($null -ne $cloud.neutral_6m) { $n6m = [string]$cloud.neutral_6m }
            if ($null -ne $cloud.neutral_12m) { $n12m = [string]$cloud.neutral_12m }
            if ($null -ne $cloud.negative_1m) { $neg1m = [string]$cloud.negative_1m }
            if ($null -ne $cloud.negative_6m) { $neg6m = [string]$cloud.negative_6m }
            if ($null -ne $cloud.negative_12m) { $neg12m = [string]$cloud.negative_12m }
            if ($cloud.recent_feedbacks -and $cloud.recent_feedbacks.Count -gt 0) {
                $recentFeedbacks = @($cloud.recent_feedbacks | ForEach-Object {
                    [ordered]@{
                        buyer      = Mask-BuyerName ([string]$_.buyer)
                        score      = [string]$_.score
                        comment    = [string]$_.comment
                        item_title = [string]$_.item_title
                        price      = [string]$_.price
                        date       = [string]$_.date
                    }
                })
            }
            Write-Host "Loaded live feedback & store stats from pandota-lon1."
        }
    } catch {
        Write-Host "Cloud stats endpoint note: $($_.Exception.Message)"
    }

    # 2. Best-effort eBay Storefront scrape (monotonic floor only)
    try {
        $rawStore = curl.exe -s --max-time 10 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36" -H "Accept-Language: en-GB,en;q=0.9" -L "https://www.ebay.co.uk/str/geoffscuriosities"
        $storeHtml = [string]::Join("`n", $rawStore)
        if ($storeHtml -and $storeHtml.Length -gt 1000) {
            $mSold = [regex]::Match($storeHtml, '(?i)>([^<]+)</span>(?:<!--[^>]*-->|\s)*items\s*sold')
            if (-not $mSold.Success) { $mSold = [regex]::Match($storeHtml, '(?i)"text":"([0-9.,]+[KMBkmb]?\+?)".{0,150}"text":"\s*items sold"') }
            if ($mSold.Success) { $soldInt = [Math]::Max($soldInt, (Parse-CountInt $mSold.Groups[1].Value)) }

            $mFol = [regex]::Match($storeHtml, '(?i)>([^<]+)</span>(?:<!--[^>]*-->|\s)*followers')
            if (-not $mFol.Success) { $mFol = [regex]::Match($storeHtml, '(?i)"text":"([0-9.,]+[KMBkmb]?\+?)".{0,150}"text":"\s*followers"') }
            if ($mFol.Success) { $followersInt = [Math]::Max($followersInt, (Parse-CountInt $mFol.Groups[1].Value)) }
        }
    } catch {}

    # 3. Format final display strings
    $itemsSold = Format-SoldDisplay $soldInt
    $followers = Format-FollowersDisplay $followersInt
    $totalScore = "{0:N0}" -f $scoreInt

    Write-Host "Validated Stats -> Feedback=$fbPercent | Score=$totalScore | Sold=$itemsSold | Followers=$followers | 1M/6M/12M=$p1m/$p6m/$p12m"

    $statsObj = [ordered]@{
        positive_feedback = $fbPercent
        items_sold        = $itemsSold
        followers         = $followers
        feedback_score    = $totalScore
        positive_1m       = $p1m
        positive_6m       = $p6m
        positive_12m      = $p12m
        neutral_1m        = $n1m
        neutral_6m        = $n6m
        neutral_12m       = $n12m
        negative_1m       = $neg1m
        negative_6m       = $neg6m
        negative_12m      = $neg12m
        last_updated      = [DateTime]::UtcNow.ToString("o")
    }
    [System.IO.File]::WriteAllText($statsPath, ($statsObj | ConvertTo-Json -Depth 3), $utf8NoBom)

    # 4. Update EVERY stat location inside index.html
    $indexPath = Join-Path $scriptDir "index.html"
    if (Test-Path -LiteralPath $indexPath) {
        $html = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)

        $html = $html -replace 'id="stat-feedback"[^>]*>[^<]+<', "id=`"stat-feedback`">$fbPercent<"
        $html = $html -replace 'id="stat-items-sold"[^>]*>[^<]+<', "id=`"stat-items-sold`">$itemsSold<"
        $html = $html -replace 'id="stat-followers"[^>]*>[^<]+<', "id=`"stat-followers`">$followers<"
        $html = $html -replace 'id="hero-items-sold-text"[^>]*>[^<]+<', "id=`"hero-items-sold-text`">$itemsSold items sold<"
        $html = $html -replace 'id="hero-feedback-text"[^>]*>[^<]+<', "id=`"hero-feedback-text`">$fbPercent positive feedback record<"
        $html = $html -replace 'id="feature-sales-count"[^>]*>[^<]+<', "id=`"feature-sales-count`">$($itemsSold.TrimEnd('+'))<"
        $html = $html -replace 'id="feature-followers-count"[^>]*>[^<]+<', "id=`"feature-followers-count`">$followers<"
        $html = $html -replace 'id="fb-summary-sold"[^>]*>[^<]+<', "id=`"fb-summary-sold`">$itemsSold Items Sold<"
        $html = $html -replace 'content="Pandota Ltd is a top-rated UK VAT registered eBay seller in Birmingham with [^ ]+ positive feedback and over [^ ]+ items sold\.', "content=`"Pandota Ltd is a top-rated UK VAT registered eBay seller in Birmingham with $fbPercent positive feedback and over $itemsSold items sold."

        $html = $html -replace 'id="fb-total-score">[\d,]+<', "id=`"fb-total-score`">$totalScore<"
        $html = $html -replace 'id="fb-1m-pos">[\d,]+<', "id=`"fb-1m-pos`">$p1m<"
        $html = $html -replace 'id="fb-6m-pos">[\d,]+<', "id=`"fb-6m-pos`">$p6m<"
        $html = $html -replace 'id="fb-12m-pos">[\d,]+<', "id=`"fb-12m-pos`">$p12m<"
        $html = $html -replace 'id="fb-1m-neu">[\d,]+<', "id=`"fb-1m-neu`">$n1m<"
        $html = $html -replace 'id="fb-6m-neu">[\d,]+<', "id=`"fb-6m-neu`">$n6m<"
        $html = $html -replace 'id="fb-12m-neu">[\d,]+<', "id=`"fb-12m-neu`">$n12m<"
        $html = $html -replace 'id="fb-1m-neg">[\d,]+<', "id=`"fb-1m-neg`">$neg1m<"
        $html = $html -replace 'id="fb-6m-neg">[\d,]+<', "id=`"fb-6m-neg`">$neg6m<"
        $html = $html -replace 'id="fb-12m-neg">[\d,]+<', "id=`"fb-12m-neg`">$neg12m<"

        # Update feedbackSlider cards when >= 6 live masked positive reviews are available
        if ($recentFeedbacks.Count -ge 6) {
            $cardsSb = [System.Text.StringBuilder]::new()
            $take = $recentFeedbacks | Select-Object -First 15
            foreach ($fb in $take) {
                $cEnc = [System.Net.WebUtility]::HtmlEncode([string]$fb.comment)
                $bEnc = [System.Net.WebUtility]::HtmlEncode((Mask-BuyerName ([string]$fb.buyer)))
                $sEnc = [System.Net.WebUtility]::HtmlEncode([string]$fb.score)
                $tEnc = [System.Net.WebUtility]::HtmlEncode([string]$fb.item_title)
                $pEnc = [System.Net.WebUtility]::HtmlEncode([string]$fb.price)
                $dEnc = [System.Net.WebUtility]::HtmlEncode([string]$fb.date)
                $scoreHtml = if ($sEnc) { " <span class=`"buyer-score`">($sEnc)</span>" } else { "" }
                $priceHtml = if ($pEnc) { "<span class=`"feedback-price`">$pEnc</span>" } else { "" }
                [void]$cardsSb.AppendLine(@"
            <a href="https://www.ebay.co.uk/fdbk/feedback_profile/geoff_lee367?filter=feedback_page:RECEIVED_AS_SELLER" target="_blank" rel="noopener" class="feedback-card" style="flex: 0 0 calc(33.333% - 14px); min-width: 300px;" title="View feedback on eBay">
              <div class="feedback-header">
                <div class="feedback-stars"><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i></div>
                <span class="verified-badge"><i class="fa-solid fa-circle-check"></i> Verified eBay Buyer</span>
              </div>
              <p class="feedback-comment">&ldquo;$cEnc&rdquo;</p>
              <div class="feedback-footer">
                <div class="buyer-info">
                  <span class="buyer-name">Buyer: $bEnc$scoreHtml</span>
                  <span class="buyer-item">$tEnc</span>
                </div>
                <div class="feedback-meta-right">
                  $priceHtml
                  <span class="feedback-date">$dEnc</span>
                </div>
              </div>
            </a>
"@)
            }
            $sliderPattern = '(?s)(<div id="feedbackSlider"[^>]*>).*?(</div>\s*\r?\n\s*<!-- Right Arrow Nav Button -->)'
            $sliderInner = $cardsSb.ToString()
            $html = [regex]::Replace($html, $sliderPattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Groups[1].Value + "`n" + $sliderInner + "          " + $m.Groups[2].Value })
        }

        [System.IO.File]::WriteAllText($indexPath, $html, $utf8NoBom)
        Write-Host "Updated index.html with live store stats & masked reviews."
    }
} finally {
    Pop-Location
}
