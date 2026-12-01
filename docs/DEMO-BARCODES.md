# C-Cube v2 - Demo Barcode List

Use these in **Manual Scan** (the bar at the top of the Case Logs area on the run
screen). Paste a barcode into the field and press Enter / click **Check**.
Every row below was run through the real app path against the local `InExpress2`
database, so the screen will show exactly what is listed.

## How to demo

1. Run `CCube.exe` (from `publish\` or `dist\CCube-v2-20261201.zip`).
2. The run screen opens maximized. Click **Manual Scan** at the top of the Case
   Logs area; the entry bar drops down.
3. Paste a barcode from the table into the field and press **Enter** (or click
   **Check**).
4. The Product Information card fills in and a row is added to Case Logs and
   Event Logs. The CSV backup file is written at the same time.
5. To demo a scanner no-read, tick the **No Read** box next to the field and
   press Enter with an empty field.
6. To demo a short/garbled barcode, paste `ABC` (3 characters).

## The list

| # | Barcode (paste exactly, 40 chars) | Verdict | Product on screen | FA code | CP # | Production date/time | What it shows |
|---|---|---|---|---|---|---|---|
| 1 | `010541070651885620891126112010MB34085922` | GOOD | MARLBORO RED 3.5 KS BOX 20 | FAD81645.07 | 34 | 2026-11-20 08:59:22 | The real case photographed on site |
| 2 | `0110461200000001000001250921000011143005` | GOOD | MARLBORO RED 3.5 KS BOX 20 | FAD81645.07 | 11 | 2025-09-21 14:30:05 | Normal pass |
| 3 | `0110461200000002000002250921000012143009` | GOOD | MARLBORO GOLD 3.5 KS BOX 20 | FAD81645.08 | 12 | 2025-09-21 14:30:09 | Normal pass |
| 4 | `0110461200000003000003250920000013223000` | GOOD | MARLBORO ICE BLAST 3.5 KS BOX 20 | FAD81645.09 | 13 | 2025-09-20 22:30:00 | Order with 2 versions: newest wins |
| 5 | `0110461200000004000004250921000014230015` | GOOD | FORTUNE RED 3.5 KS BOX 20 | FAD81645.10 | 14 | 2025-09-21 23:00:15 | Normal pass |
| 6 | `0110461200000005000005250921000015233018` | GOOD | PHILIP MORRIS BLUE 3.5 KS BOX 20 | FAD81645.11 | 15 | 2025-09-21 23:30:18 | Normal pass |
| 7 | `0110461200000006000006250921000016233022` | REJECT | - | - | 16 | 2025-09-21 23:30:22 | Label exists but not as a packing event |
| 8 | `0110461200000007000007250921000017233025` | REJECT | - | - | 17 | 2025-09-21 23:30:25 | Packing event exists but its order does not |
| 9 | `0110461200000008000008250921000018233028` | REJECT | - | - | 18 | 2025-09-21 23:30:28 | Newest event orphaned: no fallback to an older event |
| 10 | `0110461200000009000009250921000019233031` | REJECT | - | - | 19 | 2025-09-21 23:30:31 | Barcode InExpress has never seen |
| 11 | `ABC` | REJECT | - | - | - | - | Too short / garbled: rejected before any DB call |
| - | (tick the **No Read** box, empty field) | REJECT | - | - | - | - | Scanner no-read |

### Talking points per reject

- **Row 4 (ICE BLAST)** - the order has two versions in `OrderHistory`; the app shows the
  *newest* product (ICE BLAST), never the old one. This is the reason the procedure uses
  `CROSS APPLY ... TOP (1) ORDER BY OrderVersion DESC` instead of one plain `INNER JOIN`.
- **Row 7** - InExpress knows the label, but only as a non-packing event, so it is not a
  valid case.
- **Row 8** - the packing event is there but points at an order that does not exist.
- **Row 9** - the newest of two events points at a missing order, but an older event would
  have validated. The procedure is deliberately written to **reject** rather than answer from
  the older event. This is the fail-safe rule in action.
- **Row 11 / No Read** - rejected locally in the app, no InExpress call made.

## Masking ("Reject cases from machines")

Masking is a configuration, not a code change. With it on, a case from an **unticked**
machine is still validated, saved to CCube + CSV and shown with its real result - the only
change is that the signal sent to the PLC is forced to **GOOD**, so the case is physically
kept instead of ejected. Manual Scan never touches the PLC, so the Case Logs keep showing
the real result either way.

Machine numbers in this demo set: **11 to 19** (all of them are in `Masking.AllMachines`,
which is configured in `settings.json`).

### How to demonstrate it

Masking can only be seen on a **real PLC case** (the PLC path), because Manual Scan
never touches the PLC. With no PLC on the demo laptop, do it like this:

1. Click **Configuration**, sign in as `Admin` or `Supervisor`.
2. Open **Reject cases from machines**, tick the master checkbox to enable it.
3. Untick machine **17** (and/or **16**). Click **Save**, answer **Yes** to restart.
4. Show the grid: machine 17 is now greyed out / unticked while the others stay ticked.
5. Run case **8** (packer 17, a reject) through **Manual Scan**: the Case Logs row
   still shows **Reject** - that is by design, masking never changes what is recorded -
   but the **Event Logs** now print
   `Manual check: machine 17 is exempt from rejection (would be kept on a real line); real result NotValid`.
6. Explain that on a real line that case would be **kept** instead of ejected, and that
   the PLC signal is logged as `machine exempt from rejection -> PLC told GOOD
   (actual result NotValid)` in the **Event Logs** panel and in the daily log file
   (`%LocalAppData%\CCube\logs\ccube-YYYYMMDD.log`).
7. Turn the master checkbox off and restart to put the station back to normal.

If you do have a PLC on the demo bench, run case 8 as a **real** case instead of a
Manual Scan and the Event Logs line above will appear on screen.

## Housekeeping

- Every Manual Scan also writes a row to `CCube2.dbo.ScanHistory` and a line to the daily
  CSV (`C:\CCube\History\yyyy-MM\CCube-History-yyyy-MM-dd.csv` by default).
- To start the demo with a clean history: `.\scripts\clear-history.ps1 -IncludeCsv -Force`.
- The run screen is maximized with no close button; end the demo from Task Manager if needed.
- The app is single-instance: a second `CCube.exe` only shows "C-Cube is already running".

## Where the data comes from

All of the above comes from the local `InExpress2` database, seeded by
`database/02-inexpress-validate.sql` (the same procedure body as
`docs/inexpress/usp_ValidateCase.sql`). If you re-run that script before the demo, the
expected results above stay the same.