-- Note [LineTotal]: a PERSISTED computed column. Worth knowing before you copy
-- this pattern - changing a computed column's expression is one of the changes
-- DacFx implements as drop-and-recreate of the column, which is a data-loss
-- operation on a persisted column. The deploy report in CI will tell you.

CREATE TABLE [sales].[SalesOrderLine]
(
    [SalesOrderLineId] INT            IDENTITY (1, 1) NOT NULL,
    [SalesOrderId]     INT            NOT NULL,
    [ProductId]        INT            NOT NULL,
    [Quantity]         INT            NOT NULL,
    [UnitPrice]        DECIMAL(19, 4) NOT NULL,
    [DiscountPct]      DECIMAL(5, 4)  NOT NULL CONSTRAINT [DF_SalesOrderLine_DiscountPct] DEFAULT (0),
    [LineTotal]        AS CAST([Quantity] * [UnitPrice] * (1 - [DiscountPct]) AS DECIMAL(19, 4)) PERSISTED,

    CONSTRAINT [PK_SalesOrderLine]          PRIMARY KEY CLUSTERED ([SalesOrderLineId]),
    CONSTRAINT [UQ_SalesOrderLine_OrderProduct] UNIQUE NONCLUSTERED ([SalesOrderId], [ProductId]),
    CONSTRAINT [CK_SalesOrderLine_Quantity] CHECK ([Quantity] > 0),
    CONSTRAINT [CK_SalesOrderLine_Discount] CHECK ([DiscountPct] >= 0 AND [DiscountPct] <= 1),

    CONSTRAINT [FK_SalesOrderLine_SalesOrder]
        FOREIGN KEY ([SalesOrderId]) REFERENCES [sales].[SalesOrder] ([SalesOrderId]),
    CONSTRAINT [FK_SalesOrderLine_Product]
        FOREIGN KEY ([ProductId])    REFERENCES [sales].[Product] ([ProductId])
);
