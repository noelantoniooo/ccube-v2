/* ============================================================================
   02-inexpress-validate.sql
   ----------------------------------------------------------------------------
   LOCAL InExpress SIMULATION for development/testing (database: InExpress2).

   >>> This is a stand-in for the plant. PMI owns the real InExpress. <<<
   It is built to match the real schema we saw on site, so the procedure we
   develop and test here is the SAME procedure that goes to the plant:

       [PLS].[PlsEvents]              packing events (one per case)
       [intobj].[OrderHistory]        the production order
       [mda].[ManufacturedProducts]   the product master

   The real thing is documented, with the reasoning, in
   docs/inexpress/usp_ValidateCase.sql - the procedure body below must stay
   identical to the one in that file.

   WHAT THIS SCRIPT DOES (safe to re-run on a TEST database only)
     1. Drops the older stand-ins (dbo.CaseData etc.) from earlier experiments.
     2. Creates the three InExpress tables with the real names and a few of the
        real columns.
     3. Seeds them with the rows photographed on site, plus a few variants.
     4. Creates dbo.usp_ValidateCase with the real logic.
     5. Runs four test calls and shows what the app will get back.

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

/* ---- 2. The three InExpress tables (only the columns we read) -------------- */
IF SCHEMA_ID('PLS') IS NULL EXEC ('CREATE SCHEMA PLS');
IF SCHEMA_ID('intobj') IS NULL EXEC ('CREATE SCHEMA intobj');
IF SCHEMA_ID('mda') IS NULL EXEC ('CREATE SCHEMA mda');
GO

IF OBJECT_ID('PLS.PlsEvents', 'U') IS NOT NULL
    DROP TABLE PLS.PlsEvents;
IF OBJECT_ID('intobj.OrderHistory', 'U') IS NOT NULL
    DROP TABLE intobj.OrderHistory;
IF OBJECT_ID('mda.ManufacturedProducts', 'U') IS NOT NULL
    DROP TABLE mda.ManufacturedProducts;
GO

/* The product master. Code is the "FA code" the app shows; Description is what
   it shows next to it. */
CREATE TABLE [mda].[ManufacturedProducts]
(
    Id          INT           NOT NULL CONSTRAINT PK_ManufacturedProducts PRIMARY KEY,
    Code        NVARCHAR(30)  NOT NULL,      -- e.g. 'FAD81645.07'  (the FA code)
    Description NVARCHAR(100) NOT NULL,      -- e.g. 'MARLBORO RED 3.5 KS BOX 20'
    IsDisabled  BIT           NOT NULL CONSTRAINT DF_ManufacturedProducts_IsDisabled DEFAULT (0)
);
GO

/* The production order: ties an order number to the product it was made for.
   OrderVersion exists because one order number can be revised. */
CREATE TABLE [intobj].[OrderHistory]
(
    Id                   INT NOT NULL IDENTITY(1,1) CONSTRAINT PK_OrderHistory PRIMARY KEY,
    OrderNumber          INT NOT NULL,
    OrderVersion         INT NOT NULL CONSTRAINT DF_OrderHistory_OrderVersion DEFAULT (1),
    ProductionCenterId   INT NOT NULL,
    ProductionLineId     INT NOT NULL,       -- 800014 on site (NOT the FA code)
    ManufacturedProductId INT NOT NULL,      -- -> mda.ManufacturedProducts.Id
    MarketId             INT NOT NULL,
    [State]              INT NOT NULL
);
GO
CREATE INDEX IX_OrderHistory_OrderNumber ON [intobj].[OrderHistory] (OrderNumber);
GO

/* The packing events. ParentOrFirstCode holds the case barcode we scan; the
   EventTypeId we care about is 1. */
CREATE TABLE [PLS].[PlsEvents]
(
    EventId           BIGINT      NOT NULL CONSTRAINT PK_PlsEvents PRIMARY KEY,
    EventTypeId       INT         NOT NULL,
    ParentOrFirstCode NVARCHAR(50) NOT NULL, -- the case barcode
    OrderNumber       INT         NOT NULL   -- -> intobj.OrderHistory.OrderNumber
);
GO
CREATE INDEX IX_PlsEvents_ParentOrFirstCode
    ON [PLS].[PlsEvents] (ParentOrFirstCode, EventTypeId);
GO

/* ---- 3. Seed data that mirrors the real rows seen on site ------------------ */
INSERT INTO [mda].[ManufacturedProducts] (Id, Code, Description, IsDisabled) VALUES
    (400174, N'FAD81645.07', N'MARLBORO RED 3.5 KS BOX 20',       0),
    (400175, N'FAD81645.08', N'MARLBORO GOLD 3.5 KS BOX 20',      0),
    (400176, N'FAD81645.09', N'MARLBORO ICE BLAST 3.5 KS BOX 20', 0);
GO

INSERT INTO [intobj].[OrderHistory]
    (OrderNumber, OrderVersion, ProductionCenterId, ProductionLineId, ManufacturedProductId, MarketId, [State]) VALUES
    (101433487, 1, 700001, 800014, 400174, 500001, 0),   -- the real case from site
    (101433488, 1, 700001, 800014, 400175, 500001, 0),
    (101433490, 1, 700001, 800014, 400175, 500001, 0),   -- older version of the next order
    (101433491, 2, 700001, 800014, 400176, 500001, 0);   -- newer version wins
GO

INSERT INTO [PLS].[PlsEvents] (EventId, EventTypeId, ParentOrFirstCode, OrderNumber) VALUES
    -- the real barcode photographed on site
    (500000000044614541, 1, N'010541070651885620891126112010MB34085922', 101433487),
    -- another good case
    (500000000044614550, 1, N'010541070651885620891126112010MB34085923', 101433488),
    -- exists, but only as a DIFFERENT event type -> must be INVALID
    (500000000044614555, 2, N'010541070651885620891126112010MB34085924', 101433488),
    -- two packing events: the newest one (higher EventId) must win
    (500000000044614600, 1, N'010541070651885620891126112010MB34085925', 101433490),
    (500000000044614601, 1, N'010541070651885620891126112010MB34085925', 101433491);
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

    SELECT TOP (1)
        p.[OrderNumber]        AS Id,
        m.[Description]        AS ProductDescription,
        m.[Code]               AS FaCode,
        CAST(1 AS BIT)         AS IsValid
    FROM [PLS].[PlsEvents] AS p
    CROSS APPLY
    (
        SELECT TOP (1) o.[ManufacturedProductId]
        FROM [intobj].[OrderHistory] AS o
        WHERE o.[OrderNumber] = p.[OrderNumber]
        ORDER BY o.[OrderVersion] DESC, o.[Id] DESC
    ) AS o
    INNER JOIN [mda].[ManufacturedProducts] AS m
            ON m.[Id] = o.[ManufacturedProductId]
    WHERE p.[ParentOrFirstCode] = @Barcode
      AND p.[EventTypeId]       = @CaseEventTypeId
    ORDER BY p.[EventId] DESC;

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

/* ---- 5. The three test calls ---------------------------------------------- */
PRINT '--- Known good case (expect IsValid = 1, Id 101433487, FAD81645.07)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085922';

PRINT '--- Only another event type exists (expect IsValid = 0)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085924';

PRINT '--- Two events, newest wins (expect IsValid = 1, Id 101433491, FAD81645.09)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085925';

PRINT '--- Unknown barcode (expect IsValid = 0, all details NULL)';
EXEC [dbo].[usp_ValidateCase] @Barcode = N'0000000000000000000000000000000000000000';
GO
