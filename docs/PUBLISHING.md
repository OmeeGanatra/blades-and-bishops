# Publishing & Monetization Plan — 3D Blades & Bishops (Premium, Paid Upfront, No Ads)

**Product:** Premium 3D animated chess game, Godot 4.3, shipping to Apple App Store and Google Play.
**Model:** Paid upfront, no ads, no IAP. Offline single-player + local play.
**Doc status:** Planning only. All fees/percentages below were current as of mid‑2026 — **verify against the official pages linked before you commit** (Apple and Google adjust terms periodically).

---

## 1. Accounts & Costs

| Item | Apple | Google |
|---|---|---|
| Program | Apple Developer Program | Google Play Developer / Play Console |
| Fee | **$99 USD / year** (recurring) | **$25 USD one-time** (never renewed) |
| Store cut (standard) | 30% | 30% |
| Store cut (small-business, <$1M/yr proceeds) | **15%** | **15%** on first $1M/yr |

Sources to verify:
- Apple Developer Program: https://developer.apple.com/programs/
- Apple Small Business Program: https://developer.apple.com/app-store/small-business-program/
- Google Play Console signup: https://support.google.com/googleplay/android-developer/answer/6112435
- Google Play Small Business (15%): https://support.google.com/googleplay/android-developer (search "service fee")

### Small Business / reduced-commission programs — DO THIS
Both stores offer a **15% commission tier** for developers under $1M/yr in proceeds. A new indie game will always qualify.
- **Apple:** You must **enroll** in the Small Business Program (it is not automatic). Enroll as soon as your Developer account is active. Enrollment window opens after account approval; do it before your first sale.
- **Google:** The 15%-on-first-$1M rate is applied per-account once you've completed the standard setup; verify it's active in Play Console → Financial reports before launch.
At our expected volume this **halves the store cut** vs. the 30% default — see §7.

### Legal / tax / banking a PAID app requires
Free apps can skip most of this; a **paid** app cannot receive payouts until it's all complete.

1. **Legal entity (recommended, not required).** You can enroll as an **individual/sole proprietor**, but for a paid product consider a single-member **LLC** (US) or equivalent — limits personal liability and cleans up tax/banking. Apple "Organization" enrollment requires a D-U-N-S number and takes longer; individual enrollment is faster and fine to launch under. You can migrate later.
2. **Paid Applications Agreement (Apple).** In App Store Connect → Agreements, Tax, and Banking, you must **accept the "Paid Apps" agreement** and it must show **Active**. Until then the app cannot be sold.
3. **Banking.** Add a bank account for payouts on both platforms. Apple pays via the account tied to your legal entity; Google pays via the Play Console payments profile.
4. **Tax forms.**
   - US: **W-9**. Apple also collects state/regional tax info; Apple and Google both handle **US sales tax / VAT / GST collection and remittance** on your behalf in most jurisdictions (they are the merchant of record in many regions) — but you still declare your income.
   - Non-US sellers: **W-8BEN / W-8BEN-E** to set treaty withholding, plus any local tax registration.
   - Apple requires tax forms **per region** you sell into (e.g., US, then others as prompted). Fill the US one at minimum; add others to unlock those storefronts' payouts.
5. **Payout thresholds.** Both stores hold payouts until a minimum balance is reached and pay ~monthly in arrears. Expect the first payout 30–45 days after first sales.

**Gotcha:** the single most common launch blocker for paid apps is the **Paid Apps agreement sitting in "Pending" because a tax form or bank field is incomplete.** Clear all of App Store Connect → *Agreements, Tax, and Banking* to green **before** you submit the build.

---

## 2. Godot 4.3 Mobile Export Reality

You're on macOS — the ideal setup, because **iOS export requires macOS + Xcode.** Windows/Linux cannot build iOS.

### One-time setup (do once, reuse forever)

**Both platforms**
- Install **export templates** for your exact Godot version: Editor → *Manage Export Templates* → Download (or point at the offline `.tpz`). Templates must match the engine build (4.3 stable).

**iOS**
1. Install **Xcode** from the Mac App Store + Command Line Tools (`xcode-select --install`).
2. Apple Developer account active; create an **App ID / Bundle Identifier** (e.g. `com.yourstudio.knightfall`) in the Developer portal.
3. Signing: create a **Distribution certificate** and **provisioning profile** (or let Xcode manage signing). You'll need your **Team ID**.
4. In Godot: add an **iOS export preset**, set bundle id, team id, app icons, launch screen, and required device capabilities. Godot produces an **Xcode project**; you archive & upload from Xcode (or via `xcodebuild` / Transporter) to App Store Connect.
5. Register the app in **App Store Connect** (name, bundle id, SKU) before uploading the first build.

**Android**
1. Install the **Android SDK + build tools + platform tools + JDK 17** (Android Studio is the easy path; or command-line SDK). Point Godot at the SDK path in Editor Settings.
2. Install the **Android build template** into the project (Project → Install Android Build Template) if you need custom Gradle/plugins.
3. Generate a **signed release keystore**:
   `keytool -genkey -v -keystore knightfall-release.keystore -alias knightfall -keyalg RSA -keysize 2048 -validity 10000`
   **Back this keystore + passwords up in a safe place.** Losing it means you can never update the app under the same listing (Play App Signing mitigates but don't rely on it).
4. In Godot: Android export preset → set package name, version code/name, target **AAB** (`.aab`, Play requires App Bundle, not APK), attach the release keystore for the release preset.
5. Set **`targetSdkVersion`** to whatever Google currently mandates for new submissions (Play raises the floor yearly — verify at submission time).

**Shared polish before either export**
- App icons at all required resolutions, splash/launch screen, correct **orientation lock** (chess board = likely portrait or sensor-landscape — pick one and lock it), and version bump discipline (Android `versionCode` must strictly increase every upload; iOS build number likewise).

---

## 3. Premium Pricing Strategy

We deliberately chose **paid-upfront, no ads, no IAP.** For a *niche nostalgia* title this is the right call: the audience is adults with disposable income and nostalgia, who resent ads and micro-transactions in a premium-feeling game. But it caps the funnel — every install is a purchase decision, so price and store presence do all the conversion work.

### Suggested launch pricing (USD anchor)
- **Anchor price: $4.99.** High enough to signal "crafted premium product," low enough to be an impulse buy for a nostalgia hit. Avoid $0.99 (signals shovelware, and after the store cut the per-unit economics are painful). Avoid $9.99+ unless the animation/content depth clearly justifies it — a chess game with premium animations *can* reach $6.99, but launch at $4.99 and raise later if reviews are strong.
- **Consider $2.99 as a floor** only if early wishlisting/soft-launch conversion is weak.

### Regional tiers
Use each store's **price tier / pricing template** system rather than raw currency conversion. Both stores auto-suggest local tiers from your USD base and handle VAT/tax-inclusive display. **Enable purchasing-power-adjusted pricing** for lower-income regions (India, Brazil, SE Asia, Turkey, LATAM) — a flat $4.99 there kills conversion. Rough targets:
- Tier-1 (US/CA/UK/EU/AU/JP): ~$4.99 equivalent.
- Tier-2 (E. Europe, LATAM mid): ~$2.49–$2.99 equivalent.
- Tier-3 (India, SE Asia, Turkey, Brazil low): ~$0.99–$1.49 equivalent.
Let the store's auto-tiering do the first pass, then hand-tune the big-population low-ARPU markets.

### Launch discount vs. anchor pricing
- **Set the anchor at $4.99 from day one, then run a time-boxed launch sale at ~40% off ($2.99) for the first 1–2 weeks.** Both stores show the strikethrough "was $4.99" — this **anchors** perceived value and creates urgency, which fuels the launch-week ranking spike that both algorithms reward.
- Do **not** launch permanently cheap and raise later — raising prices post-launch reads as a takeaway and annoys early reviewers. Launch at the anchor, discount *from* it.
- Repeat sales around seasonal peaks (holiday, back-to-school) and any press moment.

### Tradeoffs vs. the free+IAP model we rejected
| | Premium (chosen) | Free + IAP/ads (rejected) |
|---|---|---|
| Funnel | Narrow — install = purchase | Wide — millions can try free |
| Revenue/user | Higher, one-time | Lower avg, but whales + long tail |
| Fit for nostalgia niche | **Strong** — target audience pays for quality, hates ads | Weak — ads cheapen a "premium feel" product |
| Dev complexity | **Low** — no IAP/receipt/ad SDKs, no server | High — store billing, restore, ad mediation |
| Data/privacy burden | **Minimal** (see §6) | Heavy — ad SDKs = tracking, consent, GDPR/ATT |
| Update pressure | Lower — no live-ops treadmill | High — must feed the free funnel forever |
| Discoverability | **Harder** — no free installs to climb charts | Easier to top charts, harder to monetize |

Net: premium trades reach for margin, simplicity, and brand integrity — correct for a niche nostalgia craft product. The main risk we accept is **discoverability**, which §4 (ASO) must compensate for.

---

## 4. Store Presence / ASO

### Naming — nostalgia WITHOUT infringing (read §5 first)
Lean on the *feeling* of grand animated combat-chess, never the literal mark or Interplay's assets. Name structure: **[Original evocative name] + descriptor "3D Animated Chess" / "Battle Chess" as a generic descriptor only where legally safe.**

- **App name (30 chars, iOS):** e.g. `Knightfall: 3D Chess`
- **Subtitle (30 chars, iOS) / Short description (Android):** e.g. `Animated pieces do battle` — descriptive, keyword-rich, no trademark.
- Use the phrase "battle chess" only as a lowercase *descriptive* phrase in the long description if at all, and only after a trademark check (§5). Do **not** make it the product name.

### Keyword strategy
- **iOS** has a hidden 100-char keyword field — pack it: `chess,3d chess,animated chess,battle,strategy,board game,offline chess,chess ai,two player,medieval`. Don't repeat words already in the app name/subtitle (wasted characters). No spaces after commas.
- **Android** has no keyword field — Play indexes the **long description**. Naturally repeat target terms (chess, 3D, animated, offline, single player, 2-player, AI) 3–5× across readable copy. Don't keyword-stuff (Play penalizes it).
- Primary terms: *chess, 3D chess, animated chess, offline chess, chess AI, board game*. Long-tail/nostalgia: *medieval chess, chess with animations, battle chess, retro chess*.

### Screenshots + preview video
- **First 2 screenshots decide conversion** — most users never swipe past them. Lead with a dramatic **capture animation mid-strike** (the whole selling point), captioned "Watch your pieces fight."
- Screenshot set (5–8): (1) hero capture animation, (2) full 3D board beauty shot, (3) piece variety/detail, (4) "Play the AI — 4 difficulties," (5) "Pass-and-play with a friend," (6) checkmate finale.
- **Preview video (15–30s):** open on a capture animation in the first 2 seconds (autoplay, often muted — must read without sound), show board rotation, a couple of captures, a checkmate. Both stores support it; it lifts conversion meaningfully for visually-driven games.
- Localize at least the screenshot captions for top non-English markets.

### Icon direction
- A single **iconic 3D piece** (a knight or king) in dramatic lighting on a clean board-tile background reads best at thumbnail size. Avoid cramming the whole board — it turns to mush at 60px. High contrast, one hero silhouette, no text in the icon.

---

## 5. Trademark / IP Caution (READ FIRST)

**"Battle Chess" is a title strongly associated with Interplay's 1988 game and may be a protected/registered mark.** Even where a registration has lapsed, using it as your **product name** invites takedown requests, store rejection, and legal exposure — Apple and Google both remove apps on credible IP complaints, often first and ask questions later.

**Rules:**
1. **Do not name the product "Battle Chess."** Use it, if at all, only as a lowercase generic descriptor in body copy after a professional/USPTO+EUIPO search — and honestly, just avoid it.
2. **Do not copy Interplay's assets, piece designs, specific animations, sounds, or the exact art style.** Create original models, original capture choreography, original audio. "Inspired by the genre" is fine; "recreation of" is not.
3. Consider a quick **trademark clearance search** (USPTO TESS, EUIPO, and a common-law web search) on your chosen name before you spend on art and store setup. A ~$300 attorney search is cheap insurance versus a post-launch rebrand.

### Candidate original names (pick one, then clear it)
- **Knightfall** — moody, evocative, "knight" + "nightfall," clearly chess-adjacent.
- **Checkmate Arena** — combat framing, descriptive, low collision risk.
- **Gambit Royale** — "gambit" (chess term) + regal/battle tone.
- **WarBoard Chess** — plainly descriptive of animated battle-chess without the loaded mark.

Pair the chosen name with the safe descriptor **"3D Animated Chess"** in the subtitle for discoverability.

---

## 6. Launch Checklist

### Age rating
- Chess with stylized capture animations (non-gory) rates low. Complete both questionnaires honestly: **Apple age rating** (likely 9+ or 12+ depending on "cartoon/fantasy violence" answers) and **Google's IARC questionnaire** (likely PEGI 3–7 / ESRB E). Cartoon combat with no blood keeps it broadly rated.

### Privacy labels / Data Safety — **our advantage**
A **paid, offline, no-ads, no-IAP** chess game **collects little or no personal data** — call this out as a selling point.
- **Apple Privacy Nutrition Label:** you can very likely declare **"Data Not Collected."** True *only if* you add no analytics/crash SDK that phones home. If you add even a crash reporter, declare it accurately.
- **Google Data Safety form:** same — mostly "no data collected/shared," provided no SDK collects identifiers. Fill it truthfully; false declarations get apps pulled.
- **No ATT prompt needed** (Apple's App Tracking Transparency) because you don't track — one less friction point at first launch.
- Still ship a short **privacy policy URL** (Google requires one for the listing even if you collect nothing; state plainly "this app collects no personal data").
- **Design implication for the engine/UI agents:** keep it genuinely offline. Every network SDK you add erodes the "Data Not Collected" badge, which is a real marketing asset here.

### Review-guideline pitfalls to avoid
- **Apple 4.2 "minimum functionality":** a bare chess app can be rejected as "not enough." Our 3D animations, AI difficulties, and 2-player mode clear this — but make sure the first build feels complete, not a demo.
- **Metadata rejections:** don't put competitor/trademark terms ("Battle Chess", "Interplay") in ways that imply affiliation. Don't reference other platforms in screenshots.
- **iOS:** provide a working build with no placeholder content; broken links in metadata trigger rejection.
- **Android:** correct **target SDK level**, declared permissions must be minimal (an offline chess game should request essentially none — no location, no storage beyond app sandbox), and the Data Safety form must match actual behavior.
- **Paid app specifics:** ensure the Paid Apps agreement is Active (§1) or the app can't go on sale even after approval.

### Phased soft-launch plan
1. **TestFlight (iOS) / Internal + Closed testing (Android):** friends, chess communities, a handful of testers. Catch crashes, board-logic bugs, animation glitches. *(Note: Google now requires a minimum closed-testing cohort — commonly cited as ~12 testers for 14 days — for new personal developer accounts before production. Verify current rule; start recruiting testers early so this doesn't delay launch.)*
2. **Soft launch in 1–2 small English-speaking markets** (e.g., New Zealand, Canada, Ireland) at the anchor price. Measure store-page **conversion rate** and retention with the *real* paid funnel before the main market sees it. Iterate on screenshots/subtitle here — cheap to change, high leverage.
3. **Global launch** once conversion looks healthy: flip on all regions, run the launch-week discount (§3), and coordinate any press/nostalgia-community outreach (retro-gaming subreddits, chess forums) to concentrate installs into one window for the ranking boost.
4. **Post-launch:** respond to reviews, ship a polish update within ~2–4 weeks (algorithms favor freshness), then seasonal sales.

---

## 7. Revenue Sanity-Model

Assumptions: price **P**, **X** paid downloads/month, store keeps a cut, you keep the rest. Model both the **30% standard** and the **15% small-business** rate (you should be on 15% — §1). Ignores taxes (store handles VAT/sales tax as merchant of record in most regions) and regional price variance (US-anchor approximation).

**Per-unit net to you:**
- At $4.99, 30% cut → **$3.49/sale**
- At $4.99, 15% cut → **$4.24/sale**
- At $2.99 (launch sale), 15% cut → **$2.54/sale**

**Monthly net revenue (at $4.99, 15% small-business rate — your expected case):**

| Downloads/mo (X) | Gross ($4.99·X) | Net to you (15% cut) | Net (30% cut, for comparison) |
|---|---|---|---|
| 100 | $499 | **$424** | $349 |
| 500 | $2,495 | **$2,120** | $1,745 |
| 1,000 | $4,990 | **$4,241** | $3,493 |
| 5,000 | $24,950 | **$21,207** | $17,465 |
| 10,000 | $49,900 | **$42,415** | $34,930 |

**Reading it:**
- The **15% program is worth ~21% more net revenue** than the 30% default at every volume — enrolling is the single highest-ROI admin task (§1).
- Break-even on fixed costs is trivial: the **$99 Apple + $25 Google** is covered by ~**30 sales**. Everything above that (minus your art/audio production cost) is margin.
- A niche nostalgia premium title realistically lands in the **100–1,000 downloads/month** band without marketing, spiking higher during launch week and sales. Plan finances around the low end; treat the high rows as upside from a press/nostalgia moment.
- Discounting to $2.99 during launch cuts per-unit net ~40% but should more than make up for it in **volume + ranking**, which carries into full-price weeks afterward.

---

*Verify all fees, commission tiers, target-SDK levels, and testing-cohort requirements against the official Apple and Google pages at the time you actually submit — these terms change.*
