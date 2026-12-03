// LoginPromptForm.cs
// -----------------------------------------------------------------------------
// Prompts the user for Active Directory credentials when they click
// Configuration on the run screen. Authenticates off the UI thread via
// AuthService and resolves their role (Admin / Supervisor / Operator) from
// settings.json's AccountGroups before opening SettingsForm.
// -----------------------------------------------------------------------------

using CCube.Core;

namespace CCube.Forms;

public sealed class LoginPromptForm : Form
{
    private readonly AccountGroupSettings _accountGroups;
    private readonly TextBox _usernameBox;
    private readonly TextBox _passwordBox;
    private readonly Label _errorLabel;
    private readonly Button _loginButton;
    private readonly Button _cancelButton;

    public AuthResult? Result { get; private set; }

    public LoginPromptForm(AccountGroupSettings accountGroups)
    {
        _accountGroups = accountGroups;

        Text = "Configuration Login";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterParent;
        MaximizeBox = false;
        MinimizeBox = false;
        ClientSize = new Size(430, 276);
        BackColor = Theme.Panel;
        ForeColor = Theme.Text;
        Font = Theme.NormalFont;

        var title = new Label
        {
            Text = "Sign in with your Active Directory credentials:",
            AutoSize = true,
            Location = new Point(20, 18),
            Font = Theme.BoldFont,
            ForeColor = Theme.Text,
        };

        // Tell the user which domain the login is checked against, so they know
        // whether to type "user" or "DOMAIN\user". On a laptop that isn't on the
        // plant domain, say so - the local DevTestUsers are what will be checked.
        string hint;
        if (accountGroups.NeedsSetup)
        {
            // Fresh install: the file still has the placeholder group names, so no
            // login can succeed at all. Say so here and explain the fix below.
            hint = "Not set up yet: no AD group is configured";
        }
        else if (!string.IsNullOrWhiteSpace(accountGroups.Domain))
        {
            hint = $"Domain: {accountGroups.Domain}";
        }
        else if (AuthService.IsDomainJoined())
        {
            hint = "Domain: this PC's Active Directory domain";
        }
        else if (accountGroups.DevTestUsers is { Count: > 0 })
        {
            hint = "Local test mode: this PC is not on a domain (DevTestUsers)";
        }
        else
        {
            hint = "Domain: this PC's Active Directory domain";
        }

        var domainHint = new Label
        {
            Text = hint,
            AutoSize = true,
            Location = new Point(20, 40),
            Font = Theme.SmallFont,
            ForeColor = Theme.Muted,
        };

        var userLbl = new Label
        {
            Text = "Username",
            AutoSize = true,
            Location = new Point(20, 72),
            ForeColor = Theme.Muted,
        };

        _usernameBox = new TextBox
        {
            Location = new Point(20, 94),
            Size = new Size(390, 27),
            BackColor = Theme.PanelDark,
            ForeColor = Theme.Text,
            BorderStyle = BorderStyle.FixedSingle,
            PlaceholderText = "e.g. noelantonio or DOMAIN\\username",
        };

        var passLbl = new Label
        {
            Text = "Password",
            AutoSize = true,
            Location = new Point(20, 130),
            ForeColor = Theme.Muted,
        };

        _passwordBox = new TextBox
        {
            UseSystemPasswordChar = true,
            Location = new Point(20, 152),
            Size = new Size(390, 27),
            BackColor = Theme.PanelDark,
            ForeColor = Theme.Text,
            BorderStyle = BorderStyle.FixedSingle,
        };

        _errorLabel = new Label
        {
            Text = "",
            Location = new Point(20, 186),
            Size = new Size(390, 34),
            Font = Theme.SmallFont,
            ForeColor = Theme.Reject,
        };

        _loginButton = new Button
        {
            Text = "Login",
            Location = new Point(236, 226),
            Size = new Size(84, 34),
            BackColor = Theme.Accent,
            ForeColor = Color.White,
            FlatStyle = FlatStyle.Flat,
            Cursor = Cursors.Hand,
        };
        _loginButton.FlatAppearance.BorderSize = 0;
        _loginButton.Click += async (_, _) => await TryLoginAsync();

        _cancelButton = new Button
        {
            Text = "Cancel",
            Location = new Point(326, 226),
            Size = new Size(84, 34),
            BackColor = Theme.Idle,
            ForeColor = Theme.Text,
            FlatStyle = FlatStyle.Flat,
            DialogResult = DialogResult.Cancel,
            Cursor = Cursors.Hand,
        };
        _cancelButton.FlatAppearance.BorderSize = 0;

        AcceptButton = _loginButton;
        CancelButton = _cancelButton;

        Controls.Add(title);
        Controls.Add(domainHint);
        Controls.Add(userLbl);
        Controls.Add(_usernameBox);
        Controls.Add(passLbl);
        Controls.Add(_passwordBox);
        Controls.Add(_errorLabel);
        Controls.Add(_loginButton);
        Controls.Add(_cancelButton);

        Shown += (_, _) =>
        {
            _usernameBox.Focus();

            // Nobody can sign in until the real AD groups are in settings.json, so
            // explain exactly what to edit (the small error label can't hold it).
            if (_accountGroups.NeedsSetup)
            {
                _errorLabel.Text = "Not set up yet - see the message on screen.";
                MessageBox.Show(this, AccountGroupSettings.SetupHint,
                    "Configuration is not set up yet",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        };
    }

    private async Task TryLoginAsync()
    {
        string username = _usernameBox.Text.Trim();
        string password = _passwordBox.Text;

        if (string.IsNullOrEmpty(username) || string.IsNullOrEmpty(password))
        {
            _errorLabel.Text = "Enter both username and password.";
            if (string.IsNullOrEmpty(username))
            {
                _usernameBox.Focus();
            }
            else
            {
                _passwordBox.Focus();
            }
            return;
        }

        SetBusy(true);
        _errorLabel.ForeColor = Theme.Muted;
        _errorLabel.Text = "Signing in…";

        try
        {
            AuthResult auth = await Task.Run(() =>
                AuthService.Authenticate(username, password, _accountGroups));

            if (auth.Succeeded && auth.Role is not null)
            {
                Result = auth;
                DialogResult = DialogResult.OK;
                Close();
                return;
            }

            _errorLabel.ForeColor = Theme.Reject;
            _errorLabel.Text = auth.ErrorMessage;
            _passwordBox.SelectAll();
            _passwordBox.Focus();
        }
        finally
        {
            if (!IsDisposed)
            {
                SetBusy(false);
            }
        }
    }

    private void SetBusy(bool busy)
    {
        _usernameBox.Enabled = !busy;
        _passwordBox.Enabled = !busy;
        _loginButton.Enabled = !busy;
        _cancelButton.Enabled = !busy;
        _loginButton.Text = busy ? "…" : "Login";
    }
}
