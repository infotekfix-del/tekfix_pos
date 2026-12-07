# Audit fixes P0/P1 (branch `fix/audit-p0-p1`)

Nothing here has been deployed. Rules, Edge Functions and Supabase are
changed in code only; the owner deploys them.

## Before deploying the server pieces

1. **recharge-bridge**: `TRUSTED_DEVICE_ENFORCEMENT` is now ON unless the
   secret is set. The owner turned it off on 2026-11-18, so if devices are
   not enrolled yet, set the secret to `off` explicitly before deploying, or
   recharges are refused. The `x-admin-key` bootstrap path now works only
   when `STAGING_IDENTITY_MODE=true`.
2. **storage-bridge**: set the `FIREBASE_PROJECT_ID` secret (`tekfix-45b38`
   for production). Without it every request returns 500 (fail closed).
3. **Firestore rules**: inactive or unapproved `staff/` and `members/` docs
   no longer count as shop members. `bank`, `bank_txns` and `priceApprovals`
   are readable by the owner only. Staff can still push their own cash moves
   and create price-approval logs. Check this in the emulator or on staging first.
4. **Storage rules**: staff can create receipt and invoice files but cannot
   overwrite or delete them.

## Behaviour changes users will notice

- A 100% credit bill prints **Credit / Balance Due**, not PAID IN FULL.
- A POS sale aborts when cloud stock is short or the write is refused. Only a
  network outage still falls back to the offline sale.
- An EOD close can be saved only once a day. To save it again, the owner
  re-saves it. On staff phones the button is disabled.
- `admin_pass` is stored as a salted hash and the old value is migrated on
  first start, so the password stays the same. Factory default `admin123`
  still works until the owner changes it. `9999`, `1234` and `0000` are no
  longer master codes.
- Staff sessions expire after 7 days (`AuthController.staffSessionTtl`).
- Cloud-refused sync changes are quarantined and shown as a sync error with
  Retry; they are never silently dropped.

## Purchase sync (item 7) - current state and decoupling plan

`savePurchaseBill`, `recordAdvancePayment` and `recordPurchaseReturn` write
only to Hive boxes that `SyncEngine` already mirrors to Firestore:
`purchase_bills`, `vendor_payments`, `parties`, `items`, `stock_moves`,
`bank` and `bank_txns`. They do reach the cloud through the outbox and are
now quarantined rather than dropped on refusal. `confirmPurchaseBill` and
`updateConfirmedPurchaseBill` also write to Firestore directly, so the same
data goes up by two paths.

Plan:
1. Make `SyncEngine` the only writer: remove the direct Firestore writes in
   the confirm and update paths, keeping the IMEI and stock-unit documents
   that SyncEngine does not cover.
2. Put a `PurchaseRepository` interface over the purchase boxes, with
   save/get/list/watch methods. The service then talks to the repository
   instead of `Hive.box(boxPurchaseBills)`.
3. Later, swap the repository for one backed by Firestore or Supabase,
   without changing the screens.

## Not done (follow-up)

- **Recharge volume across devices**: `RechargeAccountingService.volume()`
  still counts recharges in the local Hive cache. Syncing it needs a
  read-only server RPC (`recharge_acc_volume(shop, from, to)` over
  `recharge_transactions`), a recharge-bridge action and a client call.
  That cannot be verified without a staging deploy.
- **Reset point** now syncs across owner devices through
  `shops/{shop}/settings/recharge_reset_point`, newest reset wins.
- **`recharge_acc_void_payment`** was checked and needs no change.
  `recharge_acc_distributor_cash` already leaves voided payments out of
  Daily Register cash, and distributor payments never touch the local bank
  balance. One gap: voiding a payment dated on a day whose EOD is already
  closed leaves that closed EOD figure stale.
