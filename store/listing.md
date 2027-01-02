# App Store listing for SlipHappens

Everything typed into App Store Connect for version 1.0.0, kept here so the next version starts
from the same text. Since 2 January 2027 the app is a paid yearly plan with a free month; the
first submission (29 December 2026) was free. The screenshots are taken by `ScreenshotTests` when the tests run on GitHub
(the `sample-claim-form-ios` artifact, folder `screenshots`).

## App information

| Field | Value |
|---|---|
| Name | SlipHappens |
| Subtitle | Receipts to expense claims |
| Primary category | Business |
| Secondary category | Finance |
| Price | Free to download. In-app subscription: see "The plan" below |
| Countries | 147: the EU and China mainland are left out |
| Terms of use | Apple's standard licence agreement (linked at the end of the description) |
| Apple Silicon Mac | Not available (untested there) |
| Privacy policy URL | https://kylediaslobo.github.io/ReceiptScanner/privacy.html |
| Support URL | https://kylediaslobo.github.io/ReceiptScanner/ |
| Age rating | 4+ (every question answered None or No) |

## Promotional text

Photograph a receipt and SlipHappens reads the date and amount for you. Export the month as an Excel claim form and a PDF of the photos. First month free, no adverts.

## Keywords

receipt,expense,claim,scanner,slip,reimbursement,excel,pdf,travel,business,invoice,till,tracker

## Description

SlipHappens turns a pocketful of till slips into a finished expense claim.

Photograph a receipt and the app crops it, straightens it, and reads the date, the total and where it was bought for you. Check them, say what the expense was for and which company you went to see, and save. At the end of the month, export everything as an Excel claim form with a PDF of the receipt photos to go with it.

WHAT IT DOES
• Photographs receipts with the iPhone camera, or takes one from your photo library
• Crops and straightens the receipt out of the photo
• Reads the date, the amount and where it was bought from the receipt, on the phone itself
• Records the company you went to see and who was there; first names are enough
• Offers your usual expense types, such as Lunch, Supper and Airport Parking, or lets you type your own
• Keeps a description with each receipt, for the reason it was needed
• Groups receipts by month with a running total
• Exports a month as an Excel claim form, ready to hand in
• Exports the month's receipt photos as a single PDF
• Shows amounts in the currency you choose
• Reminds you on the 1st of each month to export and tidy up

YOUR ACCOUNT
Sign in on any iPhone and your receipts are there. You decide how long they are kept: nothing is deleted until you delete it, and you can delete a receipt, a month, or your whole account from inside the app.

PRIVATE BY DESIGN
Receipts are read by the iPhone itself, not sent to an AI service. There are no adverts, no tracking and no analytics.

THE PLAN
SlipHappens Yearly is one subscription. The first month is a free trial; after that it is R49.99 a year in South Africa, or the price shown in your currency. It renews each year until you cancel, and you can cancel at any time in your App Store account, at least a day before it renews. The app needs the plan or its free trial to open. If the plan lapses, the receipts you have saved are kept and are there again as soon as it is active.

Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy policy: https://kylediaslobo.github.io/ReceiptScanner/privacy.html

## The plan

| Field | Value |
|---|---|
| Type | Auto-renewable subscription |
| Subscription group | SlipHappens (ID 22804832) |
| Reference name | SlipHappens Yearly (Apple ID 6855469486) |
| Product ID | `com.kyled.sliphappens.yearly` (must match `PlanStore.productID`) |
| Duration | 1 year |
| Price | R49.99 in South Africa, set as the base price (R50.00 is not a price Apple offers); Apple's equivalent everywhere else, e.g. $1.99, €1.99, £1.99 |
| Availability | 1 year upfront, all 175 countries and regions (the app itself is in 147) |
| Introductory offer | Free for the first month, all countries, from 2 January 2027 with no end date |
| Display name | SlipHappens Yearly |
| Description | Scan, add and edit receipts |
| Review screenshot | `store/screenshots/medium/6-plan.png` |
| Review notes | SlipHappens Yearly is the app's only purchase: one month free, then yearly. The app needs it to open. If it lapses, saved receipts are kept and are there again once it is active. Where to find it: sign in with an account that has no plan. The plan screen shown in the screenshot is the first screen; start the free trial there and the app opens. The same plan is under Settings > Plan. The screen shows the price and length, the free trial, Restore purchases, links to the terms of use and privacy policy, and Sign out and Delete account. |

## App Privacy answers

Data is collected. None of it is used to track, and none is used for anything but App Functionality.
Each type is linked to the user. This matches `ios/ReceiptScanner/PrivacyInfo.xcprivacy`.

| Data type | Why |
|---|---|
| Contact Info: Email Address | The sign-in email |
| Contact Info: Name | The names typed on each receipt |
| Financial Info: Other Financial Info | Receipt amounts, companies and dates |
| User Content: Photos or Videos | The receipt photos |
| Identifiers: User ID | The account's ID, which receipts and photos are filed under |
| Purchases: Purchase History | Whether the account has the yearly plan: Apple's transaction number and the date it runs until |

## Notes for App Review

SlipHappens records expense receipts and exports them as a claim form.

Signing in: use the demo account given above. Anyone can also create an account inside the app with an email address and a password of 8 or more characters; no confirmation email is needed.

To try the main flow: on the receipts list tap the camera button, photograph any printed receipt (or choose one from the photo library), check the details the app read from it, choose what the expense was for, type a name under Company visited (it is required; any name will do), and tap Save. The export button at the top of the list makes an Excel claim form or a PDF of the receipt photos.

The date, the amount and the place it was bought are read from the photo on the device with Apple's Vision framework. No third-party AI or OCR service is used.

The plan: the app needs the SlipHappens Yearly subscription (one month free, then yearly). After signing in without the plan, the plan screen is shown first: start the free trial there and the app opens. That screen also has Restore purchases, links to the terms and privacy policy, Sign out and Delete account. The plan is also under Settings > Plan. The purchase is verified on our server from Apple's signed transaction.

Account deletion: Settings > Delete account. It removes the account, its receipts and its photos immediately.

The app asks for the camera (to photograph receipts) and for notifications (one reminder on the 1st of each month, which can be switched off in Settings).
