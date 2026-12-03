# C-Cube v2 - Demo Barcode List

Use these in **Manual Scan** (the bar at the top of the Case Logs area on the run
screen). Paste a barcode into the field and press Enter / click **Check**.
Every row below was run through the real app path against the local `InExpress2`
database - which is rebuilt from **PMFTC's own table exports** - so the screen
will show exactly what is listed.

## How to demo

1. Run `CCube.exe` (from `publish\` or `dist\CCube-v2-20261203.zip`).
2. The run screen opens maximized. Click **Manual Scan** at the top of the Case
   Logs area; the entry bar drops down.
3. Paste a barcode from the table into the field and press **Enter** (or click
   **Check**).
4. The Product Information card fills in and a row is added to Case Logs and
   Event Logs. The CSV backup file is written at the same time.
5. To demo a scanner no-read, tick the **No Read** box next to the field and
   press Enter with an empty field.
6. To demo a short/garbled barcode, paste `ABC` (3 characters).

## Good cases (from PMFTC's export)

These are real cases from `database\exports\CHResult.csv`, so the product, FA code and
order number are the plant's own data.

| # | Barcode (paste exactly, 40 chars) | Product on screen | FA code | CP # | Production date/time | What it shows |
|---|---|---|---|---|---|---|
| 1 | `010541070651885620891126111910MB45105249` | MARLBORO RED 3.5 KS BOX 20 | FA081645.07 | 45 | 2026-11-19 10:52:49 | Normal pass (order 101433491) |
| 2 | `010541070651885620891126111910MB34100348` | MARLBORO RED 3.5 KS BOX 20 | FA081645.07 | 34 | 2026-11-19 10:03:48 | Same product, different packer and order (101433487) |
| 3 | `010480650461077820691126111910MB31122922` | MARLBORO ICE BLAST MEGA MNT KS BOX 20 | FA072360.18 | 31 | 2026-11-19 12:29:22 | Normal pass (101433486) |
| 4 | `011480017702420420581126111910MB23135722` | FORTUNE INTLMNT MNT 100 BOX 20 | FA064196.35 | 23 | 2026-11-19 13:57:22 | Normal pass (101433484) |
| 5 | `0104806504613182200411261119102G32082515` | L&M RED 7.1 KS BOX 20 SLI | FA079171.04 | 32 | 2026-11-19 08:25:15 | Normal pass (101433500) |
| 6 | `010480650461374820111126111910MB41135605` | MARLBORO CRAFTED ICE MNT KS BOX 20 | FA083032.07 | 41 | 2026-11-19 13:56:05 | Normal pass (101433494) |

## Reject cases

The PMFTC export only contains valid cases, so `database/02-inexpress-validate.sql`
adds these three clearly-marked local demo rows (rows 7-9). They are copies of case 1
with a different time in the barcode and a deliberately broken status.

| # | Barcode (paste exactly, 40 chars) | Verdict | Product on screen | CP # | Production date/time | What it shows |
|---|---|---|---|---|---|---|
| 7 | `010541070651885620891126111910MB45105301` | REJECT | MARLBORO RED 3.5 KS BOX 20 (shown) | 45 | 2026-11-19 10:53:01 | Case exists but is **blacklisted** (`BlackListReason > 0`) |
| 8 | `010541070651885620891126111910MB45105302` | REJECT | MARLBORO RED 3.5 KS BOX 20 (shown) | 45 | 2026-11-19 10:53:02 | **Consolidation not complete** (`ConsolidationResultFlags` bit 1 cleared) |
| 9 | `010541070651885620891126111910MB45105303` | REJECT | - | 45 | 2026-11-19 10:53:03 | Case points at an **order that does not exist** (blank details, fail-safe) |
| 10 | `0000000000000000000000000000000000000000` | REJECT | - | - | - | Barcode InExpress has never seen |
| 11 | `ABC` | REJECT | - | - | - | Too short / garbled: rejected before any DB call |
| - | (tick the **No Read** box, empty field) | REJECT | - | - | - | Scanner no-read |

### Talking points per reject

- **Row 7** - the label is real and the product is known, but it is blacklisted, so the
  verdict is REJECT. This is the same `CASE` status the old VB app computed
  (`ISNULL(ConsolidationResultFlags,0) & 1 = 0 OR ISNULL(BlackListReason,0) > 0`), now
  inside the procedure.
- **Row 8** - the case exists but its consolidation never completed, so it is not a
  finished, valid case yet.
- **Row 9** - the label points at an order that is not in `intobj.Orders`. The procedure
  returns one explicit "not valid" row (no product, no id) instead of an empty result -
  the fail-safe rule.
- **Row 10** - an unknown barcode follows the same path and is rejected, never passed.
- **Row 11 / No Read** - rejected locally in the app, no InExpress call made.

## Masking ("Reject cases from machines")

Masking is a configuration, not a code change. With it on, a case from an **unticked**
machine is still validated, saved to CCube + CSV and shown with its real result - the only
change is that the signal sent to the PLC is forced to **GOOD**, so the case is physically
kept instead of ejected. Manual Scan never touches the PLC, so the Case Logs keep showing
the real result either way.

Machine numbers in this demo set: **11 to 46** (all of them are in `Masking.AllMachines`,
which is configured in `settings.json`).

### How to demonstrate it

Masking can only be seen on a **real PLC case** (the PLC path), because Manual Scan
never touches the PLC. With no PLC on the demo laptop, do it like this:

1. Click **Configuration**, sign in as `Admin` or `Supervisor`.
2. Open **Reject cases from machines**, tick the master checkbox to enable it.
3. Untick machine **45** (the packer of the reject cases above). Click **Save**, answer
   **Yes** to restart.
4. Show the grid: machine 45 is now greyed out / unticked while the others stay ticked.
5. Run case **7** (packer 45, a reject) through **Manual Scan**: the Case Logs row
   still shows **Reject** - that is by design, masking never changes what is recorded -
   but the **Event Logs** now print
   `Manual check: machine 45 is exempt from rejection (would be kept on a real line); real result NotValid`.
6. Explain that on a real line that case would be **kept** instead of ejected, and that
   the PLC signal is logged as `machine exempt from rejection -> PLC told GOOD
   (actual result NotValid)` in the **Event Logs** panel and in the daily log file
   (`%LocalAppData%\CCube\logs\ccube-YYYYMMDD.log`).
7. Turn the master checkbox off and restart to put the station back to normal.

If you do have a PLC on the demo bench, run case 7 as a **real** case instead of a
Manual Scan and the Event Logs line above will appear on screen.

## Housekeeping

- Every Manual Scan also writes a row to `CCube2.dbo.ScanHistory` and a line to the daily
  CSV (`C:\CCube\History\yyyy-MM\CCube-History-yyyy-MM-dd.csv` by default).
- To start the demo with a clean history: `.\scripts\clear-history.ps1 -IncludeCsv -Force`.
- The run screen is maximized with no close button; end the demo from Task Manager if needed.
- The app is single-instance: a second `CCube.exe` only shows "C-Cube is already running".

## Where the data comes from

All of the above comes from the local `InExpress2` database, built by
`database/02-inexpress-validate.sql` from PMFTC's CSV exports (kept in
`database/exports/`) plus three local demo rows. The procedure itself is
`docs/inexpress/usp_ValidateCase.sql` and is deployed unchanged at the plant. If you
re-run both scripts before the demo, the expected results above stay the same.
