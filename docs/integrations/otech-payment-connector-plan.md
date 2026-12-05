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

## 2. Decisions

1. **Payment mode: A** (2026-11-19). The kiosk's EMV terminal clears the card;
   OTECH records the paid sale (`CreditPaid = true`).
2. **The backend is the hub** (2026-11-22, replacing "connector inside the app").
   Every kiosk sale is reported to the backend (`opp-service`), the system of record
   for sales. Kiosks hold no ERP credentials.
3. **No ERP-specific code on the backend** (2026-12-01). The group's **sale hooks**
   (`pos_settings.hooks`: `approved`, `completed`, `sms_requested`) tell the ERP by
   running the group's generic **Action** integrations. The whole `SaveSale` document
   is configuration; see "Kiosk sales and sale hooks" in the backend's `CLAUDE.md`.
4. **Item codes come from the kiosk's local catalog** (2026-11-19). The field map is
   `pos_settings.item_code_map`, published to the kiosk in `sale_settings` on
   `GET /v1/kiosks/me/`. The kiosk resolves codes before charging (pre-flight),
   freezes them on each line, and sends them with the sale. An empty map: no codes
   are needed and nothing is checked.

## 3. Target checkout flow

```
kiosk                                   backend (opp-service)                    OTECH
  │ pre-flight: codes from local catalog (block, not charged, if any fail)
  │ begin() → pending record
  │ terminal charge → approved
  │ markApproved() + sale report queued (same DB txn)
  │── POST /v1/kiosks/me/sales/ ───────────▶ upsert Sale (idempotent on uuid)
  │◀──────── erp.status = pending ─────────│ approved hook (Celery) ── SaveSale ──▶ invoice-receipt
  │── GET /v1/kiosks/me/sales/<uuid>/ ─────▶                                    │
  │◀──────── erp.invoice_number ───────────│◀──────────────── 201000410 ────────┘
  │ receipt (invoice no. printed) / SMS: re-report at finalize → sms_requested hook
  │ finalize() → report re-queued with final state
```

- The kiosk asks once a second, for at most 10 s. Then the shopper continues and the
  background worker keeps asking (7 days).
- No network: the report stays in the kiosk's outbox and is resent with a backoff
  (30 s doubling to 30 min) until delivered. The backend ignores repeats (sale uuid).
- A report is only sent by the kiosk and tenant that made the sale.
- Sales left by app versions before 2026-12-03 are parked: they could only be charged
  on the simulated terminal. Staff can send one from the transaction viewer.

## 4. Data mapping: `TxnRecord` → `SaveSale`

What the ERP needs. The `erp_config.*` values below are now set in the group's action
integration and sale hook on the backend.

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

Shopping bags (the group's `pos_settings.bags`, or a kiosk's `catalog_config.bags`
override) must also exist as OTECH items: a
catalog bag resolves its codes like any catalog item; a kiosk-defined bag sends its
`model` (its barcode when left blank) as the item code, with the default color/size codes.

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

## 5. Code (kiosk)

- `SalePayload` (agorot math) builds the report; `SaleSyncService` / `HttpSaleApi`
  deliver it from the outbox (`beServer`) and read the ERP outcome.
- `SaleSettings` is `sale_settings` from the backend. The direct OTECH client,
  mapper and `erp_config` were removed.
- The transaction viewer has a "Server & ERP" section (send now, refresh).

### 5.1 Payment terminal selection

The payment software is set on the group (`pos_settings.payment`) and may be
overridden per kiosk; the backend publishes the result as `effective_payment_config`
= `{enabled, vendor, config, missing, …}`, secrets included, to the kiosk itself only.

In the app, `PaymentTerminalSelection` (`checkout/data/payment_terminal_registry.dart`)
maps the vendor to an adapter. It **fails closed**:

- Turned off, a required setting missing, an unknown vendor, or the simulator in a
  `prod` build → an
  `UnavailablePaymentTerminal`. The checkout then hides the card tender, or shows
  "ask a staff member" if no tender is left.
- `--dart-define=ALLOW_SIMULATED_PAYMENTS=true` allows the simulator in a demo build.
- Startup payment recovery waits until the kiosk's config has loaded, so it asks the
  configured terminal.

**Adding a terminal vendor:**
1. Write a `PaymentTerminal` adapter over the vendor's SDK.
2. Make it pass `test/features/checkout/payment_terminal_conformance.dart`, which checks:
   - final statuses and the money-safety rules;
   - that the declared capabilities are real;
   - that approvals carry the canonical keys and no card data.
3. Register it in `paymentTerminalAdapters` and add a conformance run in
   `payment_terminal_adapters_test.dart`.
4. Add the same value and its settings to the backend's `PAYMENT_VENDORS`.

## 6. Phases

**Status (2026-12-03):** the backend is the hub (see §2). Unit-tested; nothing has run against the
live OTECH API yet. Phase 0 (OTECH sandbox credentials and codes) is
needed to run the contract test against the real API. Phase 4 waits on the terminal
choice; until then the simulator emits sample approval data.


| # | Scope | Done when |
|---|---|---|
| **0** | OTECH prerequisites: test credentials, test company with items, colors, sizes and a warehouse; `doc_num_lak`; `doc_mach` per store; answers to §7 | sandbox SaveSale from curl succeeds |
| **1** | Connector core: config, API client, DTOs, mapper, resolver, error classifier. No UI | unit tests green; contract test posts a real sale to the sandbox |
| **2** | Checkout integration: pre-flight, approved→outbox, `registeringSale`, invoice no. on receipt, OTECH SMS | end-to-end on device with the simulated terminal → invoice visible in OTECH |
| **3** | Reliability and ops: outbox worker, boot recovery, unknown-outcome reconciliation via `GetInvoiceList`, admin ERP status / retry | kill-network and kill-app tests produce exactly one invoice per sale |
| **4** | Real terminal adapter: map the chosen EMV terminal's response → `AshraiLst` | selection and conformance suite done (§5.1); the adapter itself is blocked on the terminal vendor choice |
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
