/* ============================================================================
   usp_ValidateCase.sql
   ----------------------------------------------------------------------------
   THE OFFICIAL InExpress validation procedure for C-Cube v2.

   Built against the real PMFTC InExpress schema (seen on site):

       [PLS].[PlsEvents]                  one row per packing event
       [intobj].[OrderHistory]            the production order
       [mda].[ManufacturedProducts]       the product master

   C-Cube calls it ONCE PER CASE, with the scanned case barcode, and reads back
   exactly one row. This file is the single copy of the rule; the app never
   re-implements it.

   WHERE TO RUN IT
     On the InExpress SQL Server, with the procedure created in the InExpress
     database (the table names below are two-part, so the procedure must live in
     the same database as the PLS / intobj / mda schemas).

   AFTER DEPLOYING
     GRANT EXECUTE ON [dbo].[usp_ValidateCase] TO [<CCube login>];

   ----------------------------------------------------------------------------
   PART 1 - WHAT IT RETURNS (the contract with the app)

       EXEC [dbo].[usp_ValidateCase] @Barcode = N'<the case barcode>';

    Always EXACTLY ONE row, first result set:

       Id                 INT (or NULL)  PlsEvents.OrderNumber
       ProductDescription NVARCHAR       ManufacturedProducts.Description
       FaCode             NVARCHAR       ManufacturedProducts.Code
       IsValid            BIT            1 = PASS (case kept), 0 = REJECT

     Only an explicit 1 passes a case. If nothing is found the procedure still
     returns one row, with IsValid = 0 and everything else NULL, so "not found"
     is an explicit REJECT rather than a missing answer.

   ----------------------------------------------------------------------------
   PART 2 - WHERE EACH VALUE COMES FROM

     The case is found by its BARCODE, then joined to its order, then to the
     product:

       PlsEvents.ParentOrFirstCode = @Barcode
            |  PlsEvents.OrderNumber  ->  OrderHistory.OrderNumber
            v
       OrderHistory.ManufacturedProductId -> ManufacturedProducts.Id
            |
            v
       ManufacturedProducts.Description / .Code

     Id                 <- PlsEvents.OrderNumber
                           (the production order the case was made against.
                            Chosen over EventId, which is a 19-digit BIGINT
                            that does not fit the app's INT / history column,
                            and over the barcode, which is already a column of
                            its own in the app.)

     ProductDescription <- ManufacturedProducts.Description
                           e.g. 'MARLBORO RED 3.5 KS BOX 20'

     FaCode             <- ManufacturedProducts.Code
                           e.g. 'FAD81645.07'
                           (this is the product's "FA" article code, the same
                            idea as v1's FaCode = Productcode; it is NOT the
                            OrderHistory.ProductionLineId, which is the line's
                            internal object id, e.g. 800014)

     IsValid            <- 1 when the joined record EXISTS, 0 when it does not.
                           The BRD rule: a case is valid when InExpress has a
                           record we can pull for that barcode.

   ----------------------------------------------------------------------------
   PART 3 - THE PROCEDURE (this is what you deploy)
   ============================================================================ */

CREATE OR ALTER PROCEDURE [dbo].[usp_ValidateCase]
    @Barcode NVARCHAR(50)              -- the case barcode as scanned; must be named @Barcode
AS
BEGIN
    SET NOCOUNT ON;

    /* Which PLS event means "this case was packed"?
       On site the lookup was: ParentOrFirstCode = <barcode> AND EventTypeId = 1.
       PMI confirmed EventTypeId = 1 is the packing event (see PART 6).
       Kept in a variable so the value is easy to see and easy to change if the
       site ever uses a different event type. */
    DECLARE @CaseEventTypeId INT = 1;

    /* THREE LOOKUPS, EACH AN INDEX SEEK - nothing is scanned or sorted in full.

       1. PlsEvents   : the newest packing event for this barcode.
                        TOP (1) ... ORDER BY EventId DESC, served by the index on
                        (ParentOrFirstCode, EventTypeId, EventId DESC), so it reads
                        one index range and stops. This step is pinned on its own
                        (the "p" derived table) so we look at ONE event - see the
                        note in PART 5 for why that matters.
       2. OrderHistory: that order's product. A single order number can exist in
                        several versions (OrderVersion), so TOP (1) ... ORDER BY
                        OrderVersion DESC keeps the newest one and returns exactly
                        one product per order.
       3. ManufacturedProducts: the product row, by primary key.

       CROSS APPLY means "inner join to that subquery, but at most one row from
       it": no event, no order or no product = no row = IsValid = 0 (REJECT). */
    SELECT
        p.[OrderNumber]        AS Id,
        m.[Description]        AS ProductDescription,
        m.[Code]               AS FaCode,
        CAST(1 AS BIT)         AS IsValid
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

    /* Nothing found for this barcode: say so explicitly.
       @@ROWCOUNT is the row count of the SELECT just above. Returning one row
       with IsValid = 0 (instead of returning nothing) keeps the contract simple
       and keeps "not in InExpress" an explicit REJECT. */
    IF @@ROWCOUNT = 0
    BEGIN
        SELECT CAST(NULL AS INT)           AS Id,
               CAST(NULL AS NVARCHAR(200)) AS ProductDescription,
               CAST(NULL AS NVARCHAR(60))  AS FaCode,
               CAST(0 AS BIT)              AS IsValid;
    END
END
GO

/* ============================================================================
   PART 4 - HOW TO TEST IT BY HAND (SSMS, on InExpress)

   Known good case (the barcode photographed on site):
       EXEC [dbo].[usp_ValidateCase] @Barcode = N'010541070651885620891126112010MB34085922';
   Expected: one row, IsValid = 1,
             Id 101433487, ProductDescription 'MARLBORO RED 3.5 KS BOX 20',
             FaCode 'FAD81645.07'.

   Anything InExpress does not know about:
       EXEC [dbo].[usp_ValidateCase] @Barcode = N'0000000000000000000000000000000000000000';
   Expected: one row, Id NULL, description NULL, FaCode NULL, IsValid = 0.

   If the good barcode returns IsValid = 0, check in this order:
     1. Does the event exist at all?
            SELECT * FROM [PLS].[PlsEvents]
            WHERE [ParentOrFirstCode] = N'010541070651885620891126112010MB34085922';
        (If it exists with another EventTypeId, change @CaseEventTypeId above.)
     2. Does that event's OrderNumber exist in OrderHistory?
     3. Does OrderHistory.ManufacturedProductId exist in ManufacturedProducts?

   ----------------------------------------------------------------------------
   PART 5 - WHY THIS SHAPE (and the two indexes it needs)

   "Why not one plain INNER JOIN?" Because it gives the WRONG ANSWER.
   OrderHistory keeps every version of an order, so joining on OrderNumber alone
   returns several rows - one per version - and TOP (1) then picks whichever row
   the plan happens to produce, i.e. possibly the OLD product of that order.
   Measured on a 500k-event test database, the plain join also read the order
   table 50 times over for a barcode with 50 events, where this version reads it
   once. The plain join would need DISTINCT or a grouped "newest version" filter
   to be correct, and DISTINCT does more work than CROSS APPLY.

   "Why pin the event in its own TOP (1)?" Because otherwise a barcode with
   several events makes the engine re-run step 2+3 for every one of them until
   it finds a match, and - worse - if the NEWEST event points at an order that
   does not exist, the query quietly falls through to an OLDER event and reports
   that other case's product as valid. Pinning the newest event first means
   exactly three seeks, always, and an unresolvable newest event is a REJECT
   instead of another case's PASS.

   Give InExpress these two indexes (the local stand-in in
   database/02-inexpress-validate.sql creates them, so what we test is what
   runs at the plant):

       CREATE INDEX IX_PlsEvents_ParentOrFirstCode
           ON [PLS].[PlsEvents] ([ParentOrFirstCode], [EventTypeId], [EventId] DESC)
           INCLUDE ([OrderNumber]);

       CREATE INDEX IX_OrderHistory_OrderNumber
           ON [intobj].[OrderHistory] ([OrderNumber], [OrderVersion] DESC)
           INCLUDE ([ManufacturedProductId]);

   With them the plan is three Index Seeks and about 9 logical reads per case.

   Also watch the data types: the barcode column must be NVARCHAR (not VARCHAR)
   to match @Barcode NVARCHAR(50). If it is VARCHAR, the index cannot be seeked
   and every scan reads the whole event table - tell PMI so they can align them.

   ----------------------------------------------------------------------------
   PART 6 - ASSUMPTIONS (ANSWERED BY PMI, 2026-12-02)

     The procedure above already implements all six answers; PMI's replies
     needed no change to the code. Kept here as the written record.

     (a) EventTypeId = 1 is the case/packing event.                  CONFIRMED
     (b) PlsEvents.OrderNumber is the join key to
         OrderHistory.OrderNumber (the on-site query links them
         that way).                                                  CONFIRMED
     (c) ManufacturedProducts.Code is the "FA code" to show and
         log - not OrderHistory.ProductionLineId, which is the
         line's internal object id (e.g. 800014).                   CONFIRMED
     (d) Disabled products (ManufacturedProducts.IsDisabled) and
         order state (OrderHistory.State) are NOT used to
         reject. PMI: "fine for me for now". If PMI later asks
         for disabled products to reject, add
         "AND m.[IsDisabled] = 0" to the final join.                ACCEPTED FOR NOW
     (e) Newest order version is the right one
         (ORDER BY OrderVersion DESC).                               CONFIRMED
     (f) If a barcode has several packing events, the newest
         event is the case being scanned
         (ORDER BY EventId DESC).                                    CONFIRMED
   ============================================================================ */
