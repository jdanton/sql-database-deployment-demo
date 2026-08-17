CREATE VIEW [sales].[vw_OrderSummary]
AS
SELECT
    o.[SalesOrderId],
    o.[OrderNumber],
    o.[OrderDate],
    c.[CustomerNumber],
    c.[Name]                    AS [CustomerName],
    s.[Code]                    AS [StatusCode],
    s.[IsTerminal]              AS [IsTerminalStatus],
    ISNULL(t.[OrderTotal], 0)   AS [OrderTotal],
    ISNULL(t.[LineCount], 0)    AS [LineCount]
FROM [sales].[SalesOrder] AS o
    INNER JOIN [sales].[Customer]   AS c ON c.[CustomerId]    = o.[CustomerId]
    INNER JOIN [ref].[OrderStatus]  AS s ON s.[OrderStatusId] = o.[OrderStatusId]
    OUTER APPLY [sales].[fn_OrderTotal](o.[SalesOrderId]) AS t;
