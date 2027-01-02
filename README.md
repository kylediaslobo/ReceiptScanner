# Receipt Scanner

A personal Android app for phones and tablets that fills in the monthly Entertainment & Expense Claims form. You photograph a receipt in the app and it reads the date and amount. You add the nature of expense and the company (earlier values are one tap away), check the names, and tap the green **Save** button. Once a month you export that month's receipts to the claim form in Excel, then choose whether to delete or keep them.

**Install:** open this link on your Android phone, download the APK, and allow your browser to install apps when asked:
https://github.com/kylediaslobo/ReceiptScanner/releases/latest/download/ReceiptScanner.apk

## How it fits together

| Part | What it uses | Cost |
|---|---|---|
| App | Kotlin, Jetpack Compose, CameraX (in-app camera). On wide screens, the list and a receipt show side by side. | Free |
| Account, data, photos | Supabase free tier: email login, Postgres with row-level security, a private storage bucket | Free |
| Reading receipts | The `extract-receipt` Edge Function sends the photo to Claude Haiku 5.5 and gets back JSON in a fixed shape | About $0.001–0.002 per scan |
| Photo cleanup | Every night, pg_cron runs the `cleanup-images` Edge Function. It keeps your 15 newest photos that are under 14 days old and deletes the rest. | Free |
| Excel export | The claim form as an .xlsx, built on the phone for one month and shared through Android's share sheet | Free |
| APK builds | GitHub Actions builds every push. A `v*` tag publishes a GitHub Release. | Free (public repo) |

Lost a scan? Open **⋮ → Recent photos** and tap a photo to read it again. Your name for the form is under **⋮ → Your name**.

## One-time setup

### 1. Supabase project
1. Create a free project at supabase.com. You choose its database password; keep it somewhere safe.
2. From the repo root, run the setup script with the project's ref, the 20 letters in its dashboard address (`https://supabase.com/dashboard/project/<project ref>`):

```bash
bash scripts/setup-supabase.sh YOUR-PROJECT-REF
```

The script signs the Supabase CLI in through your browser, creates the tables, the photo bucket and the nightly clean-up jobs, pushes the settings in `supabase/config.toml`, deploys the `cleanup-images` and `delete-account` functions, and writes the project's address and public key into `local.properties`. When it shows the settings it is about to change, say `y` to the auth ones.

### 2. How the project is set up

| Rule | Where it lives |
|---|---|
| Anyone can create an account with an email and a password of 8 or more characters | `[auth]` in `supabase/config.toml` |
| One account per email | Supabase Auth refuses a second account with the same email |
| Each IP address gets about 30 sign-in attempts and 30 sign-up attempts straight away, then 10 of each every 5 minutes. Measured on the live project; the first 30 are fixed by Supabase. | `token_refresh` (sign-in) and `sign_in_sign_ups` (sign-up) under `[auth.rate_limit]` in `supabase/config.toml` |
| Receipts and their photos are kept until the person deletes them | The app: a month's menu on the list, and a reminder on the 1st of each month. Nothing is deleted on a timer. |
| A photo no receipt points to (the receipt was deleted, or never saved) is removed once it is a week old | The `cleanup-images` function, run nightly by `pg_cron`; see the `description_and_manual_deletion` migration |
| A person only sees their own receipts and photos | Row level security, in the `init` migration |

Email confirmation is off. Supabase's built-in email only delivers to members of the project's own team, so confirming new accounts and resetting passwords both need a custom email sender (SMTP) added first.

### 3. The Android app is paused
The Android app reads receipts with the `extract-receipt` function, which the setup script doesn't deploy. With sign-ups open, any account could call it and spend the Anthropic key. To bring it back it needs its own limit per account first.

### 4. GitHub build secrets
The APK signing key lives in `~/.receipt-scanner-signing/`, outside the repo. **Back up that folder.** Every update has to be signed with the same key, or Android won't install it over the existing app.

```bash
bash scripts/set-github-secrets.sh
```

### 5. Publish a version

```bash
git tag v1.0.0 && git push origin v1.0.0
```

The workflow builds the APK and attaches it to a GitHub Release. The install link above always points at the newest release.

## iPhone app

The iPhone version is called **SlipHappens** and lives in `ios/`. It is written in SwiftUI with no third-party packages and uses the same Supabase project and claim form as the Android app.

It doesn't read receipts with AI. Apple's on-device text recognition reads the print, and plain rules in `ios/ReceiptScanner/Camera/ReceiptReader.swift` pick out the date, the total and the company that issued the receipt as a first guess to check. What it was for and the company the claimant went to see are typed in; the issuing company and a description are optional, and Names needs first names only. On the claim form the Company column is the company visited. Nothing is sent to a reading service, so a scan costs nothing to run. Since January 2027 the app is sold as one yearly App Store subscription with a free month (`ios/ReceiptScanner/App/Plan.swift`): the app opens only for an account that has it. The phone reads the plan from StoreKit and sends Apple's signed transaction to the `register-plan` Edge Function, which checks the signature against Apple's root certificate and records the plan in `plan_entitlements`. The database then serves receipts and photos only while `has_access()` is true, so the paywall can't be skipped by changing the app or calling the API directly. Accounts in the `free_access` table (by account id; rows are added by hand with SQL) need no plan. The function's tests run with `npx deno test --allow-read --allow-env --allow-net --no-lock supabase/functions/register-plan/`. It never calls the `extract-receipt` function.

| Part | What it uses |
|---|---|
| Screens | SwiftUI, iOS 17 or later, iPhone only |
| Scanning | The system camera, which takes a photo only when you press the shutter. `ios/ReceiptScanner/Camera/ReceiptCrop.swift` then finds the receipt in the photo (Vision), cuts it out and straightens it; the review screen can switch back to the whole photo. (The document scanner was dropped: it took photos by itself whenever it saw a screen or anything rectangular.) The simulator has no camera, so it picks from the photo library instead. |
| Supabase | Plain `URLSession` calls in `ios/ReceiptScanner/Data/Supabase.swift`; the sign-in is kept in the Keychain |
| Excel export | `ios/ReceiptScanner/Export/` is a port of the Android writer, shared through the iOS share sheet |
| Photo export | `ios/ReceiptScanner/Export/ReceiptPDF.swift` puts a month's receipt photos in one PDF, a photo to a page |
| Update notice | When the app opens and a newer version exists, it shows "Update available" with an Update button. An App Store install asks Apple's public lookup for the newest version, so that needs nothing. A TestFlight install asks the `latest_app_build` database function, so after each TestFlight upload run `bash scripts/announce-build.sh BUILD` (the build number is the workflow's run number). See `ios/ReceiptScanner/App/UpdateCheck.swift`. |
| Web pages | `docs/` holds the help page and the privacy policy, served by GitHub Pages at https://kylediaslobo.github.io/ReceiptScanner/ from the `ios` branch. The app links to both from Settings. If `ios` is merged into `main`, point Pages at `main`. |
| App Store listing | `store/listing.md` holds the text typed into App Store Connect. The screenshots are taken by `ScreenshotTests` on GitHub's Mac, from the real screens with made-up receipts. |
| Currency | Chosen in Settings and kept on the phone. It changes the symbol in the app and on exports; amounts aren't converted. |
| Colours and type | The dark "Till" scheme, all in `ios/ReceiptScanner/Theme/Theme.swift`; no other file names a colour |
| Icon | Drawn by `ios/scripts/make-icon.py`; the same mark is drawn in the app by `LogoMark.swift` |
| Builds | The `iOS build` workflow compiles and tests on a GitHub Mac runner. It doesn't sign or upload yet. |

**Delete account** in Settings calls the `delete-account` Edge Function, so deploy the functions again after pulling this in:

```bash
npx supabase@2.122.0 functions deploy
```

The Xcode project is generated, not committed. To build on a Mac:

```bash
brew install xcodegen
```

```bash
bash ios/scripts/make-config.sh
```

```bash
cd ios && xcodegen generate && open ReceiptScanner.xcodeproj
```

`make-config.sh` copies `SUPABASE_URL` and `SUPABASE_ANON_KEY` from `local.properties` into `ios/Config.xcconfig`, which is git-ignored.

### TestFlight

The `iOS TestFlight` workflow signs the app and uploads it to App Store Connect. It runs when a tag starting with `ios-v` is pushed. Signing is automatic, so there are no certificate files to keep. One-time setup:

1. In the Apple Developer site, under **Certificates, Identifiers & Profiles > Identifiers**, register the App ID `com.kyled.sliphappens`. It can't be changed after the first upload.
2. In App Store Connect, under **Apps**, add a new iOS app named SlipHappens with that bundle ID.
3. In App Store Connect, under **Users and Access > Integrations > App Store Connect API**, create a team key with the Admin role and download the `AuthKey_XXXXXXXXXX.p8` file. It can only be downloaded once.
4. Put that file in `~/.sliphappens-appstore/`, and in the same folder make `appstore.properties` with `ASC_ISSUER_ID=` (shown above the list of keys) and `APPLE_TEAM_ID=` (under Membership details on the Apple Developer site).
5. Run `bash scripts/set-github-secrets.sh`. It also uploads the Supabase address and public key that the setup script put in `local.properties`.

Then push a tag to upload a build:

```bash
git tag ios-v1.0.0-1 && git push origin ios-v1.0.0-1
```

The build number is the workflow's run number, so each upload gets a higher one without editing anything.

Still to do before the public App Store: an email sender, so new accounts can be confirmed and passwords reset, and a privacy policy page.

## Excel layout
`app/src/main/java/com/kyled/receiptscanner/export/ReceiptExport.kt` copies the "dsb with formulae" sheet of the claims template:
- Name and Month Ending
- section A: Date, Nature of Expense, Company, Names and Amount, in Rand, with at least 18 rows, plus the sub total formula
- section B (motor car) and the totals, speedometer, signature and authorisation blocks, left blank to fill in by hand

Each CI run uploads a sample form as the `sample-claim-form` artifact.
