# SB Style Beyond — Developer Handover

Clothing e-commerce for Bangladesh. UI language: **Bengali**. Three parts:

| Part | Tech | Where |
|---|---|---|
| Customer app (Android) + web shop | Flutter (Material 3) | `lib/` |
| Admin panel (orders, products, resellers, settings) | Single static HTML + Firebase JS SDK 10.12.2 (compat) | `admin/index.html`, `admin/config.js` |
| Backend | Firebase project `sb-style-beyond` (Spark plan): Firestore + Email/Password Auth | Firebase console |

Live URLs: shop `https://shafin132.github.io/sb-style-beyond/`, admin `.../admin/`.

## Build and deploy (no local setup needed)
- `.github/workflows/build-apk.yml`: on push to `main` runs `flutter create --platforms=android`, builds a release APK and publishes it to the GitHub release tag `latest`, named `SB Style Beyond v<run_number>`. The release body comes from `whatsnew.txt`.
- `.github/workflows/deploy-site.yml`: builds Flutter web (`--base-href /sb-style-beyond/`), copies `admin/` to `build/web/admin`, adds SEO files, deploys to GitHub Pages.
- No `android/` or `web/` folders are committed: they are generated in CI.
- **In-app update prompt:** the app reads the `latest` release name, compares its number with `--dart-define=BUILD_NUMBER`, and shows `whatsnew.txt`. See `checkUpdate()` in `lib/main.dart`.

### APK signing (important)
CI signs with a permanent keystore from GitHub Secrets `KS_BASE64` (base64 of the .jks) and `KS_PASSWORD` (alias `sbkey`). The workflow writes a Gradle init script that overrides the release signing config. **If the key is lost, existing users must uninstall and reinstall** to get updates. Secrets cannot be read back from GitHub, so the owner keeps the backup. Without the secrets, builds fall back to a random debug key.

## App code map (`lib/`)
- `api.dart`: Firestore **REST** client (no FlutterFire, no google-services.json). Products list uses a field mask that excludes `images`; images are fetched per product page.
- `auth.dart`: Identity Toolkit REST (signUp, signInWithPassword, token refresh, reset email). Tokens persisted with `shared_preferences`. **Phone accounts** use a synthetic email `01XXXXXXXXX@phone.sbstyle.app` (no SMS OTP, so password reset for phone accounts is manual).
- `firebase_config.dart`: API key and project id.
- `main.dart` (large, sections marked by `// ----------` comments): models and `Store`, `Cart`, Home, `ProductPage`, Cart, Checkout, Profile, Auth, My Orders, Wishlist, Saved address, Notifications, Support, and the **Reseller** module (`ResellerPage`, `ResellerApply`, `ResellerProducts`, `ResellerOrders`, `ResellerProductPage`). Bottom tabs: Home, Cart, Reseller, Profile (`Shell`).

## Firestore data model
- `products/{id}`: name, cat, price, emoji, bg, desc, `image` (first), `images[]` (≤10 base64 data-URLs, ~520px JPEG), `stock{size:int}`, `colors["name|#hex"]`, active, createdAt.
- `wholesale/{productId}`: `price` (readable only by admin or approved resellers).
- `orders/{id}`: customer{name,phone,address,area}, items, subtotal, discount, delivery, total, coupon, payment, status (`নতুন`, ...), createdAt, optional trxId, payPhone, uid; reseller orders also have reseller{uid,name,phone}, profit, wholesaleTotal; admin sets `stockCut`, `profitPaid`.
- `resellers/{uid}`: application and status (`pending`/`approved`/`rejected`).
- `coupons/{code}`, and `settings/{banner|payment|delivery|support|reseller}`.
- Stock is decremented by the admin panel (batch `increment`) when an order leaves `নতুন`, and restored on `বাতিল`.

## Security rules
Admin = Firebase user with email `mdshafiulislamshafin2@gmail.com` (`isAdmin()`). The **live rules are in the Firebase console** (Firestore, then Rules). Files `firestore-paste*.txt` are the incremental snippets that were pasted there. `firestore.rules` may be older than the live rules, so check the console first. Rules for `orders` are additive (several `match /orders/{id}` blocks are OR-ed).

## Known limitations / ideas
- No background push notifications: the admin panel alerts only while open (sound and title badge). Options: Telegram bot, or FCM on the Blaze plan.
- Payments are manual bKash/Nagad with TrxID checked by the admin; a real gateway needs a merchant account.
- Images are stored in Firestore as base64 (1 MiB document limit). Moving to Firebase Storage or another host would be cleaner.
- Not built yet: product search filters, reviews, design/logo refresh, Play Store release (needs a $25 developer account and an AAB build).
- Google Search Console verification meta tag not yet added.
- Custom domain not bought.

## Never commit
Passwords, the keystore, service-account keys. The Firebase web API key in `firebase_config.dart` is public by design; access is controlled by the security rules.
