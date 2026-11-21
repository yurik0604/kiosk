# OTECH ERP — payment/sale connector: implementation plan

Source spec: `ממשק-סנכרון-אתר-אנטרנט-JSON22-11-02.pdf` (OTECH "website sync" JSON API, 151 pp.).
Base URL: `https://api.otech.co.il:21443/webservice/<Function>` · auth = `UserName` + `Password`
in every call (query string for GET, JSON body for POST) · every response carries
`HasError` / `ErrorMessage` / `SucceededMessage`.

---

## 1. What the OTECH API actually offers for payment

OTECH does **not** run card-present payments. Its payment surface is `SaveSale` (§3.22),
which saves a sale as a document (`doc_sug = "E"`, an invoice-receipt) in one of two modes:

| Mode | Flag | What we send | Who clears the card |
|---|---|---|---|
| **A: record a paid sale** | `CreditPaid = true` | `AshraiLst`: approval no., voucher, issuer, amount… | Our EMV payment terminal (already cleared) |
| **B: OTECH clears the card** | `CreditPaid = false` | `SaveForShvaLst`: **full card number, expiry, CVV2, ID number** | OTECH forwards to Shva as `CodeTransaction = "50"`, a **telephone (card-not-present) deal** |

**Recommendation: Mode A.** Mode B would mean:
- the kiosk collects raw PAN/CVV on its touch screen. That puts the app in full PCI-DSS scope
  (SAQ-D) and reverses the existing decision to stay out of PCI scope (see `TxnPayment` doc comment);
- no chip, contactless or PIN. It is a keyed card-not-present deal at a physical kiosk, so
  higher fees and the merchant carries chargeback liability;
- a bad shopper experience (typing a 16-digit card number at self-checkout).

With Mode A, "paying through OTECH" means the sale, its lines, and its tender are recorded
in OTECH as an official invoice-receipt with its own document number. That number is the
fiscal invoice number we print or SMS.

Other endpoints we use:

| Endpoint | § | Use in the kiosk |
|---|---|---|
| `POST Savesale` | 3.22 | **Core.** Post the paid sale and get back the OTECH document no. (`SucceededMessage`) |
| `POST SendInvoiceToEmail` | 3.23 | Send the official invoice by **SMS** or mail (OTECH returns a PDF link). Replaces our simulated SMS |
| `POST GetItemsByBarcodesList` | 3.32 | Barcode → `ItemCode` / `ColorCode` / `SizeCode` (+ descriptions, price lists). Used in the pre-payment check |
| `GET GetInvoiceList` | 3.27 | Reconciliation: was a sale with our `doc_asm` saved? (unknown-outcome recovery) |
| `POST CalculateDeals` | 3.24 | *(later phase)* OTECH promotions engine: same input shape as SaveSale, returns re-priced lines |
| `GET GetLastClubMembers` + `Lak` in SaveSale | 3.13 | *(later phase)* OTECH club members and points |
| `GetOrderStatus` / `SetOrderErrorPaymentStatus` | 3.25–3.26 | Web customer orders only. **Not used** for walk-up kiosk sales |

---

## 2. Decisions (agreed 2026-11-19)

1. **Payment mode: A.** The kiosk's EMV terminal clears the card; OTECH records the
   paid sale (`CreditPaid = true`).
2. **Connector runs inside the kiosk app.** OTECH credentials arrive with the kiosk's
   `erp_config` from the backend and are cached with the kiosk in secure storage.
3. **Item codes come from the local catalog**, as it works today (synced on change,
   no live lookups, no catalog schema change). A configurable `field_map` in
   `erp_config` says which catalog field holds each code. The defaults are
   `item_code = model`; color and size come from `color_code` / `size_code`, falling
   back to the leading code in `color` (`"002 שחור"` → `002`) and to `size` itself.

## 3. Target checkout flow (Mode A)

```
cart ready
  │
  ├─ (1) PRE-FLIGHT  ── resolve every line → OTECH codes (attrs, else GetItemsByBarcodesList)
  │                     validate lengths/required fields locally
  │                     ✗ unresolved → block payment, "please call staff"   ← never charge a cart OTECH will reject
  │
  ├─ (2) begin()        write-ahead TxnRecord (pending) + erpReference + code snapshot per line
  ├─ (3) terminal charge → approved
  ├─ (4) markApproved() + enqueue ERP outbox row IN THE SAME DB TXN     ← moved from finalize: money taken ⇒ must reach ERP
  │
  ├─ (5) NEW stage "registering sale": drain that one outbox row now (SaveSale, ~10 s timeout)
  │        ✓ → invoiceNumber = SucceededMessage
  │        ✗ retryable (network/timeout/5xx) → row stays pending, the worker retries later
  │        ✗ permanent (validation/auth) → row → failed, admin alert; the shopper still leaves (they paid)
  │
  ├─ (6) receipt: print shows the OTECH invoice no. when available
  │              SMS → SendInvoiceToEmail(type=sms) when the doc no. exists, else the existing path
  └─ (7) finalize() → completed (BE outbox row as today)
```

Idempotency: every SaveSale carries our `doc_asm` with **`UniqueDocAsm = true`**, so
retries after an unknown outcome cannot create a duplicate invoice. If OTECH reports a
duplicate, confirm with `GetInvoiceList` filtered on `doc_asm`, store that doc no., and
mark the row synced.

---

## 4. Data mapping: `TxnRecord` → `SaveSale`

All money math runs in **integer agorot** inside the mapper and is converted to decimal only
at serialization. Dart `double` accumulation would break OTECH's total checks, which reject
documents whose totals don't add up (§3.24 note 5).

### 4.1 `Tehuda` (TeudaDTO), required fields first

| OTECH | Source | Notes |
|---|---|---|
| `doc_sug` | `"E"` | invoice-receipt |
| `doc_num_lak` | `erp_config.cash_account` | the till's customer account (int) |
| `doc_date`, `doc_date_peraon` | `approvedAt` | ISO-8601 **with offset** (`2022-01-25T11:19:18+02:00`). Dart's `toIso8601String()` on a local `DateTime` omits it, so add a formatter |
| `doc_tot_items` | net excl. VAT | `gross − vat` |
| `doc_maam` | VAT amount | `round(gross × vat / (100 + vat))` at document level |
| `doc_ahuz_maam` | `erp_config.vat_pct` | configurable (the doc example uses 17; the current Israeli rate must come from config, not code) |
| `doc_pay_sum` | `grandTotal` | after discount, incl. VAT |
| `doc_tot_bruto_with_maam` | `subtotal` | before discount, incl. VAT |
| `doc_tot_qnt` | Σ qty | |
| `doc_mach` | `erp_config.warehouse` | store/warehouse code, ≤ 3 chars |
| `doc_asm` | **new** `TxnRecord.erpReference` | ≤ **15** chars. The receipt number (`kiosk5-20260802-000042`) is too long, so generate `<erpKioskNo><yyMMdd><seq4>` at `begin()` |
| `doc_colel_maam` | `true` | prices are VAT-inclusive |
| `doc_sum_han` / `doc_han` / `doc_ahuz_han` | member discount | line-level sum vs. document-level; pick one (see open questions) |
| `doc_lak_name`, `doc_tel_1` | member name / shopper phone | optional, ≤ 50 / 15 chars |
| `doc_num_clb` | OTECH club no. | later phase only |
| `doc_kod_sales` | `erp_config.sales_code` | optional |

### 4.2 `Items` (ItemSale): one per cart line (one per RFID tag, qty 1)

| OTECH | Source |
|---|---|
| `itm_sug` | `"E"` |
| `itm_num` | 0-based running index |
| `itm_parit` (≤15), `itm_zeva` (≤5), `itm_godel` (≤5) | resolved codes (snapshotted on `TxnLineItem`) |
| `itm_zeva_desc`, `itm_godel_desc` (≤15, **required**) | resolved descriptions |
| `itm_mach` | `doc_mach` |
| `itm_qnt`, `itm_unit_price`, `itm_han`, `itm_ahuz_han` | line snapshot |
| `itm_total` | `unit_price × qty − han` |
| `itm_colel_maam` | `"1"` |
| `itm_teur_par` | product name, truncated to 35 |

Shopping bags (`BAG-*` models) must also exist as OTECH items.

### 4.3 `AshraiLst` (ashrai): one per approved card tender

Filled by a **per-terminal adapter** that reads `TxnPayment.terminalResponseJson`. The
schema stays raw JSON and nothing card-sensitive is stored.
`ash_sum`, `ash_num_ishur` (approval), `ash_num_sovar` (voucher), `ash_num_card`
(**masked/last-4 only**, confirm with OTECH), `ash_card_mnpik` (issuer 1–6),
`ash_sug_card` (acquirer), `ash_kod_bank`, `ash_sug_ash` (1 regular / 8 installments / 6 credit),
`ash_num_tash` + `ash_tash_1` + `ash_tash_kav` (installments: total = first + fixed × n),
`ash_sug_iska` (debit/credit), `Ash_date`, `Ash_sug_hiyuv = "0"`, `ash_masof_number`,
`ash_mat = "1"` (ILS). `ash_transaction_rercord` stays null because the terminal deposits
the transaction itself.

`SaveForShvaLst = []` and `CreditPaid = true`. The doc marks the list "required", but the error
appendix only demands it when `CreditPaid = false`; verify in the sandbox.

### 4.4 Response → our state

`HasError = false` → `invoiceNumber = SucceededMessage`. Otherwise classify `ErrorMessage`:
- `Login to POS Failed …` → **config error** (permanent; flags the kiosk, not only the txn)
- `… field is required` / `maximum length` / `… does not exists in … table` / `Items list is Empty` → **data error** (permanent; dead-letter + admin)
- socket / timeout / non-2xx / unparsable body → **transient** (retry with exponential backoff + jitter)

---

## 5. Code changes (as built)

New module `lib/src/features/erp/`:

```
erp/
  domain/
    erp_config.dart            ErpConfig / ErpFieldMap parsed from kiosk `erp_config`; toString redacts credentials
    erp_connector.dart         ErpConnector interface + NoopErpConnector (no ERP = old behavior)
    erp_failure.dart           ErpException(kind: transient | config | data | duplicate)
    erp_sync_status.dart       notRequired | pending | posted | failed (persisted, append-only)
    card_approval.dart         normalized terminal approval (canonical keys, never full PAN/CVV)
  data/
    erp_item_code_resolver.dart  local catalog → item/color/size codes via field_map (pure)
    erp_catalog_source.dart      CatalogItem → resolver input
    erp_sync_service.dart        outbox drain: claim, post, backoff+jitter, park, requeue, invoice SMS
    erp_providers.dart           erpConfig / erpConnector / erpSyncService / erpSyncWorker providers
    otech/
      otech_api_client.dart    HTTP + envelope + error classification; credentials injected, never logged
      otech_sale_mapper.dart   TxnRecord → SaveSale command (agorot math, VAT split, offset dates)
      otech_connector.dart     ErpConnector for OTECH (+ duplicate-reference reconciliation)
```

Changes to existing code:

| Area | Change |
|---|---|
| `Kiosk` | parses `erp_config` |
| `TxnRecord` | appended `erpReference`, `erpStatusIndex`, `erpLastError`, `erpPostedAt`, `erpInvoiceSmsSentAt`, `erpInvoiceSmsAttempts`. The OTECH doc no. goes in `invoiceNumber` |
| `ReceiptNumberService` | `reserve()` returns the sequence too; `erpReference()` builds the 15-char reference |
| `TransactionRecorder` | `begin` issues `erpReference`; `markApproved(erpPayload:)` enqueues the ERP row in the same transaction (or parks it as failed if it can't be built); `finalize` enqueues the BE row only and records the SMS phone |
| `TransactionRepository` | `outboxFor`, `dueOutbox`, `inflightOutbox`, `invoiceSmsOwed` |
| Checkout | pre-flight dialog before charging; gift-card tile hidden when OTECH is the ERP; new `registeringSale` stage; retry after a decline now starts a fresh record |
| Receipt | prints `Invoice/Receipt: <OTECH doc no.>` and the kiosk receipt no. |
| SMS | `ErpInvoiceSmsDeliveryService` sends OTECH's invoice SMS, deferred to the worker if the sale isn't posted yet |
| Session | member discount rounded per line to whole agorot |
| Admin | transaction detail ERP section with "Retry ERP post now" |
| `main.dart` | starts the ERP sync worker (every 1 min, on reconnect, on kiosk load) |

Item codes are **not** stored as new line columns. They're resolved from each line's
catalog snapshot (`TxnLineItem.attrsJson` / `model`) when the card is approved, and frozen
in the outbox payload, so later catalog changes can't alter a paid sale.

## 6. Phases

**Status (2026-11-19):** phases 1–3 are implemented in the kiosk app (`lib/src/features/erp/`)
and unit-tested (48 new tests). Phase 0 (OTECH sandbox credentials and codes) is
needed to run the contract test against the real API. Phase 4 waits on the terminal
choice; until then the simulator emits sample approval data.


| # | Scope | Done when |
|---|---|---|
| **0** | OTECH prerequisites: test credentials, test company with items, colors, sizes and a warehouse; `doc_num_lak`; `doc_mach` per store; answers to §7 | sandbox SaveSale from curl succeeds |
| **1** | Connector core: config, API client, DTOs, mapper, resolver, error classifier. No UI | unit tests green; contract test posts a real sale to the sandbox |
| **2** | Checkout integration: pre-flight, approved→outbox, `registeringSale`, invoice no. on receipt, OTECH SMS | end-to-end on device with the simulated terminal → invoice visible in OTECH |
| **3** | Reliability and ops: outbox worker, boot recovery, unknown-outcome reconciliation via `GetInvoiceList`, admin ERP status / retry | kill-network and kill-app tests produce exactly one invoice per sale |
| **4** | Real terminal adapter: map the chosen EMV terminal's response → `AshraiLst` | blocked on terminal vendor choice |
| **5** *(optional)* | `CalculateDeals` promotions before charge; OTECH club members (`Lak`, points); refunds | separate plan |

### Tests
- **Mapper:** golden JSON against the §3.22 example; VAT/rounding property test (Σ `itm_total` = `doc_pay_sum`, net + VAT = gross); 15-char `doc_asm`; field truncation; offset-dated timestamps.
- **Client:** `package:http/testing.dart` `MockClient` for success, `HasError`, each error class, timeout and malformed body; a check that logs contain no credentials.
- **Worker:** ObjectBox store tests (existing `transaction_test_store.dart`) for backoff, dead-letter, inflight reset, and a duplicate-`doc_asm` path.
- **Contract:** an opt-in integration test against the OTECH sandbox (credentials from env, skipped in CI).

---

## 7. Open questions for OTECH

1. With `CreditPaid = true`, can `SaveForShvaLst` be empty or omitted?
2. `ash_num_card`: do you accept a masked PAN or last 4 digits? (We must not send the full PAN.)
3. What does SaveSale return for a duplicate `doc_asm` when `UniqueDocAsm = true`? (exact error text)
4. **Gift card / voucher tender:** how is a non-card tender represented? `doc_mezuman` is marked "not relevant".
5. Member discount: line-level (`itm_han`) or document-level (`doc_han`)? What rounding tolerance does the total validation allow?
6. Refunds/returns: which `doc_sug` is used for a credit document, and is `TransactionType 51` used in `AshraiLst`?
7. Can an API user be limited to the sale functions (least privilege), and can each kiosk have its own user?
8. Is there a sandbox company and a rate limit? What are the timeouts?
9. Does `SendInvoiceToEmail(type=sms)` support Hebrew text, and does it cost per message?
10. Is the printed kiosk slip a valid "original" (`מקור`) of the invoice, or must the original come from OTECH (`copy` flag)? Confirm with the customer's accountant too.
