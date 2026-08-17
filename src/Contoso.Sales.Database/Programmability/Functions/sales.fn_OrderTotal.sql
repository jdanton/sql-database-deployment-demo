-- Inline table-valued function (RETURNS TABLE, single statement). Prefer these
-- over scalar UDFs: the optimizer expands them into the calling query instead of
-- invoking them per row.

CREATE FUNCTION [sales].[fn_OrderTotal]
(
    @SalesOrderId INT
)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
(
    SELECT
        ol.[SalesOrderId],
        SUM(ol.[LineTotal]) AS [OrderTotal],
        COUNT_BIG(*)        AS [LineCount]
    FROM [sales].[SalesOrderLine] AS ol
    WHERE ol.[SalesOrderId] = @SalesOrderId
    GROUP BY ol.[SalesOrderId]
);
