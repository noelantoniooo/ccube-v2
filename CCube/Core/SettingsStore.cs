// SettingsStore.cs
// -----------------------------------------------------------------------------
// Loads and saves the app's settings to a JSON file at:
//     %ProgramData%\CCube\settings.json
//
// ProgramData is used (not next to the .exe) because a locked-down plant PC
// often won't let a normal user write into Program Files. ProgramData is shared
// per-machine and writable.
//
// On save, sensitive passwords (DB and any local dev test-user passwords) are
// ENCRYPTED (CredentialProtector). On load, they're decrypted back for the app
// to use. First run creates the file with default values.
// -----------------------------------------------------------------------------

using System.Text.Json;

namespace CCube.Core;

public static class SettingsStore
{
    public static string SettingsFolder { get; } = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "CCube");

    public static string FilePath { get; } = Path.Combine(SettingsFolder, "settings.json");

    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    // Load() runs more than once at start-up (Program picks the theme, MainForm
    // loads the rest), so remember that we already explained the locked
    // Configuration screen and don't repeat it in the log.
    private static bool _warnedAboutAccountGroups;

    /// <summary>Load settings (creating defaults on first run). Never throws.</summary>
    public static AppSettings Load()
    {
        try
        {
            if (!File.Exists(FilePath))
            {
                AppLog.Info("No settings file found; creating defaults.");
                AppSettings defaults = new();
                Save(defaults);
                return defaults;
            }

            string json = File.ReadAllText(FilePath);
            AppSettings settings = JsonSerializer.Deserialize<AppSettings>(json, JsonOptions)
                                   ?? new AppSettings();

            // A hand-edited settings.json can put "null" where a list belongs.
            // Put the empty lists back so login and machine rejection never trip over null.
            settings.AccountGroups.Admin ??= new List<string>();
            settings.AccountGroups.Supervisor ??= new List<string>();
            settings.AccountGroups.Operator ??= new List<string>();
            settings.AccountGroups.DevTestUsers ??= new List<DevTestUser>();
            settings.Masking.AllMachines ??= new List<int>();
            settings.Masking.MaskedMachines ??= new List<int>();

            // Decrypt saved passwords for use while the app runs.
            settings.InExpress.Password = CredentialProtector.Unprotect(settings.InExpress.Password);
            settings.CCube.Password = CredentialProtector.Unprotect(settings.CCube.Password);
            foreach (DevTestUser user in settings.AccountGroups.DevTestUsers)
            {
                user.Password = CredentialProtector.Unprotect(user.Password);
            }

            // Migrate older settings.json files that don't have AccountGroups yet.
            if (!json.Contains("\"AccountGroups\"", StringComparison.Ordinal))
            {
                AppLog.Info("Upgrading settings.json to include AccountGroups.");
                Save(settings);
            }

            // A new install ships placeholder group names, so Configuration is
            // locked until somebody puts the plant's real AD groups in the file.
            // Say that in the log (the first thing anyone checks) instead of
            // leaving people guessing why their login is refused.
            if (settings.AccountGroups.NeedsSetup && !_warnedAboutAccountGroups)
            {
                _warnedAboutAccountGroups = true;
                AppLog.Warn("Configuration is locked: settings.json still has placeholder "
                            + $"AccountGroups names. Replace them in {FilePath} and restart C-Cube.");
            }

            AppLog.Info($"Settings loaded (Station='{settings.StationId}').");
            return settings;
        }
        catch (Exception ex)
        {
            AppLog.Error("Failed to load settings; falling back to defaults.", ex);
            return new AppSettings();
        }
    }

    /// <summary>Save settings (encrypting passwords on disk). Throws on failure
    /// so the UI can tell the user it didn't save.</summary>
    public static void Save(AppSettings settings)
    {
        string inExpressPlain = settings.InExpress.Password;
        string ccubePlain = settings.CCube.Password;
        var testUserPlain = settings.AccountGroups.DevTestUsers
            .Select(u => u.Password)
            .ToList();

        try
        {
            Directory.CreateDirectory(SettingsFolder);

            // Temporarily swap in encrypted passwords for writing, then restore
            // plaintext in finally so the running app keeps working.
            settings.InExpress.Password = CredentialProtector.Protect(inExpressPlain);
            settings.CCube.Password = CredentialProtector.Protect(ccubePlain);
            foreach (DevTestUser user in settings.AccountGroups.DevTestUsers)
            {
                user.Password = CredentialProtector.Protect(user.Password);
            }

            string json = JsonSerializer.Serialize(settings, JsonOptions);
            File.WriteAllText(FilePath, json);
            AppLog.Info($"Settings saved to {FilePath}.");
        }
        catch (Exception ex)
        {
            AppLog.Error("Failed to save settings.", ex);
            throw;
        }
        finally
        {
            settings.InExpress.Password = inExpressPlain;
            settings.CCube.Password = ccubePlain;
            for (int i = 0; i < testUserPlain.Count && i < settings.AccountGroups.DevTestUsers.Count; i++)
            {
                settings.AccountGroups.DevTestUsers[i].Password = testUserPlain[i];
            }
        }
    }
}
