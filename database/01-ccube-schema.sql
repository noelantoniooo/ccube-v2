CREATE TABLE dbo.ScanHistory
(
    Id                 BIGINT IDENTITY(1,1) NOT NULL
        CONSTRAINT PK_ScanHistory PRIMARY KEY,
    ScannedAtUtc       DATETIME2(3)  NOT NULL,
    StationId          NVARCHAR(20)  NOT NULL,
    Barcode            NVARCHAR(50)  NOT NULL,
    CasePacker         NVARCHAR(10)  NULL,
    InExpressId        INT           NULL,
    ProductDescription NVARCHAR(100) NULL,
    FaCode             NVARCHAR(30)  NULL,
    ProductionAt       DATETIME2(3)  NULL,
    ValidationResult   NVARCHAR(10)  NOT NULL,
    ResultCode         NVARCHAR(30)  NOT NULL
        CONSTRAINT DF_ScanHistory_ResultCode DEFAULT ('Ok')
);
GO

CREATE INDEX IX_ScanHistory_ScannedAt ON dbo.ScanHistory (ScannedAtUtc);
GO
