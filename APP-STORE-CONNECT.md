# Even Keel: App Store Connect answers

What to type into each App Store Connect page, section by section. Work down
the left sidebar. Facts checked against the app as of build 7 (December 2026).

Status: **App Information** ready to enter. Decided: paid at $1.99, EU trader.
Later sections (Pricing and Availability page, App Privacy, Accessibility, the
1.0 version page) to come.

---

## 1. App Information  (sidebar: General → App Information)

### Localizable Information (English (U.S.))

| Field | Enter | Notes |
|---|---|---|
| Name | `Even Keel: Shared Budget` (24 of 30) | Recommended: the words after the colon are searchable. Plain `Even Keel` is fine too. The name on the Home Screen stays "Even Keel" either way. If App Store Connect says the name is taken, use the longer one. |
| Subtitle | `Budget together, stay level` (27 of 30) | Alternatives: `Shared budgets, no bank login` (29), `A budget you keep together` (26), `Household budget, shared` (24). No prices, "free", "best" or "#1" here; Apple rejects them. |

The Privacy Policy URL sits on the **App Privacy** page, not here (section 3):
`https://t8rygy6mc7-maker.github.io/budget-together/privacy/`

### General Information

| Field | Enter | Notes |
|---|---|---|
| Bundle ID | `com.evenkeel.app` | Already set; locked since build 7 was uploaded. |
| SKU | (already set) | Internal only. |
| Primary Language | English (U.S.) | |
| Category, primary | **Finance** | Where people browse for budget apps. |
| Category, secondary | **Productivity** | Optional. Lifestyle is the other fair choice. |
| Content Rights | **No**, it doesn't contain, show or access third-party content | True as long as the category artwork and month boat are yours. They came from your own Higgsfield generations, so check that Higgsfield's terms for your plan allow commercial use. Nothing in the app shows anyone else's content. |
| License Agreement | Leave as Apple's standard EULA | |

### Age Rating  (click "Edit" next to Age Rating)

Expected result: **4+**.

**In-app controls**
- Parental Controls: **No**
- Age Assurance: **Yes.** The app asks iOS for an age range through Declared Age Range where a state law requires it. Answering Yes doesn't raise the rating.

**Capabilities**
- Unrestricted Web Access: **No.** There's no browser and no web view.
- User-Generated Content: **Yes.** Members of a shared budget see each other's names, entry notes and fixed reactions. It doesn't raise the rating; answering it honestly matches what `APP-REVIEW-NOTES.txt` already tells the reviewer.
- Social Media: **No.** There's no feed, no profiles and no discovery.
- Messaging and Chat: **No.** There's no messaging; reactions are four fixed choices.
- Shared Location (real-world location): **No.** The app has no location code.
- Advertising: **No**

**Mature themes:** all **None.** That covers profanity or crude humor, horror or fear, alcohol/tobacco/drugs, and dating and relationships.

**Medical or wellness:** all **None.** The spending moods (Joy, Stress, Boredom, Routine, Social, Regret) tag purchases. They aren't health content.

**Sexuality or nudity:** all **None.**

**Violence:** all **None.**

**Chance-based activities:** all **None.** Challenges and badges are budgeting goals with no prizes and no chance involved.

**Made for Kids:** **No.** This can't be changed after approval.
**Age Suitability URL:** leave empty.
**Override to Higher Age Rating:** don't use it.

### Compliance  (lower on the App Information page)

| Item | Answer |
|---|---|
| App Encryption Documentation | Nothing to upload. The build declares `ITSAppUsesNonExemptEncryption = NO`, so App Store Connect won't ask. |
| Regulated Medical Device | **No** |
| Korea rating / Vietnam game licence | Not applicable. Not a game. |
| China mainland | Leave it alone here. China mainland needs an ICP filing number. Simplest is to untick China mainland under Pricing and Availability (section 2). |
| EU Digital Services Act trader status | **Trader.** Decided 2026-12-12 because the app is paid. It's set under Business, not on this page. See below. |

#### EU trader status: Trader
Even Keel sells for $1.99, so it's a trader app. Apple requires the answer before the app can be listed in any EU country. The details below appear only on EU product pages. Apple verifies the phone and email with a code.

| Detail | Use | Why |
|---|---|---|
| Address | A **P.O. Box**. Apple accepts one for individual developers. | Keeps your home address off the page. Rent it before filling this in. |
| Phone | A separate number, such as Google Voice | Must be able to receive Apple's verification text. |
| Email | `budgetog@icloud.com` | Already public in the review notes and support site. |

Your legal name already shows as **Seller** on every App Store, paid or free. Hiding it would take an LLC; not worth it at launch.

---

## 2. Pricing and Availability  (decided: paid, $1.99; page to fill in later)

Do these first, or the app can't go on sale:
1. **Business → Agreements:** accept the **Paid Apps Agreement**. Only the Account Holder can.
2. **Business → Banking and Tax:** add the bank account and the US tax form (W-9). Wait until the agreement shows **Active**.
3. **Small Business Program:** enroll at developer.apple.com/app-store/small-business-program so Apple takes 15%, not 30%. At $1.99 that's about $1.69 per sale before tax.

On the page itself (filled in when we get there):
- Price: **$1.99** (USD). Let Apple set the matching prices in other countries.
- **Family Sharing: On.** Both partners need the app; with this on, one purchase covers everyone in the buyer's Apple family group. Treat it as permanent once the app is on sale.
- Availability: all countries except **China mainland** (needs an ICP filing).

Nothing in the app, review notes or support site says "free", so no wording needs to change for a paid launch.
## 3. App Privacy  (sidebar: App Privacy)

| Field | Enter |
|---|---|
| Privacy Policy URL | `https://t8rygy6mc7-maker.github.io/budget-together/privacy/` |
| User Privacy Choices URL | Leave empty. It's optional, and there's no account or data of yours to manage. |
| Data collection: "Do you or your third-party partners collect data from this app?" | **No, we do not collect data from this app.** |

Then **Publish**. The product page will show **Data Not Collected**.

Why "No" is accurate (checked in the code, December 2026):
- Apple's definition: data is "collected" only if it's sent off the device where you or a partner can read it beyond the moment of the request. Data processed only on the device doesn't count.
- The app makes no network requests of its own: no URLSession, no web addresses, no Swift packages, no analytics, ads or crash reporting.
- Budgets sync through CloudKit into the user's **own** iCloud. Shared budgets use iCloud sharing between the members. You have no server and can't read any of it. Apple's page says you are "not responsible for disclosing data collected by Apple."
- Speech, Face ID and the declared age range stay on the device.
- Crash reports that users choose to share through Apple are Apple's collection, not yours.
- Support emails to budgetog@icloud.com come outside the app, by the user's choice.

The privacy policy says the same thing ("We do not collect, receive, store, sell, or share your personal information"), so the label and policy match.

**Revisit this if you ever add** analytics, crash reporting (Crashlytics, Sentry), a server, a sign-in, ads, or a feedback form inside the app.
## 4. Accessibility Nutrition Labels  (sidebar: App Accessibility)

Voluntary for now; Apple says it will become required later. Answered per device
(iPhone and iPad). Tick a feature only if someone can do **all the common tasks**
with it: first launch (sample budget → "Start mine"), adding an entry, reading the
month, setting limits, inviting a partner, and Settings.

Tested in the iPhone 17 Pro simulator on 2026-12-12 (sample budget, light and
dark), plus a contrast calculation on every palette color.

| Feature | Answer now | Result |
|---|---|---|
| Dark Interface | **Yes** | Settings has System / Light / Dark; every screen checked stays dark. |
| Reduced Motion | **Yes** | The only real motion (the stamp drop and glints) switches off with Reduce Motion. The other animations are short fades, which Apple allows. |
| Sufficient Contrast | **Yes** | Every text color is 4.5:1 or better on screens, cards and sheets in both modes. A few light-mode colors (teal, green, Joy, Boredom, Regret, muted) dip to 4.2-4.4 on the small grey chips and fields. Worth nudging darker, not a blocker. |
| Larger Text | **Yes, once build 8 is in** | Fixed 2026-12-12 and re-checked at the largest size: Home rows fit and names wrap, the month badge wraps, Budget's "Planned total" and category names wrap, and "Move money here" sits under the over-limit line. Build 7 still has the old layout. |
| Differentiate Without Color Alone | **Yes, once build 8 is in** | Fixed 2026-12-12: the Stats key now draws a filled bar for Spent and an outline for Income, matching the chart. Category and who-spent bars were already fine (the list gives the numbers in text). |
| VoiceOver | **Yes** | Tested by you on the iPhone, 2026-12-12. |
| Voice Control | **Not tested yet** | Swipe actions need a spoken alternative. |
| Captions | **No** | No video or audio content. |
| Audio Descriptions | **No** | No video content. |

**Publish now (iPhone):** Dark Interface, Reduced Motion, Sufficient Contrast, VoiceOver.
**Add when the 1.0 submission uses build 8 or later:** Larger Text and
Differentiate Without Color Alone. The fixes are in the code but not in build 7.
**iPad:** tested on the iPad Pro 13" simulator, 2026-12-12 (build 8 code). The
layout uses two columns, a top tab bar and Add as a side panel, and drops to one
column at the largest text sizes with nothing cut off. Same palette and motion
code as iPhone. The chart-key swatches were fixed to grow with the text.

| Feature (iPad) | Answer |
|---|---|
| Dark Interface | **Yes** |
| Reduced Motion | **Yes** |
| Sufficient Contrast | **Yes** |
| Larger Text | **Yes, once build 8 is in** |
| Differentiate Without Color Alone | **Yes, once build 8 is in** |
| VoiceOver | **Yes** if you've checked it on an iPad; same screens and labels as iPhone |
| Voice Control | Not tested yet |
| Captions / Audio Descriptions | **No** (no video or audio) |

## 5. Version 1.0 page  (sidebar: iOS App → 1.0 Prepare for Submission)

English (U.S.) text below. The other 11 languages can get their own store text
later (top-right language menu); until then every country sees the English.
No prices, "free" or other platforms anywhere in this text; Apple rejects them.

### Promotional Text (167 of 170; can be changed any time without a review)
```
Plan the month with the people you spend with. Log a purchase in seconds, see what's left to spend each day, and keep it all private in your own iCloud. No bank login.
```

### Description (1940 of 4,000)
```
Even Keel is a budget you keep together. One plan for the month, shared with the people who actually spend from it: a partner, housemates, the whole family. Everyone logs what they spend, everyone sees where the month is heading, and nobody has to connect a bank.

SEE THE MONTH AT A GLANCE
- What's left to spend, and how much that is per day from here
- Where the month is heading at the current rate, said in plain words
- Where the money went, biggest category first

LOG IT IN SECONDS
- Type an amount, or say it: speech recognition runs on your device
- Your usual places and bills are one tap away
- Siri: "Log a spend in Even Keel" or "What's left in Even Keel"

PLAN WITHOUT THE SPREADSHEET
- Monthly limits for each category, with a quiet nudge when one runs low
- Move money between categories when plans change
- Repeating rent, subscriptions and paydays
- Saving goals, and balances you owe, like student loans
- Carry leftovers into next month, or start each month fresh
- Mark an unusual month (a move, a wedding) so it doesn't skew your averages

DO IT TOGETHER
- Invite the people you share money with through iCloud
- Every entry shows who spent it, with a quick reaction if you like
- Mark anything private and it stays yours alone
- Take on challenges together, like a No Spend Weekend, and earn badges along the way

PRIVATE BY DESIGN
- No bank login, no account, no ads, no tracking
- Your budget lives on your devices and in your own iCloud. We run no servers and can't see your data
- Lock the app with Face ID
- Export everything to a file, or delete it all, whenever you want

MADE FOR EVERYONE
- Light and dark appearance
- Works with larger text sizes, VoiceOver and Reduce Motion
- Available in English, German, French, Spanish, Italian, Dutch, Portuguese, Polish, Swedish, Japanese, Korean and Simplified Chinese
- Designed for iPhone and iPad

Questions? Write to budgetog@icloud.com and a person will answer.
```

### Keywords (95 of 100)
```
couples,household,family,partner,expense,spending,tracker,money,bills,savings,allowance,private
```
Commas, no spaces. Words already in the name and subtitle (even, keel, shared,
budget, together, stay, level) are searchable already, so they aren't repeated.

### URLs and other fields

| Field | Enter |
|---|---|
| Support URL | `https://t8rygy6mc7-maker.github.io/budget-together/` |
| Marketing URL | Leave empty (optional). |
| Version | `1.0` |
| Copyright | `2026 ` followed by your legal name (the Seller name), e.g. `2026 Ren Example`. |
| Routing App Coverage File | None. Not a maps/routing app. |

### Build
Choose **build 11** once it has finished processing (the "+" next to Build). Xcode renumbered both of the 2026-12-14 uploads: the project says 9, but the 1:51 PM archive went up as build 10 (coastal redesign, before the Duo header fix) and the 2:17 PM archive as build 11 (c72f429, with the fix). Build 8 is the older look and doesn't match the screenshots.
Answer the export compliance question, if asked, with **No** (the build declares
no special encryption).

### App Review Information
| Field | Enter |
|---|---|
| Sign-in required | **Off.** There's no account. |
| Contact name, phone, email | Your name, a phone App Review can reach (not shown publicly), `budgetog@icloud.com` |
| Notes | Paste the contents of `APP-REVIEW-NOTES.txt`. |
| Attachment | None needed. |

### Version Release
**Manually release this version.** You choose the launch day after approval, so
it lines up with the featuring nomination and anything you announce.

### Screenshots (see the plan below)
Required: **iPhone 6.9"** and **iPad 13"**. Up to 10 each; 5 or 6 is plenty.


#### Screenshots (retaken 2026-12-14 after the coastal redesign, c6d95ed)
In `marketing/app-store-screenshots/`, ready to drag in, in this order:

| # | Screen | iPhone 6.3" (1206 × 2622) | iPhone 6.9" (1320 × 2868) | iPad 13" (2064 × 2752) |
|---|---|---|---|---|
| 1 | Home: "running a bit warm", where the money went | `iphone-6.3/01-home.png` | `iphone-6.9/01-home.png` | `ipad-13/01-home.png` |
| 2 | Add: $24.50 at a farmers market, "Say it instead" | `iphone-6.3/02-add.png` | `iphone-6.9/02-add.png` | `ipad-13/02-add.png` (panel beside Home) |
| 3 | Budget: limits, Fun & Misc over with "Move money here" | `iphone-6.3/03-budget.png` | `iphone-6.9/03-budget.png` | `ipad-13/03-budget.png` |
| 4 | Stats: last 6 months, by category, who spent what | `iphone-6.3/04-stats.png` | `iphone-6.9/04-stats.png` | `ipad-13/04-stats.png` |
| 5 | Daily log: who spent what, notes | `iphone-6.3/05-log.png` | `iphone-6.9/05-log.png` | `ipad-13/05-log.png` |
| 6 | Home in dark mode | `iphone-6.3/06-home-dark.png` | `iphone-6.9/06-home-dark.png` | `ipad-13/06-home-dark.png` |

Sample budget, light mode, English, 1:41 PM status bar (the headers follow the
time of day, so the clock matches "Good afternoon"). The sample-data banner is
hidden with the Debug-only `-HideSampleBanner` launch argument (compiled out of
release builds). People was left out: in the simulator it shows "Sharing needs
iCloud". PNG, RGB, no transparency. In App Store Connect (2026-12-14) the iPhone slot
is "iPhone with Dynamic Island (medium display)", which only accepts 1206 × 2622
or 1179 × 2556: use `iphone-6.3/`. The 6.9" files were rejected there ("File
dimensions are invalid"); they can go in a 6.9" slot from Media Manager if wanted.
iPad: the 13" slot.

iPhone Duo (optional; adds a Duo badge): `iphone-duo/01-home.png` to `06-home-dark.png`, same six
screens, open (inner) display in landscape, 2853 × 2007. Apple also accepts 2007 × 2853 for the
inner display and 1398 × 2034 for the outer one. Capture with
`xcrun simctl io <Duo> screenshot --display=3` (display 1 is the outer screen).
