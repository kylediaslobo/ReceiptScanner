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
1. Create a free project at supabase.com.
2. **Authentication → Users → Add user**: create your own account.
3. **Authentication → Sign In / Providers**: turn off **Allow new users to sign up**. Anyone with the APK has your anon key, so this stops strangers from signing up.
4. Copy `local.properties.example` to `local.properties` and fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY` from **Project Settings → API**.

### 2. Database, functions and secrets
Run these from the repo root. `login` and `link` ask you questions in the terminal.

```bash
npx supabase@2.122.0 login
```

```bash
npx supabase@2.122.0 link --project-ref YOUR-PROJECT-REF
```

```bash
npx supabase@2.122.0 db push
```

1. Copy `supabase/functions/.env.example` to `supabase/functions/.env`.
2. Fill in your Anthropic API key and a long random `CLEANUP_SECRET`.
3. Upload the secrets and deploy both functions:

```bash
npx supabase@2.122.0 secrets set --env-file supabase/functions/.env
```

```bash
npx supabase@2.122.0 functions deploy
```

### 3. Image cleanup schedule
The nightly job reads two values from Supabase Vault. In the dashboard **SQL Editor**, run the following once. Use your own URL and the same `CLEANUP_SECRET` as in `.env`:

```sql
select vault.create_secret('https://YOUR-PROJECT-REF.supabase.co', 'project_url');
select vault.create_secret('YOUR-CLEANUP-SECRET', 'cleanup_secret');
```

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

It doesn't read receipts with AI. You take the photo and type in the date and amount yourself, so a scan costs nothing and the app can be free for anyone. It never calls the `extract-receipt` function.

| Part | What it uses |
|---|---|
| Screens | SwiftUI, iOS 17 or later, iPhone only |
| Scanning | The system document camera (VisionKit), which finds the receipt's edges and straightens it. The simulator has no camera, so it picks from the photo library instead. |
| Supabase | Plain `URLSession` calls in `ios/ReceiptScanner/Data/Supabase.swift`; the sign-in is kept in the Keychain |
| Excel export | `ios/ReceiptScanner/Export/` is a port of the Android writer, shared through the iOS share sheet |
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
5. Fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `local.properties`, then run `bash scripts/set-github-secrets.sh`.

Then push a tag to upload a build:

```bash
git tag ios-v1.0.0-1 && git push origin ios-v1.0.0-1
```

The build number is the workflow's run number, so each upload gets a higher one without editing anything.

The app has a create-account screen, but the server side of accounts isn't built yet: opening sign-ups, rate limits on sign-in and account creation, deleting receipts after a year and photos after a month, and password reset. A privacy policy page is also still to do.

## Excel layout
`app/src/main/java/com/kyled/receiptscanner/export/ReceiptExport.kt` copies the "dsb with formulae" sheet of the claims template:
- Name and Month Ending
- section A: Date, Nature of Expense, Company, Names and Amount, in Rand, with at least 18 rows, plus the sub total formula
- section B (motor car) and the totals, speedometer, signature and authorisation blocks, left blank to fill in by hand

Each CI run uploads a sample form as the `sample-claim-form` artifact.
