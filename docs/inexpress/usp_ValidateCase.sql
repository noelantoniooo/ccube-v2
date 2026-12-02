/* ============================================================================
   usp_ValidateCase.sql
   InExpress case-validation procedure for C-Cube v2.

   Run this on the InExpress SQL Server, in the same database as the
   PLS / intobj / mda schemas. Then grant the C-Cube login permission:

       GRANT EXECUTE ON [dbo].[usp_ValidateCase] TO [<CCube login>];

   It returns exactly one row: Id, ProductDescription, FaCode, IsValid.
   IsValid = 1 only when the barcode has a packing event whose order and
   product exist; anything else returns IsValid = 0.
   ============================================================================ */

CREATE OR ALTER PROCEDURE [dbo].[usp_ValidateCase]
    @Barcode NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    -- EventTypeId 1 = the packing event.
    DECLARE @CaseEventTypeId INT = 1;

    -- Newest packing event for this barcode -> newest version of that order ->
    -- its product. Three index seeks, at most one row.
    SELECT
        p.[OrderNumber] AS Id,
        m.[Description] AS ProductDescription,
        m.[Code]        AS FaCode,
        CAST(1 AS BIT)  AS IsValid
    FROM
    (
        SELECT TOP (1) e.[OrderNumber]
        FROM [PLS].[PlsEvents] AS e
        WHERE e.[ParentOrFirstCode] = @Barcode
          AND e.[EventTypeId]       = @CaseEventTypeId
        ORDER BY e.[EventId] DESC
    ) AS p
    CROSS APPLY
    (
        SELECT TOP (1) o.[ManufacturedProductId]
        FROM [intobj].[OrderHistory] AS o
        WHERE o.[OrderNumber] = p.[OrderNumber]
        ORDER BY o.[OrderVersion] DESC, o.[Id] DESC
    ) AS o
    INNER JOIN [mda].[ManufacturedProducts] AS m
            ON m.[Id] = o.[ManufacturedProductId];

    -- Nothing found: return one explicit "not valid" row.
    IF @@ROWCOUNT = 0
    BEGIN
        SELECT CAST(NULL AS INT)           AS Id,
               CAST(NULL AS NVARCHAR(200)) AS ProductDescription,
               CAST(NULL AS NVARCHAR(60))  AS FaCode,
               CAST(0 AS BIT)              AS IsValid;
    END
END
GO

/* ----------------------------------------------------------------------------
   The two indexes the procedure seeks on. Run these once on InExpress
   (skip any that already exist). The barcode column must be NVARCHAR, not
   VARCHAR, or the index cannot be used.
   ---------------------------------------------------------------------------- */

CREATE INDEX IX_PlsEvents_ParentOrFirstCode
    ON [PLS].[PlsEvents] ([ParentOrFirstCode], [EventTypeId], [EventId] DESC)
    INCLUDE ([OrderNumber]);
GO

CREATE INDEX IX_OrderHistory_OrderNumber
    ON [intobj].[OrderHistory] ([OrderNumber], [OrderVersion] DESC)
    INCLUDE ([ManufacturedProductId]);
GO
