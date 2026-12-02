/* ============================================================================
   ccube-schema.sql
   Creates C-Cube's history table (dbo.ScanHistory) in the CCube database.

   WARNING: this drops and recreates dbo.ScanHistory. Run it only on a new or
   empty database, or archive existing rows first.
   ============================================================================ */

SET NOCOUNT ON;
GO

IF OBJECT_ID('dbo.ScanHistory', 'U') IS NOT NULL
    DROP TABLE dbo.ScanHistory;
GO

CREATE TABLE dbo.ScanHistory
(
    Id                 BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_ScanHistory PRIMARY KEY,
    ScannedAtUtc       DATETIME2(3)  NOT NULL,        -- when the case was answered (UTC)
    StationId          NVARCHAR(20)  NOT NULL,        -- which station produced this row
    Barcode            NVARCHAR(50)  NOT NULL,        -- the case barcode
    CasePacker         NVARCHAR(10)  NULL,            -- machine # parsed from the barcode
    InExpressId        INT           NULL,            -- Id from the InExpress proc
    ProductDescription NVARCHAR(100) NULL,            -- from the InExpress proc
    FaCode             NVARCHAR(30)  NULL,            -- from the InExpress proc
    ProductionAt       DATETIME2(3)  NULL,            -- production time parsed from the barcode
    ValidationResult   NVARCHAR(10)  NOT NULL,        -- 'Good' or 'Reject'
    ResultCode         NVARCHAR(30)  NOT NULL         -- reason, e.g. 'Ok', 'NotValid', 'Timeout'
        CONSTRAINT DF_ScanHistory_ResultCode DEFAULT ('Ok')
);
GO

CREATE INDEX IX_ScanHistory_ScannedAt ON dbo.ScanHistory (ScannedAtUtc);
GO
