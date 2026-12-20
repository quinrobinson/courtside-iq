# LF20: store privacy answers for Courtside IQ 2.2

Draft for Quin's review, 2026-12-20. Enter these in App Store Connect (App Privacy) and Play
Console (Data safety) when submitting 2.2 (LF21). They describe what the 2.2 app sends off the
phone; the privacy policy (`site/policy.html`, branch `lf20-legal`) says the same in plain words.

## What leaves the phone in 2.2 (checked in the code, 2026-12-20)

| Data | Where it goes | Why | Linked to a person? |
|---|---|---|---|
| Purchase history | RevenueCat | Confirm Premium, Restore purchases; RevenueCat's dashboard | New parents: no (random anonymous ID). Moved parents: yes, their RevenueCat ID is their old account ID, which our old server can tie to an email until the sunset deletes it |
| Email and account ID | Old Supabase server, once | "Bring over your games": a moving parent signs in once to copy their games down | Yes (it is their account). Only during the sunset window; the screen and the server go away at LF23 |
| Feedback message, category, app version, platform, random ID | Cloudflare Worker, then a private GitHub repo | Send Feedback | No |

Not collected: players, games, photos, notes and stories (all on the phone); location; contacts;
health; browsing; diagnostics or crash data (no crash reporting or analytics in the app); no
advertising or tracking SDKs; no advertising ID. Face ID and fingerprint checks stay on the phone.

## Apple: App Store Connect, App Privacy

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Purposes | Linked to the user? | Used for tracking? |
|---|---|---|---|
| Purchases: Purchase History | App Functionality, Analytics (RevenueCat says both are required for every RevenueCat app) | Yes (moved parents' IDs are linkable until the sunset) | No |
| Contact Info: Email Address | App Functionality | Yes | No |
| Identifiers: User ID | App Functionality | Yes | No |
| User Content: Other User Content | App Functionality (customer support) | No | No |

Resulting labels on the listing: **Data Linked to You:** Purchases, Contact Info, Identifiers.
**Data Not Linked to You:** User Content. **Data Used to Track You:** none.

After the sunset (LF23 removes the sign-in and deletes the old server), the next update can drop
Email Address and User ID, and switch Purchase History to Not Linked. The listing then reads only
Purchases (not linked) and User Content (not linked).

## Google: Play Console, Data safety

**Does your app collect or share any of the required user data types?** Yes.
**Is all of the user data collected by your app encrypted in transit?** Yes.
**Do you provide a way for users to request that their data is deleted?** Yes (email
support@courtsideiq.app; on the phone, Menu > Delete all data).

| Category: data type | Collected | Shared | Optional? | Purposes |
|---|---|---|---|---|
| Financial info: Purchase history | Yes | No (RevenueCat is our service provider) | Required | App functionality, Analytics |
| Personal info: Email address | Yes | No | Optional (only to bring over games; "Start fresh" skips it) | App functionality, Account management |
| Personal info: User IDs | Yes | No | Optional (same) | App functionality, Account management |
| App activity: Other user-generated content | Yes | No | Optional (only if they send feedback) | Developer communications |

Data processed only on the device (players, games, notes) is not "collected" under Google's
definition and is not listed.

## Things to double-check when entering them

- Apple's and Google's forms change; match the wording on the screen to the rows above, and tell
  Claude if a choice is missing or new.
- Google's account-deletion rule applies to apps that let people create accounts. 2.2 creates
  none, but existing accounts still exist until the sunset, so the email route above covers them.
- Sources: RevenueCat, [Apple App Privacy](https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy)
  and [Google Play's Data Safety](https://www.revenuecat.com/docs/platform-resources/google-platform-resources/google-plays-data-safety).
