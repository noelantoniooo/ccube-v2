/* ============================================================================
   02-inexpress-validate.sql
   ----------------------------------------------------------------------------
   LOCAL InExpress SIMULATION for development, testing and the DEMO
   (database: InExpress2).

   >>> This is a stand-in for the plant. PMI owns the real InExpress. <<<
   It is built to match the schema we saw on site, table by table: the same
   columns, types and keys, so the procedure developed and tested here is the
   SAME procedure that goes to the plant:

       [PLS].[PlsEvents]              packing events (one per case)
       [intobj].[OrderHistory]        the production order (versioned)
       [mda].[ManufacturedProducts]   the product master

   The official procedure, with the reasoning, is docs/inexpress/usp_ValidateCase.sql
   - the procedure body below must stay identical to the one in that file.

   WHAT THIS SCRIPT DOES (safe to re-run on a TEST database only)
     1. Drops the older stand-ins (dbo.CaseData etc.) from earlier experiments.
     2. Creates the three tables with the real column names, types and keys,
        plus the indexes the procedure needs to be fast.
     3. Seeds them with the row photographed on site plus the DEMO CASES listed
        in docs/DEMO-BARCODES.md (good cases, versioned order, non-packing
        event, orphan event, no-fallback case, unknown barcode).
     4. Creates dbo.usp_ValidateCase with the real logic.
     5. Runs the test calls and shows what the app will get back.

   HOW TO RUN: connect to the InExpress2 test database in SSMS and run this
   whole script (F5).
   ============================================================================ */

SET NOCOUNT ON;
GO

/* ---- 1. Remove leftovers from earlier experiments -------------------------- */
IF OBJECT_ID('FS.GetLastShippingCaseComplianceStatuses', 'P') IS NOT NULL
    DROP PROCEDURE FS.GetLastShippingCaseComplianceStatuses;
IF OBJECT_ID('intobj.ConsolidatedHierarchies', 'U') IS NOT NULL
    DROP TABLE intobj.ConsolidatedHierarchies;
IF OBJECT_ID('intobj.ConsolidatedHierarchiesArchive', 'U') IS NOT NULL
    DROP TABLE intobj.ConsolidatedHierarchiesArchive;
IF OBJECT_ID('dbo.CaseData', 'U') IS NOT NULL
    DROP TABLE dbo.CaseData;               -- the old fake table (no longer used)
GO

/* ---- 2. The three InExpress tables ----------------------------------------- */
IF SCHEMA_ID('PLS') IS NULL EXEC ('CREATE SCHEMA PLS');
GO
IF SCHEMA_ID('intobj') IS NULL EXEC ('CREATE SCHEMA intobj');
GO
IF SCHEMA_ID('mda') IS NULL EXEC ('CREATE SCHEMA mda');
GO

/* Order matters when dropping: events -> orders -> products. */
IF OBJECT_ID('PLS.PlsEvents', 'U') IS NOT NULL
    DROP TABLE PLS.PlsEvents;
IF OBJECT_ID('intobj.OrderHistory', 'U') IS NOT NULL
    DROP TABLE intobj.OrderHistory;
IF OBJECT_ID('mda.ManufacturedProducts', 'U') IS NOT NULL
    DROP TABLE mda.ManufacturedProducts;
GO

/* The product master. Code is the "FA code" the app shows; Description is what
   it shows next to it. Columns and types follow the real table. */
CREATE TABLE [mda].[ManufacturedProducts]
(
    Id                  INT            NOT NULL CONSTRAINT PK_ManufacturedProducts PRIMARY KEY,
    Code                NVARCHAR(40)   NOT NULL,          -- e.g. 'FAD81645.07' (the FA code)
    Missing             INT            NOT NULL CONSTRAINT DF_MP_Missing DEFAULT (0),
    RecordDate          DATETIME2(3)   NOT NULL CONSTRAINT DF_MP_RecordDate DEFAULT (SYSDATETIME()),
    UpdateDate          DATETIME2(3)   NOT NULL CONSTRAINT DF_MP_UpdateDate DEFAULT (SYSDATETIME()),
    Description         NVARCHAR(200)  NOT NULL,          -- e.g. 'MARLBORO RED 3.5 KS BOX 20'
    MultiProduct        NVARCHAR(100)  NULL,
    PropertiesXml       NVARCHAR(MAX)  NULL,
    SettingsXml         NVARCHAR(MAX)  NULL,
    AltCode1            NVARCHAR(40)   NULL,
    MissingDependencies NVARCHAR(MAX)  NULL,
    Version             INT            NOT NULL CONSTRAINT DF_MP_Version DEFAULT (1),
    IsDisabled          BIT            NOT NULL CONSTRAINT DF_MP_IsDisabled DEFAULT (0)
);
GO
CREATE UNIQUE INDEX UX_ManufacturedProducts_Code ON [mda].[ManufacturedProducts] (Code);
GO

/* The production order: ties an order number to the product it was made for.
   One order number can exist in several versions (OrderVersion), so a lookup by
   order number alone can return more than one row. */
CREATE TABLE [intobj].[OrderHistory]
(
    Id                      INT            NOT NULL CONSTRAINT PK_OrderHistory PRIMARY KEY,
    OrderVersion            INT            NOT NULL CONSTRAINT DF_OH_OrderVersion DEFAULT (1),
    OrderNumber             INT            NOT NULL,
    Missing                 INT            NOT NULL CONSTRAINT DF_OH_Missing DEFAULT (0),
    HostId                  INT            NOT NULL,
    OrderType               INT            NOT NULL,
    EntryItemObjectTypeId   INT            NULL,
    LeavingItemObjectTypeId INT            NULL,
    RecordDate              DATETIME2(3)   NOT NULL CONSTRAINT DF_OH_RecordDate DEFAULT (SYSDATETIME()),
    ProductionCenterId      INT            NOT NULL,      -- 700001 on site
    ProductionLineId        INT            NOT NULL,      -- 800014 on site (NOT the FA code)
    ManufacturedProductId   INT            NOT NULL,      -- -> mda.ManufacturedProducts.Id
    MarketId                INT            NOT NULL,
    [State]                 INT            NOT NULL,
    StateDate               DATETIME2(3)   NOT NULL CONSTRAINT DF_OH_StateDate DEFAULT (SYSDATETIME()),
    UpdateDate              DATETIME2(3)   NOT NULL CONSTRAINT DF_OH_UpdateDate DEFAULT (SYSDATETIME()),
    PropertiesXml           NVARCHAR(MAX)  NULL,
    SettingsXml             NVARCHAR(MAX)  NULL,
    ProductDescriptionId    INT            NULL,
    ProductCategoryId       INT            NULL,
    RecipeDate              DATETIME2(3)   NULL,
    CONSTRAINT FK_OrderHistory_ManufacturedProducts
        FOREIGN KEY (ManufacturedProductId) REFERENCES [mda].[ManufacturedProducts] (Id)
);
GO
/* Exactly the index the procedure needs: find the order by number, already
   sorted newest version first, with the product id included so no extra lookup. */
CREATE INDEX IX_OrderHistory_OrderNumber
    ON [intobj].[OrderHistory] (OrderNumber, OrderVersion DESC)
    INCLUDE (ManufacturedProductId);
GO

/* The packing events. ParentOrFirstCode holds the case barcode we scan; the
   event type we care about is 1. */
CREATE TABLE [PLS].[PlsEvents]
(
    EventId           BIGINT       NOT NULL CONSTRAINT PK_PlsEvents PRIMARY KEY,
    EventTypeId       INT          NOT NULL,
    ParentOrFirstCode NVARCHAR(50) NOT NULL,   -- the case barcode
    OrderNumber       INT          NOT NULL    -- -> intobj.OrderHistory.OrderNumber
);
GO
/* Exactly the index the procedure needs: one seek on the barcode, already
   limited to the packing event type and sorted newest event first. */
CREATE INDEX IX_PlsEvents_ParentOrFirstCode
    ON [PLS].[PlsEvents] (ParentOrFirstCode, EventTypeId, EventId DESC)
    INCLUDE (OrderNumber);
GO

/* ---- 3. Seed data: the real row + the demo cases ---------------------------- */
INSERT INTO [mda].[ManufacturedProducts]
    (Id, Code, Description, RecordDate, UpdateDate, Version, Missing, IsDisabled) VALUES
    (400174, N'FAD81645.07', N'MARLBORO RED 3.5 KS BOX 20',       '2026-02-15T22:19:06.906', '2026-02-15T22:19:06.906', 1, 0, 0),
    (400175, N'FAD81645.08', N'MARLBORO GOLD 3.5 KS BOX 20',      '2026-02-15T22:20:11.220', '2026-02-15T22:20:11.220', 1, 0, 0),
    (400176, N'FAD81645.09', N'MARLBORO ICE BLAST 3.5 KS BOX 20', '2026-02-15T22:21:45.500', '2026-02-15T22:21:45.500', 1, 0, 0),
    (400177, N'FAD81645.10', N'FORTUNE RED 3.5 KS BOX 20',        '2026-02-15T22:22:12.100', '2026-02-15T22:22:12.100', 1, 0, 0),
    (400178, N'FAD81645.11', N'PHILIP MORRIS BLUE 3.5 KS BOX 20', '2026-02-15T22:23:30.870', '2026-02-15T22:23:30.870', 1, 0, 0);
GO

/* Order 101433487 is the real one from site (HostId 184, line 800014).
   Order 101433489 deliberately has TWO versions -> only the newest counts. */
INSERT INTO [intobj].[OrderHistory]
    (Id, OrderVersion, OrderNumber, HostId, OrderType, RecordDate,
     ProductionCenterId, ProductionLineId, ManufacturedProductId, MarketId, [State], StateDate, UpdateDate) VALUES
    (184,   1, 101433487, 184, 0, '2026-11-16T06:06:24.088', 700001, 800014, 400174, 500001, 0, '2026-11-16T06:06:24.088', '2026-11-16T06:06:24.088'),
    (185,   1, 101433488, 184, 0, '2026-11-16T06:20:02.100', 700001, 800014, 400175, 500001, 0, '2026-11-16T06:20:02.100', '2026-11-16T06:20:02.100'),
    (186,   1, 101433489, 184, 0, '2026-11-16T07:00:00.000', 700001, 800014, 400175, 500001, 0, '2026-11-16T07:00:00.000', '2026-11-16T07:00:00.000'),
    (187,   2, 101433489, 184, 0, '2026-11-16T07:30:00.000', 700001, 800014, 400176, 500001, 0, '2026-11-16T07:30:00.000', '2026-11-16T07:30:00.000'),
    (188,   1, 101433490, 184, 0, '2026-11-16T08:10:41.500', 700001, 800014, 400177, 500001, 0, '2026-11-16T08:10:41.500', '2026-11-16T08:10:41.500'),
    (189,   1, 101433491, 184, 0, '2026-11-16T08:40:09.020', 700001, 800014, 400178, 500001, 0, '2026-11-16T08:40:09.020', '2026-11-16T08:40:09.020');
GO

/* THE DEMO CASES (docs/DEMO-BARCODES.md). Two label families:
     - '010541070651885620891126112010MB340859xx' - the real label read on site
     - '011046120000000X0000YY25092Z0000PPHHMMSS'  - the plant's older label style,
       which carries a different Case Packer # (chars 33-34) per case             */
INSERT INTO [PLS].[PlsEvents] (EventId, EventTypeId, ParentOrFirstCode, OrderNumber) VALUES
    -- 1. the real barcode from site                                     -> GOOD, MARLBORO RED
    (500000000044614541, 1, N'010541070651885620891126112010MB34085922', 101433487),
    -- 2. plain second case                                              -> GOOD, MARLBORO GOLD
    (500000000044614550, 1, N'010541070651885620891126112010MB34085923', 101433488),
    -- 3. exists, but only as a DIFFERENT event type                     -> REJECT
    (500000000044614555, 2, N'010541070651885620891126112010MB34085924', 101433488),
    -- 4. order with two versions: the newest (v2) must win              -> GOOD, ICE BLAST
    (500000000044614560, 1, N'010541070651885620891126112010MB34085925', 101433489),
    -- 5. event points at an order that does not exist (orphan)          -> REJECT
    (500000000044614565, 1, N'010541070651885620891126112010MB34085926', 999999999),
    -- 6. two packing events: the newest EventId must win                -> GOOD, MARLBORO GOLD
    (500000000044614570, 1, N'010541070651885620891126112010MB34085927', 101433490),
    (500000000044614571, 1, N'010541070651885620891126112010MB34085927', 101433488),
    -- 7. newest event orphaned, older event fine                        -> REJECT (no fallback)
    (500000000044614580, 1, N'010541070651885620891126112010MB34085928', 101433488),
    (500000000044614581, 1, N'010541070651885620891126112010MB34085928', 999999999),
    -- 8-12. demo labels: Case Packer 11..15, one per product            -> GOOD
    (500000000044614590, 1, N'0110461200000001000001250921000011143005', 101433487),
    (500000000044614591, 1, N'0110461200000002000002250921000012143009', 101433488),
    (500000000044614592, 1, N'0110461200000003000003250920000013223000', 101433489),
    (500000000044614593, 1, N'0110461200000004000004250921000014230015', 101433490),
    (500000000044614594, 1, N'0110461200000005000005250921000015233018', 101433491),
    -- 13. demo label, Case Packer 16: only a non-packing event exists   -> REJECT
    (500000000044614595, 2, N'0110461200000006000006250921000016233022', 101433488),
    -- 14. demo label, Case Packer 17: packing event, order missing      -> REJECT
    (500000000044614596, 1, N'0110461200000007000007250921000017233025', 999999999),
    -- 15. demo label, Case Packer 18: newest event orphaned, older fine -> REJECT (no fallback)
    (500000000044614597, 1, N'0110461200000008000008250921000018233028', 101433487),
    (500000000044614598, 1, N'0110461200000008000008250921000018233028', 999999999);
    -- 16. demo label, Case Packer 19 ('...000009...1933031') is deliberately
    --     NOT in InExpress -> REJECT
GO

PRINT 'Created and seeded PLS.PlsEvents, intobj.OrderHistory, mda.ManufacturedProducts.';
GO

/* ---- 4. The validate procedure (same body as docs/inexpress/usp_ValidateCase.sql) -- */
CREATE OR ALTER PROCEDURE [dbo].[usp_ValidateCase]
    @Barcode NVARCHAR(50)              -- the case barcode as scanned; must be named @Barcode
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CaseEventTypeId INT = 1;  -- 1 = the packing event that carries the case barcode

    /* Three index seeks: newest event -> newest order version -> product.
       The event is pinned in its own TOP (1) so we never look at more than one
       event (see the note at the bottom of this file). */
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

    IF @@ROWCOUNT = 0
    BEGIN
        SELECT CAST(NULL AS INT)           AS Id,
               CAST(NULL AS NVARCHAR(200)) AS ProductDescription,
               CAST(NULL AS NVARCHAR(60))  AS FaCode,
               CAST(0 AS BIT)              AS IsValid;
    END
END
GO

PRINT 'Created/updated dbo.usp_ValidateCase.';
GO

/* ---- 5. The test calls ---------------------------------------------------- */
PRINT '--- 1. Real case from site (GOOD, Id 101433487, FAD81645.07, MARLBORO RED)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085922';

PRINT '--- 2. Demo label, packer 11 (GOOD, MARLBORO RED)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000001000001250921000011143005';

PRINT '--- 3. Demo label, packer 12 (GOOD, MARLBORO GOLD)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000002000002250921000012143009';

PRINT '--- 4. Demo label, packer 13 (GOOD, ICE BLAST - newest order version wins)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000003000003250920000013223000';

PRINT '--- 5. Demo label, packer 14 (GOOD, FORTUNE RED)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000004000004250921000014230015';

PRINT '--- 6. Demo label, packer 15 (GOOD, PHILIP MORRIS BLUE)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000005000005250921000015233018';

PRINT '--- 7. Demo label, packer 16 - only a non-packing event (REJECT)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000006000006250921000016233022';

PRINT '--- 8. Demo label, packer 17 - packing event, order missing (REJECT)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000007000007250921000017233025';

PRINT '--- 9. Demo label, packer 18 - newest event orphaned, older fine (REJECT, no fallback)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000008000008250921000018233028';

PRINT '--- 10. Demo label, packer 19 - barcode InExpress never saw (REJECT)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0110461200000009000009250921000019233031';

PRINT '--- 11. Unknown barcode (REJECT)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0000000000000000000000000000000000000000';

PRINT '--- 12. Two events, newest wins (GOOD, MARLBORO GOLD - not FORTUNE RED)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085927';
GO

/* ---- 6. Why this shape instead of one plain INNER JOIN --------------------
   A plain join on OrderNumber multiplies rows when an order has several
   versions. Order 101433489 has two, so this query returns TWO rows with two
   different products - the OLD product is a real possibility, not a
   theoretical one:                                                              */
PRINT '--- Plain INNER JOIN on the 2-version order (WRONG: returns 2 rows, old product too)';
SELECT p.[OrderNumber] AS Id, m.[Code] AS FaCode, o.[OrderVersion]
FROM [PLS].[PlsEvents] AS p
INNER JOIN [intobj].[OrderHistory] AS o ON o.[OrderNumber] = p.[OrderNumber]
INNER JOIN [mda].[ManufacturedProducts] AS m ON m.[Id] = o.[ManufacturedProductId]
WHERE p.[ParentOrFirstCode] = N'0110461200000003000003250920000013223000'
  AND p.[EventTypeId] = 1;

/* And on a barcode with two events, a plain join also answers from the OLDER
   event when the newest event's order is gone - which would PASS a case that
   should be rejected:                                                          */
PRINT '--- Plain INNER JOIN with an orphaned newest event (WRONG: answers from the old event)';
SELECT p.[EventId], p.[OrderNumber] AS Id, m.[Code] AS FaCode
FROM [PLS].[PlsEvents] AS p
INNER JOIN [intobj].[OrderHistory] AS o ON o.[OrderNumber] = p.[OrderNumber]
INNER JOIN [mda].[ManufacturedProducts] AS m ON m.[Id] = o.[ManufacturedProductId]
WHERE p.[ParentOrFirstCode] = N'0110461200000008000008250921000018233028'
  AND p.[EventTypeId] = 1
ORDER BY p.[EventId] DESC;
GO
