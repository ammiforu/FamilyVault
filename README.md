# FamilyVault OS 🛡️

An all-in-one, **local-first Family Life & Wealth Operating System** for **Android**, **iOS**, and **Web/Desktop**. Manage your family's net worth, bank accounts, real estate with interactive map pinning, vehicle maintenance, life insurance/LIC & claims, receipts & warranties, vital documents, recurring bills, and Google Sheets sync—all encrypted on your device with **zero mock data, zero third-party tracking, and zero hardcoded API keys**.

---

## 📸 App Screenshots & Design

| Lock & PIN Setup | Home Command Center | Quick Add Launcher |
| :---: | :---: | :---: |
| <img src="docs/screenshots/01_lock_screen.png" width="240"/> | <img src="docs/screenshots/02_home_dashboard.png" width="240"/> | <img src="docs/screenshots/08_quick_add_sheet.png" width="240"/> |

| Vault & Vital Docs | Family Wealth & Net Worth | Vehicles & Maintenance |
| :---: | :---: | :---: |
| <img src="docs/screenshots/03_vault_screen.png" width="240"/> | <img src="docs/screenshots/04_wealth_screen.png" width="240"/> | <img src="docs/screenshots/05_vehicles_screen.png" width="240"/> |

| Properties & Interactive Map | More Tools Hub | Desktop / Web Responsive |
| :---: | :---: | :---: |
| <img src="docs/screenshots/06_map_properties.png" width="240"/> | <img src="docs/screenshots/07_more_hub.png" width="240"/> | <img src="docs/screenshots/09_desktop_dashboard.png" width="320"/> |

---

## ✨ Core Features

### 1. 💰 Family Wealth & Net Worth Dashboard
- **Net Worth & Asset Allocation**: Live Assets vs. Debts breakdown across Checking, High-Yield Savings, 401(k)/IRA, Stocks, Credit Cards, Real Estate Equity, and Vehicles.
- **2-Tap Bank Entry**: 1-tap popular bank chips (Chase, BofA, Wells Fargo, Fidelity, Vanguard, HDFC, ICICI, SBI, etc.) + multi-currency support (`USD`, `EUR`, `GBP`, `INR`, `CAD`, `AUD`) with live FX rate sync.

### 2. 🏡 Real Estate, Land & Interactive Map Pinning
- **Live Address Autocomplete**: Instant residential address lookup powered by ArcGIS World Geocoder, Komoot Photon & OpenStreetMap.
- **Interactive In-App Map**: View all pinned properties on OpenStreetMap, tap anywhere to drop a pin & reverse-geocode, auto-detect building footprint **Sq Ft** via Overpass, and launch 1-tap Zillow lookup or turn-by-turn navigation.
- **Live Home Valuations (RentCast AVM)**: Optional RentCast API key (stored locally in your encrypted vault) to auto-fetch and sync live property market values.

### 3. 🛡️ Life Insurance, LIC, Agent & Claims Hub
- Track **Life Insurance / LIC**, Health, Auto, and Home policies with Policy #, Coverage (Sum Assured), Premium cycle, **Nominee / Beneficiary**, and **Agent Details** (1-tap call).
- Attach **Policy/LIC Bond** and **Claim Document** photos and track Claim Reference # and Status (`Active Policy`, `Claim Filed`, `Under Review`, `Settled`).

### 4. 🚗 Vehicle Fleet, VIN Decoder & Live Market Pricing
- **Free NHTSA VIN Decoder**: Paste a 17-character VIN to auto-fill Year, Make, and Model, or pick from live Make/Year model suggestions.
- **Live MarketCheck Pricing + Offline Estimator**: Optional MarketCheck API key for live VIN + mileage market pricing, with a local depreciation estimator fallback when offline/keyless. Tracks Oil Change mileage, Registration expiry alerts, Insurance, and Service Logs.

### 5. 🧾 Receipts & Warranties + 🩺 Health + 🔄 Bills + 🛠️ Home Care + ⏳ Expiry Timeline
- **Receipts & Warranties**: Scan/attach receipt photos, track serial numbers, and view warranty expiration countdowns.
- **Recurring Bills & Subscriptions**: Monthly burn rate, annual total, due day, and Auto-Pay status.
- **Family Health & Vaccines**: Blood groups, allergy alerts, medications, immunizations, and doctor contacts.
- **Home Care Schedule**: HVAC filters, smoke detector batteries, and seasonal maintenance with 1-tap "Done" reset.
- **Unified Expiry Timeline**: All upcoming renewals & expiries across the family sorted soonest-first.
- **Google Sheets Integration**: Interactive Spreadsheet Grid View + direct Google Sheets URL fetch + smart CSV import/export.

---

## 🔒 Privacy, Security & Architecture

- **100% Local-First & Genuine Data**: Starts with a clean, empty vault (no pre-loaded sample/mock data). All family records and optional API keys are encrypted locally with **AES-256-GCM**. A random vault key is protected by your passphrase through **Argon2id** (19 MiB, 2 passes), and repeated wrong passphrases trigger an escalating lockout (30 s doubling up to 1 hour after 5 misses). Vaults from older versions that used a 4–6 digit PIN are upgraded on first unlock.
- **Responsive Light & Dark UI**: Adaptive sidebar navigation & 2-column dashboard on desktop/web browsers (`>= 840px`), and bottom navigation on mobile, in both **Matte Obsidian Dark** and **Warm Ivory Light** themes.
- **Zero Hardcoded Secrets**: Core external integrations use public, keyless APIs (with optional user-supplied keys in Settings for live valuations):
  - *Address Geocoding*: ArcGIS World Geocoder / Komoot Photon / OpenStreetMap Nominatim
  - *Map Tiles & Building Sq Ft*: OpenStreetMap & Overpass API
  - *VIN & Vehicle Models*: US Gov NHTSA vPIC API (`vpic.nhtsa.dot.gov`)
  - *Live Currency FX*: Open Exchange Rates (`open.er-api.com`)
  - *Live Home & Vehicle Valuations (Optional)*: RentCast AVM (`api.rentcast.io`) & MarketCheck (`api.marketcheck.com`) using your own locally-encrypted API keys
- **Your Own Cloud Backup**: Export an AES-256-GCM encrypted `.fvbackup` file (all records plus attached document and receipt photos), protected by a backup password, and keep it in your Google Drive, iCloud, or local storage. Restore it on any device with just that password.
- **Your Own Google Drive**: Connect Google Drive to keep encrypted backups and the dead man's switch in your own Drive, with no server. See [docs/GOOGLE_DRIVE.md](docs/GOOGLE_DRIVE.md).

---

## 📱 Build & Install

### Android (APK)
```bash
flutter pub get
flutter build apk --release
```
Output: `build/app/outputs/flutter-apk/app-release.apk`

### iPhone / iOS
- **Cloud CI (No Mac required)**: Trigger `.github/workflows/build-all.yml` in GitHub Actions to build `FamilyVault-iOS.ipa` on macOS runners.
- **Mac with Xcode**:
  ```bash
  cd ios && pod install && cd ..
  flutter build ipa --no-codesign
  ```

### Web Live Preview (Local & LAN Network)
```bash
flutter run -d web-server --web-hostname=0.0.0.0 --web-port=8080
```
Or build for static hosting:
```bash
flutter build web --release
cd build/web && python3 -m http.server 8080
```
