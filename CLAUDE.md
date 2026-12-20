# CLAUDE.md — C-Cube v2

Guidance for Claude (and any developer) working in this repository. Keep it current.

## What this app is

C-Cube is a **shipping-case (cigarette box) validation station** on a factory conveyor at PMFTC.
A Siemens **S7-1200 PLC** tells the app when a case is in position and hands it the case **barcode**
(the scanner writes into the PLC; the app never talks to the scanner directly). The app asks the
plant **InExpress** MES database "is this case valid?", writes **PASS/REJECT** back to the PLC (which
physically keeps or ejects the case), and logs every scan to its own **CCube** database and a
daily **CSV** backup.

This is a C# rebuild of the original VB.NET app (`C:\Users\Asus\Projects\CCubev1`).

## Golden rules (do not break these)

1. **Fail-safe: silence is never a PASS.** A case passes _only_ on an explicit "valid" from
   InExpress. Every timeout, error, missing answer, or unknown state becomes a **REJECT** with a
   named reason code. When in doubt, reject.
2. **Keep it simple and commented.** The owner is not a C# developer. Prefer plain, readable code
   with "what/why" header comments over clever abstractions. No MVVM, no unnecessary layers.
3. **Never block the conveyor.** The verdict must reach the PLC fast. History/DB logging happens
   _after_ the verdict is sent and must never delay it.
4. **Never trust input.** All SQL uses parameters (never string concatenation). Barcodes are
   validated for plausibility before use.
5. **Secrets are never plain text.** DB passwords (and any local dev test-user passwords)
   are DPAPI-encrypted in `settings.json`; Configuration access uses Active Directory login.

## Tech stack (locked)

- **C# / .NET 10**, **WinForms** (code-behind, no XAML/MVVM), **single project**.
- **S7.NET plus** (`S7netplus`) for the PLC. **Microsoft.Data.SqlClient** for SQL Server.
- Config in **`%ProgramData%\CCube\settings.json`** (secrets DPAPI-encrypted; encrypted DB
  passwords only decrypt on the PC that saved them).
- **Manual Scan** is a button on the run screen that opens a panel where the operator
  types/scans a barcode by hand; it runs the _exact same_ validate → display → save path
  as a PLC case (through `ScanEngine.ManualCheck` → the same `Report()`), only it writes
  nothing back to the PLC.
- There is **no Demo mode** in the current build: `MainForm` always creates `S7PlcLink`.
  **Manual Scan** is the no-hardware test path, but it still needs a working InExpress
  connection. Older docs (`DESIGN.md`, `CONFIGURATION.md`) still mention a Demo mode.
- The run screen is a **light/dark industrial HMI** (see `Forms/Theme.cs`, toggle in the
  header). It opens maximized and **cannot be closed from the UI** (no minimize/maximize/
  close buttons, Alt+F4 blocked — only Task Manager can end it). It auto-scans (no start/
  stop button) and shows a **Product Information** card (labels for the last/current scan),
  a full-width **Case Logs** table (max 100 rows on screen), **Event Logs** (max 100 rows), and an
  InExpress/CCube DB/PLC/Scanner **health strip** (green only when confirmed good, red otherwise;
  CCube DB shows NOT SET when no history DB is configured). The **Manual Scan** bar toggles
  in at the _top_ of the Case Logs area (not the window bottom, where a maximized window's
  taskbar hides it). The PMFTC Solutions logo (`CCube/Assets/pmftc-logo.png`) sits top-left.
  Case Logs has 9 columns: Id (from InExpress), Station, Barcode, Case Packer # (parsed
  from the barcode), Product Description + FA Code (from InExpress), Production Date/Time
  (parsed from the barcode), Validation Result (Good/Reject), Scanned Date/Time.

## Where things live (single project, `CCube/`)

| Folder       | What's in it                                                                                                                                                                                                                                                                                         |
| ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Program.cs` | App start-up: single-instance guard, opens `MainForm`.                                                                                                                                                                                                                                               |
| `Forms/`     | The screens: `MainForm` (operator run screen), `SettingsForm`, `LoginPromptForm`, `Theme`.                                                                                                                                                                                                           |
| `Plc/`       | The PLC contract + link. `Db100Layout`/`Db100Frame`/`S7Data` = the byte format; `IPlcLink` with `S7PlcLink` (real S7-1200 link); `ResultCode` (verdict reasons).                                                                                                                                     |
| `Core/`      | The logic: `ScanEngine` (the loop), `Validation`, `HealthMonitor`, `Settings*`, `AuthService`, `CredentialProtector`, `ConnectionTester`, `AppLog`.                                                                                                                                                  |
| `Data/`      | SQL seams: `IValidator`+`InExpressValidator` (the validate SP call → `CaseResult`), `IHistorySink` with `SqlHistoryRepository` (INSERT ScanHistory), `CsvHistoryRepository` (daily CSV backup) and `CompositeHistorySink` (writes to both at once).                                                  |
| `Models/`    | Small data holders like `ScanRecord`.                                                                                                                                                                                                                                                                |
| `database/`  | `01-ccube-schema.sql` (creates `dbo.ScanHistory` + its index in a new or existing DB; never drops a table) and `02-inexpress-validate.sql` (local `InExpress2` simulation: recreates PMFTC's four real InExpress tables from the CSV exports in `database/exports/`, ready for the shipped proc).                                                                                                                        |
| `scripts/`   | `build.ps1`, `start.ps1`, `publish.ps1`, `watch-log.ps1`, `clear-history.ps1`.                                                                                                                                                                                                                       |
| `docs/`      | `DESIGN.md` (living spec), `CODE-TOUR.md` (file-by-file guide), `CONFIGURATION.md`, `HOW-TO-BUILD-RUN-DEBUG.md`, `QUICK-START.txt` (client set-up guide, shipped as README-FIRST.txt in every publish), `inexpress/` (the official `usp_ValidateCase.sql` proc + the generic contract/reference SQL), and the Project Overview `.docx` hand-outs. |

## The scan loop (the heart of the app)

`Core/ScanEngine` polls the PLC ~every 200 ms:

1. Read the whole PLC data block once (a consistent snapshot).
2. New case? (the PLC's `SeqNo` changed **and** its heartbeat is alive).
3. Scanner no-read or implausible barcode → REJECT immediately (no DB call).
4. Otherwise call `InExpressValidator` → the validate proc returns one row:
   `Id, ProductDescription, FaCode, IsValid`. `IsValid=1` → PASS, `0` → REJECT. Hard ~2 s
   timeout; any error/timeout ⇒ REJECT (fail-safe). A missing `IsValid` column also ⇒ REJECT.
5. Write the result to the PLC, echoing `AckSeqNo` **last** so the PLC knows the answer is ready.
6. Build the `ScanRecord`: the InExpress fields above **plus** two fields parsed from the
   barcode client-side for display only — **Case Packer #** and **Production Date/Time**
   (`Core/Validation.cs` → `BarcodeFields`, v1's CBL positions). Parsing is display/history
   only; it is NEVER part of the verdict.
7. Save the scan to history — to **both** the CCube DB and a daily **CSV** backup (the boss
   wants two copies), off the critical path so neither can stall the line.

Two heartbeats run continuously: watch the **PLC heartbeat** (expected to change ~every 500 ms;
frozen for 2 s means the PLC is hung) and pulse our own **PC heartbeat** each loop (~200 ms), so
the PLC fail-safe-rejects if the PC dies.

**Reject cases from machines** (Configuration → checkbox + a grid of machine #s, stored in
`settings.json` under `Masking`). The roster of machines shown is `Masking.AllMachines`, a plain
array that lives ONLY in `settings.json` (the code keeps no built-in list) — add/remove numbers
there and restart; the grid just loops over whatever the file provides. When the master checkbox
is on, every machine is ticked by default (normal scan → InExpress → Accept/Reject). Unticking a
machine EXEMPTS it: `MaskedMachines` stores the unticked set, and a case from one of those machines
is still validated, saved to CCube + CSV, and shown with its **real** result — the _only_ change is
the signal sent back to the PLC in step 5 is forced to **GOOD**, so the case is physically kept
(never ejected) whatever InExpress said. This is a deliberate operator override, so it doesn't
violate the fail-safe rule (it's an explicit config, not silence). It's checked in
`ScanEngine.IsMachineBypassed` and applied only on the PLC path (manual scans don't touch the PLC).

## Build / run / test

```powershell
.\scripts\build.ps1      # compile
.\scripts\start.ps1      # build + run
.\scripts\publish.ps1 -SingleFile -Zip   # versioned self-contained build -> publish\v<version>\ + dist\CCube-v<version>-YYYYMMDD.zip
.\scripts\watch-log.ps1  # watch live logs
.\scripts\clear-history.ps1   # wipe dbo.ScanHistory on a TEST DB (asks to confirm; -IncludeCsv, -Force)
```

Or in **Visual Studio 2022**: open `CCube.slnx`, press **F5**. (Visual Studio is recommended for the
WinForms drag-and-drop designer; VS Code works too but has no visual designer.)

`publish.ps1` reads the version from `CCube\CCube.csproj` (`<Version>`), builds into
`publish\v<version>\` (older version folders stay beside it), and copies `docs\QUICK-START.txt` to
`README-FIRST.txt`, root `CHANGELOG.txt` to `CHANGELOG.txt`, `database\01-ccube-schema.sql` to
`ccube-schema.sql`, and the InExpress procedure to `usp_ValidateCase.sql` beside the exe; `-Zip`
writes the versioned hand-over zip to `dist\` (git-ignored). The publish output is
**self-contained win-x64**, so the plant PC needs no .NET, Visual Studio, or SQL client installed.
Daily log files under `%LocalAppData%\CCube\logs\` older than 6 months are deleted automatically
(checked once per day; CSV history is untouched).

To test without a PLC, use **Manual Scan**: it validates and saves through the same path as a
case but sends nothing to the PLC. It still needs a working InExpress connection.

## Deployment (new plant PC)

- Copy the published folder (keep `Assets\` beside `CCube.exe`) and run `CCube.exe`.
- First run creates `%ProgramData%\CCube\settings.json` with **placeholder** `AccountGroups`
  names (`PMFTC-CCube-Admins` / `-Supervisors` / `-Operators`). Nobody can open Configuration
  until those are replaced with the real PMFTC Active Directory group names (and
  `AccountGroups.Domain` set if needed) and the app restarted. The app tells people instead of
  failing silently: `SettingsStore.Load()` logs `Configuration is locked…` once per start-up
  (`AccountGroupSettings.NeedsSetup`) and the Configuration login shows
  `AccountGroupSettings.SetupHint`. Scanning is unaffected while it is unset.
- Clicking **Configuration** prompts for AD credentials (`LoginPromptForm` → `AuthService`):
  every role can VIEW all sections; `Admin` can edit everything, `Supervisor` can edit only the
  "Reject cases from machines" list, and `Operator` is view-only.
  `DevTestUsers` in `AccountGroups` only applies when the PC is not joined to an AD domain.
  DevTestUsers is temporary — development/testing only — and will be removed in a future
  release once real PMFTC Active Directory group names are in place.
- Run `01-ccube-schema.sql` in the database that will hold history — a new empty database or an
  existing one (PMFTC will import it into `capas2026_db`). It only creates `dbo.ScanHistory` + its
  index and never drops or alters an existing table, so it is safe on a live database. The script
  has no `USE` and no database name, so it creates the table in whichever database is selected, and
  the app reads the name from settings (`CCube.Database`) — **no database name is hardcoded in the
  app**. Ensure the real InExpress proc exists and the C-Cube login has `EXECUTE` on it. The C-Cube
  login needs `SELECT`/`INSERT` on `dbo.ScanHistory` in that database (and `DELETE` only if somebody
  will run `scripts/clear-history.ps1` there — never on the plant DB).
- Configure Station ID, InExpress, CCube, and PLC through Configuration, use the Test buttons,
  Save, then restart. `HistoryCsvFolder` and `Masking.AllMachines` are JSON-only settings.
- PLC prerequisites: reachable on **TCP 102**, "optimized block access" **OFF**, and PUT/GET
  enabled on the CPU.
- DB passwords are DPAPI machine-scoped: if `settings.json` is copied to another PC, re-enter
  them there.

## Integration items still open (confirm before plant deployment)

- **InExpress stored proc is written** — `docs/inexpress/usp_ValidateCase.sql` (official, deploy this).
  `database/02-inexpress-validate.sql` rebuilds the local `InExpress2` stand-in from PMFTC's own
  table exports; it deliberately does NOT contain a copy of the proc (run the shipped file after it).
  Contract: `usp_ValidateCase(@Barcode NVARCHAR(50))` returns ONE row
  `Id INT, ProductDescription NVARCHAR, FaCode NVARCHAR, IsValid BIT`.
  Built on the **real** PMFTC schema (their column-list exports + data samples, 2026-12-03):
  `intobj.ConsolidatedHierarchies` (`AltCode1` = scanned barcode, `ItemObjectTypeId = 3` = a case) →
  `intobj.Orders` (`Id` = `CH.OrderId`, giving `OrderNumber` + `ManufacturedProductId`) →
  `mda.ManufacturedProducts` (`Code` = FA code, `Description`). `Id` = `Orders.OrderNumber`,
  `ProductDescription`/`FaCode` = `ManufacturedProducts.Description`/`.Code`, and `IsValid` is the
  status v1 computed in `CCube1.sql`: 1 only when the joined record exists **and**
  `ConsolidationResultFlags & 1 = 1` **and** `BlackListReason = 0`. Newest `ValidationDate`/`Id`
  wins if a barcode has several rows. Three index seeks (~6 logical reads, ~0.3 ms measured).
- **The real schema corrected the earlier guess**: validation is NOT
  `PLS.PlsEvents → intobj.OrderHistory` (that was an assumption that did not hold at PMFTC).
  There is no event table in the path; the label itself lives in `ConsolidatedHierarchies`.
  `CH.Id` is a 19-digit **BIGINT**, so the proc returns `Orders.OrderNumber` (INT) as `Id`
  because the app's `ScanHistory.InExpressId` is INT.
- **Lookups the proc needs on InExpress**: `intobj.ConsolidatedHierarchies (AltCode1, ItemObjectTypeId)
  INCLUDE (OrderId, ValidationDate, ConsolidationResultFlags, BlackListReason)`; `Orders` and
  `ManufacturedProducts` are already keyed on `Id`. The barcode column must be `NVARCHAR` (a
  `VARCHAR` column cannot seek against `@Barcode NVARCHAR(50)`). The scanned barcode is
  `AltCode1` — **not** `Code` (the 40-char full code) and not `FullCode`.
- **Missing `IsValid` column** is now a REJECT: `InExpressValidator` reads the column by name and never
  falls back to another column.
- **PLC data-block number + byte offsets** live in `Plc/Db100Layout.cs`; confirm against the real
  TIA Portal program. The DB must have "optimized block access" **off** and PUT/GET enabled.
- **Connection strings / PLC IP / station id** are configured per-machine in `settings.json` — no
  code change to move from laptop to plant.
- **Barcode field positions** (v1's CBL rule, all in `Core/Validation.cs` → `BarcodeFields`,
  1-based chars): **Case Packer #** = chars 33-34; **Production Date/Time** = year 23-24,
  month 25-26, day 27-28, hour 35-36, min 37-38, sec 39-40. These feed display/history only,
  never the verdict. They return null for a short/garbled barcode so the grid shows a blank cell
  instead of a wrong value. **Checked against the real site barcode**
  `010541070651885620891126112010MB34085922` and it parses correctly: chars 23-28 are `261120`
  (2026-11-20), 33-34 are `34` (Case Packer #34) and 35-40 are `085922` (08:59:22), i.e. the
  layout is `... YYMMDD 10 MB <packer 2> HHMMSS`. Still worth a confirming word with PMI, but
  the mapping is no longer a suspicion.
- **Local test databases**: `localhost\SQLEXPRESS`, `InExpress2` (`intobj.ConsolidatedHierarchies`,
  `intobj.Orders`, `intobj.OrdersHistory`, `mda.ManufacturedProducts` + `usp_ValidateCase`) and `CCube2`
  (`dbo.ScanHistory`). Refresh InExpress2 with `database/02-inexpress-validate.sql`, then run
  `docs/inexpress/usp_ValidateCase.sql`; refresh CCube2 with `database/01-ccube-schema.sql`. The four
  CSV exports PMFTC provided are kept in `database/exports/`; copy them to `C:\ProgramData\CCube\import\`
  before running 02 (the SQL service account must be able to read that folder). The exports contain
  only valid cases, so 02 adds three clearly-marked local demo rows (blacklisted / not consolidated /
  missing order) for the REJECT demo.
- **CSV history backup** is written to `AppSettings.HistoryCsvFolder` (default `C:\CCube\History`),
  one file per day under a `yyyy-MM` subfolder. It runs alongside the DB save, not instead of it.

## Reference material (not shipping code)

- `C:\Users\Asus\Projects\CCubev1` — the original VB app (business-logic source of truth).
- `C:\Users\Asus\Projects\__backup\c-cube` — a mature WPF rebuild we borrow PLC/security patterns from.
- `C:\Users\Asus\Projects\__backup\CCubev2` — an earlier simple WinForms attempt.
