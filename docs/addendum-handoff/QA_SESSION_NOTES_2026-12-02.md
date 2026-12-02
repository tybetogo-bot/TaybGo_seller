# QA Session Notes — 2026-12-02

> Companion to `SESSION_HANDOFF_2026-12-02.md`. This file records what was actually tested in the interactive staging QA session, what broke, what was fixed, what is blocked, and what remains untested. All changes below are committed to the PR branches listed below.

## 0. Pull Requests Opened

| Repository | PR | Base ← Head |
| :--- | :--- | :--- |
| `tybetogo-bot/backend` | [#96](https://github.com/tybetogo-bot/backend/pull/96) | `dev` ← `codex/change-request-payment-choice` |
| `tybetogo-bot/TaybGo_seller` | [#14](https://github.com/tybetogo-bot/TaybGo_seller/pull/14) | `dev` ← `codex/qa-fixes-seller-notes-20261202` |
| `tybetogo-bot/TaybGo_driver` | [#15](https://github.com/tybetogo-bot/TaybGo_driver/pull/15) | `dev` ← `codex/localize-invalid-credentials-20261202` |
| `tybetogo-bot/TaybGo_admin` | [#13](https://github.com/tybetogo-bot/TaybGo_admin/pull/13) | `dev` ← `codex/localize-invalid-credentials-20261202` |
| `tybetogo-bot/customerapp` | [#21](https://github.com/tybetogo-bot/customerapp/pull/21) | `main` ← `codex/orders-payment-choice-fixes-20261202` |
| `tybetogo-bot/customer` | [#18](https://github.com/tybetogo-bot/customer/pull/18) | `dev` ← `codex/orders-store-filter-20261202` |

## 1. Environment

- Staging API: `https://dev.taybgo.com` (Backend PR #95 state, `orders/0032` applied)
- Test order: **Addendum scenarios first**, then Core scenarios
- Dev APKs: Admin `1.0.13+14`, Seller `1.0.25+30`, Driver `1.0.19+23`, Customer `0.5.9+23`
- Customer OTP test code: `000000` (customer role only)
- Admin/Seller/Driver use phone + password on dev

## 2. Scenario Results

| Scenario | Verdict | Notes |
| :--- | :--- | :--- |
| C-01 Customer OTP & dev password auth | **Pass** | OTP `000000` and password login both work; config verified (`otp_enabled_roles: ["customer"]`) |
| C-02 Cross-role phone conflict | **Pass** | Returns 409 with role-specific guidance; driver cannot enter customer session |
| A-01 Dev password gate & 403 | **Pass (dev evidence)** | Dev toggle present; prod absence code-verified in `app_config.dart` / `features.ts`; live 403 simulation not performed |
| A-02 Mandatory email gate | **Blocked** | No seller/driver/admin accounts with `needs_email: true` exist on dev; customer fresh-signup portion not run |
| A-03 General Market store type | **Pass** | Toggle, storefront filter, badges, empty-featured fallback work |
| A-04 Stock clamping / zero-stock / override | **Pass** | Cart clamps at stock; zero-stock shows Out of stock; push alert and `allow_out_of_stock` work; cancel restocks |
| A-05 min_order_amount | **Pass** | Enforcement uses items subtotal (delivery/tip do not count); Seller manual warns but proceeds |
| A-06 Pickup + RESTAURANT_DELIVERED | **Pass** | Stays Active as "Ready for pickup"; no driver assigned; Complete pickup moves to Finished |
| A-07 Cloudinary attachments | **Pass** | Upload/delete, file type/size/count limits, signed URLs in Seller/Admin |
| A-08 Live order editing | **Pass** | Cash, partial gift-card, PENDING and pre-driver ACCEPTED edits, decline; customer note issue fixed (see §3.3) |
| A-09 Change request response | **Partially tested** | Decline and customer note tested; wallet/card/cash settlement needs retest after backend deploy |
| A-10 Seller Cash override & audit | **Not tested** | Next up |
| A-11 – A-18 | **Not tested** | See §6 |
| C-03 – C-16 | **Not tested** | Addendum-first order; C-01/C-02 done |
| E2E-1 – E2E-8 | **Not tested** | See §6 |
| Stripe-dependent checks | **Deferred** | C-10, A-09 Stripe leg, A-11 purchase, A-13 PaymentSheet, card E2E paths |

## 3. Bugs Found & Fixes Applied

### 3.1 Customer order history mixed market and restaurant orders

**Symptom:** Customer Mobile/Web orders pages filter only by service (`FOOD`/`TAXI`/`SHIPPING`); General Market orders are `FOOD`, so they mix with restaurant orders.

**Fix — Customer Mobile:**
- `CustomerOrder` now parses `restaurant.store_type` (`restaurantStoreType`, `isGeneralMarket`).
- New `OrderStoreFilter { all, restaurants, markets }` in `order_filters.dart`.
- Orders page adds an All stores / Restaurants / Markets pill row, shown only for food views; combines with service + status filters.
- "Market" badge on active and past order cards.
- New locale key `ordersStoreFilterAll` in en/ar/de/fr + generated localizations.

**Fix — Customer Web:**
- Store filter row on `/profile/orders` with counts, using `restaurant.store_type`.
- "General Market" badge on order cards.
- New `orders.filters.allStores` key in 4 locales.
- Shared matcher `src/lib/orderFilters.ts` + unit tests.

### 3.2 Seller item editor did not state that stock is untracked

**Symptom:** With Track stock off, the editor gave no "unlimited availability" confirmation; the note existed only on item details.

**Fix:** `add_menu_item_screen.dart` now renders `menu.stockUntrackedNote` when tracking is off. Existing zero-stock + available warning (`edit-item-zero-stock-available-warning`) was confirmed already present.

### 3.3 Seller full-screen incoming order hid the customer change-request note

**Symptom:** Customer accepted a proposed edit with a note; the note appeared only in order details, not on the full-screen pending order.

**Fix:** `incoming_order_alert.dart` shows a "Customer Note" card from the latest resolved change request in the item summary. Regression test added.

### 3.4 Admin/Driver showed raw English invalid-credentials error

**Symptom:** Wrong password showed `No active account found with the given credentials` (DRF/SimpleJWT intentionally returns the same generic 401 for wrong password/inactive/unknown user to prevent enumeration).

**Fix — Admin:** `resolveError` maps the DRF credential messages and connection errors to localized copy; new `errorAuthInvalidCredentials` in en/ar/nl/fr/de. Test added.
**Fix — Driver:** 401 login responses map to `AuthErrorCode.invalidCredentials`; new `invalidCredentials` key in all 11 locales + regenerated localizations. Test added.
**Seller:** already mapped to `errors.auth.invalidCredentials`; no change.

### 3.5 Change request stuck in PAYMENT_REQUIRED could not be declined

**Symptom:** On a fully gift-card-paid order, a seller price increase created a card adjustment and moved the request to `PAYMENT_REQUIRED`. Tapping Decline returned the payment-required state instead of cancelling — the backend replay branch ignored the decline.

**Fix:** `decide_order_change_request` now:
- Replays payment sessions only for approvals.
- Allows decline from `PAYMENT_REQUIRED`: cancels the pending adjustment PaymentIntent/transaction, marks the request `DECLINED`, cancels the order, releases stock and queues the full refund.
- New helper `_cancel_pending_change_adjustment`; raises `change_request_already_paid` if the adjustment captured first, `payment_cancel_failed` on provider failure.
- Regression test: decline after PAYMENT_REQUIRED cancels the adjustment and order.

### 3.6 Misleading wallet toggle on change requests

**Symptom:** "Apply wallet balance to extra charge" was shown whenever wallet balance > 0, even if it could not cover the full difference; toggling it silently fell back to card.

**Fix — Customer Mobile:** wallet is offered only when it fully covers the difference and the request is still PENDING; the accept button shows "Approve" for wallet, "Approve & pay €X" for card, and `Approve · pay €X cash` for cash.

## 4. Payment Choice Feature (implemented)

### 4.1 Rules

For a price increase on a change request:

1. **Unpaid cash leg** (`payment_type=CASH`, `is_paid=false`): default and normally only option is **cash**; the difference increases `cash_amount_due`. Wallet is allowed if it fully covers the difference.
2. **Captured card leg** (`card_amount_paid > 0`): default is **card** (same-card adjustment). Wallet allowed if it fully covers. Cash is rejected.
3. **Fully prepaid** (gift card/wallet only; no captured card, no cash leg): wallet if it fully covers, otherwise the customer picks **card or cash**.
4. **Already PAYMENT_REQUIRED**: only card settlement (or decline). Wallet/cash are no longer offered.
5. Declines are always allowed from `PENDING` and `PAYMENT_REQUIRED`; refunds return to the original sources (gift-card refunds restore the gift card balance through `_process_gift_card_allocation`).

### 4.2 Backend

- `CustomerOrderChangeRequestApproveSerializer` accepts `payment_choice: WALLET | CARD | CASH`.
- `decide_order_change_request(..., payment_choice="")` validates the choice against the order's remaining payment leg and rejects invalid combinations with `payment_choice_not_allowed` (409) or `wallet_insufficient` (409).
- Cash branch for prepaid orders: applies the proposed items, switches `payment_type` to `CASH`, sets `is_paid=false` and `payment_status=PENDING`, then `sync_cash_order_payment` creates the cash-due row (`total - electronic applied`).
- Older clients that send only `use_wallet_balance` keep working; insufficient wallet still falls back to the default leg for that legacy flag.
- Order payloads now expose `card_amount_paid` (Base, Food, Order, Shipping, Taxi serializers).
- Tests added: cash settlement for gift-card orders, cash rejected on captured-card orders, card rejected on cash-leg orders, explicit wallet requires full coverage, decline from PAYMENT_REQUIRED.

### 4.3 Customer Mobile

- Order model parses `card_amount_paid`.
- Repository sends `payment_choice` for authenticated and guest approvals (falls back to `use_wallet_balance` when no choice is sent).
- Change request card shows payment-choice pills with wallet balance, card, or cash based on the rules above; button label reflects the selection.
- 4 locales updated: `orderChangeRequestPaymentMethod`, `orderChangeRequestPayWallet`, `orderChangeRequestPayCard`, `orderChangeRequestPayCash`, `orderChangeRequestPayCashAndApprove`.
- Tests: cash-leg defaults to cash, wallet priority when it covers, card-leg defaults to card, guest explicit cash choice, `card_amount_paid` parsing.

### 4.4 Customer Web

**Not implemented.** Web still uses `use_wallet_balance` + default card/backend defaults. It remains functional, but it does not offer the explicit cash choice or the payment-choice pills. This is a parity follow-up.

## 5. Validation Results

| Repo | Command | Result |
| :--- | :--- | :--- |
| Backend | `manage.py check` / `makemigrations --check --dry-run` | Clean / no changes |
| Backend | `manage.py test` | **609 OK** (`skipped=5`, Postgres-only) |
| Customer Mobile | `flutter analyze --no-fatal-infos --no-fatal-warnings` | 0 issues |
| Customer Mobile | `flutter test` | **330/330 passed** |
| Seller | `flutter analyze --no-fatal-infos --no-fatal-warnings` + `flutter test` | 0 errors (81 pre-existing infos/warnings) / **175/175 passed** |
| Admin | `flutter analyze` + `flutter test` | 0 issues / **144/144 passed** |
| Driver | `flutter analyze` + `flutter test` | 0 issues / **96/96 passed** |
| Customer Web | `npm test` / `tsc --noEmit` / `npm run lint` / `npm run build` | **126/126**, 0, 0, compiled successfully |

## 6. Blockers & Untested Paths

### Blockers

1. **Backend changes are not deployed to `dev.taybgo.com`.** The `payment_choice` field and the decline-from-PAYMENT_REQUIRED fix will be ignored by the deployed backend until promoted. Retest A-09/A-10 cash/wallet/decline flows only after deploy.
2. **Dev client builds are stale.** The installed APKs do not include the Seller note fix, Admin/Driver localized login, or the Customer payment-choice/store-filter UI. Rebuild/reinstall before retesting those.
3. **Stripe is intentionally unavailable in the Customer dev APK** (`STRIPE_PUBLISHABLE_KEY` blanked at build time). All card PaymentSheet checks are deferred; rebuild with a `pk_test_...` key to test.
4. **A-02 is data-blocked.** No email-less seller/driver/admin accounts exist. Create a fresh OTP customer (skip email) for the customer-route portion, or legacy accounts for role gates.
5. **Admin account password was unknown**, not a code issue. Reset it in Django admin; the generic 401 message is intentional.
6. **Customer Web payment-choice parity** is not implemented.

### Not tested / deferred

- C-03 through C-16 (except C-01, C-02)
- A-09 wallet settlement and cash settlement end-to-end after backend deploy
- A-10 through A-18
- E2E-1 through E2E-8
- Stripe: C-10, A-09 Stripe adjustment, A-11 gift-card purchase, A-13 PaymentSheet, E2E card paths
- Physical-device checks for Admin/Driver/Customer rebuilds
- Seller/Driver cash collection reminders for the new gift-card→cash split (backend fields are in place; runtime not yet retested)
- Web change-request payment choice UI

## 7. Changed Files (in the PR branches)

**Backend**
- `orders/api/change_request_serializers.py`
- `orders/api/change_request_views.py`
- `orders/api/serializers.py`
- `orders/services/seller_order_actions.py`
- `sellers/test_seller_order_actions.py`

**Seller**
- `lib/features/menu/presentation/screens/add_menu_item_screen.dart`
- `lib/features/orders/presentation/widgets/incoming_order_alert.dart`
- `test/features/batch3_seller_polish_test.dart`

**Driver**
- `lib/core/providers/auth_provider.dart`
- `lib/core/l10n/app_*.arb` (11 locales) + generated `app_localizations*.dart`
- `test/core/providers/auth_provider_test.dart`

**Admin**
- `lib/core/l10n/app_localizations.dart`
- `test/widget_test.dart`
- `analysis_options.yaml` was already modified before this session

**Customer Mobile**
- `lib/features/orders/data/order_repository.dart`
- `lib/features/orders/domain/order_filters.dart`
- `lib/features/orders/domain/order_models.dart`
- `lib/features/orders/presentation/order_tracking_page.dart`
- `lib/features/orders/presentation/orders_page.dart`
- `lib/l10n/app_*.arb` (4 locales) + generated localizations
- Tests: `order_filters_test.dart`, `order_models_test.dart`, `order_tracking_page_test.dart`, `phase3_customer_addendum_test.dart`, `orders_page_store_filter_test.dart` (new)

**Customer Web**
- `src/app/[locale]/(app)/profile/orders/page.tsx`
- `src/lib/orderFilters.ts` (new) + `src/lib/orderFilters.test.ts` (new)
- `messages/{en,ar,de,fr}.json`

## 8. Retest Checklist After Deploy/Rebuild

1. Deploy backend to `dev`; verify `orders` migrations are already applied (`0032`).
2. Rebuild Customer Mobile with the new source (optionally `STRIPE_PUBLISHABLE_KEY=pk_test_...` for card tests).
3. Rebuild Seller; re-check A-08 note visibility and stock untracked note.
4. Rebuild Admin/Driver; verify wrong-password copy is localized in all languages.
5. Run A-09 wallet/cash settlement:
   - Gift-card-only order + increase → wallet covers → Approve, wallet debited, change APPLIED.
   - Gift-card-only order + increase → cash → order becomes partially paid, cash due visible to Seller/Driver.
   - Gift-card + card order + increase → card adjustment PaymentSheet (requires pk_test).
   - Decline after card PaymentSheet opens → intent cancelled, order cancelled, gift card refunded.
6. Continue A-10 → A-18, then Core C-03 → C-16 and E2E.
