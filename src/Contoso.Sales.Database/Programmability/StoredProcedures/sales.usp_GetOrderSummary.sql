CREATE PROCEDURE [sales].[usp_GetOrderSummary]
    @CustomerNumber VARCHAR(20) = NULL,
    @FromDate       DATE        = NULL,
    @ToDate         DATE        = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        v.[SalesOrderId],
        v.[OrderNumber],
        v.[OrderDate],
        v.[CustomerNumber],
        v.[CustomerName],
        v.[StatusCode],
        v.[OrderTotal],
        v.[LineCount]
    FROM [sales].[vw_OrderSummary] AS v
    WHERE (@CustomerNumber IS NULL OR v.[CustomerNumber] = @CustomerNumber)
      AND (@FromDate       IS NULL OR v.[OrderDate]     >= @FromDate)
      AND (@ToDate         IS NULL OR v.[OrderDate]     <= @ToDate)
    ORDER BY v.[OrderDate] DESC, v.[SalesOrderId] DESC
    OPTION (RECOMPILE);
END;
