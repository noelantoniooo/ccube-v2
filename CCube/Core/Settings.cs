// Settings.cs
// -----------------------------------------------------------------------------
// The app's configuration, as plain C# objects, loaded from and saved to
// %ProgramData%\CCube\settings.json (see SettingsStore). It holds the database
// connections, the PLC address and the station id - the values that differ per
// machine.
//
// DB passwords (and any local dev test-user passwords) are held in memory while
// the app runs but stored ENCRYPTED on disk (CredentialProtector). Configuration
// access is gated by Active Directory login + AccountGroups role mapping.
// -----------------------------------------------------------------------------

using System.Text.Json.Serialization;
using Microsoft.Data.SqlClient;

namespace CCube.Core;

public sealed class AppSettings
{
    public string StationId { get; set; } = "STN1";

    // Dark colour theme (off = light).
    public bool ThemeDark { get; set; }

    // Where the daily CSV history backup is written (a folder per month is created
    // underneath). Edit in settings.json to point at a shared/plant location.
    public string HistoryCsvFolder { get; set; } = @"C:\CCube\History";

    public InExpressSettings InExpress { get; set; } = new();
    public CCubeSettings CCube { get; set; } = new();
    public PlcSettings Plc { get; set; } = new();
    public AccountGroupSettings AccountGroups { get; set; } = new();
    public MaskingSettings Masking { get; set; } = new();
}

/// <summary>
/// "Reject cases from machines" (Configuration -> checkbox + a grid of machine #s,
/// stored in settings.json under "Masking").
///
/// When the master checkbox is ON, the grid is shown with EVERY machine ticked by
/// default (ticked = the normal scan -> InExpress -> Accept/Reject path). Unticking
/// a machine EXEMPTS it: its cases are still validated, saved and shown with their
/// real result, but the signal sent to the PLC is forced to GOOD so the case is
/// physically kept. Machine numbers run 11-46.
/// </summary>
public sealed class MaskingSettings
{
    // Master switch ("Reject cases from machines"). When OFF, every case follows
    // the normal reject path; the machine grid is hidden.
    public bool Enabled { get; set; }

    // The full roster of machine numbers the Configuration screen shows as
    // checkboxes. The list lives ONLY in settings.json ("AllMachines"): add or
    // remove a machine there and restart. The code keeps no built-in list - the
    // grid simply loops over whatever settings.json provides.
    public List<int> AllMachines { get; set; } = new();

    // Machines whose cases are EXEMPT from rejection (shown UNTICKED in the grid).
    // Only cases from these get the forced-GOOD signal to the PLC.
    public List<int> MaskedMachines { get; set; } = new();

    /// <summary>True if this machine's cases should be kept regardless of the result.</summary>
    public bool IsMasked(int machineNumber) =>
        Enabled && MaskedMachines.Contains(machineNumber);

    /// <summary>The roster from settings.json, sorted and de-duplicated.</summary>
    public IReadOnlyList<int> Roster() =>
        (AllMachines ?? new List<int>()).Distinct().OrderBy(m => m).ToList();
}

/// <summary>Connection to the plant's InExpress (MES) database.</summary>
public sealed class InExpressSettings
{
    public string Server { get; set; } = "";
    public string Database { get; set; } = "";
    public bool IntegratedSecurity { get; set; } = true; // use the Windows login
    public string Username { get; set; } = "";
    public string Password { get; set; } = "";
    public string ProcName { get; set; } = "dbo.usp_ValidateCase";
    public int TimeoutSeconds { get; set; } = 2;

    [JsonIgnore] // computed, not stored
    public bool IsConfigured => !string.IsNullOrWhiteSpace(Server) && !string.IsNullOrWhiteSpace(Database);

    public string BuildConnectionString() =>
        SqlConnStrings.Build(Server, Database, IntegratedSecurity, Username, Password);
}

/// <summary>Connection to C-Cube's own database (history / audit).</summary>
public sealed class CCubeSettings
{
    public string Server { get; set; } = "";
    public string Database { get; set; } = "";
    public bool IntegratedSecurity { get; set; } = true;
    public string Username { get; set; } = "";
    public string Password { get; set; } = "";

    [JsonIgnore] // computed, not stored in the file
    public bool IsConfigured => !string.IsNullOrWhiteSpace(Server) && !string.IsNullOrWhiteSpace(Database);

    public string BuildConnectionString() =>
        SqlConnStrings.Build(Server, Database, IntegratedSecurity, Username, Password);
}

/// <summary>How to reach the Siemens S7-1200 PLC.</summary>
public sealed class PlcSettings
{
    public string IpAddress { get; set; } = "192.168.0.1";
    public int Rack { get; set; } = 0;
    public int Slot { get; set; } = 1;      // S7-1200/1500 typically slot 1
    public int DbNumber { get; set; } = 100; // the shared data block number
}

/// <summary>
/// Active Directory account-group mapping for Configuration access.
/// Users sign in with AD credentials when opening Configuration; their AD groups
/// are matched against Admin, Supervisor, and Operator (highest privilege wins).
/// All roles can VIEW every section; the role only decides what may be EDITED:
///   Admin      - everything (databases, PLC, machine rejection).
///   Supervisor - only the machine rejection list.
///   Operator   - nothing (view only).
/// </summary>
public sealed class AccountGroupSettings
{
    // The names a NEW install starts with. They are NOT real groups: nobody can
    // open Configuration until someone replaces them with PMFTC's real Active
    // Directory group names in settings.json and restarts the app. They are
    // obvious on purpose (so they are never mistaken for a working group) and
    // are constants so the app can tell "still the placeholder" from "a real
    // group was configured" and warn instead of just denying every login.
    public const string AdminPlaceholder = "PMFTC-CCube-Admins";
    public const string SupervisorPlaceholder = "PMFTC-CCube-Supervisors";
    public const string OperatorPlaceholder = "PMFTC-CCube-Operators";

    // Optional AD domain (e.g. "PMFTC"). Leave blank to use the domain this PC
    // is joined to.
    public string Domain { get; set; } = "";

    public List<string> Admin { get; set; } = new() { AdminPlaceholder };
    public List<string> Supervisor { get; set; } = new() { SupervisorPlaceholder };
    public List<string> Operator { get; set; } = new() { OperatorPlaceholder };

    // Optional test users used ONLY when this PC is not joined to an AD domain
    // (for local dev/testing without plant AD). Ignored on domain-joined PCs.
    public List<DevTestUser> DevTestUsers { get; set; } = new();

    /// <summary>
    /// True while every list still holds only its placeholder (or is empty), i.e.
    /// no real group has been chosen yet and Configuration cannot be opened by
    /// anyone. Used to warn in the log and to explain the login refusal.
    /// </summary>
    [JsonIgnore]
    public bool NeedsSetup =>
        !HasRealEntry(Admin, AdminPlaceholder) &&
        !HasRealEntry(Supervisor, SupervisorPlaceholder) &&
        !HasRealEntry(Operator, OperatorPlaceholder);

    /// <summary>What an administrator has to do to unlock Configuration.</summary>
    public static string SetupHint =>
        "C-Cube is not set up yet: no PMFTC Active Directory group has been chosen, "
        + "so Configuration cannot be opened.\r\n\r\n"
        + "An administrator must open this file\r\n\r\n"
        + "    " + SettingsStore.FilePath + "\r\n\r\n"
        + "and replace the placeholder names under \"AccountGroups\" (Admin, Supervisor, "
        + "Operator) with the real PMFTC AD group names, then restart C-Cube.\r\n\r\n"
        + "Scanning, validation and history on the run screen are not affected.";

    // A list "has a real entry" once it holds anything other than its placeholder.
    // ("*" is allowed by AuthService and counts as a real entry.)
    private static bool HasRealEntry(List<string>? groups, string placeholder) =>
        groups is not null && groups.Any(g =>
            !string.IsNullOrWhiteSpace(g) &&
            !string.Equals(g.Trim(), placeholder, StringComparison.OrdinalIgnoreCase));
}

/// <summary>Local-only fallback user for testing on non-domain-joined PCs.</summary>
public sealed class DevTestUser
{
    public string Username { get; set; } = "";
    public string Password { get; set; } = ""; // DPAPI-encrypted ("enc:...") on save
    public List<string> Groups { get; set; } = new();
}

// Small helper so both DB settings build their connection string the same way.
internal static class SqlConnStrings
{
    public static string Build(string server, string database, bool integrated,
        string username, string password)
    {
        var b = new SqlConnectionStringBuilder
        {
            DataSource = server,
            InitialCatalog = database,
            ConnectTimeout = 5,
            // Internal plant SQL servers usually don't have public certificates,
            // so we trust the server cert rather than fail to connect.
            TrustServerCertificate = true,
            Encrypt = false,
        };
        if (integrated)
        {
            b.IntegratedSecurity = true;
        }
        else
        {
            b.UserID = username;
            b.Password = password;
        }
        return b.ConnectionString;
    }
}
