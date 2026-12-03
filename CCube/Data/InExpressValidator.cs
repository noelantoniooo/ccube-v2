// InExpressValidator.cs
// -----------------------------------------------------------------------------
// The REAL validator: asks the plant's InExpress database whether a case is
// valid, by calling ONE stored procedure and passing the barcode.
//
// This is the ONLY file that knows anything about InExpress. If PMI finalizes a
// different procedure name, parameters, or result columns, you change it HERE
// and nowhere else.
//
// The contract we rely on:
//     EXEC dbo.usp_ValidateCase @Barcode = '...'
//   returns exactly ONE row with:
//     IsValid            bit       1 = valid (PASS), 0 = invalid (REJECT)  [required]
//     Id                 int       the InExpress order number              [optional]
//     ProductDescription nvarchar  for display + history                   [optional]
//     FaCode             nvarchar  for display + history                   [optional]
//
// The official implementation of that procedure (written against PMFTC's real
// InExpress tables: intobj.ConsolidatedHierarchies -> intobj.Orders ->
// mda.ManufacturedProducts) is docs/inexpress/usp_ValidateCase.sql.
//
// The column named "IsValid" is REQUIRED. If a procedure returns no IsValid
// column we REJECT: reading "some other column" instead could turn a case id
// into a false PASS, and silence is never a PASS.
//
// Security: the barcode is passed as a PARAMETER (@Barcode), never glued into the
// SQL text, so a malicious barcode can't inject SQL.
// -----------------------------------------------------------------------------

using System.Data;
using CCube.Core;
using Microsoft.Data.SqlClient;

namespace CCube.Data;

public sealed class InExpressValidator : IValidator
{
    private readonly string _connectionString;
    private readonly string _procName;
    private readonly int _timeoutSeconds;

    public InExpressValidator(string connectionString,
        string procName = "dbo.usp_ValidateCase", int timeoutSeconds = 2)
    {
        _connectionString = connectionString;
        _procName = string.IsNullOrWhiteSpace(procName) ? "dbo.usp_ValidateCase" : procName;
        _timeoutSeconds = timeoutSeconds < 1 ? 1 : timeoutSeconds; // SQL minimum is 1s
    }

    public CaseResult Validate(string barcode)
    {
        try
        {
            using var connection = new SqlConnection(_connectionString);
            connection.Open();

            using var command = new SqlCommand(_procName, connection)
            {
                CommandType = CommandType.StoredProcedure,
                CommandTimeout = _timeoutSeconds, // give up if the DB is too slow
            };
            command.Parameters.Add(new SqlParameter("@Barcode", SqlDbType.NVarChar, 50)
            {
                Value = barcode,
            });

            using var reader = command.ExecuteReader();
            if (!reader.Read())
            {
                // No row = we can't confirm it's valid = reject (fail-safe).
                AppLog.Warn($"InExpress returned no row for '{barcode}'; treating as INVALID.");
                return new CaseResult(false);
            }

            bool isValid = ReadIsValid(reader);
            int? id = TryGetInt(reader, "Id");
            string? product = TryGetString(reader, "ProductDescription");
            string? faCode = TryGetString(reader, "FaCode");

            AppLog.Info($"InExpress: '{barcode}' -> {(isValid ? "VALID" : "INVALID")}"
                + (id is null ? "" : $" (id {id})"));
            return new CaseResult(isValid, id, product, faCode);
        }
        catch (Exception ex)
        {
            // Log with full detail, then rethrow so the scan engine can turn this
            // into a safe REJECT (and decide if it was a timeout or a hard error).
            AppLog.Error($"InExpress validation FAILED for '{barcode}'.", ex);
            throw;
        }
    }

    public bool Ping()
    {
        try
        {
            using var connection = new SqlConnection(_connectionString);
            connection.Open();
            using var command = new SqlCommand("SELECT 1", connection)
            {
                CommandTimeout = _timeoutSeconds,
            };
            command.ExecuteScalar();
            return true;
        }
        catch (Exception ex)
        {
            AppLog.Warn("InExpress health ping failed.", ex);
            return false;
        }
    }

    // Read the "IsValid" column BY NAME. It is required: if the procedure has no
    // column with that name we reject (never fall back to "the first column",
    // which could be the Id and would read as a false PASS).
    // The value is read flexibly - bit/int/numeric, anything non-zero = valid.
    private static bool ReadIsValid(SqlDataReader reader)
    {
        int col = -1;
        for (int i = 0; i < reader.FieldCount; i++)
        {
            if (string.Equals(reader.GetName(i), "IsValid", StringComparison.OrdinalIgnoreCase))
            {
                col = i;
                break;
            }
        }

        if (col < 0)
        {
            // Fail-safe: a proc that doesn't tell us pass/fail can't pass a case.
            AppLog.Error("InExpress answer has no 'IsValid' column -> treating as INVALID.");
            return false;
        }

        if (reader.IsDBNull(col))
        {
            return false;
        }

        object value = reader.GetValue(col);
        return value switch
        {
            bool b => b,
            byte by => by != 0,
            short s => s != 0,
            int n => n != 0,
            long l => l != 0,
            _ => Convert.ToInt32(value) != 0,
        };
    }

    // Read an optional text column; return null if the proc didn't include it.
    private static string? TryGetString(SqlDataReader reader, string columnName)
    {
        try
        {
            int i = reader.GetOrdinal(columnName);
            return reader.IsDBNull(i) ? null : reader.GetValue(i)?.ToString();
        }
        catch (IndexOutOfRangeException)
        {
            return null;
        }
    }

    // Read an optional integer column; return null if it's missing or NULL.
    // A value too big for INT (e.g. a BIGINT id) is logged and skipped rather than
    // allowed to fail the whole scan: it is display/history data, not the verdict.
    private static int? TryGetInt(SqlDataReader reader, string columnName)
    {
        try
        {
            int i = reader.GetOrdinal(columnName);
            if (reader.IsDBNull(i))
            {
                return null;
            }
            return Convert.ToInt32(reader.GetValue(i));
        }
        catch (IndexOutOfRangeException)
        {
            return null; // the proc doesn't return that column at all
        }
        catch (OverflowException)
        {
            AppLog.Warn($"InExpress column '{columnName}' is too large for INT; leaving it blank.");
            return null;
        }
    }
}
