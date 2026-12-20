// Pandota Ltd - Clean Landing Page, Inventory Controls & Live Store Hydration (v4.0)

(function() {
  var PUBLIC_STATS_API = 'https://messages-pwa.pandota.co.uk/api/public-storefront-stats';

  function escapeHtml(str) {
    return String(str == null ? '' : str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatFaIconClass(icon) {
    var s = String(icon || 'fa-boxes-stacked').trim();
    if (/\b(fa-brands|fa-regular|fa-solid)\b/.test(s)) {
      return s;
    }
    return 'fa-solid ' + s;
  }

  function formatSoldDisplay(val) {
    if (!val) return '13,000+';
    var s = String(val).trim();
    var m = s.match(/^(\d+)(?:\.(\d+))?K\+?$/i);
    if (m) {
      var whole = parseInt(m[1], 10);
      var dec = m[2] ? parseFloat('0.' + m[2]) : 0;
      return Math.round((whole + dec) * 1000).toLocaleString('en-GB') + '+';
    }
    return s.indexOf('+') !== -1 ? s : (s + '+');
  }

  function formatFollowersDisplay(val) {
    if (!val) return '6.6K+';
    var s = String(val).trim();
    return s.indexOf('+') !== -1 ? s : (s + '+');
  }

  function setText(id, val) {
    if (val == null || val === '') return;
    var el = document.getElementById(id);
    if (el) el.textContent = String(val);
  }

  // 1. Theme Engine (default: light)
  if (typeof window.applyPandotaTheme !== 'function') {
    window.applyPandotaTheme = function(theme) {
      var t = theme === 'dark' ? 'dark' : 'light';
      document.documentElement.setAttribute('data-theme', t);
      try { localStorage.setItem('pandota_theme', t); } catch (e) {}
      document.querySelectorAll('#themeToggleBtn, .theme-toggle-btn').forEach(function(btn) {
        btn.innerHTML = t === 'dark'
          ? '<i class="fa-solid fa-sun"></i>'
          : '<i class="fa-solid fa-moon"></i>';
        btn.setAttribute('title', t === 'dark' ? 'Switch to Light Mode' : 'Switch to Dark Mode');
      });
    };
  }

  if (typeof window.togglePandotaTheme !== 'function') {
    window.togglePandotaTheme = function() {
      var current = document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
      window.applyPandotaTheme(current === 'dark' ? 'light' : 'dark');
    };
  }

  if (typeof window.togglePandotaMobileMenu !== 'function') {
    window.togglePandotaMobileMenu = function() {
      var navLinks = document.getElementById('navLinks');
      var btn = document.getElementById('mobileToggle');
      if (!navLinks) return;
      var isOpen = navLinks.classList.toggle('active');
      if (btn) {
        var icon = btn.querySelector('i');
        if (icon) icon.className = isOpen ? 'fa-solid fa-xmark' : 'fa-solid fa-bars';
      }
    };
  }

  if (typeof window.handleHeroSearch !== 'function') {
    window.handleHeroSearch = function(e) {
      if (e && e.preventDefault) e.preventDefault();
      var input = document.getElementById('ebaySearchInput');
      var query = input ? input.value.trim() : '';
      window.location.href = query ? ('/inventory?q=' + encodeURIComponent(query)) : '/inventory';
      return false;
    };
  }

  // 2. Cookie Consent Engine
  if (typeof window.showCookieBanner !== 'function') {
    window.showCookieBanner = function() {
      var banner = document.getElementById('cookieConsentBanner');
      if (!banner) return;
      banner.style.display = 'flex';
      setTimeout(function() { banner.classList.add('show'); }, 20);
    };
  }
  if (typeof window.hideCookieBanner !== 'function') {
    window.hideCookieBanner = function() {
      var banner = document.getElementById('cookieConsentBanner');
      if (!banner) return;
      banner.classList.remove('show');
      setTimeout(function() { banner.style.display = 'none'; }, 300);
    };
  }
  if (typeof window.acceptAllCookies !== 'function') {
    window.acceptAllCookies = function() {
      try {
        localStorage.setItem('pandota_cookie_consent', 'granted');
        if (typeof gtag === 'function') gtag('consent', 'update', { analytics_storage: 'granted' });
      } catch (e) {}
      window.hideCookieBanner();
    };
  }
  if (typeof window.declineNonEssentialCookies !== 'function') {
    window.declineNonEssentialCookies = function() {
      try {
        localStorage.setItem('pandota_cookie_consent', 'denied');
        if (typeof gtag === 'function') gtag('consent', 'update', { analytics_storage: 'denied' });
      } catch (e) {}
      window.hideCookieBanner();
    };
  }
  if (typeof window.resetCookiePreferences !== 'function') {
    window.resetCookiePreferences = function() {
      try { localStorage.removeItem('pandota_cookie_consent'); } catch (e) {}
      window.showCookieBanner();
      var btn = document.querySelector('.btn-cookie-reset');
      if (btn) {
        var origText = btn.innerHTML;
        btn.innerHTML = '<i class="fa-solid fa-circle-check" style="color: #10b981;"></i> <span>Preferences Reset - Banner Opened Below!</span>';
        btn.style.borderColor = '#10b981';
        setTimeout(function() {
          btn.innerHTML = origText;
          btn.style.borderColor = '';
        }, 3500);
      }
    };
  }
  if (typeof window.initCookieConsent !== 'function') {
    window.initCookieConsent = function() {
      try {
        var consent = localStorage.getItem('pandota_cookie_consent');
        var banner = document.getElementById('cookieConsentBanner');
        if (!consent) {
          if (banner) {
            banner.style.display = 'flex';
            setTimeout(function() { banner.classList.add('show'); }, 400);
          }
        } else {
          if (banner) {
            banner.classList.remove('show');
            banner.style.display = 'none';
          }
          if (consent === 'granted' && typeof gtag === 'function') {
            gtag('consent', 'update', { analytics_storage: 'granted' });
          }
        }
      } catch (e) {}
    };
  }

  // Apply saved theme immediately
  try {
    window.applyPandotaTheme(localStorage.getItem('pandota_theme') || 'light');
  } catch (e) {
    window.applyPandotaTheme('light');
  }

  // 3. Apply Storefront Stats Everywhere on index.html
  function applyStoreStats(stats) {
    if (!stats || typeof stats !== 'object') return;
    var soldText = stats.items_sold ? formatSoldDisplay(stats.items_sold) : '';
    var folText = stats.followers ? formatFollowersDisplay(stats.followers) : '';
    var fbPct = stats.positive_feedback ? String(stats.positive_feedback) : '';

    setText('stat-feedback', fbPct);
    setText('stat-items-sold', soldText);
    setText('stat-followers', folText);
    if (soldText) {
      setText('hero-items-sold-text', soldText + ' items sold');
      setText('feature-sales-count', soldText.replace(/\+$/, ''));
      setText('fb-summary-sold', soldText + ' Items Sold');
    }
    if (folText) setText('feature-followers-count', folText);
    if (fbPct) setText('hero-feedback-text', fbPct + ' positive feedback record');

    setText('fb-total-score', stats.feedback_score);
    setText('fb-1m-pos', stats.positive_1m);
    setText('fb-6m-pos', stats.positive_6m);
    setText('fb-12m-pos', stats.positive_12m);
    setText('fb-1m-neu', stats.neutral_1m);
    setText('fb-6m-neu', stats.neutral_6m);
    setText('fb-12m-neu', stats.neutral_12m);
    setText('fb-1m-neg', stats.negative_1m);
    setText('fb-6m-neg', stats.negative_6m);
    setText('fb-12m-neg', stats.negative_12m);
  }

  function hydrateLiveReviews(reviews) {
    if (!Array.isArray(reviews) || reviews.length < 4) return;
    var slider = document.getElementById('feedbackSlider');
    if (!slider) return;
    var safeReviews = reviews.filter(function(r) { return r && r.comment; }).slice(0, 15);
    if (safeReviews.length < 4) return;
    slider.innerHTML = safeReviews.map(function(fb) {
      var scoreHtml = fb.score ? ' <span class="buyer-score">(' + escapeHtml(fb.score) + ')</span>' : '';
      var priceHtml = fb.price ? '<span class="feedback-price">' + escapeHtml(fb.price) + '</span>' : '';
      return '' +
        '<a href="https://www.ebay.co.uk/fdbk/feedback_profile/geoff_lee367?filter=feedback_page:RECEIVED_AS_SELLER" target="_blank" rel="noopener" class="feedback-card" style="flex: 0 0 calc(33.333% - 14px); min-width: 300px;" title="View feedback on eBay">' +
          '<div class="feedback-header">' +
            '<div class="feedback-stars"><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i><i class="fa-solid fa-star"></i></div>' +
            '<span class="verified-badge"><i class="fa-solid fa-circle-check"></i> Verified eBay Buyer</span>' +
          '</div>' +
          '<p class="feedback-comment">&ldquo;' + escapeHtml(fb.comment) + '&rdquo;</p>' +
          '<div class="feedback-footer">' +
            '<div class="buyer-info">' +
              '<span class="buyer-name">Buyer: ' + escapeHtml(fb.buyer || 'a***z') + scoreHtml + '</span>' +
              '<span class="buyer-item">' + escapeHtml(fb.item_title || 'High Performance Laptop') + '</span>' +
            '</div>' +
            '<div class="feedback-meta-right">' +
              priceHtml +
              '<span class="feedback-date">' + escapeHtml(fb.date || 'Recently') + '</span>' +
            '</div>' +
          '</div>' +
        '</a>';
    }).join('');
  }

  async function fetchEbayLiveStats() {
    var hasStatsTargets = document.getElementById('stat-feedback') || document.getElementById('fb-total-score');
    if (!hasStatsTargets) return;

    // 1. Instant local static JSON generated at deploy time
    try {
      var localRes = await fetch('/live_store_stats.json?v=' + Date.now());
      if (localRes.ok) {
        var localStats = await localRes.json();
        applyStoreStats(localStats);
      }
    } catch (e) {}

    // 2. Live background refresh from first-party pandota-lon1 public endpoint (30-min cached)
    try {
      var ctrl = typeof AbortController === 'function' ? new AbortController() : null;
      var tmr = ctrl ? setTimeout(function() { ctrl.abort(); }, 6000) : null;
      var cloudRes = await fetch(PUBLIC_STATS_API, ctrl ? { signal: ctrl.signal } : undefined);
      if (tmr) clearTimeout(tmr);
      if (cloudRes.ok) {
        var cloudStats = await cloudRes.json();
        if (cloudStats && cloudStats.ok) {
          applyStoreStats(cloudStats);
          hydrateLiveReviews(cloudStats.recent_feedbacks);
        }
      }
    } catch (e) {}
  }

  // 4. Hero Featured Stock Carousel (Single Authoritative Controller)
  function setupHeroStockCarousel() {
    var container = document.getElementById('heroLiveStockContainer');
    if (!container || window.__pandotaHeroBound) return;
    window.__pandotaHeroBound = true;

    var prevBtn = document.getElementById('heroPrevBtn');
    var nextBtn = document.getElementById('heroNextBtn');
    var counterEl = document.getElementById('heroCardCounter');
    var imgEl = document.getElementById('heroStockImg');
    var titleEl = document.getElementById('heroStockTitle');
    var priceEl = document.getElementById('heroStockPrice');
    var linkEl = document.getElementById('heroStockLink');

    var liveListings = [];
    if (titleEl && priceEl && linkEl && imgEl) {
      liveListings.push({
        title: titleEl.textContent.trim(),
        price: priceEl.textContent.trim(),
        img: imgEl.getAttribute('src') || '/images/panda_logo.png',
        url: linkEl.getAttribute('href') || 'https://www.ebay.co.uk/str/geoffscuriosities',
        watchers: 0,
        views: 0,
        isJustListed: false,
        startTime: '',
        relistParentId: ''
      });
    }

    var currentIndex = 0;
    var autoCycleTimer = null;

    function renderHeroItem(idx, animate) {
      if (!liveListings.length) return;
      var item = liveListings[idx];
      if (!item) return;

      function updateDOM() {
        if (imgEl) {
          imgEl.onerror = function() {
            if (!imgEl.dataset.triedFull && imgEl.src.indexOf('$_12.JPG') !== -1) {
              imgEl.dataset.triedFull = '1';
              imgEl.src = imgEl.src.replace('$_12.JPG', '$_57.JPG');
            } else if (!imgEl.dataset.triedLogo) {
              imgEl.dataset.triedLogo = '1';
              imgEl.src = '/images/panda_logo.png';
            }
          };
          imgEl.dataset.triedFull = '';
          imgEl.dataset.triedLogo = '';
          imgEl.src = item.img || '/images/panda_logo.png';
          imgEl.alt = item.title || 'Pandota Laptop';
        }
        if (titleEl) titleEl.textContent = item.title || '';
        if (priceEl) priceEl.textContent = item.price || '';
        if (linkEl) linkEl.href = item.url || 'https://www.ebay.co.uk/str/geoffscuriosities';
        if (counterEl) counterEl.textContent = (idx + 1) + ' / ' + liveListings.length;

        var heroWatcherEl = document.getElementById('heroStockWatcher');
        var heroWatcherTextEl = document.getElementById('heroStockWatcherText');
        if (heroWatcherEl && heroWatcherTextEl) {
          heroWatcherEl.style.display = 'inline-flex';
          heroWatcherTextEl.textContent = item.watchers > 0 ? (item.watchers + ' watching') : 'Active';
        }

        var heroViewsEl = document.getElementById('heroStockViews');
        var heroViewsTextEl = document.getElementById('heroStockViewsText');
        if (heroViewsEl && heroViewsTextEl) {
          var vCount = Number(item.views || 0);
          var isJust = false;
          if (!item.relistParentId) {
            if (item.isJustListed === true) {
              isJust = true;
            } else if (item.startTime) {
              var stMs = new Date(item.startTime).getTime();
              if (!isNaN(stMs) && (Date.now() - stMs) >= 0 && (Date.now() - stMs) <= 24 * 60 * 60 * 1000) {
                isJust = true;
              }
            }
          }
          var icon = heroViewsEl.querySelector('i');
          if (isJust) {
            heroViewsEl.style.display = 'inline-flex';
            heroViewsEl.className = 'inv-card-views-prominent-badge new-listing-views-badge';
            heroViewsEl.setAttribute('title', 'Listed on eBay within the last 24 hours');
            heroViewsTextEl.textContent = 'Just Listed';
            if (icon) icon.className = 'fa-solid fa-bolt';
          } else if (vCount > 0) {
            heroViewsEl.style.display = 'inline-flex';
            heroViewsEl.className = 'inv-card-views-prominent-badge';
            heroViewsEl.setAttribute('title', vCount.toLocaleString('en-GB') + ' views in the last 30 days on eBay');
            heroViewsTextEl.textContent = vCount.toLocaleString('en-GB') + ' views (30d)';
            if (icon) icon.className = 'fa-solid fa-eye';
          } else {
            heroViewsEl.style.display = 'none';
          }
        }
      }

      if (animate) {
        container.classList.add('is-transitioning');
        setTimeout(function() {
          updateDOM();
          container.classList.remove('is-transitioning');
        }, 120);
      } else {
        updateDOM();
      }
    }

    function stopAutoCycle() {
      if (autoCycleTimer) {
        clearInterval(autoCycleTimer);
        autoCycleTimer = null;
      }
    }

    function startAutoCycle() {
      stopAutoCycle();
      if (liveListings.length <= 1) return;
      autoCycleTimer = setInterval(function() {
        currentIndex = (currentIndex + 1) % liveListings.length;
        renderHeroItem(currentIndex, true);
      }, 5000);
    }

    window.heroPrevItem = function(e) {
      if (e && e.preventDefault) e.preventDefault();
      if (!liveListings.length) return;
      currentIndex = (currentIndex - 1 + liveListings.length) % liveListings.length;
      renderHeroItem(currentIndex, true);
      startAutoCycle();
    };

    window.heroNextItem = function(e) {
      if (e && e.preventDefault) e.preventDefault();
      if (!liveListings.length) return;
      currentIndex = (currentIndex + 1) % liveListings.length;
      renderHeroItem(currentIndex, true);
      startAutoCycle();
    };

    if (prevBtn && !prevBtn.getAttribute('onclick')) {
      prevBtn.addEventListener('click', window.heroPrevItem);
    }
    if (nextBtn && !nextBtn.getAttribute('onclick')) {
      nextBtn.addEventListener('click', window.heroNextItem);
    }
    container.addEventListener('mouseenter', stopAutoCycle);
    container.addEventListener('mouseleave', startAutoCycle);

    fetch('/all_82_with_exact_scraped_prices.json?v=' + Date.now())
      .then(function(res) { return res.ok ? res.json() : null; })
      .then(function(data) {
        if (!Array.isArray(data) || !data.length) return;
        // Prefer high-spec diverse items with images
        var sorted = data.slice().sort(function(a, b) {
          var wDiff = (parseInt(b.Watchers || 0, 10) || 0) - (parseInt(a.Watchers || 0, 10) || 0);
          var pDiff = (parseFloat(b.NumPrice || 0) || 0) - (parseFloat(a.NumPrice || 0) || 0);
          return pDiff !== 0 ? pDiff : wDiff;
        });
        liveListings = sorted.slice(0, 10).map(function(it) {
          return {
            title: it.Title || it.title || '',
            price: it.Price || it.price || '',
            img: it.Img || it.img || '/images/panda_logo.png',
            url: it.Url || it.url || 'https://www.ebay.co.uk/str/geoffscuriosities',
            watchers: parseInt(it.Watchers || it.watchers || 0, 10) || 0,
            views: parseInt(it.Views || it.views || 0, 10) || 0,
            isJustListed: !!it.IsJustListed,
            startTime: it.StartTime || it.startTime || '',
            relistParentId: it.RelistParentID || ''
          };
        });
        currentIndex = 0;
        renderHeroItem(0, false);
        startAutoCycle();
      })
      .catch(function() {});
  }

  // 5. Inventory Page Filter, Search & Sort Controls (Single Authoritative Implementation)
  function setupInventoryPageControls() {
    var grid = document.getElementById('inventoryGrid') || document.getElementById('fullInventoryGrid');
    if (!grid || window.__pandotaInventoryControlsBound) return;
    window.__pandotaInventoryControlsBound = true;

    var searchInput = document.getElementById('inventorySearchInput');
    var sortSelect = document.getElementById('inventorySortSelect');
    var categoryRow = document.getElementById('categoryFilterRow');
    var conditionRow = document.getElementById('conditionFilterRow');

    var BRAND_RULES = [
      { name: 'Alienware', icon: 'fa-gamepad', pattern: /\bAlienware\b/i },
      { name: 'Dell', icon: 'fa-desktop', pattern: /\b(Dell|XPS|Precision|Latitude|Inspiron)\b/i },
      { name: 'Lenovo', icon: 'fa-laptop', pattern: /\b(Lenovo|Legion|ThinkPad|LOQ|Yoga|IdeaPad)\b/i },
      { name: 'ASUS', icon: 'fa-microchip', pattern: /\b(ASUS|ROG|Zephyrus|Strix|SCAR|TUF|ZenBook|Flow|ProArt)\b/i },
      { name: 'HP', icon: 'fa-bolt', pattern: /\b(HP|Omen|Victus|ZBook|EliteBook|Envy|Pavilion|Spectre)\b/i },
      { name: 'Sony', icon: 'fa-camera', pattern: /\b(Sony|Alpha\s*A\d+|SEL\d+|ILCE)\b/i },
      { name: 'Microsoft', icon: 'fa-tablet-screen-button', pattern: /\b(Surface|Microsoft)\b/i },
      { name: 'MacBook', icon: 'fa-brands fa-apple', pattern: /\b(MacBook|Apple|iMac|Mac\s*Mini)\b/i },
      { name: 'Razer', icon: 'fa-shield-halved', pattern: /\b(Razer|Blade)\b/i },
      { name: 'MSI', icon: 'fa-dragon', pattern: /\b(MSI|Titan|Raider|Stealth|Vector|Katana|Pulse|Creator)\b/i },
      { name: 'Acer', icon: 'fa-display', pattern: /\b(Acer|Predator|Helios|Nitro|Swift|Triton)\b/i },
      { name: 'PC Specialist', icon: 'fa-gears', pattern: /\b(PC\s*Specialist|Defiance|Recoil|Elimina)\b/i },
      { name: 'Samsung', icon: 'fa-mobile-screen', pattern: /\b(Samsung|Galaxy\s*Book)\b/i },
      { name: 'Gigabyte', icon: 'fa-server', pattern: /\b(Gigabyte|AORUS|Aero)\b/i },
      { name: 'Framework', icon: 'fa-screwdriver-wrench', pattern: /\bFramework\b/i }
    ];

    function detectCardBrand(title) {
      for (var i = 0; i < BRAND_RULES.length; i++) {
        if (BRAND_RULES[i].pattern.test(title)) return BRAND_RULES[i];
      }
      return { name: 'Other', icon: 'fa-boxes-stacked' };
    }

    var activeCategory = 'all';
    var activeCondition = 'all';

    function refreshLiveFilterPills() {
      var cards = Array.from(grid.querySelectorAll('.inventory-card'));
      if (!cards.length) return;

      var brandCounts = {};
      var condCounts = {
        'New': 0,
        'Opened - never used': 0,
        'Used': 0,
        'For parts or not working': 0,
        'coupon': 0
      };

      cards.forEach(function(card) {
        var titleEl = card.querySelector('.inv-card-title');
        var title = (titleEl ? titleEl.textContent : '').trim();
        var detected = detectCardBrand(title);
        brandCounts[detected.name] = (brandCounts[detected.name] || 0) + 1;

        var cond = (card.getAttribute('data-condition') || '').trim();
        if (Object.prototype.hasOwnProperty.call(condCounts, cond)) condCounts[cond]++;
        if (card.getAttribute('data-coupon') === 'true') condCounts.coupon++;
      });

      var qualifying = [];
      var otherCount = 0;
      BRAND_RULES.forEach(function(rule) {
        var count = brandCounts[rule.name] || 0;
        if (count >= 2) {
          qualifying.push({ name: rule.name, icon: rule.icon, count: count });
        } else if (count > 0) {
          otherCount += count;
        }
      });
      if (brandCounts.Other) otherCount += brandCounts.Other;
      qualifying.sort(function(a, b) { return b.count - a.count; });

      cards.forEach(function(card) {
        var titleEl = card.querySelector('.inv-card-title');
        var title = (titleEl ? titleEl.textContent : '').trim();
        var detected = detectCardBrand(title);
        var isQual = qualifying.some(function(q) { return q.name.toLowerCase() === detected.name.toLowerCase(); });
        card.setAttribute('data-category', isQual ? detected.name : 'Other');
      });

      if (categoryRow) {
        var catHtml = '<div class="filter-group-label"><i class="fa-solid fa-layer-group"></i> Category:</div>';
        catHtml += '<button class="category-pill-btn' + (activeCategory === 'all' ? ' active' : '') + '" data-category="all"><i class="fa-solid fa-border-all"></i> All (' + cards.length + ')</button>';
        qualifying.forEach(function(q) {
          var isAct = activeCategory.toLowerCase() === q.name.toLowerCase();
          catHtml += '<button class="category-pill-btn' + (isAct ? ' active' : '') + '" data-category="' + escapeHtml(q.name) + '"><i class="' + formatFaIconClass(q.icon) + '"></i> ' + escapeHtml(q.name) + ' (' + q.count + ')</button>';
        });
        if (otherCount > 0) {
          var isOth = activeCategory.toLowerCase() === 'other';
          catHtml += '<button class="category-pill-btn' + (isOth ? ' active' : '') + '" data-category="Other"><i class="fa-solid fa-boxes-stacked"></i> Other (' + otherCount + ')</button>';
        }
        categoryRow.innerHTML = catHtml;
      }

      if (conditionRow) {
        var condHtml = '<div class="filter-group-label"><i class="fa-solid fa-filter"></i> Condition:</div>';
        condHtml += '<button class="condition-pill-btn' + (activeCondition === 'all' ? ' active' : '') + '" data-condition="all"><i class="fa-solid fa-border-all"></i> All Conditions (' + cards.length + ')</button>';
        if (condCounts.New > 0) {
          condHtml += '<button class="condition-pill-btn' + (activeCondition === 'New' ? ' active' : '') + '" data-condition="New"><i class="fa-solid fa-sparkles"></i> New (' + condCounts.New + ')</button>';
        }
        if (condCounts['Opened - never used'] > 0) {
          condHtml += '<button class="condition-pill-btn' + (activeCondition === 'Opened - never used' ? ' active' : '') + '" data-condition="Opened - never used"><i class="fa-solid fa-box-open"></i> Opened - never used (' + condCounts['Opened - never used'] + ')</button>';
        }
        if (condCounts.Used > 0) {
          condHtml += '<button class="condition-pill-btn' + (activeCondition === 'Used' ? ' active' : '') + '" data-condition="Used"><i class="fa-solid fa-rotate-left"></i> Used (' + condCounts.Used + ')</button>';
        }
        if (condCounts['For parts or not working'] > 0) {
          condHtml += '<button class="condition-pill-btn' + (activeCondition === 'For parts or not working' ? ' active' : '') + '" data-condition="For parts or not working"><i class="fa-solid fa-wrench"></i> For Parts (' + condCounts['For parts or not working'] + ')</button>';
        }
        if (condCounts.coupon > 0) {
          condHtml += '<button class="condition-pill-btn coupon-pill-btn' + (activeCondition === 'coupon' ? ' active' : '') + '" data-condition="coupon"><i class="fa-solid fa-tag"></i> eBay Coupons (' + condCounts.coupon + ')</button>';
        }
        conditionRow.innerHTML = condHtml;
      }
    }

    function getCardNum(card, attr, fallbackSel, stripRe) {
      var val = parseFloat(card.getAttribute(attr) || '');
      if (!isNaN(val)) return val;
      if (fallbackSel) {
        var el = card.querySelector(fallbackSel);
        if (el) {
          var parsed = parseFloat(el.textContent.replace(stripRe, ''));
          if (!isNaN(parsed)) return parsed;
        }
      }
      return 0;
    }

    function applySorting(mode) {
      var cards = Array.from(grid.querySelectorAll('.inventory-card'));
      cards.sort(function(a, b) {
        if (mode === 'watchers-desc') {
          var wDiff = getCardNum(b, 'data-watchers') - getCardNum(a, 'data-watchers');
          return wDiff !== 0 ? wDiff : (getCardNum(b, 'data-price', '.inv-card-price', /[^\d.]/g) - getCardNum(a, 'data-price', '.inv-card-price', /[^\d.]/g));
        }
        if (mode === 'watchers-asc') {
          var waDiff = getCardNum(a, 'data-watchers') - getCardNum(b, 'data-watchers');
          return waDiff !== 0 ? waDiff : (getCardNum(a, 'data-price', '.inv-card-price', /[^\d.]/g) - getCardNum(b, 'data-price', '.inv-card-price', /[^\d.]/g));
        }
        if (mode === 'views-desc') {
          var vDiff = getCardNum(b, 'data-views') - getCardNum(a, 'data-views');
          return vDiff !== 0 ? vDiff : (getCardNum(b, 'data-price', '.inv-card-price', /[^\d.]/g) - getCardNum(a, 'data-price', '.inv-card-price', /[^\d.]/g));
        }
        var pA = getCardNum(a, 'data-price', '.inv-card-price', /[^\d.]/g);
        var pB = getCardNum(b, 'data-price', '.inv-card-price', /[^\d.]/g);
        return mode === 'price-asc' ? (pA - pB) : (pB - pA);
      });
      cards.forEach(function(card) { grid.appendChild(card); });
    }

    function filterCards() {
      var query = searchInput ? searchInput.value.toLowerCase().trim() : '';
      var words = query ? query.split(/\s+/).filter(Boolean) : [];
      var cards = grid.querySelectorAll('.inventory-card');
      var visible = 0;
      var total = cards.length;

      cards.forEach(function(card) {
        var title = (card.querySelector('.inv-card-title') ? card.querySelector('.inv-card-title').textContent : '').toLowerCase();
        var features = (card.querySelector('.inv-card-features') ? card.querySelector('.inv-card-features').textContent : '').toLowerCase();
        var cond = (card.getAttribute('data-condition') || '').trim();
        var cat = (card.getAttribute('data-category') || '').trim();
        var combined = title + ' ' + features + ' ' + cond.toLowerCase() + ' ' + cat.toLowerCase();

        var matchSearch = !words.length || words.every(function(w) { return combined.indexOf(w) !== -1; });
        var matchCat = (activeCategory === 'all') || (cat.toLowerCase() === activeCategory.toLowerCase());
        var matchCond = true;
        if (activeCondition !== 'all') {
          matchCond = activeCondition === 'coupon'
            ? card.getAttribute('data-coupon') === 'true'
            : cond.toLowerCase() === activeCondition.toLowerCase();
        }

        if (matchSearch && matchCat && matchCond) {
          card.style.display = 'flex';
          card.style.opacity = '1';
          card.classList.add('is-visible');
          visible++;
        } else {
          card.style.display = 'none';
          card.classList.remove('is-visible');
        }
      });

      setText('inventoryHeaderCount', total);
      var subtext = document.getElementById('filteredResultsCount');
      if (subtext) {
        var activeFilters = [];
        if (activeCategory !== 'all') activeFilters.push('Category: ' + escapeHtml(activeCategory));
        if (activeCondition !== 'all') activeFilters.push('Condition: ' + escapeHtml(activeCondition));
        if (query) activeFilters.push('Search: &quot;' + escapeHtml(query) + '&quot;');
        if (activeFilters.length) {
          subtext.innerHTML = '<i class="fa-solid fa-filter"></i> Showing <strong>' + visible + '</strong> of <strong>' + total + '</strong> active listings (' + activeFilters.join(' &bull; ') + ')';
        } else {
          subtext.innerHTML = 'Showing <span id="visibleCount" style="font-weight: 700; color: var(--text-main);">' + total + '</span> of ' + total + ' items in stock';
        }
      }
    }

    document.addEventListener('click', function(e) {
      var catBtn = e.target.closest('.category-pill-btn');
      if (catBtn && grid) {
        e.preventDefault();
        document.querySelectorAll('.category-pill-btn').forEach(function(b) { b.classList.remove('active'); });
        catBtn.classList.add('active');
        activeCategory = catBtn.getAttribute('data-category') || 'all';
        filterCards();
        return;
      }
      var condBtn = e.target.closest('.condition-pill-btn');
      if (condBtn && grid) {
        e.preventDefault();
        document.querySelectorAll('.condition-pill-btn').forEach(function(b) { b.classList.remove('active'); });
        condBtn.classList.add('active');
        activeCondition = condBtn.getAttribute('data-condition') || 'all';
        filterCards();
      }
    });

    refreshLiveFilterPills();

    if (searchInput) {
      var params = new URLSearchParams(window.location.search);
      var initialQ = params.get('q');
      if (initialQ) searchInput.value = initialQ;
      searchInput.addEventListener('input', filterCards);
    }

    if (sortSelect) {
      sortSelect.addEventListener('change', function() { applySorting(sortSelect.value); });
      applySorting(sortSelect.value || 'price-desc');
    }

    filterCards();
  }

  function setupLiveSearchPlaceholder() {
    var inputs = [
      document.getElementById('ebaySearchInput'),
      document.getElementById('inventorySearchInput')
    ].filter(Boolean);
    if (!inputs.length) return;

    var gridCards = document.querySelectorAll('.inventory-card .inv-card-title');
    var terms = ['Lenovo Legion', 'Alienware 18', 'HP Omen', 'ASUS ROG'];
    if (gridCards.length) {
      var picked = [];
      gridCards.forEach(function(el) {
        var m = el.textContent.match(/(Legion Pro \d+|Legion Go \d+|Alienware \d+|HP Omen \d+|Zephyrus G\d+|ProArt PX\d+|Surface Pro \d+|Precision \d+)/i);
        if (m && picked.indexOf(m[1]) === -1) picked.push(m[1]);
      });
      if (picked.length >= 3) terms = picked.slice(0, 4);
    }
    var placeholder = 'e.g. ' + terms.join(', ') + '...';
    inputs.forEach(function(inp) { inp.setAttribute('placeholder', placeholder); });
  }

  function setupEmailSpecsHandler() {
    var emailBtns = document.querySelectorAll('.btn-specs-highlight, .sell-cta-subtext');
    if (!emailBtns.length) return;
    var emailAddress = 'purchasing@pandota.co.uk';
    emailBtns.forEach(function(btn) {
      if (btn.getAttribute('onclick')) return; // Avoid double-binding when inline handler is present
      if (btn.tagName === 'A' && btn.getAttribute('href') && btn.getAttribute('href').indexOf('mailto:') !== 0) return;
      btn.addEventListener('click', function(e) {
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(emailAddress).catch(function() {});
        }
        if (!btn.getAttribute('href')) e.preventDefault();
      });
    });
  }

  function initAll() {
    try { window.initCookieConsent(); } catch (e) {}

    // Dynamic footer year
    setText('currentYear', new Date().getFullYear());

    // Mobile menu (skip button listener if inline onclick already handles it)
    var mobileToggle = document.getElementById('mobileToggle');
    var navLinks = document.getElementById('navLinks');
    if (mobileToggle && navLinks) {
      if (!mobileToggle.getAttribute('onclick')) {
        mobileToggle.addEventListener('click', window.togglePandotaMobileMenu);
      }
      navLinks.querySelectorAll('a').forEach(function(link) {
        link.addEventListener('click', function() {
          navLinks.classList.remove('active');
          var icon = mobileToggle.querySelector('i');
          if (icon) icon.className = 'fa-solid fa-bars';
        });
      });
    }

    // Theme toggle (skip if inline onclick already binds it)
    var themeBtn = document.getElementById('themeToggleBtn');
    if (themeBtn && !themeBtn.getAttribute('onclick')) {
      themeBtn.addEventListener('click', window.togglePandotaTheme);
    }

    // Hero search form (skip if inline onsubmit already handles it)
    var searchForm = document.getElementById('ebaySearchForm');
    if (searchForm && !searchForm.getAttribute('onsubmit')) {
      searchForm.addEventListener('submit', window.handleHeroSearch);
    }

    // FAQ accordions if present
    var faqItems = document.querySelectorAll('.faq-item');
    faqItems.forEach(function(item) {
      var qBtn = item.querySelector('.faq-question');
      if (qBtn) {
        qBtn.addEventListener('click', function() {
          var isAct = item.classList.contains('active');
          faqItems.forEach(function(other) { other.classList.remove('active'); });
          if (!isAct) item.classList.add('active');
        });
      }
    });

    // Ensure inventory cards visible
    document.querySelectorAll('.inventory-card').forEach(function(card) {
      card.style.display = 'flex';
      card.style.opacity = '1';
      card.classList.add('is-visible');
    });

    setupInventoryPageControls();
    setupHeroStockCarousel();
    setupLiveSearchPlaceholder();
    setupEmailSpecsHandler();
    fetchEbayLiveStats();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initAll);
  } else {
    initAll();
  }
})();
