/* ============================================================================
   02-inexpress-validate.sql
   ----------------------------------------------------------------------------
   LOCAL InExpress SIMULATION for development/testing (database: InExpress2).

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
     3. Seeds them with the rows photographed on site, plus variants that test
        the tricky cases (other event type, orphan event, two order versions,
        two events for one barcode).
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
IF SCHEMA_ID('intobj') IS NULL EXEC ('CREATE SCHEMA intobj');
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

/* ---- 3. Seed data that mirrors the real rows seen on site ------------------ */
INSERT INTO [mda].[ManufacturedProducts]
    (Id, Code, Description, RecordDate, UpdateDate, Version, Missing, IsDisabled) VALUES
    (400174, N'FAD81645.07', N'MARLBORO RED 3.5 KS BOX 20',       '2026-02-15T22:19:06.906', '2026-02-15T22:19:06.906', 1, 0, 0),
    (400175, N'FAD81645.08', N'MARLBORO GOLD 3.5 KS BOX 20',      '2026-02-15T22:20:11.220', '2026-02-15T22:20:11.220', 1, 0, 0),
    (400176, N'FAD81645.09', N'MARLBORO ICE BLAST 3.5 KS BOX 20', '2026-02-15T22:21:45.500', '2026-02-15T22:21:45.500', 1, 0, 0);
GO

/* Order 101433487 is the real one from site (HostId 184, line 800014).
   Order 101433490 deliberately has TWO versions -> only the newest counts. */
INSERT INTO [intobj].[OrderHistory]
    (Id, OrderVersion, OrderNumber, HostId, OrderType, RecordDate,
     ProductionCenterId, ProductionLineId, ManufacturedProductId, MarketId, [State], StateDate, UpdateDate) VALUES
    (184,   1, 101433487, 184, 0, '2026-11-16T06:06:24.088', 700001, 800014, 400174, 500001, 0, '2026-11-16T06:06:24.088', '2026-11-16T06:06:24.088'),
    (185,   1, 101433488, 184, 0, '2026-11-16T06:20:02.100', 700001, 800014, 400175, 500001, 0, '2026-11-16T06:20:02.100', '2026-11-16T06:20:02.100'),
    (186,   1, 101433490, 184, 0, '2026-11-16T07:00:00.000', 700001, 800014, 400175, 500001, 0, '2026-11-16T07:00:00.000', '2026-11-16T07:00:00.000'),
    (187,   2, 101433490, 184, 0, '2026-11-16T07:30:00.000', 700001, 800014, 400176, 500001, 0, '2026-11-16T07:30:00.000', '2026-11-16T07:30:00.000');
GO

/* Every case here is a 40-character barcode like the one photographed on site:
   '010541070651885620891126112010MB34085922' (30 chars + 10-char suffix).       */
INSERT INTO [PLS].[PlsEvents] (EventId, EventTypeId, ParentOrFirstCode, OrderNumber) VALUES
    -- the real barcode from site                                          -> VALID, order 101433487
    (500000000044614541, 1, N'010541070651885620891126112010MB34085922', 101433487),
    -- plain second case                                                   -> VALID, order 101433488
    (500000000044614550, 1, N'010541070651885620891126112010MB34085923', 101433488),
    -- exists, but only as a DIFFERENT event type                          -> INVALID
    (500000000044614555, 2, N'010541070651885620891126112010MB34085924', 101433488),
    -- order with two versions: the newest (OrderVersion 2) must win       -> VALID, order 101433490
    (500000000044614560, 1, N'010541070651885620891126112010MB34085925', 101433490),
    -- event points at an order that does not exist (orphan)               -> INVALID
    (500000000044614565, 1, N'010541070651885620891126112010MB34085926', 999999999),
    -- two packing events for one barcode: the newest EventId must win     -> VALID, order 101433488
    (500000000044614570, 1, N'010541070651885620891126112010MB34085927', 101433490),
    (500000000044614571, 1, N'010541070651885620891126112010MB34085927', 101433488),
    -- newest event points at an order that does not exist, an older one is
    -- fine: the case must be REJECTED, never answered from the older event  -> INVALID
    (500000000044614580, 1, N'010541070651885620891126112010MB34085928', 101433488),
    (500000000044614581, 1, N'010541070651885620891126112010MB34085928', 999999999);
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
PRINT '--- 1. Real case from site (expect IsValid 1, Id 101433487, FAD81645.07, MARLBORO RED)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085922';

PRINT '--- 2. Second case (expect IsValid 1, Id 101433488, FAD81645.08)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085923';

PRINT '--- 3. Only another event type (expect IsValid 0, all details NULL)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085924';

PRINT '--- 4. Two order versions (expect IsValid 1, FAD81645.09 - version 2 wins)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085925';

PRINT '--- 5. Orphan event, order missing (expect IsValid 0)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085926';

PRINT '--- 6. Two packing events (expect IsValid 1, Id 101433488 - newest EventId wins)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085927';

PRINT '--- 7. Newest event orphaned, older one fine (expect IsValid 0 - no fallback)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085928';

PRINT '--- 8. Unknown barcode (expect IsValid 0)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0000000000000000000000000000000000000000';
GO

/* ---- 6. Why this shape instead of one plain INNER JOIN --------------------
   A plain join on OrderNumber multiplies rows when an order has several
   versions. Order 101433490 has two, so this query returns TWO rows with two
   different products - the OLD product is a real possibility, not a
   theoretical one:                                                              */
PRINT '--- Plain INNER JOIN on the 2-version order (WRONG: returns 2 rows, old product too)';
SELECT p.[OrderNumber] AS Id, m.[Code] AS FaCode, o.[OrderVersion]
FROM [PLS].[PlsEvents] AS p
INNER JOIN [intobj].[OrderHistory] AS o ON o.[OrderNumber] = p.[OrderNumber]
INNER JOIN [mda].[ManufacturedProducts] AS m ON m.[Id] = o.[ManufacturedProductId]
WHERE p.[ParentOrFirstCode] = N'010541070651885620891126112010MB34085925'
  AND p.[EventTypeId] = 1;

/* And on a barcode with two events, a plain join also answers from the OLDER
   event when the newest event's order is gone - which would PASS a case that
   should be rejected:                                                          */
PRINT '--- Plain INNER JOIN with an orphaned newest event (WRONG: answers from the old event)';
SELECT p.[EventId], p.[OrderNumber] AS Id, m.[Code] AS FaCode
FROM [PLS].[PlsEvents] AS p
INNER JOIN [intobj].[OrderHistory] AS o ON o.[OrderNumber] = p.[OrderNumber]
INNER JOIN [mda].[ManufacturedProducts] AS m ON m.[Id] = o.[ManufacturedProductId]
WHERE p.[ParentOrFirstCode] = N'010541070651885620891126112010MB34085928'
  AND p.[EventTypeId] = 1
ORDER BY p.[EventId] DESC;
GO
