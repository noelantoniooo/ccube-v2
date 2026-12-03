/* ============================================================================
   C-Cube v2  -  InExpress validation stored procedure: CONTRACT + EXAMPLES
   ----------------------------------------------------------------------------
   PURPOSE
     C-Cube asks InExpress "is this case valid?" by calling ONE stored procedure
     per scanned case. This file shows the exact shape that procedure must have,
     with a runnable example and the results C-Cube expects.

   >>> THE OFFICIAL PROCEDURE IS IN usp_ValidateCase.sql <<<
     That file is written against PMFTC's real InExpress schema
     (intobj.ConsolidatedHierarchies -> intobj.Orders -> mda.ManufacturedProducts)
     and is what gets deployed at the plant. It contains only the procedure and
     the one index it needs - no notes. THIS file is the reference: the contract,
     how the official procedure resolves a case, a self-contained example that
     runs on ANY database (no real tables needed) and a template for a different
     implementation. This file is NOT copied into the publish folder.

   HOW THE OFFICIAL PROCEDURE RESOLVES A CASE
     Built against PMFTC's real InExpress schema (their column-list exports and
     data samples, 2026-12-03):

       intobj.ConsolidatedHierarchies   the scanned label: AltCode1, ItemObjectTypeId = 3
          -> OrderId               ->  intobj.Orders             (OrderNumber, ManufacturedProductId)
          -> ManufacturedProductId ->  mda.ManufacturedProducts  (Code = FA code, Description)

     Returned columns:
       Id                  = Orders.OrderNumber (INT). CH.Id is a 19-digit BIGINT,
                             too large for the app's INT column, so it is not used.
       ProductDescription  = ManufacturedProducts.Description
       FaCode              = ManufacturedProducts.Code
       IsValid             = the status the v1 app computed (CCube1.sql): 1 only when
                             ConsolidationResultFlags bit 1 is set AND BlackListReason = 0.

     If a barcode has several rows, the newest ValidationDate (then Id) wins.
     If any link is missing (no case row, no order, no product) the procedure still
     returns ONE row with IsValid = 0 - never an empty result (fail-safe).
     Only BlackListReason is checked; Compliance/ManufacturingBlackListReason exist
     in the table but v1 did not use them (revisit only if PMI asks).

     The lookup it needs - created once by the same script:
       intobj.ConsolidatedHierarchies (AltCode1, ItemObjectTypeId)
         INCLUDE (OrderId, ValidationDate, ConsolidationResultFlags, BlackListReason)
     The barcode column must be NVARCHAR (a VARCHAR column cannot seek against
     @Barcode NVARCHAR(50)). Then a case costs three index seeks, ~6 logical reads.
     The scanned barcode is AltCode1 - NOT Code (the 40-char full code) or FullCode.

   LOCAL TESTING
     Run database/02-inexpress-validate.sql first (it rebuilds InExpress2 from
     PMFTC's CSV exports in database/exports/), then run usp_ValidateCase.sql on
     InExpress2 and try a barcode from docs/DEMO-BARCODES.md.

   SAFE TO RUN
     This script only creates/drops a procedure called
     dbo.usp_ValidateCase_Example. It does NOT create, change or drop your real
     procedure or any table.

   THE CONTRACT (what C-Cube depends on)
     Name    : any name - set it in C-Cube > Configuration > "Validate procedure"
               (default dbo.usp_ValidateCase).
     Input   : ONE parameter, named exactly  @Barcode  NVARCHAR(50)
               (the scanned case barcode, up to 40 characters).
     Output  : the FIRST result set must contain at least ONE row with these
               columns (matched by NAME, case-insensitive; order doesn't matter):

                 Id                  INT       order number / case id  (may be NULL)
                 ProductDescription  NVARCHAR  product description    (may be NULL)
                 FaCode              NVARCHAR  FA code                (may be NULL)
                 IsValid             BIT       1 = PASS, 0 = REJECT   (REQUIRED)

               Only the first row is read. Extra columns are ignored.
     Time    : must answer within the C-Cube "Validation Timeout" (default 2 s).

   HOW C-CUBE TREATS THE ANSWER  (fail-safe: only an explicit 1 passes)
     IsValid = 1                          -> PASS (case kept)
     IsValid = 0 or NULL                  -> REJECT  (reason: NotValid)
     No row returned                      -> REJECT  (reason: NotValid)
     No column named IsValid              -> REJECT  (reason: NotValid)
     SQL error / proc missing / bad perms -> REJECT  (reason: Error)
     Slower than the timeout              -> REJECT  (reason: Timeout)

   RULES OF THUMB FOR YOUR PROCEDURE
     * Use SET NOCOUNT ON.
     * Return the answer as the FIRST result set - no debug SELECTs before it.
     * The column MUST be called IsValid. A procedure without it rejects every
       case (C-Cube never guesses by column position).
     * Id must fit in an INT.
     * Do not use output parameters or RETURN values for the result - C-Cube
       only reads the result set.
     * The C-Cube SQL login needs EXECUTE permission on the procedure.
   ============================================================================ */

SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------------------
   1. RUNNABLE EXAMPLE
      Uses a small built-in list of sample cases instead of real InExpress
      tables, so you can run it anywhere and see the exact output shape.
      The barcodes below are DEMO DATA for this example only - they are not real
      cases, so running them on the real InExpress database returns IsValid = 0.
   --------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_ValidateCase_Example
    @Barcode NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    -- Stand-in for your real InExpress data / checks.
    DECLARE @Cases TABLE
    (
        Id                 INT,
        Barcode            NVARCHAR(50),
        ProductDescription NVARCHAR(100),
        FaCode             NVARCHAR(30),
        IsValid            BIT
    );
    INSERT INTO @Cases (Id, Barcode, ProductDescription, FaCode, IsValid) VALUES
        (1001, N'0110461200000001000001250921000007143005', N'Marlboro Red KS 20s',    N'10461200', 1),
        (1002, N'0110461200000002000002250921000012150522', N'Marlboro Gold KS 20s',   N'10461201', 1),
        (1003, N'0110461200000003000003250920000007221240', N'Philip Morris Blue 20s', N'10461202', 1),
        (1004, N'0110461200000004000004250921000012034711', N'Marlboro Red KS 20s',    N'10461200', 0),
        (1005, N'0110461200000005000005250921000003093000', N'Fortune Red 20s',        N'10461205', 1);

    IF EXISTS (SELECT 1 FROM @Cases WHERE Barcode = @Barcode)
    BEGIN
        -- Known case: return its row (IsValid says pass or reject).
        SELECT TOP (1) Id, ProductDescription, FaCode, IsValid
        FROM   @Cases
        WHERE  Barcode = @Barcode;
        RETURN;
    END

    -- Unknown case: still return ONE row, with IsValid = 0 (reject).
    SELECT
        CAST(NULL AS INT)           AS Id,
        CAST(NULL AS NVARCHAR(100)) AS ProductDescription,
        CAST(NULL AS NVARCHAR(30))  AS FaCode,
        CAST(0    AS BIT)           AS IsValid;
END
GO

/* ---------------------------------------------------------------------------
   2. EXAMPLES - run these and compare with the expected results.
   --------------------------------------------------------------------------- */

-- Example A: VALID case
EXEC dbo.usp_ValidateCase_Example @Barcode = N'0110461200000001000001250921000007143005';
--  Id    ProductDescription    FaCode    IsValid
--  1001  Marlboro Red KS 20s   10461200  1          -> C-Cube: PASS

-- Example B: case exists but is NOT valid
EXEC dbo.usp_ValidateCase_Example @Barcode = N'0110461200000004000004250921000012034711';
--  Id    ProductDescription    FaCode    IsValid
--  1004  Marlboro Red KS 20s   10461200  0          -> C-Cube: REJECT (NotValid)

-- Example C: UNKNOWN barcode (not in InExpress)
EXEC dbo.usp_ValidateCase_Example @Barcode = N'9999999999999999999999999999999999999999';
--  Id    ProductDescription    FaCode    IsValid
--  NULL  NULL                  NULL      0          -> C-Cube: REJECT (NotValid)
GO

/* ---------------------------------------------------------------------------
   3. TEMPLATE FOR A DIFFERENT PROCEDURE  (just text - nothing to run here)
      The official one is usp_ValidateCase.sql (real InExpress tables). Use this
      shape only if you must write a different procedure: copy it, rename it, put
      your own logic in place of the placeholders, and then put its name in
      C-Cube > Configuration > "Validate procedure".

    CREATE OR ALTER PROCEDURE dbo.usp_ValidateCase_MyOwn
        @Barcode NVARCHAR(50)                  -- name must be exactly @Barcode
    AS
    BEGIN
        SET NOCOUNT ON;

        -- 1. Your checks for @Barcode go here (aggregation, compliance, etc.).
        --    Work out: the order/case id, product description, FA code, pass/fail.

        -- 2. Return EXACTLY ONE row, as the FIRST result set:
        SELECT
            <case id or NULL>               AS Id,                  -- INT
            <product description or NULL>   AS ProductDescription,  -- text
            <FA code or NULL>               AS FaCode,              -- text
            CAST(<1 or 0> AS BIT)           AS IsValid;             -- 1 = PASS, 0 = REJECT
    END
   --------------------------------------------------------------------------- */

/* ---------------------------------------------------------------------------
   4. CLEAN UP the example when you're done (optional)
   --------------------------------------------------------------------------- */
-- DROP PROCEDURE dbo.usp_ValidateCase_Example;
