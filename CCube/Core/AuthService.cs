// AuthService.cs
// -----------------------------------------------------------------------------
// Authenticates a user against Active Directory (or local dev test users when
// running on a non-domain-joined PC) and maps their account groups against the
// Admin / Supervisor / Operator lists in settings.json.
//
// Highest privilege wins if a user belongs to groups in multiple categories:
//     Admin  >  Supervisor  >  Operator
//
// Fail-safe: if credentials fail, AD is unreachable on a domain PC, or the user
// belongs to none of the configured groups, access is denied.
// -----------------------------------------------------------------------------

using System.DirectoryServices.AccountManagement;
using System.Runtime.InteropServices;

namespace CCube.Core;

public enum UserRole
{
    Admin,
    Supervisor,
    Operator,
}

public sealed record AuthResult(
    bool Succeeded,
    string Username,
    UserRole? Role,
    IReadOnlyList<string> MatchedGroups,
    string ErrorMessage,
    bool UsedTestFallback = false);

public static class AuthService
{
    /// <summary>
    /// Verify the username/password and resolve the user's Configuration role
    /// from <paramref name="config"/>. Never throws.
    /// </summary>
    public static AuthResult Authenticate(string username, string password, AccountGroupSettings config)
    {
        username = username?.Trim() ?? "";
        if (string.IsNullOrEmpty(username) || string.IsNullOrEmpty(password))
        {
            return Fail(username, "Enter both username and password.");
        }

        // Split "DOMAIN\user" if typed that way, while keeping the raw value for UPNs.
        (string? typedDomain, string accountName) = SplitDomainUser(username);
        string? adDomain = !string.IsNullOrWhiteSpace(config.Domain)
            ? config.Domain.Trim()
            : typedDomain;

        bool domainJoined = IsDomainJoined();
        // DevTestUsers are a local-only fallback; never read a null list.
        List<DevTestUser> devUsers = config.DevTestUsers ?? new List<DevTestUser>();

        // 1. Real Active Directory path (always used when domain-joined or Domain is set).
        if (domainJoined || !string.IsNullOrWhiteSpace(adDomain))
        {
            try
            {
                return AuthenticateWithPrincipalContext(
                    ContextType.Domain, adDomain, username, accountName, password, config);
            }
            catch (Exception ex) when (!domainJoined && devUsers.Count > 0)
            {
                // On a non-domain PC with a configured Domain that isn't reachable,
                // allow falling through to DevTestUsers for offline development.
                AppLog.Warn($"AD domain '{adDomain}' unreachable on non-domain PC; trying DevTestUsers.", ex);
            }
            catch (Exception ex)
            {
                AppLog.Error($"Active Directory login failed for '{username}'.", ex);
                return Fail(username, $"Active Directory error: {ex.Message}");
            }
        }

        // 2. Non-domain PC fallback (local dev/testing without plant AD).
        if (!domainJoined && devUsers.Count > 0)
        {
            return AuthenticateWithDevTestUsers(devUsers, accountName, username, password, config);
        }

        // 3. Last-resort workgroup fallback: local Windows machine accounts (if no DevTestUsers).
        if (!domainJoined)
        {
            try
            {
                return AuthenticateWithPrincipalContext(
                    ContextType.Machine, null, username, accountName, password, config);
            }
            catch (Exception ex)
            {
                AppLog.Warn($"Local Windows login failed for '{username}'.", ex);
                return Fail(username, "Invalid username or password, or no AD domain is available.");
            }
        }

        return Fail(username, "Authentication failed.");
    }

    /// <summary>
    /// Map a set of group names onto Admin / Supervisor / Operator (highest wins).
    /// </summary>
    public static (UserRole? role, List<string> matchedGroups) ResolveRole(
        IEnumerable<string> userGroups, AccountGroupSettings config)
    {
        var userSet = new HashSet<string>(
            userGroups.Where(g => !string.IsNullOrWhiteSpace(g)).Select(g => g.Trim()),
            StringComparer.OrdinalIgnoreCase);

        // Also index stripped "GroupName" for any "DOMAIN\GroupName" entries.
        var strippedUserSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string g in userSet)
        {
            int slash = g.IndexOf('\\');
            strippedUserSet.Add(slash >= 0 && slash + 1 < g.Length ? g[(slash + 1)..] : g);
        }

        List<string> adminMatches = FindMatches(userSet, strippedUserSet, config.Admin);
        if (adminMatches.Count > 0)
        {
            return (UserRole.Admin, adminMatches);
        }

        List<string> supMatches = FindMatches(userSet, strippedUserSet, config.Supervisor);
        if (supMatches.Count > 0)
        {
            return (UserRole.Supervisor, supMatches);
        }

        List<string> opMatches = FindMatches(userSet, strippedUserSet, config.Operator);
        if (opMatches.Count > 0)
        {
            return (UserRole.Operator, opMatches);
        }

        return (null, new List<string>());
    }

    private static List<string> FindMatches(
        HashSet<string> exactGroups, HashSet<string> strippedGroups, IEnumerable<string>? configured)
    {
        var matched = new List<string>();
        if (configured is null)
        {
            return matched;
        }

        foreach (string raw in configured)
        {
            string entry = raw?.Trim() ?? "";
            if (entry.Length == 0)
            {
                continue;
            }
            if (entry == "*" || exactGroups.Contains(entry) ||
                (!entry.Contains('\\') && strippedGroups.Contains(entry)))
            {
                matched.Add(entry);
            }
        }
        return matched;
    }

    private static AuthResult AuthenticateWithPrincipalContext(
        ContextType contextType,
        string? domain,
        string rawUsername,
        string accountName,
        string password,
        AccountGroupSettings config)
    {
        using var context = string.IsNullOrWhiteSpace(domain)
            ? new PrincipalContext(contextType)
            : new PrincipalContext(contextType, domain);

        if (!context.ValidateCredentials(accountName, password, ContextOptions.Negotiate) &&
            !string.Equals(accountName, rawUsername, StringComparison.Ordinal) &&
            !context.ValidateCredentials(rawUsername, password, ContextOptions.Negotiate))
        {
            AppLog.Warn($"Login rejected for '{rawUsername}': invalid credentials ({contextType}).");
            return Fail(rawUsername, "Invalid username or password.");
        }

        using UserPrincipal? user = FindUser(context, accountName, rawUsername);
        if (user is null)
        {
            AppLog.Warn($"Login rejected for '{rawUsername}': user principal not found.");
            return Fail(rawUsername, "Authenticated, but user account details could not be loaded.");
        }

        List<string> groups = ReadUserGroups(user);
        (UserRole? role, List<string> matched) = ResolveRole(groups, config);
        if (role is null)
        {
            AppLog.Warn($"Login denied for '{rawUsername}': none of {groups.Count} group(s) matched Admin/Supervisor/Operator.");
            return Fail(rawUsername, AccessDeniedMessage(config));
        }

        string displayUser = string.IsNullOrWhiteSpace(user.SamAccountName) ? rawUsername : user.SamAccountName;
        AppLog.Info($"User '{displayUser}' signed in as {role} via {contextType} (matched: {string.Join(", ", matched)}).");
        return new AuthResult(true, displayUser, role, matched, "");
    }

    // Look the signed-in person up in AD. People type either the short account
    // name ("noelantonio"), a UPN ("noelantonio@pmftc.com") or "DOMAIN\user",
    // so try the common identity forms in turn.
    private static UserPrincipal? FindUser(PrincipalContext context, string accountName, string rawUsername) =>
        UserPrincipal.FindByIdentity(context, IdentityType.SamAccountName, accountName)
        ?? UserPrincipal.FindByIdentity(context, IdentityType.UserPrincipalName, rawUsername)
        ?? UserPrincipal.FindByIdentity(context, rawUsername);

    private static AuthResult AuthenticateWithDevTestUsers(
        List<DevTestUser> devUsers, string accountName, string rawUsername,
        string password, AccountGroupSettings config)
    {
        DevTestUser? match = devUsers.FirstOrDefault(u =>
            string.Equals(u.Username?.Trim(), accountName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(u.Username?.Trim(), rawUsername, StringComparison.OrdinalIgnoreCase));

        if (match is null || !string.Equals(match.Password, password, StringComparison.Ordinal))
        {
            AppLog.Warn($"Dev test-user login failed for '{rawUsername}'.");
            return Fail(rawUsername, "Invalid username or password.");
        }

        (UserRole? role, List<string> matched) = ResolveRole(match.Groups ?? new List<string>(), config);
        if (role is null)
        {
            AppLog.Warn($"Dev test-user '{rawUsername}' has no matching Admin/Supervisor/Operator group.");
            return Fail(rawUsername, AccessDeniedMessage(config));
        }

        AppLog.Warn($"User '{match.Username}' signed in as {role} via DevTestUsers fallback (non-domain PC; matched: {string.Join(", ", matched)}).");
        return new AuthResult(true, match.Username, role, matched, "", UsedTestFallback: true);
    }

    // Enumerate AD groups defensively: GetAuthorizationGroups() includes nested
    // groups, but individual foreign/unresolvable SIDs can throw during iteration.
    private static List<string> ReadUserGroups(UserPrincipal user)
    {
        var names = new List<string>();
        try
        {
            using PrincipalSearchResult<Principal> results = user.GetAuthorizationGroups();
            using IEnumerator<Principal> enumerator = results.GetEnumerator();
            while (true)
            {
                bool hasNext;
                try
                {
                    hasNext = enumerator.MoveNext();
                }
                catch (Exception ex)
                {
                    AppLog.Warn("Skipping an unresolvable AD group during authorization lookup.", ex);
                    break;
                }
                if (!hasNext)
                {
                    break;
                }

                try
                {
                    using Principal group = enumerator.Current;
                    if (!string.IsNullOrWhiteSpace(group.SamAccountName))
                    {
                        names.Add(group.SamAccountName);
                    }
                    if (!string.IsNullOrWhiteSpace(group.Name))
                    {
                        names.Add(group.Name);
                    }
                }
                catch (Exception ex)
                {
                    AppLog.Warn("Could not read one AD group name.", ex);
                }
            }
        }
        catch (Exception ex)
        {
            AppLog.Warn("GetAuthorizationGroups failed; falling back to direct GetGroups().", ex);
            foreach (Principal group in user.GetGroups())
            {
                using (group)
                {
                    if (!string.IsNullOrWhiteSpace(group.SamAccountName))
                    {
                        names.Add(group.SamAccountName);
                    }
                    if (!string.IsNullOrWhiteSpace(group.Name))
                    {
                        names.Add(group.Name);
                    }
                }
            }
        }
        return names;
    }

    private static (string? domain, string account) SplitDomainUser(string username)
    {
        int slash = username.IndexOf('\\');
        if (slash > 0 && slash + 1 < username.Length)
        {
            return (username[..slash], username[(slash + 1)..]);
        }
        return (null, username);
    }

    private static AuthResult Fail(string username, string message) =>
        new(false, username, null, Array.Empty<string>(), message);

    // Refusal for "authenticated, but no role". If the settings file still has the
    // placeholder group names, nobody *could* have a role - say that instead of
    // blaming the person's account (the dialog also shows the full fix, and the
    // start-up log warns about it).
    private static string AccessDeniedMessage(AccountGroupSettings config) =>
        config.NeedsSetup
            ? "Access denied: C-Cube has no Active Directory group configured yet.\r\n"
              + "An administrator must edit settings.json (AccountGroups), then restart."
            : "Access denied. Your account does not belong to any configured group (Admin, Supervisor, or Operator).";

    // ---- Windows domain-join check -------------------------------------------

    public static bool IsDomainJoined()
    {
        IntPtr domainPtr = IntPtr.Zero;
        try
        {
            int result = NetGetJoinInformation(null, out domainPtr, out NetJoinStatus status);
            return result == 0 && status == NetJoinStatus.NetSetupDomainName;
        }
        catch
        {
            return false;
        }
        finally
        {
            if (domainPtr != IntPtr.Zero)
            {
                NetApiBufferFree(domainPtr);
            }
        }
    }

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetGetJoinInformation(
        string? server, out IntPtr domain, out NetJoinStatus status);

    [DllImport("netapi32.dll")]
    private static extern int NetApiBufferFree(IntPtr buffer);

    private enum NetJoinStatus
    {
        NetSetupUnknownStatus = 0,
        NetSetupUnjoined = 1,
        NetSetupWorkgroupName = 2,
        NetSetupDomainName = 3,
    }
}
