/*
 Reference data for ref.OrderStatus.

 MERGE, not INSERT. The script must produce the same end state whether the table
 is empty, partly populated, or already correct - because it runs on every
 publish to every environment.

 Note what is deliberately NOT here: `WHEN NOT MATCHED BY SOURCE THEN DELETE`.
 Deleting a status row that an order still references would fail the foreign key
 mid-deploy. Retire a lookup row by adding a retirement flag, not by deleting it.
*/

PRINT '  seeding ref.OrderStatus';

MERGE INTO [ref].[OrderStatus] AS target
USING
(
    VALUES
        (1,  'NEW',       N'New',       0, 10),
        (2,  'APPROVED',  N'Approved',  0, 20),
        (3,  'PICKING',   N'Picking',   0, 30),
        (4,  'SHIPPED',   N'Shipped',   0, 40),
        (5,  'INVOICED',  N'Invoiced',  0, 50),
        (90, 'COMPLETED', N'Completed', 1, 90),
        (99, 'CANCELLED', N'Cancelled', 1, 99)
)
AS source ([OrderStatusId], [Code], [Name], [IsTerminal], [SortOrder])
    ON target.[OrderStatusId] = source.[OrderStatusId]

WHEN MATCHED AND
    (
        target.[Code]       <> source.[Code]
     OR target.[Name]       <> source.[Name]
     OR target.[IsTerminal] <> source.[IsTerminal]
     OR target.[SortOrder]  <> source.[SortOrder]
    )
    THEN UPDATE SET
        [Code]       = source.[Code],
        [Name]       = source.[Name],
        [IsTerminal] = source.[IsTerminal],
        [SortOrder]  = source.[SortOrder]

WHEN NOT MATCHED BY TARGET
    THEN INSERT ([OrderStatusId], [Code], [Name], [IsTerminal], [SortOrder])
         VALUES (source.[OrderStatusId], source.[Code], source.[Name],
                 source.[IsTerminal], source.[SortOrder]);

PRINT '    ref.OrderStatus rows affected: ' + CAST(@@ROWCOUNT AS VARCHAR(10));
GO
