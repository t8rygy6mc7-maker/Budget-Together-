# Design notes — visual budget cues and chart readability

Working notes from the design pass on 25 July 2026. Covers the colour system, the
pace-state maths, chart decisions, and the accessibility fixes that fall out of
the current `Palette`.

## 1. Colour: identity and status must not share a namespace

### The problem

Four hexes currently do double duty:

| Hex | Used by |
| --- | --- |
| `#E86A4A` | `Bucket.housing` **and** `Palette.over` |
| `#3FB984` | `Bucket.food` **and** `Palette.green` |
| `#C69BFF` | `Bucket.subs` **and** `Person.friend` / `Palette.purple` |
| `#5EEAD4` | `Bucket.savings` **and** `Person.you` / `Palette.teal` |

So a coral bar is ambiguous — alarm, or just Housing? And a teal number is
ambiguous three ways: brand accent, "good", or Savings.

### Why adding a third status colour doesn't work

The eight bucket colours occupy the whole hue wheel:

| Bucket | Hue |
| --- | --- |
| housing | 41° |
| shopping | 90° |
| food | 160° |
| savings | 181° |
| transport | 283° |
| subs | 309° |
| health | 351° |
| fun | 360° |

Largest gaps: 102° (savings→transport, midpoint 232°), 70° (shopping→food),
49° (housing→shopping). Nothing in the blue-violet gap reads as a warning, so
there is exactly one usable slot: amber, in the housing→shopping gap.

### The rule

**Fill encodes identity. Status lives in a dedicated slot.** A bar is
Housing-coral because it is Housing, always. Status is carried by a marker, a
tail, an icon, and words — never by recolouring the fill.

That reduces status to two colours plus an absence:

| State | Colour | Encoding |
| --- | --- | --- |
| On pace | *none* | no marker text, no icon. Absence of alarm is the signal. |
| Drifting | `#F5A623` | icon + "N% ahead of pace" |
| Over | `#F2555A` | overage tail **past the cap marker** + icon + "Over by $N" |

Contrast, measured against `Palette.card` (`#1D2130`) and `Palette.screen`
(`#141620`):

| Role | Hex | vs card | vs screen |
| --- | --- | --- | --- |
| drift | `#F5A623` | 7.89 | 8.89 |
| over | `#F2555A` | 4.74 | 5.34 |

Both clear WCAG AA (4.5:1). `#F2555A` sits only ΔE76 17.4 from housing coral,
which is acceptable *only* because the overage tail can never appear anywhere a
bucket fill appears — it exists exclusively to the right of the cap marker.
Position disambiguates what hue cannot.

Suggested shape in `Theme.swift`: a separate `enum Status` namespace, with a
test asserting that no hex appears in both `Status` and `Bucket.all`.

## 2. Pace-state maths

```
daysInMonth  = days in the current month
dayOfMonth   = today's day number
expected     = cap * Double(dayOfMonth) / Double(daysInMonth)
paceRatio    = spent / expected            // guard expected > 0
projected    = spent / Double(dayOfMonth) * Double(daysInMonth)
```

```
if spent > cap                  -> .over(by: spent - cap)
else if !isMeaningful           -> .neutral
else if paceRatio > 1.25        -> .drifting(pct: Int((paceRatio - 1) * 100))
else                            -> .onPace

isMeaningful = dayOfMonth >= 5 && spent >= cap * 0.08
```

Two guards matter more than they look:

**Early-month suppression.** On day 1 a single $50 grocery run against a $500
cap is 3,100% ahead of pace. Without `isMeaningful`, every month opens with the
UI screaming. Suppressing until day 5 *and* 8% of cap keeps it quiet until
there's signal.

**A 25% tolerance band.** This was 15% until it was simulated over a month of
synthetic spending, which showed 1.15 producing isolated single-day drift
spikes — flag on day 5, clear on day 6, flag again on day 9 — four state flips
in a normal month. That is precisely the pattern that trains people to ignore a
cue. Measured flips over days 5–31:

| Threshold | Normal month | Blowout month |
| --- | --- | --- |
| 1.15 | 4 flips, warns day 5 | 1 flip, warns day 5 |
| 1.20–1.30 | 1 flip | 1 flip, warns day 5 |
| 1.40 | 1 flip | 3 flips |

A 2-day hysteresis and a 1.25-enter / 1.10-exit dead band both fixed it too,
but both require remembering yesterday's state — which makes pace impure and
therefore unreliable across relaunch and across sync from the partner's device.
A plain 1.25 threshold gets the same result statelessly. Prefer it.

### The tension a higher threshold creates

At 1.25 the simulated "normal" month gets no badge until day 30 — and it does
finish 9% over cap. So a threshold quiet enough to be trusted is also too quiet
to warn in a marginal month.

The resolution probably isn't the threshold. It's a division of labour: **the
pace tick carries the fine-grained signal continuously and silently, and the
badge is reserved for genuine trouble.** A month that ends 9% over doesn't
warrant an alarm — the tick sitting slightly behind the fill was visible all
along for anyone who looked. Worth confirming against real spending data before
committing.

### Fixed vs variable buckets — the one that breaks the pace line

Pace is meaningless for a bucket paid as one charge. Rent lands on day 1, so
Housing reads "3,000% ahead of pace" every month until roughly day 28. Same for
Subscriptions and Savings transfers.

This needs a `cadence` on `Bucket`:

- `.fixed` — housing, subs, savings. Evaluate **over/under only**, never pace.
- `.variable` — food, transport, fun, shopping, health. Pace applies.

**Consequence for the month-level pace chart:** computing it on total spend is
wrong for the same reason. With $1,300 of a $3,110 cap landing on day 1, the
cumulative line sits above the straight pace line for most of the month and
reads as alarming when nothing is wrong. The chart should either plot variable
spend against a variable-only cap, or draw fixed commitments as a baseline
offset the pace line starts from. Worth deciding before building it.

## 3. Chart decisions

**Add: cumulative spend vs pace line.** Makes "on pace" literal — a line you
are above or below, with a dotted projection to month end. Subject to the fixed
vs variable caveat above.

**Retire: the 8-slice donut.** No labels, no leader lines, so every read
requires cross-referencing the legend below it; slices under 5% are invisible
slivers. Replace with a single sorted horizontal stacked bar, labels attached
inline, everything under 5% folded into "Other, N more". Answers the same
question in one glance instead of two.

**Fix: the bubble cloud's scale is decorative, not informative.**
`size = base * (0.74 + 0.26 * (total / largest))` means a bucket at 5% of the
largest still renders at 76% of its slot diameter. Combined with five
hand-placed slots of differing `base`, a smaller amount in slot 1 can render
larger than a bigger amount in slot 2. Also buckets 6–8 vanish silently.
Either scale by √area across a full 0→1 range, or keep bubbles as a top-3 hero
with an honest ranked list beneath. Home is the wrong place for it either way —
move it to Stats, where decoration is fine.

**Split the two questions the category bars are currently answering.** On Stats
they're normalised to share of total spend; on Budget they should be against
cap with a pace tick. A category at 40% of spend but comfortably under budget
currently looks alarming.

## 4. Accessibility fixes in the current palette

Measured, not estimated. The whole neutral type ladder in the dark scheme,
darkest rung first:

| Token | Hex | card | screen | navBar | Verdict |
| --- | --- | --- | --- | --- | --- |
| `Palette.muted` | `#82889F` | 4.55 | 5.12 | 4.88 | pass |
| `Palette.sub` | `#8F94AC` | 5.33 | 6.01 | 5.71 | pass |
| `Palette.label9` | `#9AA0B6` | 6.15 | 6.93 | 6.59 | pass |
| `Palette.chipText` | `#B7BDD0` | 8.54 | 9.61 | 9.15 | pass |
| `Palette.text` | `#EDEFF7` | 13.94 | 15.70 | 14.93 | pass |

`muted` and `sub` are the two that moved; `#565C72` and `#7C8199` are what they
used to be, at 2.41 and 4.16 on `card`. §4c has the derivation.

Note the ordering: `card` is the strictest surface for every rung, not `screen`.
Dark-scheme intuition runs the wrong way here — `card` is the *lighter* surface,
so it is the one that squeezes light text. Anything measured only against
`screen` is measured against the easy case.

`Palette.muted` renders the unselected tab labels in `BottomBar`, the `/`
separator, and the `$` prefix in `BudgetRow`. Those are the smallest type in the
app — a 9.5pt base for the tab labels — and since every size now scales through
`.appFont()` (see `Comfort.swift`), 9.5pt is the *floor* rather than the fixed
size. A token that only just works at the default size has to work there.

`Palette.sub` is the most-used secondary colour in the app; it now clears AA on
`card` outright, so the "reserve it for screen backgrounds and use `label9` on
cards" workaround is no longer needed.

Beyond contrast: the donut, the bubbles, and the person split bar are all
colour-only encodings. Every one needs a redundant channel — a value label, an
icon, or a pattern.

## 4c. Lifting the two failing dark neutrals

`muted` and `sub` were the last tokens failing AA in either scheme — their light
counterparts were fixed during the light-scheme pass (§4b), so this was an
asymmetry rather than a plain bug. Both dark halves were lifted; the light
halves are untouched.

### The rule

Same principle as §4b, but held in **LCh rather than HSL**: keep `C*` and hue
fixed, move `L*` only. Held in HSL it isn't actually true — above HSL-L 50 a
constant `S` sheds chroma as `L` rises, so a token quietly greys out as it
lifts. In LCh the cool blue-grey cast survives the lift:

| Token | Before | After | ΔC* | Δhue |
| --- | --- | --- | --- | --- |
| `muted` | `#565C72` | `#82889F` | 13.6 → 13.3 | 282.7° → 282.3° |
| `sub` | `#7C8199` | `#8F94AC` | 13.9 → 13.6 | 284.3° → 284.1° |

Both deltas are hex-quantisation noise, not drift.

### Why `#777F9D` was not the answer

The value this note previously suggested for `muted` reaches 4.55 on `screen`
and 4.04 on `card` — it clears the easy surface and fails the one that governs.
Landing on `card` instead puts the floor at `#82889F`, L\* 56.9.

### The consequence nobody gets to avoid

4.5:1 on `card` requires L\* ≥ 56.6. `label9` sits at L\* 66.1 and already
passes, so it is the ceiling. That leaves **9.2 L\* of room for two rungs** —
`muted` on the floor, `sub` somewhere below `label9`:

| Rung | L\* before | L\* after |
| --- | --- | --- |
| `muted` | 39.3 | 56.9 |
| `sub` | 54.3 | 61.7 |
| `label9` | 66.1 | 66.1 |
| `chipText` | 76.7 | 76.7 |
| `text` | 94.5 | 94.5 |

| Gap | Before | After |
| --- | --- | --- |
| `muted` → `sub` | 15.0 | 4.7 |
| `sub` → `label9` | 11.7 | 4.4 |
| `label9` → `chipText` | 10.6 | 10.6 |
| `chipText` → `text` | 17.8 | 17.8 |

Placing `sub` at the midpoint is what maximises the smaller of the two gaps, so
4.4 is the best available, not a rounding choice. The ordering survives and the
bottom three rungs are still distinguishable side by side — but they are
distinguishable, not obviously stepped, where they used to span 26.7 L\*.

That is the honest cost of holding `label9`, `chipText` and `text` fixed while
raising the floor 17.6 points. **If the hierarchy needs to breathe again, the
move is to lift the upper rungs too and redistribute across the whole legal band
(L\* 56.6–100, ~43 points for five rungs), or to accept that the ladder has one
rung too many.** Compressing further is not available.

### Found while measuring: `sub` and `label9` are swapped in light

Not introduced here, and not fixed here — the light values are frozen — but it
turned up while checking the ladder held in both schemes, and it should be
written down before someone "fixes" one scheme to match the other.

In light, darker means more prominent, so a mirrored ladder should run
`muted` → `sub` → `label9` → `chipText` with L\* *decreasing*. It doesn't:

| Token | Light hex | L\* | vs screen |
| --- | --- | --- | --- |
| `muted` | `#686F84` | 46.9 | 4.59 |
| `label9` | `#646B82` | 45.4 | 4.86 |
| `sub` | `#5A6076` | 41.0 | 5.72 |
| `chipText` | `#474D61` | 32.9 | 7.70 |

`sub` and `label9` trade places. In dark, `label9` is the more prominent of the
two; in light, `sub` is. Both schemes clear AA, so nothing is broken — but the
same two tokens rank differently depending on the scheme, which means any view
that leans on their relative weight reads differently in light than in dark.

Deciding which order is correct is a design call, not a contrast one, and it
wants doing in one place for both schemes rather than as a patch to whichever
scheme is being looked at.

### Residual: `chip`

`muted` measures 4.17 on `chip` (`#232838`), which is lighter than `card` and
therefore stricter still. Every remaining `muted`-on-`chip` use is an inactive
control — the disabled save buttons, the month-stepper arrow at 0.4 alpha, the
locked badge icons in `WinsSheet` — and WCAG 1.4.3 exempts inactive components,
so this is deliberate rather than outstanding. It stops being exempt the moment
`muted` is used for live text on a chip. Related to the accent-on-`chip` gap at
the end of §4b, and with the same fix: lighten `chip`.

## 4b. Deriving the light scheme

The dark palette is the "Midnight" comp and stays fixed. Light is derived from
it by rule, not redrawn, so the two schemes can't drift apart.

### The rule

1. **Hue and saturation are held constant.** Per §1, fill encodes identity. A
   bucket that changes hue between schemes stops being the same bucket.
2. **Lightness is inverted into a light-surface band.** Each family's dark
   lightness range is mapped onto a light band with the order reversed —
   brightest-in-dark becomes darkest-in-light. This preserves *relative*
   prominence and, more importantly, the spacing between neighbours.
3. **Then darkened until it clears 4.5:1** against both `card` (`#FFFFFF`) and
   `screen` (`#F4F5F9`), whichever is stricter.

Step 2 is the one that matters. Two earlier attempts failed:

| Attempt | What broke |
| --- | --- |
| Straight inversion of the hex | `#5EEAD4` teal lands at 1.3:1 on white. Unusable as text or icon. |
| Mirror each token's *dark contrast ratio* | Pale hues become near-black. Savings went to `#09453C` (L 15%) and Shopping to `#584611`, which reads as mud, not yellow. |

### Why spacing, not contrast, is the thing to preserve

Health (`#F6A5C8`, H 334°) and Fun (`#D45C87`, H 338°) are 4° apart. In dark
they are separable only by lightness — 80.6 vs 59.6, a 21-point gap. Any
derivation that targets contrast per-token collapses that gap and makes two
buckets indistinguishable. Band-mapping keeps it:

| Pair | Dark ΔH / ΔL | Light ΔH / ΔL |
| --- | --- | --- |
| fun / health | 4.4° / 21.0 | 4.1° / 15.5 |
| food / savings | 16.6° / 15.7 | 16.9° / 13.7 |
| stress / regret | 15.1° / 0.6 | 15.5° / 0.6 |

### Derived values

Measured against `card` `#FFFFFF` and `screen` `#F4F5F9`:

| Token(s) | Dark | Light | card | screen |
| --- | --- | --- | --- | --- |
| `teal`, savings, member teal | `#5EEAD4` | `#107F6E` | 4.90 | 4.50 |
| `green`, food, salary | `#3FB984` | `#2B7E5A` | 4.96 | 4.55 |
| `purple`, subs, moodSocial | `#C69BFF` | `#390085` | 13.88 | 12.74 |
| `over`, housing | `#E86A4A` | `#BC3918` | 5.62 | 5.16 |
| `overText`, health, gifts | `#F6A5C8` | `#790C3B` | 10.89 | 9.99 |
| transport, refunds | `#5B8DEF` | `#1147B0` | 8.23 | 7.55 |
| fun | `#D45C87` | `#A82C59` | 6.63 | 6.08 |
| shopping, other-in | `#E0C05B` | `#886D1A` | 4.94 | 4.54 |
| `moodJoy`, member amber | `#F5C15E` | `#98670A` | 4.91 | 4.50 |
| `moodStress` | `#F2555A` | `#D51017` | 5.36 | 4.92 |
| `moodBoredom` | `#8892B0` | `#626E93` | 5.03 | 4.62 |
| `moodRoutine`, member blue | `#7FB2FF` | `#0048B6` | 8.07 | 7.41 |
| `moodRegret` | `#E0846A` | `#BB4827` | 5.16 | 4.74 |

Surfaces mirror the dark scheme's *relationships* rather than its values —
`card` lifts off `screen` in both, `field` recedes into it in both, only the
direction of the lift flips:

| Token | Dark | Light | Separation dark → light |
| --- | --- | --- | --- |
| `screen` | `#141620` | `#F4F5F9` | — |
| `card` | `#1D2130` | `#FFFFFF` | 1.13 → 1.09 |
| `field` | `#141620` | `#EFF1F7` | 1.13 → 1.13 |
| `chip` | `#232838` | `#EAEDF5` | 1.09 → 1.17 |
| `cardBorder` | `#2A3042` | `#D6DBE9` | 1.22 → 1.38 |
| `cardBorderSoft` | `#23283A` | `#E5E9F3` | 1.09 → 1.22 |

Borders are deliberately *firmer* in light. A light UI has less luminance
headroom above the card, so a border matched to the dark scheme's 1.09 would
disappear.

### The two things that don't derive

**Coloured glows.** The add button, the pairing hero, and the Home bubbles all
carry a bloom of their own colour. That reads as light on a dark screen and as
a smudge on a white one. `Palette.addGlow` and `Bucket.glow` carry both schemes
with the alpha baked in — a plain neutral drop shadow at 0.18 in light, the
original teal bloom at 0.55 in dark. Alpha has to live inside the colour
because `.opacity()` at the call site cannot vary by scheme.

**Avatar ink.** In dark, a member is a pale chip with dark ink. In light the
fill inverts to deep, so ink flips to white — verified ≥4.5:1 on every one of
the eight member colours.

### Known gap

Accent colours sit at 4.08–4.67 against `chip` (`#EAEDF5`), just under AA. In
practice accents are never drawn on chip — `chipText` is — but if that changes,
lighten `chip` or darken the accents.

## 5. IA and flow

Rewritten 27 July 2026, after the usability pass (`4c6bada`…`0671715`). Most of
what this section listed as missing is now built, and one item was resolved by
deciding the opposite of what it recommended. What follows is what shipped, the
mechanics that shipped without ever being written down, and what's still open.

### Settled

**Month navigation.** *(Since 31 October 2026 this is `MonthControls` in the
navigation bar rather than `MonthStepper` in the header; see §7. The selection
model below is unchanged.)* `MonthStepper` (`RootView.swift:134`) sits in the header of
all four tabs and drives a single selection for the whole app —
`AppModel.selectedMonth`, stepped by `stepMonth(_:)` and reset by
`goToCurrentMonth()`. Forward stops at the current month, since there's nothing
to show past it; tapping the label jumps back. `isCurrentMonth` turned out to be
the load-bearing part: pace, safe-daily, days-left, rollover and the weekly
framing all suppress themselves on a closed month rather than reporting a figure
that can't mean anything. `MonthDigest.previousSpent` is now wired through to
`monthOverMonth`.

**Onboarding asks for nothing, and seeds no caps.** This resolved the opposite
way from the recommendation it replaces. `createHousehold` takes an *optional*
`monthlyTotal`, and with nothing supplied the household starts with **no limits
at all** (`AppModel.swift:156`); the field is folded behind "Set a monthly figure
now (optional)" on `PairingView`. Asking for a number on the first screen makes
people commit before they've seen anything, and the ones who don't know their
monthly total — the ones with most to gain — are exactly the ones it turns away.

That makes *no plan* a normal starting state rather than a broken one, which has
consequences everywhere: `hasPlan` guards every cap-derived figure, anti-budget
mode is unavailable without one, and Home omits the "Left to spend / A day from
here" row rather than announcing `$0` to someone who simply hasn't set anything
yet.

The number is earned later instead. `suggestedPlan()` derives a per-category
limit from real spending — each category's own monthly average plus 10% headroom,
rounded to a figure someone would say out loud ($10/$25/$50 steps by magnitude) —
and `canSuggestPlan` withholds the offer until there are 10+ expenses and no plan
yet. `SuggestedPlanCard` presents it on Budget. Hidden categories are filtered
out, so no limit can land on the plan without a row anywhere to change it.

There's a third way in as well: **"Have a look around first"**
(`startLookingAround()`) fills the app with a worked example, and
`discardSampleAndStartOver()` throws it away, so a first real entry never lands
in a demo household next to Sam's rent.

**`LogView` has filters and edit.** Kind (`All` / `Spending` / `Income`) and
per-person chips, both view-local; tapping any row opens `AddSheet` in edit mode.
Delete is no longer the only verb.

**Search is still missing**, and that part of the original bullet stands. The
filters answer *who* and *which direction*; they don't answer "what did we pay
that plumber". That question gets more common the more history there is — which
is precisely when scrolling stops being an answer.

*Update, 4 August 2026 — search landed.* A field above the filters matches place,
note, category label, person, mood, and the amount as typed: "26" finds a $26.00
lunch, because bare digits are what somebody actually types. Category and person
are searchable even though neither is in the entry's own text, since "which
category" and "who" are exactly how people describe a purchase they're trying to
find again. The matching lives in `AppModel.search(_:monthOnly:)` rather than in
the view, because the full ledger is `AppModel.allEntries` and is deliberately
unpublished — the Log screen only ever holds the selected month.

Scope turned out to be the actual design decision. Searching only the month on
screen answers the plumber question by luck of which month happens to be
showing; silently widening to every month would file March's dinners under a
July heading with nothing to explain why. So it stays inside the selected month,
and when nothing matches there the empty state says how many matches sit
elsewhere and offers to widen — an offer taken by the user, not for them. Once
widened, day headings switch from "Yesterday" to the full date, because across
months a weekday names nothing.

**The "together" half.** Entries carry a free-text `note` in the spender's own
words, and anyone can react to one: `ReactionKind` is four options (`heart`,
`thumbsUp`, `flame`, `smile`), one per person per entry, tap-again to clear.
Reactions are their own `CDReaction` rows rather than a field on the entry, so
two people reacting from two phones merge instead of overwriting each other.
`EntryRow.showsSocial` keeps notes and reactions off Home, where the list is a
glance, and on in the log, where it's the shared space. `LogView` also opens with
an ambient presence line — overlapping avatars plus "Alex added something today"
— which reports that somebody is keeping up their end without naming a figure.
That distinction is the whole design: company, not surveillance.

*Added 4 August 2026 — savings goals.* `Goal` is deliberately the mirror image of
`Loan`: both are a balance moving toward a number, which is why the "Saving for"
card sits directly above "Owed" on Budget, and why a goal is typed in by hand the
way a loan is. There is no bank connection, so the app holds the figure it was
given and never claims to know a balance it wasn't told.

The tempting alternative was to derive progress from entries filed under Savings,
and it doesn't survive contact with a second goal: nothing in a transfer says
which goal it belonged to. Attributing it would be a guess, and a progress bar
built on a guess is worse than one that asks — so contributions are recorded
explicitly, via a top-up sheet of their own. That separation is the point. Adding
to a goal is the frequent action and rewriting its target is the rare one, and
they shouldn't share a screen where a slip does the wrong one.

Both the deadline and the monthly contribution are optional, and `paceLabel(on:)`
says the most useful true thing the user has given it the means to say — months
to go at the current contribution, or what has to go in monthly to make a date,
or just what's left. A form that demands a deadline gets an invented deadline,
which then drives every "you need $N a month" line underneath it. The picker
opens six months out rather than today for a related reason: a deadline of today
contains no months, so the pace line falls back to the open-ended answer and
switching the toggle on appears to do nothing.

`CDGoal` marks name, target, saved and contribution as `secret()`, so they ride
in CloudKit's `encryptedValues` alongside the loan figures rather than sitting in
the record's plain fields. The reasoning is on `CDModel.secret(_:_:)` in
`Persistence.swift`: identifiers and flags stay in the clear because predicates
need them, and what a thing costs does not.

*Updated 28 August 2026 — goals now reach the plan arithmetic, by being named
in it rather than subtracted from it.* The gap recorded below under "Still open"
was that a monthly contribution reached nothing outside its own sheet: Home said
one thing, Goals said another, and both were on screen.

Folding the contribution into `committed` was the obvious fix and is the wrong
one. Nothing has left the account — a contribution is an intention, and the app
never saw a debit — so deducting it would have the app inventing a transaction
to make its own arithmetic tidy. That is the same move `Goal` already refuses
when it declines to derive progress from entries filed under Savings, and it
fails in the direction that matters: it shrinks someone's spending money on the
strength of a number they typed once and may never have acted on.

So `promisedToGoals` is stated beside the spending figure and never inside it.
Home carries it under safe-to-spend (a card in anti-budget mode, one line in the
full view), Budget carries it under the planned total in the same position as
the rollover note, and the Goals sheet says from its own side that a monthly
figure is a plan rather than a transfer. `funLeft`, `left` and `plannedTotal`
are untouched, so every streak, badge and forecast reading them still measures
what was actually spent.

Two details worth keeping. `promisedToGoals` counts **open goals only** —
`monthlyGoalContributions`, which the Goals sheet still uses to report what was
set up, sums all of them, and a reached goal that went on claiming its old
contribution would overstate the promise every month afterwards. And every
placement is guarded on `hasPlan` as well as on the promise: the whole point is
to relate the promise to what's free to spend, and with no limits set there is
no such figure — "more than the $0 free to spend" is a verdict on somebody who
has simply not filled anything in yet. The Goals sheet's own line is ungated,
because what a monthly figure *means* is true with or without a plan.

*Added 22 September 2026 — a review pass against the running app.* Most of it
was the same finding in different places: a figure computed one way on one
screen and another way beside it.

- **Entries have a day.** Every entry used to be filed under the day it was
  typed in, so last night's dinner logged over breakfast landed on the wrong
  day, in the wrong streak, and at month end in the wrong month. The add sheet's
  details now open with Today / Yesterday / Earlier (a calendar that stops at
  today), and the folded summary line always names the day — in the accent
  colour when it isn't today, because the day deliberately survives "Add
  another": catching up on a weekend is a run of entries on one earlier day.
  Knock-on decisions: the presence line judges "added something today" by
  `createdAt`, not by the day filed under; a repeating item logged late takes
  the *entry's* month as `lastPostedMonth`, so last month's rent entered now
  still lets this month's post itself.
- **`daysLeft` counts today.** It counted from tomorrow, which made the 29th and
  the 30th both "1 day to go" and overstated the weekly figure by a day's worth
  (a tomorrow-onward daily allowance times a today-onward count of days). Ask
  already counted today. The early-month guard in `Copy.summary` moved from 24
  to 25 to keep the same five quiet days.
- **"vs last month" is like for like.** A month in progress is compared with the
  previous month *up to the same day* (`previousSpentToDate`), and not at all
  for its first four days. Against last month's whole total, every month read
  as a steep drop, in the encouraging colour, until its final week.
  `previousSpent` stays whole, because the rollover needs the finished month.
- **One-offs are out of every spending figure, not most of them.** The trend
  chart, the closed months the badges judge (which read from the chart's
  history, so the month with the laptop lost "Under budget" after the fact),
  "gone so far this week", suggested limits, and Ask's answers all counted them
  while Home didn't.
- **Suggested limits are averaged over time, not calendar months.** A household
  that started on the 12th counted as having a month behind it and was offered
  limits the size of a fortnight's spending — the first-month failure the 10%
  headroom exists to prevent. Variable categories now divide by days covered;
  fixed ones by the months they appeared in (rent logged in someone's first
  fortnight shouldn't come back as two rents a month); and `canSuggestPlan`
  waits for fourteen days as well as ten entries, which is what the copy has
  always promised.
- **Wins describe the live month from every month.** `dailyAllowance` read the
  *selected* month's plan and length, and the closed months came from a history
  ending at the selected month, so stepping back to March changed the streak
  and made "Three in a row" come and go.
- **No plan, no pretend plan.** Budget without limits drew "Planned total $0",
  a full bar and "$0 left"; each unlimited category drew a full bar too. It now
  shows what's been spent and nothing to measure it against, and bars appear
  only where there's a limit for them to be a share of. The streak copy stopped
  inviting people to "stay under $0 today", and Home's no-plan sentence stopped
  restating the total printed directly beneath it.
- **The simplified view talks about the fun money throughout.** Its sentence
  and weekly line quoted the whole plan — "$1,178 left" over "Free to spend
  $646", and a week's allowance larger than everything the screen said was free
  for the month. On a closed month it no longer shows days left.
- **Budget leads with the limits.** They sat under five cards of settings and
  side-ledgers, so the thing the header tells you to tap was the thing you had
  to scroll to. Repeating, goals, debts, rollover and "was this month strange"
  now follow the categories; rollover is hidden without a plan to roll over.
- **A Budget bar keeps its category's colour past the limit.** It turned
  `Palette.over` — the exact coral of Housing — which broke §1's rule and made
  an overspent Fun bar read as Housing. Past the limit is now an icon and the
  words, and the accessibility statement, which had described the §1 design (cap
  marker, overage tail, an amber drift state) as shipped, now describes what
  actually is. The marker and tail are still the plan; see the order of work.
- **The accessibility sizes, checked on screen.** Rows pairing a name with
  figures broke the name mid-word ("Housi" / "ng") and wrapped fixed-width share
  columns ("62" over "%"); log entries truncated to "Par…"; the month stepper
  broke "Septemb" / "er". `AdaptiveRow` (`Comfort.swift`) puts the figures on
  their own line past `prefersStackedLayout`, `figureColumn` lets a share column
  grow instead of wrapping, log rows drop their controls under the text, and the
  stepper falls back to "Sep 2026". The tab bar also gained a minimum height: at
  the *smallest* sizes it was shorter than the add button, sat centred in the
  taller box, and let the list show through beneath it.

*Added 2 October 2026 — the roadmap, first steps.* The app has a test target
now (`Even KeelTests`, Swift Testing, hosted in the app, in-memory store), and
changes from here on are expected to arrive with tests.

- **Bills still to come are out of the daily figure.** `left` is the plan minus
  what's been spent, and a bill due on the 20th hasn't been spent on the 3rd, so
  "a day from here" spread the rent across the month's days until the day it
  posted. `AppModel.billReserve` now holds each unposted recurring bill back
  from `safeDaily` (and from `funDaily`, for bills in variable categories), and
  Home says so in a line under the figures: "A day from here leaves out $60 for
  Meal kit on the 5th." Three choices in it:
  - *Only the daily figure moves.* "Left to spend" is still plan minus spent,
    because that is what Budget shows against the planned total and two screens
    disagreeing about one word is worse than one figure needing a footnote.
  - *A bill is held against its own category's remaining room.* One filed under
    a category with no limit was never in the plan, so the plan holds nothing
    back for it.
  - *This is the opposite call from goals, on purpose.* A goal contribution is
    an intention the app never sees happen, so it is named and not subtracted
    (28 August, above). A recurring bill is an entry the app will write itself.

  What this doesn't do is treat the unspent part of a **fixed category** as
  spoken for when there's no recurring item behind it — $400 planned for Savings
  with nothing transferred yet still counts toward the daily figure. Doing that
  would make the full view's daily number equal the simplified view's, which is
  probably right, and is the same fixed-versus-variable decision as the streak
  (see "Still open").

- **More badges, and badges that stay earned.** Six became sixteen (seventeen
  on a shared budget), in four groups: getting going, inside the plan, saving,
  together. The additions lean toward what the roadmap asked the feature to
  encourage — a first limit, a repeating bill, a savings goal, a goal half
  reached, a goal reached, a month that kept more than it spent, a challenge
  seen through, six months running. The rules changed with them:
  - *A badge is asked of the whole ledger.* "Clean week" meant "the current
    streak is seven or more", so it was handed back on the 1st of every month
    when the streak restarts, and "Under budget" lapsed the month after a bad
    one. Both are now the best there has ever been (`Wins.bestStreak`, the
    longest run of months), computed over every month with entries rather than
    the six the trend chart keeps. The live streak is unchanged.
  - *An empty stretch earns nothing.* A day without spending still counts, but
    only between days the ledger was in use. Before this a budget created with
    limits held "Under budget" and "Three in a row" before its first entry
    (five empty months behind it, each "inside the plan"), and a limit set on
    the 20th of a first month started the streak at twenty.
  - *Locked badges say how far along they are*, where that's a count: "6 of 10",
    with a bar. The six that are yes-or-no say nothing.
  - *A newly earned badge is pointed out once.* Home's wins line turns teal and
    names it; the sheet tags it "New"; opening the sheet clears it. No
    notification — the roadmap rules those out, and this is news, not a nag.
    The only state behind it is which badges this device has already shown
    (`BudgetStore.seenBadges`, per budget, in UserDefaults like the other
    per-device facts). What's *earned* is still derived, every time. Whatever
    is already earned when a budget is first seen is taken as read, so an
    update doesn't announce a year of old badges at once.
  - Home's line used to read "Latest badge: …" and named the last badge in the
    list, not the last one earned. Nothing knows when a badge was earned, so it
    now says "8 of 17 badges earned".

  Two limits worth knowing. A badge derived from something deletable goes with
  it: delete the finished goal and "Goal reached" locks again. And the streak
  itself still can't run past the end of a month, because the allowance it's
  measured against is a month's — best-run is how that stops costing badges,
  but "23 days in a row" on the 3rd isn't a thing this can say.

### Mechanics that shipped undocumented

Most of these are one idea: **a budget you've broken should offer you a move, not
just a verdict.**

- **Undo on every destructive action.** `AppModel.UndoableChange` covers nine
  cases — deleted entries (with their reactions), edits, recurring items, loans,
  members (with all their entries), cap changes, cap moves, and category edits
  and deletions. Stored as data rather than closures, so nothing captures `self`
  and the pending change stays inspectable. The offer stands 12 seconds, up from
  7: the window has to cover noticing the toast, reading it, deciding, *and*
  reaching the button, while it covers part of the list the whole time. The point
  isn't recovery — most deletions are deliberate — it's that people tap and
  explore more freely when a mistake visibly costs one tap.

- **Move money between categories.** `MoveMoneySheet` reallocates headroom from
  one category to another for the selected month, prefilled with exactly the
  shortfall. The plan total never changes, and that's what keeps it honest — it's
  a reallocation, not a quiet raise, so a household reaching for it repeatedly
  can still see the overall figure holding steady. With every other category
  already spent up, it says so and suggests raising the limit directly instead.

- **Rollover.** Off by default, toggled on Budget. What last month left on the
  table carries into this one (`AppModel.rollover` → `plannedTotal`), current
  month only, and **only ever positive** — carrying an overspend forward would be
  a punishment mechanic, and this exists to be the opposite of one.

- **Unusual months.** A month can be flagged with a reason (`markMonthUnusual`,
  `UnusualMonthSheet`: seven presets plus free text). It keeps its entries and
  its totals — it happened — but drops out of streaks, badges and the
  month-over-month comparison, and `monthOverMonth` returns `nil` when either
  side of the comparison is flagged. The argument is arithmetic before it's
  kindness: one month with a deposit and a moving van in it sits in the trailing
  average for the next six, and the app spends that whole stretch reporting a
  decline that never happened.

- **One forgiven day in the streak.** `Wins.graceDays = 1`. A single
  over-allowance day is absorbed inside a run; a second ends it. The forgiven day
  is carried, not credited — it doesn't extend the count — and `graceUsed` is
  surfaced so the next slip doesn't read as an unexplained reset. Without it the
  first dinner out in a good fortnight zeroes the counter, and a counter that
  punishes one ordinary evening gets ignored by about the third time it happens.

- **Limit alerts are opt-in.** They used to be on for everything from first
  launch: the app's loudest possible voice, carrying its least welcome message,
  unprompted. `limitAlertsEnabled` is now off until asked for, the system
  permission prompt is attached to the user turning it on rather than to launch,
  and each category can be muted individually (`Notifier.setMuted(_:for:)`) —
  health being the obvious case where an unsolicited push lands worst. Raising a
  cap clears that month's fired flags, so new headroom can alert on its own
  terms.

- **Progressive tab disclosure.** `AppModel.visibleTabs` starts at Home and Log.
  Budget appears once there's a plan or three entries, Stats at five. Both stay
  reachable from Home before that, so nothing is actually locked away, and
  `revealedTabs` makes a revealed tab permanent — having one vanish again under
  someone who just used it would be worse than never hiding it. `reload()` moves
  off a tab that's just been hidden rather than leaving it selected.

- **Dynamic Type throughout.** Every font was a hardcoded `.system(size:)`, which
  silently ignores the text size the user chose — in a money app, for the users
  most likely to have changed it. `.appFont()` (`Comfort.swift`) is the drop-in
  replacement: `@ScaledMetric` against a text style picked by size band, so a
  9.5pt tab label scales harder than a 44pt balance and the hierarchy survives
  instead of collapsing into one size. `mono()` gained `lineLimit(1)` and
  `minimumScaleFactor(0.5)`, because an unconstrained "$1,965" breaking after the
  comma isn't a degraded reading of the number — it's a different number.
  Layouts that can't survive the top of the range switch rather than truncate:
  `prefersStackedLayout` turns `StatRow`'s three columns into rows, and
  `prefersPlainList` swaps the bubble cloud for the honest ranked list §3 asks
  for.

- **Reduce Motion, honoured.** `Comfort.swift`'s header had claimed the app gave
  "motion that stops when they've asked for less of it" since the comfort pass;
  nothing in the target read the setting, so for a year that sentence was just
  aspiration. `withAppAnimation`, `.appAnimation(_:value:)` and
  `Binding.appAnimation` are the drop-in replacements, in the same shape as
  `appFont`. The rule they encode is that **Reduce Motion objects to movement,
  not to animation** — Apple names the cross-dissolve as the safe substitute for
  a slide, so an animation that moves, resizes or reflows is suppressed outright
  and one that only cross-fades is left alone. Hence `JoiningOverlay`,
  `PrivacyCover` and the appearance picker keep their plain `.animation`: fading
  is already the accommodation. `UndoToast` is the interesting case and doesn't
  fit either branch — it expires on a timer, so it has to be *noticed* to be
  taken, and suppressing its animation entirely would have it blink into
  existence mid-scroll. It swaps the slide for a cross-fade and the spring for a
  plain ease, since overshoot is precisely the motion being objected to. That
  also means `AppModel.dismissUndo` must keep animating, and it carries a comment
  saying so — routing it through `withAppAnimation` would take the fade away
  from the one view that still wants one.

Two further changes landed immediately after the pass and belong here too:

- **Categories are user-defined.** `CategoryRegistry` replaces the fixed eight,
  which can now be added to, renamed, recoloured and hidden. §1's bucket table is
  therefore the *seed* set, not the whole set. Colours come from a closed list of
  the thirteen pairs already measured in §4b rather than a free colour well: a
  free picker would let someone choose a hue with no verified light counterpart,
  which fails in exactly one direction — the light scheme, on somebody else's
  phone, where the person who chose it never looks.

- **Export and erase.** `DataSheet` puts both on one screen deliberately. An app
  that keeps everything on-device has to let you take it away *and* destroy it,
  or "we never see your data" just means "you can't leave". Erase requires typing
  `DELETE`, since a destructive-role button is one stray tap away and a word you
  have to spell is not.

### Still open

- **Home and Stats still overlap.** Home now opens with a plain-language summary
  sentence rather than a large number and a red badge, and leads with
  safe-to-spend wherever there's a plan — which is what this section asked for.
  But the bubble cloud is still on Home, directly above the same "where did the
  money go" material Stats covers retrospectively. Moving it (§3) is what
  actually separates the two questions; until then the split is softer than it
  looks. Folding Budget into Stats still gets to three tabs.
- ~~**No search in the log.** As above — the filters don't reach it.~~ Done
  4 August 2026 — see the update under "Settled" above.
- ~~**Goals don't reach the plan arithmetic.** A goal's monthly contribution is
  displayed on its own sheet and nowhere else — it isn't in `committed`, so it
  doesn't reduce `funMoney`, and it isn't in `plannedTotal` or the forecast.~~
  Done 28 August 2026 — resolved in the direction this bullet suspected was
  right: named beside the spending figure, not folded into it. See the update
  under "Settled" above.
- **No shared-vs-personal split, and no settle-up.** Notes, reactions and
  presence made the log feel shared; none of them answer "we each put in $X, so
  who owes whom". `SplitBar` still reports proportions of spending, not balance.
  This is the last structurally missing piece of the differentiator.
- **Fixed bills break the streak.** Noted 22 September 2026. The streak compares
  each day's *total* spending with the whole plan spread evenly, so the day rent
  lands is always over the allowance and uses up the forgiven day, every month.
  It's §2's fixed-vs-variable problem again. The obvious fix — variable spending
  against a variable-only allowance — is honest but much harder to keep (the
  sample household's 20-day streak becomes 7, because a normal grocery run
  outspends a day's fun money). A cumulative "days on pace" run would be
  smoother. Either changes what the streak means, so it's a decision rather than
  a fix.
- **No way from a category to its entries.** Home's rows open Stats and Stats'
  rows open nothing, so "where did the $400 of Food go" is answered by typing
  "Food" into the log's search, which also matches places and notes containing
  the word. A category filter in the log, reachable from both, would close it.

## 6. The app icon

### Paper Sail · 14 December 2026

The three 1024×1024 PNGs in `AppIcon.appiconset` are the current masters.
The default and dark versions use the approved daylight and moonlit artwork.
The tinted version uses the simplified sail in greyscale so iOS can apply
the chosen tint. Mint is the example colour in the mockup.

### Previous ledger icon · August 2026

The SVGs and measurements below describe the retired ledger design only.
Do not use those SVGs to regenerate the Paper Sail PNGs.

Redrawn 13 August 2026, alongside the rename to Even Keel. Three 1024×1024
masters — default, dark, tinted — each generated from an SVG kept beside it in
`AppIcon.appiconset`. `actool` ignores the stray `.svg` files without warning,
and keeping master and output in the same directory is the only thing that
reliably stops the two drifting apart.

### The two decisions worth recording

**The `$` is gone.** The old mark led with a US currency glyph. Nothing else in
the app is currency-specific — amounts format from the device locale — so the
icon was the one place that told a non-US user this app wasn't meant for them.
The replacement is two overlapping cards of ledger rows sharing a single total:
the same "two people, one budget" claim, made without picking a currency.

**The light icon deliberately does not use `Palette.teal`'s dark value.** §4b
records why: `#5EEAD4` lands at 1.3:1 on white and is unusable as an icon. The
light master runs its gradients down to `#107F6E` and `#2B7E5A` — the *derived
light* values of `teal` and `green` from the §4b table — and the dark master
runs down to `#5EEAD4` and `#3FB984`, the dark ones. Backgrounds are
`Palette.screen` in each scheme. So the icon obeys the same derivation rule as
the UI, and nobody should "correct" the light variant back to brand teal.

| | Left card | Right card | Background |
| --- | --- | --- | --- |
| Light | `#159785` → `#107F6E` | `#4BBE92` → `#2B7E5A` | `#F4F5F9` |
| Dark | `#5EEAD4` → `#23BFA8` | `#67DFA8` → `#3FB984` | `#141620` |

Each gradient terminates on a documented palette value; only the bright end of
each is new.

### Known gap: the light variant is much weaker than the dark one

Sampled from the rendered PNGs — ink against the card immediately beside it,
which is what the eye actually resolves:

| Element | Light | Dark | Tinted |
| --- | --- | --- | --- |
| Ledger rows | 2.80–3.80 | 7.46–9.04 | 14.19 |
| Centre seam | 2.52 | 8.75 | 14.19 |
| Shared total | 3.58–3.98 | 7.31–7.80 | 14.19 |
| Right card vs screen | 2.67 | 9.64 | 14.19 |

WCAG's 3:1 bar for non-text graphics doesn't formally bind an app icon, but it
is the only objective yardstick available, and in light the seam, the top-right
ledger row and the right card's own silhouette all sit under it. Dark clears it
roughly three times over. The cause is step 2 of §4b working against us here:
the bright end of each light gradient is chosen for prominence rather than for
contrast with the ink drawn on top of it, and the ledger rows sit in the
brightest corner of the canvas. Darkening the two bright stops — or shortening
the gradients so the rows fall on the darker half — would close it. Not done,
because it changes the mark's appearance and that is a taste call, not a
measurement.

### Two smaller things, both left alone

**A 6 px notch at the seam.** Both cards use `rx=136`, so the union silhouette
dips about 6 px where they meet, top and bottom — 0.6% of the canvas, invisible
at any size iOS actually draws, most noticeable in the tinted variant where the
two cards share one flat fill.

**The tinted plate isn't strictly greyscale.** `#202431` carries 17 points of
RGB spread where Apple's guidance says grey. iOS maps the variant by luminance,
so the rendered result is identical; it's a spec nit with no visible effect.

### The cost

Full-canvas diagonal gradients don't compress. Compiling the catalog with
identical flags before and after: 799,096 → 2,081,208 bytes, a 2.6× increase and
now the dominant asset in the app. (The absolute figure moves with the thinning
flags Xcode passes; the ratio is the durable part.) Flattening the two
backgrounds to solid colours would reclaim most of it and cost little — the
gradients read as texture, not as information. Worth doing if binary size ever
becomes a question; not worth doing on its own.

## 7. The native pass

Written 31 October 2026, on the complaint that the app felt like the flat-UI era
and like an Android port. Both were accurate, and both had specific causes.

**What made it read as a port.** A square floating action button centred in an
opaque bottom bar is Material's layout, not iOS's. There were no navigation bars,
so titles scrolled away and nothing collapsed. Nearly every destination was a
bottom sheet, so there was no push and no swipe back; on iOS a sheet means "finish
this and come back", and using it for places taught the app the wrong grammar.
Rows were outlined cards rather than grouped rows, filters were Material chips,
and each log row carried its own ✕ where iOS would have a swipe. Money was set in
SF Mono, which read as a terminal, and body text sat at 12–14pt beside a system
that uses 15–17pt.

**Principle: stop drawing what the system draws.** The system's versions come with
behaviour no hand-built copy would keep up with. Replacing `BottomBar`, `SideBar`
and `VerticalBarEdgeReader` with `TabView` was the clearest proof: on iPhone Duo's
outer display iOS now stands the whole bar on its end, Add included, with no code
here at all. Custom glass is used nowhere on content. Apple's adoption guide
(`technologyoverviews/adopting-liquid-glass`) is explicit that Liquid Glass is the
navigation layer and that custom uses should be rare, so cards stay solid and
glass only appears on bars, sheets and the buttons floating over them.

**Add.** `TabRole.prominent` on iOS 27 sets one tab apart as its own round control
at the end of the bar, and it stays when the bar shrinks on scroll. iOS 26 only
gives that treatment to `.search`, so that's the fallback there. The tab is never
selected: `TabSlot.add` opens the add panel and leaves the selection alone.

**Places push, jobs are modal.** `Route` lists the places: wins, insights,
challenges, repeating, goals, owed, categories. Each tab owns a `NavigationStack`,
so leaving one mid-scroll or three screens deep and coming back finds it unchanged.
Forms stay modal, with save in the bar as `ConfirmItem`. At the bottom of the form
the keypad used to cover it. The type names still say `Sheet` for the ones that
now push, because this document and the code's history use those names.

**The scales.** Everything comes off `Space` and `Radius` in `Theme.swift`.
`appFont` keeps its call shape but lands every nominal size on an Apple text style
a step up, which brought the whole app onto one type ramp without touching call
sites. `mono` keeps its name but uses SF's tabular digits, with the rounded design
for hero figures. Hairlines around cards are gone: at 1.09–1.38:1 they were never
contributing as an accessible boundary, and outlines were much of the flat look.

**Adaptive means measured, not size classes.** `CardFlow` lays cards out in as many
columns as the width it was actually given can hold, packing each into the shortest
column. A size class can't do this: a sidebar, a pinned panel or a resized window
can leave a "regular" scene with a phone's width of content. On a phone it's a
`VStack`.

**Panels.** A list of panel-framework features (PanelKit's, archived in 2019,
iOS 10 and UIKit) prompted this question, and most of what it offered is now
built in, so nothing was added. Pinned and resizable with limits: `.inspector`
with `inspectorColumnWidth(min:ideal:max:)`, which is how Add appears on wide
displays. Floating over content: sheets at `.medium`. Keyboard avoidance and
popovers: the system. Restoring the arrangement: `@SceneStorage` for the tab, and
iOS itself for the column. Free dragging of panels was deliberately left out. It
suits a canvas tool, and on a phone it would be the opposite of the brief.

**Things that bit, worth keeping.**

- `minimumScaleFactor` reads height as well as width. `CardFlow` originally placed
  subviews with the exact height it had measured, which turned that height into a
  constraint, and figures across the app shrank to half size to "fit". It now
  proposes the width and leaves height open.
- iOS writes `true` into an inspector's `isPresented` binding while setting a scene
  up, if it remembers the column being open. A two-way binding opened the add panel,
  keyboard included, on launch. `AddPanel`'s binding only ever closes.
- `contentMargins` on a `List` loses its trailing side beside a pinned inspector.
  `listColumn` uses `safeAreaPadding` at regular width for that reason.
- `tabViewBottomAccessory(isEnabled:)` needs 26.1, so `ClassicTabs` covers 26.0 too.
- Toolbar content renders with vibrancy, which blends overlapping views. The avatar
  stack needs `drawingGroup`, not `compositingGroup`.

**Not done.** The trend chart on Stats is still hand-drawn rather than Swift Charts.
iPad isn't a shipping target, though the layouts are ready for it: see the
accessibility statement's "iPhone only". `UICloudSharingController` and the export
share sheet would need checking there first. The `ClassicTabs` path has been run on
iOS 27 with the check forced off, not on a real iOS 17 or 18 system, because no such
runtime is installed.

## Suggested order of work

1. ~~Fix `Palette.muted` and `Palette.sub` contrast in the dark scheme.~~ Done —
   see §4c. Every neutral now clears AA in both schemes.
2. Split `Status` from `Bucket` in `Theme.swift`, add the no-shared-hex test.
   Worth adding a contrast test alongside it: assert the neutral ladder is
   monotonic in L\* and that every rung clears 4.5:1 on `card` in both schemes.
   §4c leaves `muted` sitting exactly on that floor, so it can't absorb a nudge.
3. Add `cadence` to `Bucket` and the `PaceState` computation to `AppModel`.
4. Rebuild the Budget row with cap marker, overage tail, and status line.
   Partly done 22 September 2026: the fill no longer turns to `over`, and past
   the limit carries an icon and words. Marker and tail still to build.
5. Rebuild Home to lead with pace and safe-to-spend; move bubbles to Stats.
6. ~~Replace the donut with the sorted stacked bar.~~ Done — `CategoryCard` on
   Stats. See §7.
7. Then the pace line chart, once the fixed vs variable question is settled.
