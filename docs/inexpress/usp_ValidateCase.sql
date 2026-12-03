CREATE OR ALTER PROCEDURE [dbo].[usp_ValidateCase]
    @Barcode NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
        o.[OrderNumber]        AS Id,
        p.[Code]               AS FaCode,
        p.[Description]        AS ProductDescription,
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

    IF @@ROWCOUNT = 0
    BEGIN
        SELECT CAST(NULL AS INT)           AS Id,
               CAST(NULL AS NVARCHAR(100)) AS FaCode,
               CAST(NULL AS NVARCHAR(200)) AS ProductDescription,
               CAST(0 AS BIT)              AS IsValid;
    END
END
GO

-- One-time setup: the lookup index this procedure needs.
IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE name = 'IX_CH_AltCode1'
                 AND object_id = OBJECT_ID('intobj.ConsolidatedHierarchies'))
    CREATE INDEX IX_CH_AltCode1
        ON [intobj].[ConsolidatedHierarchies] ([AltCode1], [ItemObjectTypeId])
        INCLUDE ([OrderId], [ValidationDate], [ConsolidationResultFlags], [BlackListReason], [Id]);
GO
