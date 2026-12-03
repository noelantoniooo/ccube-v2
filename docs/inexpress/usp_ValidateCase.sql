/* ============================================================================
   usp_ValidateCase.sql
   InExpress case-validation procedure for C-Cube v2.

   Built against the real PMFTC InExpress schema:

       intobj.ConsolidatedHierarchies   the scanned code (AltCode1) and its order
       intobj.Orders                    OrderId -> OrderNumber / product id
       mda.ManufacturedProducts         product Code (FA code) and Description

   Run this on the InExpress SQL Server, in the same database as those schemas.
   Then grant the C-Cube login permission:

       GRANT EXECUTE ON [dbo].[usp_ValidateCase] TO [<CCube login>];

   For a local dry run: run database/02-inexpress-validate.sql first (it rebuilds
   InExpress2 from PMFTC's exports), then run this file against InExpress2. This
   file is the only copy of the procedure - nothing else redefines it.

   Returns exactly one row: Id, FaCode, ProductDescription, IsValid.
   IsValid = 1 only when the barcode is a case (ItemObjectTypeId = 3), its order
   and that order's product exist, its consolidation is complete
   (ConsolidationResultFlags bit 1) and it is not blacklisted; anything else
   returns IsValid = 0 (fail-safe). This is the status the v1 app computed.
   ============================================================================ */

CREATE OR ALTER PROCEDURE [dbo].[usp_ValidateCase]
    @Barcode NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
        o.[OrderNumber]        AS Id,
        p.[Code]               AS FaCode,
        p.[Description]        AS ProductDescription,
        -- v1's status rule (`CCube1.sql`), unchanged: a case passes only when the
        -- consolidation completed (flags bit 1) and nothing blacklisted it.
        -- The table also has Compliance/ManufacturingBlackListReason columns;
        -- v1 did not use them, so neither do we (revisit only if PMI asks).
        CAST(CASE
                 WHEN (ISNULL(ch.[ConsolidationResultFlags], 0) & 1) = 0
                      OR ISNULL(ch.[BlackListReason], 0) > 0
                 THEN 0
                 ELSE 1
             END AS BIT)       AS IsValid
    FROM [intobj].[ConsolidatedHierarchies] AS ch
    INNER JOIN [intobj].[Orders] AS o
            ON o.[Id] = ch.[OrderId]
    INNER JOIN [mda].[ManufacturedProducts] AS p
            ON p.[Id] = o.[ManufacturedProductId]
    WHERE ch.[ItemObjectTypeId] = 3
      AND ch.[AltCode1] = @Barcode
    ORDER BY ch.[ValidationDate] DESC, ch.[Id] DESC;

    -- Nothing found: one explicit "not valid" row, never an empty result.
    IF @@ROWCOUNT = 0
    BEGIN
        SELECT CAST(NULL AS INT)           AS Id,
               CAST(NULL AS NVARCHAR(100)) AS FaCode,
               CAST(NULL AS NVARCHAR(200)) AS ProductDescription,
               CAST(0 AS BIT)              AS IsValid;
    END
END
GO

-- The lookup the procedure needs: barcode -> case row. Run once on InExpress.
IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE name = 'IX_CH_AltCode1'
                 AND object_id = OBJECT_ID('intobj.ConsolidatedHierarchies'))
    CREATE INDEX IX_CH_AltCode1
        ON [intobj].[ConsolidatedHierarchies] ([AltCode1], [ItemObjectTypeId])
        INCLUDE ([OrderId], [ValidationDate], [ConsolidationResultFlags], [BlackListReason], [Id]);
GO
