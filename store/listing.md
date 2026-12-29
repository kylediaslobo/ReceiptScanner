# App Store listing for SlipHappens

Everything typed into App Store Connect for version 1.0.0, kept here so the next version starts
from the same text. The screenshots are taken by `ScreenshotTests` when the tests run on GitHub
(the `sample-claim-form-ios` artifact, folder `screenshots`).

## App information

| Field | Value |
|---|---|
| Name | SlipHappens |
| Subtitle | Receipts to expense claims |
| Primary category | Business |
| Secondary category | Finance |
| Price | Free, all 175 countries and regions |
| Apple Silicon Mac | Not available (untested there) |
| Privacy policy URL | https://kylediaslobo.github.io/ReceiptScanner/privacy.html |
| Support URL | https://kylediaslobo.github.io/ReceiptScanner/ |
| Age rating | 4+ (every question answered None or No) |

## Promotional text

Photograph a receipt and SlipHappens reads the date, company and amount for you. Export the month as an Excel claim form and a PDF of the photos. Free, with no adverts.

## Keywords

receipt,expense,claim,scanner,slip,reimbursement,excel,pdf,travel,business,invoice,till,tracker

## Description

SlipHappens turns a pocketful of till slips into a finished expense claim.

Photograph a receipt and the app crops it, straightens it, and reads the date, the company and the total for you. Check them, say what the expense was for, and save. At the end of the month, export everything as an Excel claim form with a PDF of the receipt photos to go with it.

WHAT IT DOES
• Photographs receipts with the iPhone camera, or takes one from your photo library
• Crops and straightens the receipt out of the photo
• Reads the date, company and amount from the receipt, on the phone itself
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

FREE
SlipHappens is free, with no subscription and nothing to buy inside the app.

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

## Notes for App Review

SlipHappens records expense receipts and exports them as a claim form.

Signing in: use the demo account given above. Anyone can also create an account inside the app with an email address and a password of 8 or more characters; no confirmation email is needed.

To try the main flow: on the receipts list tap the camera button, photograph any printed receipt (or choose one from the photo library), check the details the app read from it, choose what the expense was for, and tap Save. The export button at the top of the list makes an Excel claim form or a PDF of the receipt photos.

The date, company and amount are read from the photo on the device with Apple's Vision framework. No third-party AI or OCR service is used.

Account deletion: Settings > Delete account. It removes the account, its receipts and its photos immediately.

The app asks for the camera (to photograph receipts) and for notifications (one reminder on the 1st of each month, which can be switched off in Settings).
