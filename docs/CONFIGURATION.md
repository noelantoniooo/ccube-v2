# Configuring C-Cube (and going live at the plant)

Everything that changes between your laptop and the plant lives in **settings**, not
in code. You never rebuild to deploy — you just fill in the connections.

## Where settings are stored

`C:\ProgramData\CCube\settings.json`

- DB passwords (and any local dev test-user passwords) are **encrypted** (you'll see
  `enc:...`), tied to that PC.
- **AccountGroups** in the same file decides *who* may open Configuration and *what
  they may edit* (see below).
- You normally edit settings **through the app** (Configuration screen), not the file.

## Opening the Configuration screen

1. Click **⚙ Configuration** (top-right of the run screen).
2. Sign in with your **PMFTC Active Directory** credentials (there is no separate
   admin password any more). The app looks up your AD groups and maps them to the
   `AccountGroups` lists in `settings.json`:
   - **Admin** — sees and can edit every section, including **PLC** and the
     **Reject cases from machines** list.
   - **Supervisor** — sees every section, but can only edit the
     **Reject cases from machines** list (database and PLC fields are read-only).
   - **Operator** — sees every section but can edit nothing (view only).
   - A user in none of the listed groups is **denied**.
   - Highest privilege wins if a user is in several categories (Admin > Supervisor > Operator).
3. The screen opens **read-only**. Admin and Supervisor can click **Edit** to unlock
   the fields they are allowed to change — no second password prompt. (Operator has
   no Edit button; it is view-only.)
4. Change what you need, click **Save**, then **restart** when prompted.
   Admins also see **Reboot** and **Shutdown** buttons on the right side of the
   button bar — these restart or close the whole app (confirm first).">

### Test connection buttons

Each database and the PLC has a **Test connection** button. These only read, so they
can be used as soon as the screen opens.

## Account groups (`settings.json` → `AccountGroups`)

```json
"AccountGroups": {
    "Domain": "",
    "Admin":      [ "PMFTC-CCube-Admins" ],
    "Supervisor": [ "PMFTC-CCube-Supervisors" ],
    "Operator":   [ "PMFTC-CCube-Operators" ],
    "DevTestUsers": []
}
```

- The three names above are **placeholders**: the app writes them on first run so the
  setting is visible and obviously not real yet. **Nothing works until you replace
  them** with PMFTC's real Active Directory group names and restart — no account can
  match a placeholder, so Configuration refuses every login. The app says so in two
  places: a `Configuration is locked…` line in the log at start-up, and a message when
  the Configuration login opens. The run screen (scanning, validation, history) is
  unaffected.
- A user matches if **any** of their AD groups (direct or nested) equals an entry.
  Entries are matched case-insensitively and `DOMAIN\Group` is accepted.
- `"*"` as an entry matches every authenticated user (usable, but it makes everyone
  in that role — normally you want the real group names).
- `Domain` — leave blank to use the domain this PC is joined to. Set it (e.g.
  `"PMFTC"`) to force a specific domain.
- `DevTestUsers` is a **local-only** fallback used when the PC is **not** joined to
  an AD domain (for testing on a laptop). Each user has `Username`, `Password`
  (encrypted when saved; a hand-typed plain password also works and gets encrypted
  the next time Configuration saves) and `Groups` (matched against the lists above).
  It is ignored on domain-joined PCs.
  > **NOTE:** `DevTestUsers` is for development/testing only and will be removed
  > in a future release once real PMFTC Active Directory group names are in place.

## Settings explained

| Setting | What it is |
|---|---|
| **Station ID** | A short name for this station (stored with every scan). |
| **InExpress → Server / Database** | The plant MES SQL Server and database. |
| **InExpress → Use Windows login** | Ticked = connect as the Windows user. Unticked = use the SQL username/password. |
| **InExpress → Validate procedure** | The stored proc to call, default `dbo.usp_ValidateCase` (we supply it: `docs/inexpress/usp_ValidateCase.sql`). |
| **InExpress → Timeout** | Max seconds to wait for a validation answer before rejecting. |
| **C-Cube → Server / Database** | C-Cube's own database, for scan history. Leave blank to skip history. |
| **PLC → IP / Rack / Slot** | How to reach the Siemens S7-1200. S7-1200 is usually Rack 0, Slot 1. (Admin can edit; every role can view.) |
| **PLC → Data block number** | The shared data block (DB) number in the PLC program. (Admin can edit; every role can view.) |

## Going live at the plant (checklist)

1. Run the database scripts once:
   - `database/01-ccube-schema.sql` in the database that will hold history — a new empty one,
     or an existing one (PMFTC uses `capas2026_db`). The script only creates `dbo.ScanHistory`
     and its index (no DROP), so it is safe on an existing database; then point
     Configuration → C-Cube → Database at it (the app has no database name built in).
   - `docs/inexpress/usp_ValidateCase.sql` on the **InExpress** database (it is written
     against the real InExpress tables — `intobj.ConsolidatedHierarchies` → `intobj.Orders` →
     `mda.ManufacturedProducts`), then grant the C-Cube login EXECUTE on it. For a local
     dry run use `database/02-inexpress-validate.sql`, which recreates those tables from
     PMFTC's CSV exports, then run the same proc script against `InExpress2`.
2. On the plant PC, run `.\scripts\publish.ps1` output (or copy the published folder) and start `CCube.exe`.
3. Put the real PMFTC AD group names in `AccountGroups`, replacing the placeholders
   (see above), then restart. Without this step Configuration refuses every login.
4. Configuration → sign in as an **Admin** → Edit:
   - Fill in **InExpress** and **C-Cube** connections (use the Test buttons).
   - Fill in the **PLC** IP / rack / slot / DB number (Test reachability).
5. **Save** and **restart**. The app now validates live cases automatically.

### PLC (TIA Portal) prerequisites

For the app to read/write the data block, PMI must, on that DB:
- Turn **OFF** "Optimized block access".
- Enable **PUT/GET** communication on the CPU.

The exact byte layout the app expects is in `CCube/Plc/Db100Layout.cs` — it must match
the PLC program.
