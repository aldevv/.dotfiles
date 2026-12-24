---
name: spain-car-deals
description: Find the best current used-car deals in Spain (default Madrid) for a hybrid or electric SUV within a budget (default max 22,000 EUR). Searches the ranked Spanish used-car sites, filters by fuel, body, price and km rules, compares cash prices against medians of comparable cars and new-car prices, and returns a ranked deal table with links. Triggers on "/spain-car-deals", "find me car deals in Spain", "search used cars Madrid", "check coches.net / flexicar / toyota ocasion for deals", "any good used hybrid SUV deals", "re-run the car search", "install/set up the daily car search on this machine". Use this over `investigate` for any Spanish used-car listing or deal hunt. Not for selling a car or for car advice outside Spain.
argument-hint: "[install | daily] [max-price EUR, default 22000] [province, default madrid] [model filter, optional e.g. rav4]"
---

# spain-car-deals

Live search of Spanish used-car sites for the best hybrid/EV SUV deal, scored against the market brief.

**Install** (`install` argument): run `scripts/install.sh` to set up the daily schedule on this machine (copies `references/systemd/` units, enables `spain-car-deals.timer`, turns on linger, warns if the personal-manage Gmail profile is missing). Then stop.

**Daily mode** (`daily` argument): run unattended by `scripts/daily.sh` (systemd timer `spain-car-deals.timer`, every morning; set up with `install`). Same steps, but never ask questions, and finish by writing the report files in Step 5; the script emails them. Run every subagent with `run_in_background: false` (all in one message so they still run in parallel): `claude -p` exits when the turn ends, so a run that waits on background agents never writes the report (happened 2026-12-01).

Cache: `scripts/cache.py` (state in `~/.cache/spain-car-deals/listings.json`, entries pruned after 30 days unseen) keeps every evaluated listing so a run only opens detail pages for listings that are new or whose card price/km changed.

## Buyer rules (non-negotiable unless the user overrides in the turn)

- Fuel: full hybrid (HEV), plug-in hybrid (PHEV) or electric (BEV). **Reject mild hybrids (MHEV, "48V", "microhibrido")**, portals tag them "hibrido".
- Body: SUV / crossover.
- Price: cash price ("al contado") at or below the max. Never rank by a financed price.
- Km: the buyer drives about 10k km a year and sells within 5 years, so judge km at sale (purchase km + 50k). Max at purchase: **Toyota/Lexus 130k** (sells under about 180k, where their hybrids still resell), **Honda 120k**, **every other brand 100k** (sells around 150k, where most brands' buyer pool shrinks). Toyota/Lexus/Honda over 100k need full official service history. Any brand: flag more than 20k km per year of age.
- Warranty left: for brands other than Toyota/Lexus, prefer cars whose factory warranty covers most of the 5 years (Kia 7 years / 150k km, Hyundai 5 years unlimited km, both transfer). With no factory warranty left, subtract about 1,500 EUR from the deal gap as a repair buffer.
- Brand: any brand that passes the fuel, body and km rules competes on equal terms; no brand gets a bonus or a tie-break. The fuel rule still applies, so Mazda only counts as a full hybrid or PHEV (CX-30 / CX-5 "e-Skyactiv" are MHEV, reject them).
- Goal: the biggest real discount, not a favourite model. Cheaper is better: a 12,000 EUR car with the same discount as a 19,000 EUR car ranks above it. There is no minimum price or year; the km rules and the "too cheap" flag in Step 4 are the floor.
- Example of a strong deal (a reference for what "good" looks like, not a target profile): Toyota C-HR 1.8 125H Active 2022, 64,693 km, 18,990 EUR cash, dealer, 1 owner, official service history.

## Step 1: Load the brief

Read `references/market-brief.md`: target models, "insanely good" price thresholds, ranked sites with URLs, checklist. Detail files `references/sites-detail.md` (fees, warranties, financing traps per site) and `references/resale-detail.md` (depreciation, liquidity) are read only when a question needs them.

The brief is dated. If it is older than about 6 months, or new-car prices / promos in it have expired, say so and refresh the thresholds with a quick web search (new-car prices on toyota.es promos, coches.net medians) before scoring.

## Step 2: Check current promotions

One web search for current promos (e.g. "black friday coches segunda mano <year>", "ofertas toyota ocasion <month year>", Clicars, Flexicar). Note deadlines and whether financing is required.

## Step 3: Search the sites

Use the URLs from the brief's "Where to search" table, substituting price and province from arguments (Spoticar, Das WeltAuto and other extra sites are in `references/sites-detail.md` section 1). If a model filter was given, search only that model. Order: coches.net (per target model), Toyota Ocasion, Autocasion, Autohero, Clicars, Flexicar/OcasionPlus, Spoticar/Das WeltAuto for non-Toyota, A Car For You, Wallapop last.

- Try WebFetch first. If it returns a block, captcha, or empty JavaScript shell, switch to the Playwright browser tools (snapshot, then read listing cards). If both fail, record the site as `NOT SEARCHED: <reason>`, never silently skip it. Clicars, AutoScout24 and Milanuncios blocked automated clients when the brief was written: try each once with the browser, then move on.
- Cover every brand, not just Toyota. Prefer each site's all-brands search (fuel + SUV body + price, sorted by price ascending). Brand-only sites (Toyota Ocasion, Kobe Motor, Lexus Seminuevos) add stock but never count as covering the market. On per-model sites like coches.net, spend the request budget breadth first: page 1 of every target model in the brief, all brands, before page 2 of any model (on 2026-12-15 the run read C-HR pages 1 to 5 and never reached Kia, Hyundai, Renault or Nissan).
- Fan out with parallel subagents when searching more than 3 sites; give each the buyer rules above and the thresholds table, and ask for rows: model, version, year, km, cash price, financed price if shown, seller, location, warranty, URL, photo URL (the listing's main image, from the card or detail page).
- For each listing capture the cash price. If only a financed price is shown (Flexicar, OcasionPlus, many dealer ads), mark it and estimate cash (Flexicar about +2,300 EUR, OcasionPlus about +10%, Clicars about +10%) until confirmed.

Site access notes (learned on the first run, 2026-11):
- JSON sources found 2026-12-21 (faster than the browser):
  - Coches.net: plain curl with a Chrome UA returns the page's results as JSON in `window.__staticRouterHydrationData` (`loaderData[...].initialResults.items`, 35 cards with cash `price`, `financedPrice`, km, year, seller, warranty, photo); WebFetch sees only about 7 cards. The IP block came after 5 requests 22 to 38 s apart and lasted over an hour, so space requests 90 to 120 s and do coches.net first.
  - Wallapop: web UI is CloudFront-blocked; use `https://api.wallapop.com/api/v3/search?category_id=100&latitude=40.4168&longitude=-3.7038&distance_in_km=50&max_sale_price=22000&body_type=4X4&engine=electric-hybrid,hybride,hybride_plugin` (next page: `?next_page=<meta.next_page>`). `distance=` only filters page 1. Km, description and "Precio al contado" are in `/api/v3/items/<id>`, seller type in `/api/v3/users/<id>`.
  - Flexicar: `https://services.flexicar.es/api/v1/vehicles?page=N&size=24&fuels=<hibrido-no-enchufable|hibrido-enchufable|electrico>&bodyTypes=suv-4x4&priceTo=22000`, each car has a real `cashPrice` (the cash/financed gap varies 2,000 to 3,000, so don't estimate).
  - OcasionPlus: parse the vehicle data embedded in `/coches-segunda-mano/<hibrido|hibrido-enchufable|electrico>?bodywork=TODOTERRENO&page=N`. Cash is `price.withoutFinancing`; `price.cash` is the old struck-through price. Mild hybrids are `motorType: HIBRIDO_SUAVE`. Add 350 transfer/prep.
  - Autohero: POST `https://www.autohero.com/v1/retail-customer-gateway/graphql/searchAdV9AdsV2` with headers `rq-sender-app: web`, `rq-sender: search-0.0.847` (the `page=` URL param does nothing). Its "Hybrid" filter is mostly mild hybrids.
  - Toyota Ocasion and Lexus (lexusauto.es/lexus-seminuevos): POST `https://usc-webcomponents.toyota-europe.com/v1/api/usedcars/results/es/es?brand=toyota|lexus` with `sortOrder:"cashAsc"`. The price is financed: Kobe Motor's cash runs about 1,000 above it.
  - Kobe Motor: WooCommerce Store API `kobemotor.es/wp-json/wc/store/v1/products?per_page=100&page=N`.
  - Seller names to drop as non-retail/damaged: AutoAccidentados, Damaged Cars, Siniestros, "Peritaciones ... a profesionales". Flag "Subastacar".
- Autocasion: plain `curl` works when WebFetch fails; sort by cash price with `?direction=asc&sort=price`.
- Coches.net: bot-blocks after about 5 quick requests; space requests out and prefer WebFetch for page 1 per model.
- Wallapop: the web UI geolocates by IP; Flexicar cross-posts list the wrong town, read the dealer location from the ad text.
- Toyota Ocasion: listings load via JavaScript; read the page's results data in the browser. One price shown; it may be the financed one.
- Clicars: Cloudflare 403 for curl and headless browsers. Black Days prices need 84+ month financing; cash is about 2,000 more plus 490 fees.
- A Car For You: the page is a JavaScript app, but the whole stock comes from one POST: `curl -s -X POST https://acarforyou.es/api/api/buscador_vehiculos --data-urlencode 'json={"busqueda":"2","marca":"","modelo":"","carroceria":"","puerta":"","km":"0","fecha":0,"combustible":"","cambio":"","potencia":"0","precio":30000,"orden":"","direccion":""}'`. Fields: `VehMake`, `VehModelShortName`, `VehModelYear`, `VehMileage`, `VehPublicPriceInclVAT`, `VehEnergy`, `VehDistintivoAmbiental`, `VehState`, `permalink`. Listing URL: `https://acarforyou.es/ficha/<permalink>`. Its "Híbrido" includes mild hybrids (e.g. 2019 Tucson 48V); check the version.
- AutoScout24.es and Milanuncios geo-block non-Spanish IPs (checked 2026-11-26 from a Colombian IP with a real Chrome and a reader proxy: AutoScout24 serves a fake "page no longer exists" on every URL, Milanuncios a captcha). Check `curl -s ipinfo.io/country`: unless it prints `ES`, mark both `NOT SEARCHED: non-Spanish IP` and skip them. AutoScout24.es now belongs to Sumauto (same owner as Autocasion), so stock likely overlaps with Autocasion (not verified).
- Spoticar: page is 403 to curl; its JSON API works with browser-style headers: `https://www.spoticar.es/api/vehicleoffers/paginate/search?page=N&filters[0][energy]=híbrido&filters[1][category]=suv`.
- Das WeltAuto: fuel URLs don't filter and WebFetch is 403; curl `https://www.dasweltauto.es/esp/get-anuncios?condicion[provincia]=M&por_pagina=100&pagina=N` and filter locally. Listed price is cash. No Toyota/Lexus/Honda/Kia/Hyundai stock near Madrid when checked.
- Coches.net slugs: `/honda/hr-v/`, `/lexus/ux/` (no `/hibrido/`), `/kia/sportage/hibrido/` (includes MHEV, filter by version), `/toyota/yaris_cross/`, `/toyota/corolla_cross/` (underscore: a wrong slug silently shows all Toyota hybrids). Page N: `&pg=N`. The big card price is cash; cards marked "Contado" show the lower financed price next to it. `MaxPrice` filters on the financed price, so read the cash price per listing.
- Listing-card prices sometimes differ from the detail page: always use the detail page.
- Each parallel subagent needs its own browser. Other sessions share the Playwright MCP profiles (Edge uses `mcp-edge-epam`), so work in a new tab and close only that tab; never call `browser_close` / `browser.close()`. For sites that block headless browsers, start a separate real Chrome on its own hidden display `:100` (never `:99`, the ollama-login display: one VNC viewer per display, sharing one makes the window flip between sessions). If `:100` isn't running: `setsid nohup Xvfb :100 -screen 0 1400x1000x24 &`, `setsid nohup x11vnc -display :100 -localhost -nopw -forever -shared -quiet -rfbport 6000 &`, `DISPLAY=:0 setsid nohup xtigervncviewer -SecurityTypes None localhost::6000 &`. Then: `DISPLAY=:100 setsid nohup /opt/google/chrome/chrome --user-data-dir=$HOME/.cache/ms-playwright/ollama-login-car-sites --remote-debugging-port=9401 --no-first-run about:blank &`, then drive it with `CDP_PORT=9401 node ~/.claude/skills/ollama-login/scripts/pw.js`. Never use port 9400 (the ollama-login browser other sessions use).

## Step 3b: Skip what was already evaluated

After collecting listing cards (url, price as shown on the card, km, year) and before opening any detail page:

```bash
python3 -I ~/.claude/skills/spain-car-deals/scripts/cache.py check cards.jsonl > tagged.jsonl
```

- `unchanged`: reuse the cached fields (cash price, warranty, verdict); do NOT open the detail page. A matching km + year on a different URL counts as the same car cross-posted on another site.
- `price_drop` / `price_up`: re-open the detail page and show the old and new price; a drop on a good car is news.
- `new`: open and evaluate normally.

Then list cars from earlier reports that are no longer listed: `python3 -I ~/.claude/skills/spain-car-deals/scripts/cache.py gone cards.jsonl`.

After scoring, save every evaluated listing (one JSON object per line with at least `url`, `price` as on the card, `km`, plus `cash`, `model`, `year`, `seller`, `warranty`, `verdict`; add `"reported": true` on every row that goes into the report, so a later run can flag it as gone):

```bash
python3 -I ~/.claude/skills/spain-car-deals/scripts/cache.py save evaluated.jsonl
```

Keep the jsonl files in a temp dir, not in the skill folder.

## Step 4: Score

For each surviving listing:
- **Deal gap** = `market_median` minus cash price. Get it with `python3 -I ~/.claude/skills/spain-car-deals/scripts/cache.py market evaluated.jsonl` (median cash of the same model, year within 1, km within 25k, today's rows plus the cache). Never use a model-wide median: on 2026-12-15 a 2019 C-HR with 125k km was reported "4,326 under median 19,490" against all C-HRs, which are mostly newer, lower-km cars. When `market_median` is null (under 5 comparable cars), write "thin data" in `vs market` and claim no gap. The brief's "insanely good" thresholds apply only inside their own target year/km band (Madrid figures); below threshold there = top tier.
- **Too cheap is a flag, not a deal.** Cash more than 25% under `market_median`: write "SUSPICIOUSLY CHEAP: rule out scam, accident damage or odometer rollback first" in `Why / flags` and never rank it in the top 3, whatever the gap.
- **Private sellers**: comparable cars are mostly dealer prices with warranty. Before comparing, add the ITP to the private price and knock about 10% off the median for no warranty; only the gap left after that counts.
- **Warranty column on private sales**: a private seller gives no warranty. Months shown on the ad for a Toyota/Lexus are Toyota Relax, valid only with official servicing; write "Relax if serviced (unverified)", not the months.
- Add known fees (transfer/prep, delivery) to the price before comparing. A car outside the search province needs its transfer or delivery cost added (Flexicar and OcasionPlus list national stock); drop Canary Islands, Ceuta and Melilla cars, they are priced under a different tax (IGIC/IPSI) and cost extra to bring to the mainland.
- For 2024+ cars, compare against the new-car cash price; if the used price is within about 2,000 EUR of new, mark "buy new instead".
- Penalise: no warranty, private sale (add 4% ITP for Madrid; other regions have their own ITP rate, look it up), missing official service history, ex-rental with high km/year, any red flag from the brief's checklist.
- **Rank** by deal gap as a percent of `market_median`, after the fees and private-sale adjustments above; on a tie the lower total cost wins. Resale value is already inside the comparable median, so no brand weighting. Slow-to-sell cars (EVs, Chinese brands, rare models) get a "slower to resell" note in `Why / flags`, not a lower rank.

## Step 5: Report

Lead with the verdict line: how many sites searched, which were NOT SEARCHED and why, and the single best deal.

Then two tables, best first in each. `Seen` is `times_shown` from `cache.py check` (number of reports the car has been in, counting today):

1. **Fresh deals**: cars with `Seen` 1 or 2.
2. **Still around**: cars with `Seen` 3 or more, so the first table stays fresh. Skip the table when empty.

| # | Photo | Model / version | Year | Km | Cash price | vs market | Seller / site | Warranty | Seen | Why / flags | Link |

Start each row with the status emoji from `cache.py` (the user asked for emojis here): 🆕 new, 📉 price drop (old -> new), 📈 price up, 👀 same as before, ❌ gone (from `cache.py gone`, listed at the end). The verdict line counts each (e.g. "🆕 2, 📉 1, 👀 5, ❌ 1"). Then, for the top 3, the next actions from the brief's checklist (ask cash price in writing, DGT report by plate, service history printout, hybrid check). Keep it short. No em-dashes, no emojis.

The full report is a PDF with a photo per car (`$(date +%F)` for the date):
- Write `~/.cache/spain-car-deals/report-<date>.html`: verdict line, both tables as simple HTML tables, clickable links, the photo as `<img src="<photo URL>" width="160">` in the Photo cell (leave it empty when no photo was found). Use print-friendly CSS (A4 landscape `@page`, small font, no page break inside a row).
- Render it: `~/.claude/skills/spain-car-deals/scripts/report-pdf.sh ~/.cache/spain-car-deals/report-<date>.html` writes `report-<date>.pdf` next to it. Outside daily mode, open the PDF with `xdg-open`.

In daily mode, also write `~/.cache/spain-car-deals/report-<date>.txt` for the mail body: the verdict line plus the top 5 fresh deals as one short line each with the link. Plain text, under about 2,000 characters (the mailer types it into Gmail). If nothing is new or changed and no cached deal is still listed, the txt says so in one line. The mailer attaches the PDF.

Never contact sellers, submit forms, reserve cars, or start financing applications. Read-only browsing only.
