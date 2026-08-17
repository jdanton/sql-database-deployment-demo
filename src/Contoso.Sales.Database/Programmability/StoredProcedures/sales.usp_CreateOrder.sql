-- Application entry point. Note that the app is granted EXECUTE on procedures
-- only (see Security/Roles.sql) - it has no direct table permissions. That is
-- easy to hold once permissions are declared in source, and nearly impossible
-- to hold when they are granted by hand in SSMS.

CREATE PROCEDURE [sales].[usp_CreateOrder]
    @CustomerNumber VARCHAR(20),
    @OrderNumber    VARCHAR(20),
    @Lines          [sales].[OrderLineType] READONLY,
    @SalesOrderId   INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @CustomerId    INT;
    DECLARE @OrderStatusId TINYINT;

    SELECT @CustomerId = c.[CustomerId]
    FROM [sales].[Customer] AS c
    WHERE c.[CustomerNumber] = @CustomerNumber
      AND c.[IsActive] = 1;

    IF @CustomerId IS NULL
        THROW 50001, 'Unknown or inactive customer.', 1;

    IF NOT EXISTS (SELECT 1 FROM @Lines)
        THROW 50002, 'An order must have at least one line.', 1;

    SELECT @OrderStatusId = s.[OrderStatusId]
    FROM [ref].[OrderStatus] AS s
    WHERE s.[Code] = 'NEW';

    BEGIN TRANSACTION;

        INSERT INTO [sales].[SalesOrder] ([OrderNumber], [CustomerId], [OrderStatusId])
        VALUES (@OrderNumber, @CustomerId, @OrderStatusId);

        SET @SalesOrderId = SCOPE_IDENTITY();

        -- UnitPrice is captured from the product at order time, not joined at
        -- read time: the order must not change when the price list changes.
        INSERT INTO [sales].[SalesOrderLine]
            ([SalesOrderId], [ProductId], [Quantity], [UnitPrice], [DiscountPct])
        SELECT
            @SalesOrderId,
            l.[ProductId],
            l.[Quantity],
            p.[UnitPrice],
            l.[DiscountPct]
        FROM @Lines AS l
            INNER JOIN [sales].[Product] AS p
                ON p.[ProductId] = l.[ProductId]
               AND p.[IsActive]  = 1;

        IF @@ROWCOUNT <> (SELECT COUNT(*) FROM @Lines)
            THROW 50003, 'One or more lines reference an unknown or inactive product.', 1;

    COMMIT TRANSACTION;
END;
