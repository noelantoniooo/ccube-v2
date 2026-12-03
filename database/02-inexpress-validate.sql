/* ============================================================================
   02-inexpress-validate.sql
   ----------------------------------------------------------------------------
   LOCAL InExpress SIMULATION for development, testing and the DEMO
   (database: InExpress2).

   >>> This is a stand-in for the plant. PMI owns the real InExpress. <<<

   It rebuilds InExpress2 from the REAL tables and data PMFTC exported, so the
   procedure we develop and test here is the same one that goes to the plant:

       [intobj].[ConsolidatedHierarchies]   the scanned code (AltCode1) + its order
       [intobj].[Orders]                    OrderId -> OrderNumber / product id
       [mda].[ManufacturedProducts]         product Code (FA code) + Description
       [intobj].[OrdersHistory]             the order versions (reference only)

   Column names, types and the four CSV exports come straight from PMFTC:
       CHResult.csv -> intobj.ConsolidatedHierarchies   (1000 rows)
       MPResult.csv -> mda.ManufacturedProducts         (259 rows)
       OHResult.csv -> intobj.OrdersHistory             (765 rows)
       OrdersResult.csv -> intobj.Orders                (558 rows)

   WHAT THIS SCRIPT DOES (safe to re-run on a TEST database only)
     1. Drops the older local stand-ins (the PLS.PlsEvents simulation etc.).
     2. Bulk-loads the four CSV exports into staging tables, then converts them
        into the typed tables, with the primary keys the real tables use and
        the one index the procedure seeks on.
     3. Adds three extra LOCAL demo cases (clearly marked) so the demo can show
        the REJECT paths too - the export only contains valid cases.
     4. Prints the loaded row counts at the end.

   HOW TO RUN
     1. Copy the four CSV files from database\exports\ (they are PMFTC's original
        exports) into C:\ProgramData\CCube\import\ and make sure the SQL Server
        service account can read that folder. The file names must stay as they are.
     2. Run this whole script in SSMS/sqlcmd against the server.
     3. Run docs\inexpress\usp_ValidateCase.sql next - that installs the
        procedure (kept in one place, never copied) and its index.
   ============================================================================ */

SET NOCOUNT ON;
GO

IF DB_ID('InExpress2') IS NULL CREATE DATABASE InExpress2;
GO

USE InExpress2;
GO

/* ---- Drop the previous simulation objects -------------------------------- */
DROP PROCEDURE IF EXISTS dbo.usp_ValidateCase;
DROP TABLE IF EXISTS intobj.ConsolidatedHierarchies;
DROP TABLE IF EXISTS intobj.Orders;
DROP TABLE IF EXISTS intobj.OrdersHistory;
DROP TABLE IF EXISTS intobj.OrderHistory;
DROP TABLE IF EXISTS mda.ManufacturedProducts;
DROP TABLE IF EXISTS PLS.PlsEvents;
DROP TABLE IF EXISTS stg.CH;
DROP TABLE IF EXISTS stg.MP;
DROP TABLE IF EXISTS stg.OH;
DROP TABLE IF EXISTS stg.Orders;
GO

IF SCHEMA_ID('intobj') IS NULL EXEC('CREATE SCHEMA intobj');
IF SCHEMA_ID('mda')    IS NULL EXEC('CREATE SCHEMA mda');
IF SCHEMA_ID('stg')    IS NULL EXEC('CREATE SCHEMA stg');
GO

/* ---- staging: CHResult.csv (86 columns) ---- */
CREATE TABLE [stg].[CH] (
    [Id] NVARCHAR(MAX) NULL,
    [Code] NVARCHAR(MAX) NULL,
    [OrderId] NVARCHAR(MAX) NULL,
    [CodeAppliedEmitted] NVARCHAR(MAX) NULL,
    [AggregationEmitted] NVARCHAR(MAX) NULL,
    [FinishedGoodEmitted] NVARCHAR(MAX) NULL,
    [ConsolidationResultFlags] NVARCHAR(MAX) NULL,
    [ConsolidationResultVersion] NVARCHAR(MAX) NULL,
    [BlackListReason] NVARCHAR(MAX) NULL,
    [HostId] NVARCHAR(MAX) NULL,
    [ItemObjectTypeId] NVARCHAR(MAX) NULL,
    [ContainsBaseUnit] NVARCHAR(MAX) NULL,
    [Position] NVARCHAR(MAX) NULL,
    [ParentId] NVARCHAR(MAX) NULL,
    [ProductionLineId] NVARCHAR(MAX) NULL,
    [ProductionCenterId] NVARCHAR(MAX) NULL,
    [BatchId] NVARCHAR(MAX) NULL,
    [FullCodeFormatId] NVARCHAR(MAX) NULL,
    [AltCode1FormatId] NVARCHAR(MAX) NULL,
    [AltCode2FormatId] NVARCHAR(MAX) NULL,
    [AltCode3FormatId] NVARCHAR(MAX) NULL,
    [AltCode4FormatId] NVARCHAR(MAX) NULL,
    [ProductId] NVARCHAR(MAX) NULL,
    [ManufacturedProductId] NVARCHAR(MAX) NULL,
    [ProductDescriptionId] NVARCHAR(MAX) NULL,
    [LotId] NVARCHAR(MAX) NULL,
    [Variant] NVARCHAR(MAX) NULL,
    [CodeDateType] NVARCHAR(MAX) NULL,
    [RecordDate] NVARCHAR(MAX) NULL,
    [ReferenceDate] NVARCHAR(MAX) NULL,
    [CodeDate] NVARCHAR(MAX) NULL,
    [ParentDate] NVARCHAR(MAX) NULL,
    [CodeAppliedGuid] NVARCHAR(MAX) NULL,
    [AggregationGuid] NVARCHAR(MAX) NULL,
    [ConsAggrGuid] NVARCHAR(MAX) NULL,
    [DisaggregationGuid] NVARCHAR(MAX) NULL,
    [FinishedGoodGuid] NVARCHAR(MAX) NULL,
    [FullCode] NVARCHAR(MAX) NULL,
    [AltCode1] NVARCHAR(MAX) NULL,
    [AltCode2] NVARCHAR(MAX) NULL,
    [AltCode3] NVARCHAR(MAX) NULL,
    [AltCode4] NVARCHAR(MAX) NULL,
    [ValidationDate] NVARCHAR(MAX) NULL,
    [AggregationDate] NVARCHAR(MAX) NULL,
    [CodeAppliedDate] NVARCHAR(MAX) NULL,
    [ConsAggrDate] NVARCHAR(MAX) NULL,
    [DisaggregationDate] NVARCHAR(MAX) NULL,
    [FinishedGoodDate] NVARCHAR(MAX) NULL,
    [AggregationId] NVARCHAR(MAX) NULL,
    [UnitId] NVARCHAR(MAX) NULL,
    [SerialTypeId] NVARCHAR(MAX) NULL,
    [SeqNumber] NVARCHAR(MAX) NULL,
    [EventFormat] NVARCHAR(MAX) NULL,
    [EventSize] NVARCHAR(MAX) NULL,
    [StorageTypeId] NVARCHAR(MAX) NULL,
    [EfficienciesJson] NVARCHAR(MAX) NULL,
    [IntegrityJson] NVARCHAR(MAX) NULL,
    [EventDataBin] NVARCHAR(MAX) NULL,
    [EventDataTxt] NVARCHAR(MAX) NULL,
    [EventDataXml] NVARCHAR(MAX) NULL,
    [ComplianceBlackListReason] NVARCHAR(MAX) NULL,
    [ManufacturingBlackListReason] NVARCHAR(MAX) NULL,
    [UserAcknowledgedStatus] NVARCHAR(MAX) NULL,
    [AlternateOrderId] NVARCHAR(MAX) NULL,
    [RegulationStateUpdateDate] NVARCHAR(MAX) NULL,
    [RegulationState] NVARCHAR(MAX) NULL,
    [RegulationStateVersion] NVARCHAR(MAX) NULL,
    [RegulationStateJson] NVARCHAR(MAX) NULL,
    [PlsReceptionDate] NVARCHAR(MAX) NULL,
    [CreationGuid] NVARCHAR(MAX) NULL,
    [UpdateGuid] NVARCHAR(MAX) NULL,
    [RegulationGuid] NVARCHAR(MAX) NULL,
    [CodeExpiryDate] NVARCHAR(MAX) NULL,
    [OrderVersion] NVARCHAR(MAX) NULL,
    [MonitoredOrderId] NVARCHAR(MAX) NULL,
    [CodeDistributedEmitted] NVARCHAR(MAX) NULL,
    [ArchiveCycle] NVARCHAR(MAX) NULL,
    [ArchiveDate] NVARCHAR(MAX) NULL,
    [CodeMarkedGuid] NVARCHAR(MAX) NULL,
    [CodeDistributedGuid] NVARCHAR(MAX) NULL,
    [AggregationCycle] NVARCHAR(MAX) NULL,
    [AggrAsChildGuid] NVARCHAR(MAX) NULL,
    [CodeMarkedDate] NVARCHAR(MAX) NULL,
    [CodeDistributedDate] NVARCHAR(MAX) NULL,
    [ReadTimestampAsParent] NVARCHAR(MAX) NULL,
    [ReadTimestampAsChild] NVARCHAR(MAX) NULL
);
GO

/* ---- staging: MPResult.csv (13 columns) ---- */
CREATE TABLE [stg].[MP] (
    [Id] NVARCHAR(MAX) NULL,
    [Code] NVARCHAR(MAX) NULL,
    [Missing] NVARCHAR(MAX) NULL,
    [RecordDate] NVARCHAR(MAX) NULL,
    [UpdateDate] NVARCHAR(MAX) NULL,
    [Description] NVARCHAR(MAX) NULL,
    [MultiProduct] NVARCHAR(MAX) NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [AltCode1] NVARCHAR(MAX) NULL,
    [MissingDependencies] NVARCHAR(MAX) NULL,
    [Version] NVARCHAR(MAX) NULL,
    [IsDisabled] NVARCHAR(MAX) NULL
);
GO

/* ---- staging: OHResult.csv (21 columns) ---- */
CREATE TABLE [stg].[OH] (
    [Id] NVARCHAR(MAX) NULL,
    [OrderVersion] NVARCHAR(MAX) NULL,
    [OrderNumber] NVARCHAR(MAX) NULL,
    [Missing] NVARCHAR(MAX) NULL,
    [HostId] NVARCHAR(MAX) NULL,
    [OrderType] NVARCHAR(MAX) NULL,
    [EntryItemObjectTypeId] NVARCHAR(MAX) NULL,
    [LeavingItemObjectTypeId] NVARCHAR(MAX) NULL,
    [RecordDate] NVARCHAR(MAX) NULL,
    [ProductionCenterId] NVARCHAR(MAX) NULL,
    [ProductionLineId] NVARCHAR(MAX) NULL,
    [ManufacturedProductId] NVARCHAR(MAX) NULL,
    [MarketId] NVARCHAR(MAX) NULL,
    [State] NVARCHAR(MAX) NULL,
    [StateDate] NVARCHAR(MAX) NULL,
    [UpdateDate] NVARCHAR(MAX) NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [ProductDescriptionId] NVARCHAR(MAX) NULL,
    [ProductCategoryId] NVARCHAR(MAX) NULL,
    [RecipeDate] NVARCHAR(MAX) NULL
);
GO

/* ---- staging: OrdersResult.csv (21 columns) ---- */
CREATE TABLE [stg].[Orders] (
    [Id] NVARCHAR(MAX) NULL,
    [OrderVersion] NVARCHAR(MAX) NULL,
    [OrderNumber] NVARCHAR(MAX) NULL,
    [Missing] NVARCHAR(MAX) NULL,
    [HostId] NVARCHAR(MAX) NULL,
    [OrderType] NVARCHAR(MAX) NULL,
    [EntryItemObjectTypeId] NVARCHAR(MAX) NULL,
    [LeavingItemObjectTypeId] NVARCHAR(MAX) NULL,
    [RecordDate] NVARCHAR(MAX) NULL,
    [ProductionCenterId] NVARCHAR(MAX) NULL,
    [ProductionLineId] NVARCHAR(MAX) NULL,
    [ManufacturedProductId] NVARCHAR(MAX) NULL,
    [MarketId] NVARCHAR(MAX) NULL,
    [State] NVARCHAR(MAX) NULL,
    [StateDate] NVARCHAR(MAX) NULL,
    [UpdateDate] NVARCHAR(MAX) NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [ProductDescriptionId] NVARCHAR(MAX) NULL,
    [ProductCategoryId] NVARCHAR(MAX) NULL,
    [RecipeDate] NVARCHAR(MAX) NULL
);
GO

BULK INSERT [stg].[CH]
FROM 'C:\ProgramData\CCube\import\CHResult.csv'
WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDQUOTE = '"', CODEPAGE = '65001', TABLOCK);
GO

BULK INSERT [stg].[MP]
FROM 'C:\ProgramData\CCube\import\MPResult.csv'
WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDQUOTE = '"', CODEPAGE = '65001', TABLOCK);
GO

BULK INSERT [stg].[OH]
FROM 'C:\ProgramData\CCube\import\OHResult.csv'
WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDQUOTE = '"', CODEPAGE = '65001', TABLOCK);
GO

BULK INSERT [stg].[Orders]
FROM 'C:\ProgramData\CCube\import\OrdersResult.csv'
WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDQUOTE = '"', CODEPAGE = '65001', TABLOCK);
GO

/* ---- intobj.ConsolidatedHierarchies ---- */
CREATE TABLE [intobj].[ConsolidatedHierarchies] (
    [Id] BIGINT NOT NULL,
    [Code] NVARCHAR(100) NULL,
    [OrderId] INT NULL,
    [CodeAppliedEmitted] BIT NULL,
    [AggregationEmitted] BIT NULL,
    [FinishedGoodEmitted] BIT NULL,
    [ConsolidationResultFlags] INT NULL,
    [ConsolidationResultVersion] INT NULL,
    [BlackListReason] INT NULL,
    [HostId] INT NULL,
    [ItemObjectTypeId] INT NULL,
    [ContainsBaseUnit] BIT NULL,
    [Position] INT NULL,
    [ParentId] BIGINT NULL,
    [ProductionLineId] INT NULL,
    [ProductionCenterId] INT NULL,
    [BatchId] INT NULL,
    [FullCodeFormatId] INT NULL,
    [AltCode1FormatId] INT NULL,
    [AltCode2FormatId] INT NULL,
    [AltCode3FormatId] INT NULL,
    [AltCode4FormatId] INT NULL,
    [ProductId] INT NULL,
    [ManufacturedProductId] INT NULL,
    [ProductDescriptionId] INT NULL,
    [LotId] INT NULL,
    [Variant] INT NULL,
    [CodeDateType] INT NULL,
    [RecordDate] DATETIMEOFFSET(3) NULL,
    [ReferenceDate] DATETIMEOFFSET(3) NULL,
    [CodeDate] DATETIMEOFFSET(3) NULL,
    [ParentDate] DATETIMEOFFSET(3) NULL,
    [CodeAppliedGuid] UNIQUEIDENTIFIER NULL,
    [AggregationGuid] UNIQUEIDENTIFIER NULL,
    [ConsAggrGuid] UNIQUEIDENTIFIER NULL,
    [DisaggregationGuid] UNIQUEIDENTIFIER NULL,
    [FinishedGoodGuid] UNIQUEIDENTIFIER NULL,
    [FullCode] NVARCHAR(100) NULL,
    [AltCode1] NVARCHAR(100) NULL,
    [AltCode2] NVARCHAR(100) NULL,
    [AltCode3] NVARCHAR(100) NULL,
    [AltCode4] NVARCHAR(100) NULL,
    [ValidationDate] DATETIMEOFFSET(3) NULL,
    [AggregationDate] DATETIMEOFFSET(3) NULL,
    [CodeAppliedDate] DATETIMEOFFSET(3) NULL,
    [ConsAggrDate] DATETIMEOFFSET(3) NULL,
    [DisaggregationDate] DATETIMEOFFSET(3) NULL,
    [FinishedGoodDate] DATETIMEOFFSET(3) NULL,
    [AggregationId] BIGINT NULL,
    [UnitId] BIGINT NULL,
    [SerialTypeId] INT NULL,
    [SeqNumber] INT NULL,
    [EventFormat] INT NULL,
    [EventSize] INT NULL,
    [StorageTypeId] INT NULL,
    [EfficienciesJson] NVARCHAR(MAX) NULL,
    [IntegrityJson] NVARCHAR(MAX) NULL,
    [EventDataBin] VARBINARY(MAX) NULL,
    [EventDataTxt] NVARCHAR(MAX) NULL,
    [EventDataXml] NVARCHAR(MAX) NULL,
    [ComplianceBlackListReason] INT NULL,
    [ManufacturingBlackListReason] INT NULL,
    [UserAcknowledgedStatus] INT NULL,
    [AlternateOrderId] INT NULL,
    [RegulationStateUpdateDate] DATETIMEOFFSET(3) NULL,
    [RegulationState] INT NULL,
    [RegulationStateVersion] INT NULL,
    [RegulationStateJson] NVARCHAR(MAX) NULL,
    [PlsReceptionDate] DATETIMEOFFSET(3) NULL,
    [CreationGuid] UNIQUEIDENTIFIER NULL,
    [UpdateGuid] UNIQUEIDENTIFIER NULL,
    [RegulationGuid] UNIQUEIDENTIFIER NULL,
    [CodeExpiryDate] DATETIMEOFFSET(3) NULL,
    [OrderVersion] INT NULL,
    [MonitoredOrderId] INT NULL,
    [CodeDistributedEmitted] BIT NULL,
    [ArchiveCycle] INT NULL,
    [ArchiveDate] DATETIMEOFFSET(3) NULL,
    [CodeMarkedGuid] UNIQUEIDENTIFIER NULL,
    [CodeDistributedGuid] UNIQUEIDENTIFIER NULL,
    [AggregationCycle] INT NULL,
    [AggrAsChildGuid] UNIQUEIDENTIFIER NULL,
    [CodeMarkedDate] DATETIMEOFFSET(3) NULL,
    [CodeDistributedDate] DATETIMEOFFSET(3) NULL,
    [ReadTimestampAsParent] DATETIMEOFFSET(3) NULL,
    [ReadTimestampAsChild] DATETIMEOFFSET(3) NULL,
    CONSTRAINT [PK_ConsolidatedHierarchies] PRIMARY KEY ([Id])
);
GO

/* ---- mda.ManufacturedProducts ---- */
CREATE TABLE [mda].[ManufacturedProducts] (
    [Id] INT NOT NULL,
    [Code] NVARCHAR(100) NULL,
    [Missing] INT NULL,
    [RecordDate] DATETIMEOFFSET(3) NULL,
    [UpdateDate] DATETIMEOFFSET(3) NULL,
    [Description] NVARCHAR(200) NULL,
    [MultiProduct] INT NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [AltCode1] NVARCHAR(100) NULL,
    [MissingDependencies] INT NULL,
    [Version] INT NULL,
    [IsDisabled] BIT NULL,
    CONSTRAINT [PK_ManufacturedProducts] PRIMARY KEY ([Id])
);
GO

/* ---- intobj.OrdersHistory ---- */
CREATE TABLE [intobj].[OrdersHistory] (
    [Id] INT NOT NULL,
    [OrderVersion] INT NOT NULL,
    [OrderNumber] INT NULL,
    [Missing] INT NULL,
    [HostId] INT NULL,
    [OrderType] INT NULL,
    [EntryItemObjectTypeId] INT NULL,
    [LeavingItemObjectTypeId] INT NULL,
    [RecordDate] DATETIMEOFFSET(3) NULL,
    [ProductionCenterId] INT NULL,
    [ProductionLineId] INT NULL,
    [ManufacturedProductId] INT NULL,
    [MarketId] INT NULL,
    [State] INT NULL,
    [StateDate] DATETIMEOFFSET(3) NULL,
    [UpdateDate] DATETIMEOFFSET(3) NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [ProductDescriptionId] INT NULL,
    [ProductCategoryId] INT NULL,
    [RecipeDate] DATETIMEOFFSET(3) NULL,
    CONSTRAINT [PK_OrdersHistory] PRIMARY KEY ([Id], [OrderVersion])
);
GO

/* ---- intobj.Orders ---- */
CREATE TABLE [intobj].[Orders] (
    [Id] INT NOT NULL,
    [OrderVersion] INT NULL,
    [OrderNumber] INT NULL,
    [Missing] INT NULL,
    [HostId] INT NULL,
    [OrderType] INT NULL,
    [EntryItemObjectTypeId] INT NULL,
    [LeavingItemObjectTypeId] INT NULL,
    [RecordDate] DATETIMEOFFSET(3) NULL,
    [ProductionCenterId] INT NULL,
    [ProductionLineId] INT NULL,
    [ManufacturedProductId] INT NULL,
    [MarketId] INT NULL,
    [State] INT NULL,
    [StateDate] DATETIMEOFFSET(3) NULL,
    [UpdateDate] DATETIMEOFFSET(3) NULL,
    [PropertiesXml] NVARCHAR(MAX) NULL,
    [SettingsXml] NVARCHAR(MAX) NULL,
    [ProductDescriptionId] INT NULL,
    [ProductCategoryId] INT NULL,
    [RecipeDate] DATETIMEOFFSET(3) NULL,
    CONSTRAINT [PK_Orders] PRIMARY KEY ([Id])
);
GO

INSERT INTO [intobj].[ConsolidatedHierarchies] ([Id], [Code], [OrderId], [CodeAppliedEmitted], [AggregationEmitted], [FinishedGoodEmitted], [ConsolidationResultFlags], [ConsolidationResultVersion], [BlackListReason], [HostId], [ItemObjectTypeId], [ContainsBaseUnit], [Position], [ParentId], [ProductionLineId], [ProductionCenterId], [BatchId], [FullCodeFormatId], [AltCode1FormatId], [AltCode2FormatId], [AltCode3FormatId], [AltCode4FormatId], [ProductId], [ManufacturedProductId], [ProductDescriptionId], [LotId], [Variant], [CodeDateType], [RecordDate], [ReferenceDate], [CodeDate], [ParentDate], [CodeAppliedGuid], [AggregationGuid], [ConsAggrGuid], [DisaggregationGuid], [FinishedGoodGuid], [FullCode], [AltCode1], [AltCode2], [AltCode3], [AltCode4], [ValidationDate], [AggregationDate], [CodeAppliedDate], [ConsAggrDate], [DisaggregationDate], [FinishedGoodDate], [AggregationId], [UnitId], [SerialTypeId], [SeqNumber], [EventFormat], [EventSize], [StorageTypeId], [EfficienciesJson], [IntegrityJson], [EventDataBin], [EventDataTxt], [EventDataXml], [ComplianceBlackListReason], [ManufacturingBlackListReason], [UserAcknowledgedStatus], [AlternateOrderId], [RegulationStateUpdateDate], [RegulationState], [RegulationStateVersion], [RegulationStateJson], [PlsReceptionDate], [CreationGuid], [UpdateGuid], [RegulationGuid], [CodeExpiryDate], [OrderVersion], [MonitoredOrderId], [CodeDistributedEmitted], [ArchiveCycle], [ArchiveDate], [CodeMarkedGuid], [CodeDistributedGuid], [AggregationCycle], [AggrAsChildGuid], [CodeMarkedDate], [CodeDistributedDate], [ReadTimestampAsParent], [ReadTimestampAsChild])
SELECT
    TRY_CONVERT(BIGINT, NULLIF(NULLIF([Id], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([Code], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderId], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([CodeAppliedEmitted], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([AggregationEmitted], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([FinishedGoodEmitted], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ConsolidationResultFlags], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ConsolidationResultVersion], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([BlackListReason], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([HostId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ItemObjectTypeId], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([ContainsBaseUnit], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Position], 'NULL'), '')),
    TRY_CONVERT(BIGINT, NULLIF(NULLIF([ParentId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionLineId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionCenterId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([BatchId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([FullCodeFormatId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AltCode1FormatId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AltCode2FormatId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AltCode3FormatId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AltCode4FormatId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ManufacturedProductId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductDescriptionId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([LotId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Variant], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([CodeDateType], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecordDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ReferenceDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([CodeDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ParentDate], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([CodeAppliedGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([AggregationGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([ConsAggrGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([DisaggregationGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([FinishedGoodGuid], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([FullCode], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([AltCode1], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([AltCode2], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([AltCode3], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([AltCode4], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ValidationDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([AggregationDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([CodeAppliedDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ConsAggrDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([DisaggregationDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([FinishedGoodDate], 'NULL'), '')),
    TRY_CONVERT(BIGINT, NULLIF(NULLIF([AggregationId], 'NULL'), '')),
    TRY_CONVERT(BIGINT, NULLIF(NULLIF([UnitId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([SerialTypeId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([SeqNumber], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([EventFormat], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([EventSize], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([StorageTypeId], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([EfficienciesJson], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([IntegrityJson], 'NULL'), '')),
    TRY_CONVERT(VARBINARY(MAX), NULLIF(NULLIF([EventDataBin], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([EventDataTxt], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([EventDataXml], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ComplianceBlackListReason], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ManufacturingBlackListReason], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([UserAcknowledgedStatus], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AlternateOrderId], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RegulationStateUpdateDate], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([RegulationState], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([RegulationStateVersion], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([RegulationStateJson], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([PlsReceptionDate], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([CreationGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([UpdateGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([RegulationGuid], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([CodeExpiryDate], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderVersion], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([MonitoredOrderId], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([CodeDistributedEmitted], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ArchiveCycle], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ArchiveDate], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([CodeMarkedGuid], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([CodeDistributedGuid], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([AggregationCycle], 'NULL'), '')),
    TRY_CONVERT(UNIQUEIDENTIFIER, NULLIF(NULLIF([AggrAsChildGuid], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([CodeMarkedDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([CodeDistributedDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ReadTimestampAsParent], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([ReadTimestampAsChild], 'NULL'), ''))
FROM [stg].[CH];
GO

INSERT INTO [mda].[ManufacturedProducts] ([Id], [Code], [Missing], [RecordDate], [UpdateDate], [Description], [MultiProduct], [PropertiesXml], [SettingsXml], [AltCode1], [MissingDependencies], [Version], [IsDisabled])
SELECT
    TRY_CONVERT(INT, NULLIF(NULLIF([Id], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([Code], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Missing], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecordDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([UpdateDate], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(200), NULLIF(NULLIF([Description], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([MultiProduct], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([PropertiesXml], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([SettingsXml], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(100), NULLIF(NULLIF([AltCode1], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([MissingDependencies], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Version], 'NULL'), '')),
    TRY_CONVERT(BIT, NULLIF(NULLIF([IsDisabled], 'NULL'), ''))
FROM [stg].[MP];
GO

INSERT INTO [intobj].[OrdersHistory] ([Id], [OrderVersion], [OrderNumber], [Missing], [HostId], [OrderType], [EntryItemObjectTypeId], [LeavingItemObjectTypeId], [RecordDate], [ProductionCenterId], [ProductionLineId], [ManufacturedProductId], [MarketId], [State], [StateDate], [UpdateDate], [PropertiesXml], [SettingsXml], [ProductDescriptionId], [ProductCategoryId], [RecipeDate])
SELECT
    TRY_CONVERT(INT, NULLIF(NULLIF([Id], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderVersion], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderNumber], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Missing], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([HostId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderType], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([EntryItemObjectTypeId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([LeavingItemObjectTypeId], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecordDate], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionCenterId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionLineId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ManufacturedProductId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([MarketId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([State], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([StateDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([UpdateDate], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([PropertiesXml], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([SettingsXml], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductDescriptionId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductCategoryId], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecipeDate], 'NULL'), ''))
FROM [stg].[OH];
GO

INSERT INTO [intobj].[Orders] ([Id], [OrderVersion], [OrderNumber], [Missing], [HostId], [OrderType], [EntryItemObjectTypeId], [LeavingItemObjectTypeId], [RecordDate], [ProductionCenterId], [ProductionLineId], [ManufacturedProductId], [MarketId], [State], [StateDate], [UpdateDate], [PropertiesXml], [SettingsXml], [ProductDescriptionId], [ProductCategoryId], [RecipeDate])
SELECT
    TRY_CONVERT(INT, NULLIF(NULLIF([Id], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderVersion], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderNumber], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([Missing], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([HostId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([OrderType], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([EntryItemObjectTypeId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([LeavingItemObjectTypeId], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecordDate], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionCenterId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductionLineId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ManufacturedProductId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([MarketId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([State], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([StateDate], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([UpdateDate], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([PropertiesXml], 'NULL'), '')),
    TRY_CONVERT(NVARCHAR(MAX), NULLIF(NULLIF([SettingsXml], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductDescriptionId], 'NULL'), '')),
    TRY_CONVERT(INT, NULLIF(NULLIF([ProductCategoryId], 'NULL'), '')),
    TRY_CONVERT(DATETIMEOFFSET(3), NULLIF(NULLIF([RecipeDate], 'NULL'), ''))
FROM [stg].[Orders];
GO

/* ---- The one index the validation procedure seeks on ---------------------- */
-- barcode -> case row. Without it every scan would read the whole table.
CREATE INDEX IX_CH_AltCode1 ON [intobj].[ConsolidatedHierarchies]
    ([AltCode1], [ItemObjectTypeId])
    INCLUDE ([OrderId], [ValidationDate], [ConsolidationResultFlags], [BlackListReason]);
GO

DROP TABLE [stg].[CH];
DROP TABLE [stg].[MP];
DROP TABLE [stg].[OH];
DROP TABLE [stg].[Orders];
GO

/* ---- Extra LOCAL demo cases (NOT from PMFTC's export) ---------------------
   Three copies of one real case, with a different time in the barcode, so the
   demo can also show a REJECT. The export itself only contains valid cases.

       ...10MB45105301   blacklisted                -> REJECT
       ...10MB45105302   consolidation not complete -> REJECT
       ...10MB45105303   points at a missing order  -> REJECT (fail-safe)

   Delete this block if you want the clean PMFTC export only.
   -------------------------------------------------------------------------- */
DECLARE @BaseBarcode NVARCHAR(50) = N'010541070651885620891126111910MB45105249';

-- 1. Blacklisted (BlackListReason > 0).
INSERT INTO [intobj].[ConsolidatedHierarchies]
    ([Id], [Code], [OrderId], [ItemObjectTypeId], [AltCode1], [FullCode],
     [ValidationDate], [ConsolidationResultFlags], [BlackListReason],
     [ManufacturedProductId], [RecordDate])
SELECT 300000000099999001, [Code], [OrderId], 3,
       N'010541070651885620891126111910MB45105301', [FullCode],
       SYSDATETIMEOFFSET(), 1, 7, [ManufacturedProductId], SYSDATETIMEOFFSET()
FROM [intobj].[ConsolidatedHierarchies] WHERE [AltCode1] = @BaseBarcode;

-- 2. Consolidation not complete (ConsolidationResultFlags bit 1 cleared).
INSERT INTO [intobj].[ConsolidatedHierarchies]
    ([Id], [Code], [OrderId], [ItemObjectTypeId], [AltCode1], [FullCode],
     [ValidationDate], [ConsolidationResultFlags], [BlackListReason],
     [ManufacturedProductId], [RecordDate])
SELECT 300000000099999002, [Code], [OrderId], 3,
       N'010541070651885620891126111910MB45105302', [FullCode],
       SYSDATETIMEOFFSET(), 0, 0, [ManufacturedProductId], SYSDATETIMEOFFSET()
FROM [intobj].[ConsolidatedHierarchies] WHERE [AltCode1] = @BaseBarcode;

-- 3. Order does not exist (an orphaned case).
INSERT INTO [intobj].[ConsolidatedHierarchies]
    ([Id], [Code], [OrderId], [ItemObjectTypeId], [AltCode1], [FullCode],
     [ValidationDate], [ConsolidationResultFlags], [BlackListReason],
     [ManufacturedProductId], [RecordDate])
SELECT 300000000099999003, [Code], 999999, 3,
       N'010541070651885620891126111910MB45105303', [FullCode],
       SYSDATETIMEOFFSET(), 1, 0, [ManufacturedProductId], SYSDATETIMEOFFSET()
FROM [intobj].[ConsolidatedHierarchies] WHERE [AltCode1] = @BaseBarcode;
GO

/* ---- Did it load? --------------------------------------------------------- */
SELECT 'intobj.ConsolidatedHierarchies' AS [table], COUNT(*) AS [rows]
  FROM [intobj].[ConsolidatedHierarchies]
UNION ALL SELECT 'intobj.Orders',          COUNT(*) FROM [intobj].[Orders]
UNION ALL SELECT 'intobj.OrdersHistory',   COUNT(*) FROM [intobj].[OrdersHistory]
UNION ALL SELECT 'mda.ManufacturedProducts', COUNT(*) FROM [mda].[ManufacturedProducts];
GO

PRINT 'Loaded. Next: run docs\inexpress\usp_ValidateCase.sql to install the procedure.';


