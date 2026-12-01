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
       Kept in a variable so it is easy to see and easy to change if PMI says a
       different event type is the packing event. */
    DECLARE @CaseEventTypeId INT = 1;

    /* Take the newest matching event (a barcode can appear in more than one
       event), find that event's order, and pin the order's product. One order
       number can exist in several versions, so CROSS APPLY picks the newest
       version (highest OrderVersion) and therefore one product per order.
       CROSS APPLY means: no order / no product = no row = REJECT. */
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
   Also watch the actual execution plan: PlsEvents.ParentOrFirstCode should be
   an index SEEK. If the column is VARCHAR and the parameter NVARCHAR(50), the
   index cannot be seeked; tell PMI so they can align the types.

   ----------------------------------------------------------------------------
   PART 5 - ASSUMPTIONS STILL TO CONFIRM WITH PMI
     (a) EventTypeId = 1 is the case/packing event.
     (b) PlsEvents.OrderNumber is the join key to OrderHistory.OrderNumber
         (the on-site query links them that way).
     (c) ManufacturedProducts.Code is the "FA code" to show and log.
     (d) Disabled products (ManufacturedProducts.IsDisabled) and order state
         (OrderHistory.State) are NOT used to reject. If a disabled product must
         reject, add "AND m.[IsDisabled] = 0" to the join.
     (e) Newest order version is the right one (ORDER BY OrderVersion DESC).
   ============================================================================ */
