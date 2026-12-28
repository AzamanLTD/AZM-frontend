# Money lock inventory

What the member money privacy lock actually covers today, taken from
`lib/router/app_router.dart` by reading each `GoRoute` block rather than by
searching for the guard word (a search attributes a later guard to an earlier
route, which is how the first version of this list was wrong).

The rule the lock enforces: a member who has not unlocked money can still browse
catalogues, businesses, social surfaces and stories. They must not see balances,
amounts, references, saved bill details, payment initiations or receipts, and a
blocked surface must exclude that content from accessibility semantics rather
than blur it.

## How money opens and closes (owner, 25 December 2026)

- Opening the app asks nothing, and the PIN signs nobody in. There is no lock in
  front of the whole app.
- The launcher is the key. A tap while money is locked opens the **unlock page**
  (`lib/widgets/security/money_unlock_page.dart`). The phone's finger or face
  check comes first, always; the PIN pad is already under it. After success the
  page leaves, the launcher plays its unlock and its actions open.
- Money locks again when the person leaves the app: at once, unless they chose 1,
  5 or 15 minutes in Security. It also locks when somebody signs out or another
  person signs in. The phone's own check moving the app to the background is not
  leaving. Coming back never asks by itself.

One page serves everything that asks. The ways to reach it:

- `PlusLauncherTrigger`: the launcher.
- `MoneyRouteGuard`: the whole route is the unlock page until it is proved, and
  it asks at once. If money locks again while the page is open, the page is kept
  but hidden, and the unlock page rests with one Unlock button.
- `MoneyLockGate` and `LockedMoneySurface`: a section inside an otherwise
  browsable screen (`/bills` is the model case: the hub is public, `YOUR BILLS`
  is gated). A tap opens the unlock page; what was locked appears when it leaves.
- `askForMoney`, `askBeforePaying` and `askIfItIsYou`
  (`lib/services/money_unlock_flow.dart`): an act that has no page of its own.

## Acts that ask

**When money is locked** (`askForMoney`), and once more at each one when "Ask at
every payment" is on where the row says so (`askBeforePaying`):

| Act | What is asked | Where |
| --- | --- | --- |
| Open a way to pay a shop (invoice, table, stay, seat, order) | money unlocked | `pay_outside/outside_payment_flow.dart` |
| Tell the shop you have paid | unlocked, each time if chosen | the same |
| Send, withdraw, upload a proof, release or fulfil a request | unlocked, each time if chosen | `AzamanBiometricGate` |
| Accept, pay or decline money in a chat, a group or a ticket | a locked card shows no amount; the first tap unlocks, the next one acts | `chat_money_card.dart`, `chat_finance_moment.dart`, `ticket_detail_screen.dart`, `bill_pay_request_card.dart` |
| Confirm or refuse money received, a receipt or a quote between people | unlocked, each time if chosen | `external_payments/` |
| Pay a bill; pay, decline or cancel a bill request | unlocked, each time if chosen for paying | `screens/bills/` |
| Decline a money request, confirm or report a boarding or a check-in from Notifications | money unlocked | `notification_ticket.dart`, `notification_actions.dart` |
| Fund, satisfy, cancel or dispute an escrow | money unlocked | `escrow_status_panel.dart` |
| Bid in an auction, deposit to a vault, fund or withdraw a savings goal | unlocked, each time if chosen | their screens |

**Always asked afresh**, whether money is unlocked or not:

| Act | Proof |
| --- | --- |
| Change or stop sharing where friends pay you | finger, face or PIN |
| Keep money unlocked for longer; stop asking at every payment | finger, face or PIN |
| Turn two-step sign-in on (its codes open money too) | finger, face or PIN |
| Turn two-step sign-in off | its code |
| Create the first PIN | the phone's own lock, when it has one |
| Change the PIN | the current PIN |
| Turn finger or face on or off for money | the phone's own check |
| Set a password; change it | a fresh Google or Apple sign-in; the current password |
| Change a shop's payout account | its own fresh proof |
| Delete the account | password or a fresh Google or Apple sign-in |

**Never asked**: opening the app, browsing, chat, stories, saving, baskets,
placing an order that is not paid yet, friend requests, loyalty points, signing
out other devices, cancelling an account deletion.

## Guarded at the route (35 routes)

The count is the table below, row by row. `test/router/money_lock_route_coverage_test.dart`
enforces 30 of them by name; the four Bills child routes (`/bills/add`, `/bills/pay/:accountId`,
`/bills/request`, `/bills/request/:requestId`) are enforced by the Bills suite, and `/bills`
is listed because the hub itself is deliberately public with only its saved section gated.

| Route | Mechanism | Notes |
| --- | --- | --- |
| `/account/activity` | `MoneyRouteGuard` | amounts and references in the feed |
| `/bills/add` | `MoneyRouteGuard` | a saved reference is money |
| `/bills/pay/:accountId` | `MoneyRouteGuard` | quote and payment |
| `/bills/request` | `MoneyRouteGuard` | shares account details with a contact |
| `/bills/request/:requestId` | `MoneyRouteGuard` | shared bill details |
| `/bills` | hub public, `YOUR BILLS` in `MoneyLockGate` | catalogue stays browsable |
| `/pay-outside/:kind/:id` | `MoneyRouteGuard` | a bill, where to pay it and the proof |
| `/dispute/:disputeId` | `MoneyRouteGuard` | the disputed amount and its evidence |
| `/bookings` | `MoneyRouteGuard` | Orders, tables, bills and unknown tabs need an unlock. Trips, stays and the reservations shortcut use a separate travel view. |
| `/marketplace/transit/my-trips` | Open | Passengers can reach tickets and hotel stays. Payment still opens the guarded payment route. |
| `/savings` | `MoneyRouteGuard` inside `BubbleMorphDestination` | Hero pair preserved |
| `/payment-requests` | `MoneyRouteGuard` | request amounts |
| `/request/:token` | `MoneyRouteGuard` | public link to a money request |
| `/receive` | `MoneyRouteGuard` | address and QR |
| `/deposit` | `MoneyRouteGuard` | funding |
| `/send` | `MoneyRouteGuard` | transfer |
| `/withdraw` | `MoneyRouteGuard` | payout destination |
| `/convert` | `MoneyRouteGuard` | GHS/USDC conversion |
| `/card-transfer` | `MoneyRouteGuard` | card-to-card |
| `/susu` | `MoneyRouteGuard` | group balances |
| `/susu/:id` | `MoneyRouteGuard` | group ledger |
| `/susu/:id/contract` | `MoneyRouteGuard` | contract terms and amounts |
| `/spending-insights` | `MoneyRouteGuard` | spending totals |
| `/round-up` | `MoneyRouteGuard` | round-up savings amounts |
| `/my-orders` | `MoneyRouteGuard` | order totals and payment state |
| `/vault/:vaultId/yield` | `MoneyRouteGuard` | vault yield figures |
| `/storefront/staking` | `MoneyRouteGuard` | staked amounts and yield |
| `/susu/completion` | `MoneyRouteGuard` | group payout amounts |
| `/worker/payroll` | `MoneyRouteGuard` | wage amounts |
| `/worker/ewa` | `MoneyRouteGuard` | earned wage access |
| `/business-market/dine-in/:tabId` | `MoneyRouteGuard` | a running tab is money owed |
| `/business-market/orders` | `MoneyRouteGuard` | order totals and payment state |
| `/business-market/invoices` | `MoneyRouteGuard` | amounts owed and paid |
| `/business-market/invoices/:invoiceId` | `MoneyRouteGuard` | invoice amount, payment state, private paperwork |
| `/wallet-pass/:passType/:itemId` | `MoneyRouteGuard` | a pass can carry stored value and payment credentials |

## Guarded inside the screen, not at the route

These read `moneyAccessProvider` themselves, so a route-level guard would be
redundant. They were listed as unguarded in the first version of this file
because the audit only looked at route blocks; a screen-level gate is invisible
from the router.

| Route | Mechanism |
| --- | --- |
| `/transactions` | `TransactionHistoryScreen` watches `moneyAccessProvider` |

## The four open surfaces: decided 2026-10-31

Each was a candidate, not a conclusion. The owner decided all four. A section
gate is not a route gate, so the "guarded at the route" count does not include
the two that are gated inside the screen.

| Surface | Decision | Where the gate lives |
| --- | --- | --- |
| Business paperwork (`/business-market/orders`, `/business-market/invoices`, `/business-market/invoices/:invoiceId`) | **Gated at the route.** Order totals, amounts owed, payment state and attached private paperwork are the member's money, even when the document is business-shaped. | `MoneyRouteGuard` on all three routes |
| Transit seats (`/marketplace/transit/:tripId/seats`) | **Section gated.** The seat map, the fare and the selection stay browsable: they are catalogue. Reserving and paying are not. | `MoneyLockGate(compact: true)` wraps only the dock's commitment button ("Continue to book"). Because the guard replaces the button, a locked tap cannot hold a seat. |
| Loyalty (`/loyalty-cards`, `/wallet-pass/:passType/:itemId`) | **Split.** Points are not money, so the loyalty list stays open. A wallet pass is a stored-value representation and can carry payment credentials. | `/loyalty-cards` unguarded (points only: `pointsBalance` is the sole money-shaped field, and it is reproducible, not owned money); `/wallet-pass/...` behind `MoneyRouteGuard` |
| Susu position picker (`/susu/position-picker`) | **Stays open.** It chooses a hand before joining. It shows no amount, holds no money and commits nothing; the commitment is the contract at `/susu/:id/contract`, already gated. | none here; `/susu`, `/susu/:id`, `/susu/:id/contract` and `/susu/completion` remain route-guarded |

Why the picker is genuinely not money: it renders a wheel of positions, a legend
and the member list, and calls back with an index. There is no quote, no hold, no
payment call and no balance in the widget, so gating it would hide browsing
without protecting anything.

## Deliberately not gated

`/business-market`, `/business/:bizId`, `/worker` profiles,
`/friends`, `/messages`, `/notifications`, `/settings`, `/profile/edit`,
`/discover/storefronts`, `/loyalty-cards`, `/marketplace/transit/:tripId/seats`
(the route; its commitment is gated inside), `/susu/position-picker`, story
surfaces. Prices on a public menu, a business profile or a story are catalogue
data; the member is not exposing their own money by looking at them.

## Rules for adding a surface

1. Money the member owns, owes, has paid, or is about to pay: gate it.
2. A catalogue with a money section: `MoneyLockGate` the section, keep the rest
   browsable.
3. Never render a real amount behind a blur. Either the section is gated, or the
   amount is not built at all.
4. A blocked tap opens the unlock page. Unlocking a hidden amount only shows it:
   the next tap acts, so nobody pays a figure they have not seen. Leaving the
   page never quotes, requests or pays.
5. The backend remains the authority for authz, KYC, limits and idempotency.
   This lock is a local privacy gate, not a security boundary.
6. An act without a page of its own calls one of the three functions above, and
   is added to the list here.
