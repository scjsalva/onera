# Onera

Shared expenses, settled without the spreadsheet.

A Rails monolith for splitting costs across groups and people: multi-payer
expenses, four ways to split them, balances held per currency, and a settle-up
flow that decides when — and whether — anything gets converted.

Vue is embedded in the Rails app for the interactive parts. There is no
separate frontend, no API-only backend, and no SPA.

---

## Running it locally

Requires Ruby 3.4.13, Node 22, and PostgreSQL.

```bash
bundle install
npm install
bin/rails db:prepare   # creates, migrates, and seeds
bin/dev                # Rails + Vite together on :3000
```

Sign in with any of the seeded usernames — `scjsalva`, `cnasayao`,
`ljvalencia`, `kaflores`, `egblance`, `aegonia` — and the password
`password`.

`db:prepare` loads reference data (currencies, categories, exchange rates) and
the accounts. Demo groups and expenses are opt-in:

```bash
SEED_DEMO_DATA=1 bin/rails db:reset   # sample trips, mixed currencies, settlements
SKIP_DEMO_DATA=1 bin/rails db:reset   # accounts and reference data only
```

## Accounts

Sign in with a **username**, or an email once you've added one. Email is
optional for using Onera but required to recover an account — a username is
visible to everyone in your groups, so allowing a reset against one would let
any member start a recovery for anybody else. The app asks for an email once
per sign-in until you give it.

**There is no public sign-up.** Someone already inside shares an invite link
and the new person creates their own account. The link is built from the
request, so it is correct on localhost, on a preview deploy and in production
without anything to configure.

**Password recovery is by offline codes**, not email. Ten single-use codes,
shown once when generated, redeemed against your email address. This is why
the app is useful the moment it's deployed: no mail service, no domain
verification, no deliverability problems. Only digests are stored.

Lost both password and codes? From a console:

```bash
bin/rails onera:codes ONERA_USERNAME=scjsalva      # what they have, and what is spent
bin/rails onera:password ONERA_USERNAME=scjsalva   # issue a new password
```

The seeded accounts and their `password` password exist in development only.
A deployed instance starts with no accounts at all — see `docs/deployment.md`.

**Closing an account** anonymizes rather than deletes. Expenses and
settlements point at the user row, so removing it would either orphan
financial history or cascade a delete through records the app promises never
to destroy. Name, email and birthday are erased; the person becomes "Removed
person 3", keeps their own number and colour so two of them are never alike,
and can never sign in again.

`Current.user` was the seam all of this hung on. Introducing real
authentication changed one line — where it gets set — and nothing in the
financial domain at all.

## How money works

Three rules the rest of the app is built on.

**Nothing is stored as a float.** Every amount is an integer count of minor
units alongside a currency whose `exponent` says where the decimal point goes,
so ¥ (no decimals) and ₱ (two) need no special cases. `MoneyAmount` wraps it.

**Splits always reconcile.** `SplitCalculator` divides a total by the largest
remainder method: floor everyone's exact share, then hand the leftover minor
units to the largest fractional parts, earliest participant first. ₱100 across
three people is ₱33.34 / ₱33.33 / ₱33.33 — never ₱99.99. The tie-break is
deterministic, so editing an expense doesn't reshuffle who absorbed the odd cent.

**Balances are derived, never stored.** Every figure comes from expenses,
payers, splits and settlements at read time. There are no balance columns to
drift out of sync, and any total can be rebuilt from the ledger.

## Currencies

Currency precedence is: **the group's currency where there is a group, the
owner's own currency otherwise.** Groups have a primary currency (default PHP,
changeable per group); each person has one too, used for their own cross-group
totals and for personal expenses.

Balances are held **per currency**. A trip with yen and peso expenses carries a
yen balance and a peso balance, and neither is converted into the other. That's
the honest representation: a debt incurred in yen is a yen debt.

Conversion therefore happens twice, for two different reasons:

1. **At entry, as a guide.** Typing a foreign amount shows a quiet
   "about ₱3,276" underneath. It is recalculated on every edit, labelled as an
   estimate, and the money does not follow it.
2. **At settle-up, as the decision.** Consolidating locks one rate per currency
   onto the underlying expenses — the expense, its payers and its splits are all
   restated — and stamps `rate_locked_at`. From then on that rate is frozen: no
   later rate movement rewrites it, and editing the expense reuses it.

Consolidating is optional. Settle-up offers two routes: pay each currency
separately and convert nothing, or convert everything into one currency
(defaulting to the group's, editable at that step).

Rates come from the `exchange_rates` table. The first time a date is needed,
`LiveRates` pulls the European Central Bank's reference rates for it from
[Frankfurter](https://frankfurter.dev) — free, no key, nothing to set up — and
stores them, so the rate behind every figure stays on file. There is no
schedule, since the free host sleeps; if the feed is unreachable the older
rates in the table are used. Pairs are triangulated through PHP, and
`LIVE_RATES=0` turns the fetch off.

## How it moves

Turbo Drive swaps pages in place, so navigating does not flash white, lose
your scroll position or re-fetch avatars. Pages cross-fade while the top and
tab bars stay put.

On a phone it takes gestures, not just taps:

- **Swipe an expense row** left to edit, right to void. A long swipe fires
  straight away; a short one rests the row open so you can tap the action.
- **Hold a row** for the same actions, for anyone who would rather not swipe.
- **Pull the add button upward** to open the composer. It follows your thumb
  and springs back if you let go early.
- Haptics where the device offers them, and every animation collapses under
  `prefers-reduced-motion`.

## Paying for a stretch of dates

A payment, in a group or directly between two friends, can say which expenses
it was for by date, both ends inclusive. Choosing the dates fills in the
amount: what one owes the other for expenses dated in that range, net of
anything owed back and of payments already made for overlapping dates.
Installments count by their date even before it arrives, so the coming months
can be paid ahead. The amount stays editable, and balances never look at the
dates: a payment always reduces the whole balance between the two people.

Payments between friends live under **People → Payments**, and each person
you owe or who owes you has a button to settle it there.

## Receipts and proof of payment

Every payment has its own page, and recording one lands there. **Download
receipt** draws the payment as a PNG in the browser - amount, who paid whom,
date, method, the dates it covers, the note - and hands it to the share sheet
on a phone or downloads it elsewhere. Nothing is generated on the server.

Pictures of a payment made outside the app (a bank or e-wallet receipt) can
be attached, up to five per payment. The browser shrinks each to at most
1600px and re-encodes it as a JPEG of a few hundred kilobytes before sending,
and the server refuses anything over 1 MB or not an image. They are stored in
Postgres, because the host's disk is wiped on every deploy; at that size
Neon's free 0.5 GB holds a couple of thousand alongside the data. Anyone who
can see the payment can see and add pictures; only whoever added one can
remove it.

## The timeline

A group's Expenses tab and the global list interleave settlements with
expenses, in one chronological list. The order is the story — two expenses,
then somebody paying somebody back — and splitting them across tabs made you
reconstruct it in your head. Settlement rows are tinted and inset so they read
as something that happened *between* the expenses rather than as one of them.

Filters that describe an expense (a category, a currency, who paid) hide the
settlements, since those filters have no meaning for a payment.

## Installments

Any expense can be paid monthly: tick it in the form, pick the number of
months, and the date becomes the first one. Every installment is written
straight away as an ordinary expense dated the day it falls due, because the
free host sleeps and nothing could be relied on to create one later. An
installment counts towards balances once its date arrives, which is worked
out when a page is read.

The whole expense is split once and then spread over the months, so no month
and nobody's share drifts by a rounding cent. Editing any installment edits the
plan: months are rewritten in place, ones past a shorter plan are voided, and
voiding one voids them all. Lists show what has arrived plus the first month
of a plan that has not started; the expense page shows the full schedule.

A fee or charge (a processing fee, late interest) can be put on top of any
month. It is shared and paid in the same proportions as the plan, kept with
the plan so editing regenerates it, and shown against its month.

## Archiving a group

For a trip that is over. From **Settings** inside a group:

- It moves to Archived in your groups list and stays readable.
- Nobody can add expenses or record payments in it.
- Anything still unsettled stops counting towards what you owe or are owed.
- Its spending still appears in your insights — it happened, after all.
- Everyone in the group is told.
- You can reopen it from the same place, and everything comes back.

A group holding any money is archived rather than deleted, whichever button
was pressed. Only a group with nothing in it can actually be deleted.

## Nothing is deleted

Expenses and settlements are **voided**, not destroyed. A voided record keeps
its row, stays visible, is clearly marked, and stops counting towards balances.
Every create, edit, void and rate lock writes a `Revision` snapshot and an
`ActivityEvent`, so any historical figure can be explained.

Debt simplification is presentation only. Switching to the simplified view
changes what is drawn and nothing else.

## Layout

```
app/
  models/       ActiveRecord plus MoneyAmount, the value object for money
  services/     all financial logic - calculators, writers, the rate locker
  queries/      ExpenseFilter and ExpenseQuery (filtering and search, in SQL)
  presenters/   the shapes handed to Vue
  controllers/  thin; they call a service and render
  views/        HAML
  javascript/   Vue 3 components, built by Vite
```

Controllers hold no money logic. See `docs/architecture.md` and
`docs/financial-model.md`.

## Deploying

Any host that runs a container and reaches a Postgres database. What is set up
here is Render for the container and Neon for the database, both free and
neither needing a card. `render.yaml` builds the Dockerfile, runs migrations
and reference seeds on boot, and health-checks `/up`.

The database is deliberately not Render's own free Postgres: that is deleted
after 30 days, and the point is that the records outlive the trial.

A free Render service sleeps after fifteen minutes idle, so an external cron
pings `/up` every twelve minutes through waking hours — 527 instance-hours a
month against an allowance of 750. Not GitHub Actions: scheduled workflows are
best-effort and, when tried, simply did not fire. Full walkthrough in
`docs/deployment.md`.

Required environment: `DATABASE_URL`, `SECRET_KEY_BASE`, `APP_HOST`. See
`.env.example`. No accounts are seeded outside development; the first one is
made with `bin/rails onera:owner`. Demo data is opt-in via `SEED_DEMO_DATA`.

## Tests

    bin/check    # autoload, build, rubocop, brakeman, route crawl, Ruby + JS tests
    bin/e2e      # 50 browser journeys against a throwaway server and database

325 Ruby tests over the calculators, models, queries and request paths; 39
Vitest specs over the Vue layer; a route crawl; and a browser suite driving
real Chrome through the things a person actually does.

Three of those are worth knowing about. `money_conservation_test` throws
randomised awkward shapes at the ledger — totals that divide evenly by nothing,
a currency with no subunit, more payers than participants — and asserts what
must never stop being true. `query_budget_test` holds every list page to a
query count at twelve groups, so a per-group query cannot creep back in.
`foreign_key_ownership_test` walks the schema and fails if a foreign key has no
owning association, which is a delete waiting to break in somebody's hands.
