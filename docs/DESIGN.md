# C-Cube v2 — Design (living document)

> This is the running spec. We update it as we build. Last updated: 2026-09-03 (Phase 1 scaffold).

## 1. Purpose

C-Cube validates shipping cases (cigarette boxes) on a conveyor. For each case the PLC presents,
the app decides **PASS** (valid — keep the case) or **REJECT** (invalid — eject it), and records
the scan. The app is the "brain" between three things it does **not** own: the barcode scanner, the
Siemens S7-1200 PLC, and the InExpress MES database.

## 2. End-to-end flow

```
 [Scanner] --writes barcode--> [S7-1200 PLC] <==read/write==> [C-Cube app] --SP--> [InExpress DB]
                                                                     |
                                                                     +--log--> [CCube DB]
```

1. A case reaches the station; the scanner reads its barcode and writes it into the PLC.
2. The PLC raises a "new case" signal (increments a sequence number) with the barcode.
3. C-Cube reads the barcode from the PLC.
4. C-Cube calls one InExpress stored procedure with the barcode → gets `1` (valid) or `0` (invalid).
5. C-Cube writes the verdict back to the PLC; the PLC keeps or ejects the case.
6. C-Cube logs the scan (barcode, verdict, reason, timing) to the CCube database.

**Fail-safe:** a case passes only on an explicit `1`. Anything else (no-read, bad barcode, DB
timeout, DB error, unknown) → REJECT with a specific reason code.

## 3. PLC contract (data block)

The app and PLC share one Data Block, read/written as a single block so all fields are one
consistent snapshot. Field names and directions below; **exact DB number and byte offsets are a PMI
integration item** and live in `Plc/Db100Layout.cs`.

| Field | Direction | Meaning |
|---|---|---|
| `SeqNo` | PLC → PC | Bumped (last) when a new case is presented. A change = new case. |
| `Barcode` | PLC → PC | The case barcode (S7 String). |
| `PlcHeartbeat` | PLC → PC | Counts up ~every 500 ms; frozen = PLC hung. |
| `ScannerNoRead` | PLC → PC | The scanner failed to read this case. |
| `PlcReady` | PLC → PC | PLC is in run/ready state. |
| `AckSeqNo` | PC → PLC | Echoes `SeqNo` (written **last**) to say "verdict is ready". |
| `ResultValid` | PC → PLC | This verdict word is meaningful. |
| `ResultGood` | PC → PLC | `true` = PASS, `false` = REJECT. |
| `ResultCode` | PC → PLC | Reason code (see `Plc/ResultCode.cs`). |
| `PcHeartbeat` | PC → PLC | Our liveness pulse; if it stops, the PLC fail-safe-rejects. |
| `PcOnline` | PC → PLC | We're alive **and** able to validate (distinct from heartbeat). |

**Handshake:** PLC writes barcode then bumps `SeqNo` last; PC writes the verdict then sets
`AckSeqNo = SeqNo` last. Each side waits for the other's "last" field before trusting the rest.

**TIA Portal requirements:** on the shared DB, "optimized block access" must be **OFF** (so absolute
byte addressing works) and **PUT/GET** communication enabled. S7.NET plus speaks classic S7comm.

## 4. Validation (InExpress)

- One call per scan: `usp_ValidateCase(@Barcode NVARCHAR(50))` → **one row** with
  `IsValid BIT` (1 = PASS, 0 = REJECT), plus `Id`, `ProductDescription`, `FaCode` for
  display and history. Parameterized, hard timeout ~2 s; timeout or error → system REJECT.
- **The rule lives in the procedure, and the procedure is written**:
  `docs/inexpress/usp_ValidateCase.sql`. It is built on the **real** InExpress schema
  (PMFTC's own table exports, 2026-12-03) and resolves a case like this:

  ```
  intobj.ConsolidatedHierarchies   (AltCode1 = scanned barcode, ItemObjectTypeId = 3)
     -> OrderId -> intobj.Orders          (OrderNumber, ManufacturedProductId)
     -> ManufacturedProductId -> mda.ManufacturedProducts (Code, Description)
  ```

  | Returned column | Comes from |
  |---|---|
  | `Id` | `Orders.OrderNumber` (INT — an order number like `101433491`) |
  | `ProductDescription` | `ManufacturedProducts.Description` (e.g. `MARLBORO RED 3.5 KS BOX 20`) |
  | `FaCode` | `ManufacturedProducts.Code` (e.g. `FA081645.07` — the product's FA article code, as in v1) |
  | `IsValid` | 1 only when the joined record exists **and** `ConsolidationResultFlags & 1 = 1` **and** `BlackListReason = 0` |

- **"IsValid = 1" is the only pass.** Not found, no row, `NULL`, a missing `IsValid`
  column, an error or a timeout are all REJECT (fail-safe).
- **Cost per case:** three index seeks — about 6 logical reads, ~0.3 ms measured locally. The
  barcode (`AltCode1`) is the seek; the case's own row carries `ConsolidationResultFlags` /
  `BlackListReason`, so the status needs no extra lookups. If a barcode has several CH rows the
  newest (`ValidationDate`, then `Id`) wins, so a re-labelled case is answered from its latest
  record. If any link in the chain is missing (no case row, no order, no product) the result is
  REJECT — never an empty result.
  `AltCode1` is the barcode column; `Code` (the 40-char full code) and `FullCode` are not used
  for lookup, and `CH.Id` is a 19-digit BIGINT, which is why the proc returns `OrderNumber`.
- **Disabled products (`IsDisabled`) and order `State` do not reject a case** — accepted
  "for now"; revisit only if PMI asks otherwise.
- v1 computed validity in the app (counting aggregation rows, hardcoded "50 bundles"). In v2
  all that logic moves **into the SP** — the app just asks and obeys.

## 5. CCube database (history/audit)

`dbo.ScanHistory`, one row per case answered:

| Column | Notes |
|---|---|
| `Id` | identity PK |
| `ScannedAtUtc` | when we answered |
| `StationId` | which station (from settings) |
| `Barcode` | the case barcode |
| `Verdict` | `PASS` / `REJECT` |
| `ResultCode` | reason name (e.g. `Ok`, `NotValid`, `ScannerNoRead`, `Timeout`, `Error`) |
| `IsSystemReject` | true when we rejected due to *our* fault (timeout/error), so outages don't hide in the reject rate |
| `InExpressId`, `ProductDescription`, `FaCode` | optional, from the SP |
| `CasePacker`, `ProductionAt` | parsed from the barcode (display only) |
| `InExpressMs`, `TotalMs` | timings for monitoring |

Full schema in `database/01-ccube-schema.sql` (creates the table only; it never
drops or changes an existing one).

## 6. Configuration & security

- Stored in `%ProgramData%\CCube\settings.json`. Sections: InExpress connection, CCube connection,
  PLC (IP/rack/slot/DB number), Station id, theme, reject cases from machines, and **AccountGroups**.
- DB passwords (and local dev test-user passwords) stored **DPAPI-encrypted** (`enc:` prefix),
  tied to this machine.
- Configuration access is gated by **Active Directory login**: the user's AD groups are mapped to
  the `Admin` / `Supervisor` / `Operator` lists in `settings.json` (highest privilege wins). Every
  role can VIEW all sections; Admin can edit everything, Supervisor can edit only the machine
  rejection list, and Operator is view-only. Users in no listed group are denied. There is no
  separate admin password.
- Settings screen is **read-only** until **Edit** unlocks the fields the role may change; there is
  no second password prompt. **Test connection** buttons only read, so they work immediately.

## 7. Health checks

- **PLC**: socket connected **and** heartbeat advancing (an open socket alone is not "alive").
- **InExpress**: periodic `SELECT 1` ping, plus live SP-call success/failure.
- **Scanner**: reported *through* the PLC (per-case `ScannerNoRead`, and a scanner-status bit if PMI
  exposes one). The app has no direct scanner link.
- Surfaced as three LEDs on the run screen with plain-language alarm text.

## 8. Running with no hardware (Manual Scan)

There is no Demo mode in this build: `MainForm` always creates the real `S7PlcLink`. Without a
PLC, use **Manual Scan** on the run screen: it validates and saves a typed/scanned barcode through
the *same* validate → display → history path and writes nothing to the PLC. It still needs a
working InExpress connection (run `database/02-inexpress-validate.sql` to build the local
`InExpress2` simulation, then `docs/inexpress/usp_ValidateCase.sql` to install the proc).

## 9. Open items

- [x] InExpress procedure rebuilt against PMFTC's **real** schema + exported data (2026-12-03):
      `intobj.ConsolidatedHierarchies` (`AltCode1` = barcode) → `intobj.Orders` → `mda.ManufacturedProducts`,
      with v1's `CASE` status as `IsValid`. Verified against all 20 real case barcodes in the export
      plus the unknown / blacklisted / not-consolidated / missing-order rejects, through the app.
- [ ] Ask the InExpress DBA for the one index the procedure seeks on —
      `intobj.ConsolidatedHierarchies (AltCode1, ItemObjectTypeId) INCLUDE (OrderId, ValidationDate,
      ConsolidationResultFlags, BlackListReason)` — and for `AltCode1` to be `NVARCHAR`, not `VARCHAR`
      (a type mismatch turns every seek into a full scan).
- [ ] Real PLC DB number + byte offsets + scanner-status bit (PMI / TIA Portal).
- [ ] Confirm CCube DB instance + connection string (email says it's provisioned).
- [ ] Barcode format/length rules (v1 used a fixed 40-char layout; confirm for v2 plausibility check).

## 10. Build order (progress)

- [x] Phase 1 — Scaffold + CLAUDE.md + docs
- [x] Phase 2 — PLC contract (+ an early in-memory Demo PLC, since removed)
- [x] Phase 3 — Validation + InExpress (+ logging brought forward)
- [x] Phase 4 — Scan engine + history
- [x] Phase 5 — Run screen (MainForm) — runnable end-to-end (Manual Scan is the no-hardware path)
- [x] Phase 6 — Settings + admin gate (DPAPI + PBKDF2, read-only→Edit→Save, Test buttons)
- [x] Phase 7 — Real S7 link (`S7PlcLink` via S7.NET plus — the only PLC link in this build)
- [x] Phase 8 — Polish + docs (config guide, shareable design page)
- [x] Phase 9 — Official InExpress stored procedure against the real schema (`docs/inexpress/usp_ValidateCase.sql`)
- [x] Phase 10 — Local InExpress stand-in rebuilt from PMFTC's real tables + CSV exports (`database/02-inexpress-validate.sql`)

**Status: feature-complete for live operation. Pending real-hardware validation at the plant.**
