# Configuring C-Cube (and going live at the plant)

Everything that changes between your laptop and the plant lives in **settings**, not
in code. You never rebuild to deploy — you just fill in the connections.

## Where settings are stored

`C:\ProgramData\CCube\settings.json`

- DB passwords (and any local dev test-user passwords) are **encrypted** (you'll see
  `enc:...`), tied to that PC.
- **AccountGroups** in the same file decides *who* may open Configuration and *which
  sections they see* (see below).
- You normally edit settings **through the app** (Configuration screen), not the file.

## Opening the Configuration screen

1. Click **⚙ Configuration** (top-right of the run screen).
2. Sign in with your **PMFTC Active Directory** credentials (there is no separate
   admin password any more). The app looks up your AD groups and maps them to the
   `AccountGroups` lists in `settings.json`:
   - **Admin** — sees and can edit every section, including **PLC**.
   - **Supervisor** / **Default** — see and can edit everything **except** the PLC
     section (it is hidden).
   - A user in none of the listed groups is **denied**.
   - Highest privilege wins if a user is in several categories (Admin > Supervisor > Default).
3. The screen opens **read-only**. Click **Edit** to unlock the fields — no second
   password prompt.
4. Change what you need, click **Save**, then **restart** when prompted.

### Test connection buttons

Each database and the PLC has a **Test connection** button. These only read, so they
can be used as soon as the screen opens.

## Account groups (`settings.json` → `AccountGroups`)

```json
"AccountGroups": {
    "Domain": "",
    "Admin":      [ "PMFTC_CCube_Admin", "acct_group1" ],
    "Supervisor": [ "PMFTC_CCube_Supervisor", "acct_group2" ],
    "Default":    [ "PMFTC_CCube_Default", "acct_group3" ],
    "DevTestUsers": []
}
```

- Replace the placeholder names with the real PMFTC Active Directory group names.
  A user matches if **any** of their AD groups (direct or nested) equals an entry.
  Both the group's short name (`SamAccountName`) and display name are compared.
  An entry of `*` matches every user (handy in `Default`; use with care in `Admin`).
- `Domain` — leave blank to use the domain this PC is joined to. Set it (e.g.
  `"PMFTC"`) to force a specific domain.
- `DevTestUsers` is a **local-only** fallback used when the PC is **not** joined to
  an AD domain (for testing on a laptop). Each user has `Username`, `Password`
  (encrypted when saved) and `Groups` (matched against the lists above). It is
  ignored on domain-joined PCs.
  > **NOTE:** `DevTestUsers` is for development/testing only and will be removed
  > in a future release once real PMFTC Active Directory group names are in place.

## Settings explained

| Setting | What it is |
|---|---|
| **Station ID** | A short name for this station (stored with every scan). |
| **InExpress → Server / Database** | The plant MES SQL Server and database. |
| **InExpress → Use Windows login** | Ticked = connect as the Windows user. Unticked = use the SQL username/password. |
| **InExpress → Validate procedure** | The stored proc to call, default `dbo.usp_ValidateCase`. |
| **InExpress → Timeout** | Max seconds to wait for a validation answer before rejecting. |
| **C-Cube → Server / Database** | C-Cube's own database, for scan history. Leave blank to skip history. |
| **PLC → IP / Rack / Slot** | How to reach the Siemens S7-1200. S7-1200 is usually Rack 0, Slot 1. (Admin only.) |
| **PLC → Data block number** | The shared data block (DB) number in the PLC program. (Admin only.) |

## Going live at the plant (checklist)

1. Run the database scripts once:
   - `database/01-ccube-schema.sql` on the **C-Cube** database.
   - PMI provides the real `usp_ValidateCase` on **InExpress** (see `database/02-inexpress-validate.sql` for the contract).
2. On the plant PC, run `.\scripts\publish.ps1` output (or copy the published folder) and start `CCube.exe`.
3. Put the real PMFTC AD group names in `AccountGroups` (see above), then restart.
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
