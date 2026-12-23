# Play Console answers for SnapSpec 1.0.4+7 (updated 24 Dec 2026)

These are the answers the forms need, based on what the app actually does (code
on `main` after pre-production audit fixes). The developer submits every form and
is responsible for the declarations; check each answer before submitting.

Package: `com.suvraneel.snapspec` · Version **1.0.4 (7)** · minSdk 24, targetSdk 36.

## App content

| Form | Answer | Why |
|---|---|---|
| Privacy policy | https://psuvraneel-cyber.github.io/snapspec/privacy.html | Updated in `website/snapspec/privacy.html` & `terms.html` (24 Dec 2026: all 6 AdMob formats incl. collapsible/native/app open/rewarded interstitial, optional +1 ad-free use bonus videos, Pro, Play In-App Updates, temp cache). |
| App access | All functionality is available without special access (no login). | No accounts; Pro is a purchase, the free tier covers every tool (premium tools via one rewarded ad). |
| Ads | Yes, the app contains ads. | Google AdMob (banner, interstitial, rewarded) in the free version. |
| Content rating (IARC) | Category: Utility, Productivity, Communication, or Other. Violence, sexuality, language, controlled substances, gambling: all **No**. User interaction / sharing: users can't talk to each other; no user-generated content shared in the app. Shares location: **No**. Digital purchases: **Yes** (subscription). Expected result: Everyone / PEGI 3 / IARC 3+. | Document tools only. |
| Target audience and content | 18 and over (as decided in HANDOFF). Not designed for children. | Avoids Families policy; AdMob ads are personalised where allowed. |
| News app | No. | |
| Government apps | No. The app is not affiliated with any government; the listing and the app show the non-affiliation disclaimer. | Exam/portal presets only describe public requirements. |
| Financial features | None. | |
| Health | None. | |
| Data deletion | No account is created; the developer collects no user data on a server. Users delete their files from the Vault or uninstall. | |

## Data safety

Collected or shared **by the app or its SDKs** (Google Mobile Ads SDK in the free
version; Google Play Billing; Google Play In-App Updates `2.1.0`; RevenueCat for
purchases; Google ML Kit on-device):

| Data type | Collected | Shared | Purpose | Optional? | Source |
|---|---|---|---|---|---|
| Device or other IDs (advertising ID, app set ID) | Yes | Yes (Google, for ads) | Advertising or marketing, Analytics, Fraud prevention, security and compliance | Required in the free version (users can reset/delete the ad ID; Pro never starts the ads SDK) | Google Mobile Ads SDK disclosure |
| Approximate location (from IP address) | Yes | Yes (Google) | Advertising, Analytics, Fraud prevention | Required (free version) | Google Mobile Ads SDK disclosure |
| App activity → App interactions (ad views/taps, app launches) | Yes | Yes (Google) | Advertising, Analytics, Fraud prevention | Required (free version) | Google Mobile Ads SDK disclosure |
| App info and performance → Crash logs, Diagnostics | Yes | Yes (Google for Ads/diagnostics; ML Kit diagnostics are **not** shared with third parties) | Analytics, Fraud prevention, Diagnostics | Required | Google Mobile Ads SDK disclosure; **Google ML Kit Data Safety docs** (collects device manufacturer/model/OS/ML accelerators, package name/app version, and per-installation IDs on thin features for diagnostics & usage analytics; HTTPS encrypted, not shared with third parties). |
| Financial info → Purchase history | Yes | No (RevenueCat is a service provider processing it for SnapSpec, not ad/marketing sharing) | App functionality (unlocking SnapSpec Pro), Analytics (sales totals) | Required if buying/restoring Pro | Google Play Billing (`9.1.0`); **RevenueCat Google Play Data Safety guide** (Collected, NOT ephemeral, Required for purchases, App functionality, HTTPS encrypted). |
| Device or other IDs → RevenueCat anonymous app user ID (`$RCAnonymousID`) | Yes | No | App functionality (linking purchases to this install) | Required (created when RevenueCat configures; SnapSpec never calls `logIn()` with PII or sets Customer Attributes) | **RevenueCat Google Play Data Safety guide** (Personal Info left unchecked because only `$RCAnonymousID` is used). |
| App info and performance → App version / update availability check | Yes | No | App functionality (checking Google Play for newer releases) | Required | Google Play In-App Update library (`com.google.android.play:app-update:2.1.0`; communicates directly with Google Play over HTTPS; no user documents sent). |

**Not collected:** photos, documents, files, names, email, contacts, precise
location, messages. Files are processed on the phone and never leave it
(verified: 0 network imports/calls in `lib/core/pdf/`, `lib/core/photo/`, `lib/core/utils/`, `lib/core/security/`).

- Is all user data encrypted in transit? **Yes** (Google Mobile Ads, ML Kit, Play Billing, Play In-App Updates, and RevenueCat all use HTTPS/TLS).
- Do you provide a way for users to request that their data be deleted? **Yes** — email `psuvraneel@gmail.com` with the Google Play `GPA.` order number (for RevenueCat anonymous purchase record deletion via RevenueCat dashboard/REST API); Vault files are deleted in-app or by uninstalling; advertising ID can be reset/deleted in Android Settings.
- Ephemeral processing: files are processed on the device only; nothing is sent. RevenueCat purchase history is **not** ephemeral (stored to maintain active subscriptions).

## Monetisation setup (needed before Pro can be bought)

Subscription product id **`snapspec_pro`** (must match the app):

| Base plan id | Type | Billing period | Price (suggested) |
|---|---|---|---|
| `monthly` | Auto-renewing | 1 month | US $2.99; India ₹99 (set by hand) |
| `yearly` | Auto-renewing | 1 year | US $19.99 (44% off 12 × monthly); India ₹699 (41% off, set by hand) |

On the `yearly` base plan add an **offer**: id e.g. `yearly-trial`, eligibility
"New customer acquisition — never had this subscription", one phase **Free
trial, 7 days**. Google Play only shows it to people who haven't had a trial;
everyone else sees the plain yearly price (the app handles both). The app
reads the prices, the trial length and the trial end date from Google Play, so
nothing in the app needs changing when prices or the trial change.

Keep the base plan ids exactly `monthly` and `yearly`. When RevenueCat is
added, its offering decides which plan is highlighted, so that and the prices
can be changed from the dashboard without an app update.

Benefits to list: No ads · Every premium tool · No monthly limit · Works offline.
Add licence testers (Settings → License testing) before testing purchases on an
internal-testing build.

## Store listing

Text: `store_assets/play_listing.md` (app name, short and full description,
what's new — all updated for Pro and the 3 free uses). Category: Productivity
(or Tools). Contact email: the one in the listing.

Graphics: `store_assets/screenshots/` should be retaken to show the current Home,
Tools (with Premium tags) and the Pro screen.

## Testing tracks

A new personal developer account must run a closed test with at least 12
testers for 14 days before production access. Testers' email addresses are
needed; SnapSpec can't supply them.
