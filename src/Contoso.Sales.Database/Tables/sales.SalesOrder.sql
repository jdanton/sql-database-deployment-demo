CREATE TABLE [sales].[SalesOrder]
(
    [SalesOrderId]  INT          IDENTITY (1, 1) NOT NULL,
    [OrderNumber]   VARCHAR(20)  NOT NULL,
    [CustomerId]    INT          NOT NULL,
    [OrderStatusId] TINYINT      NOT NULL,
    [OrderDate]     DATE         NOT NULL CONSTRAINT [DF_SalesOrder_OrderDate]  DEFAULT (CAST(SYSUTCDATETIME() AS DATE)),
    [CreatedUtc]    DATETIME2(3) NOT NULL CONSTRAINT [DF_SalesOrder_CreatedUtc] DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT [PK_SalesOrder]        PRIMARY KEY CLUSTERED ([SalesOrderId]),
    CONSTRAINT [UQ_SalesOrder_Number] UNIQUE NONCLUSTERED ([OrderNumber]),

    -- Foreign keys are declared, not remembered. The build fails if the target
    -- column does not exist - that check is the whole point of the model.
    CONSTRAINT [FK_SalesOrder_Customer]
        FOREIGN KEY ([CustomerId])    REFERENCES [sales].[Customer] ([CustomerId]),
    CONSTRAINT [FK_SalesOrder_OrderStatus]
        FOREIGN KEY ([OrderStatusId]) REFERENCES [ref].[OrderStatus] ([OrderStatusId])
);
GO

CREATE NONCLUSTERED INDEX [IX_SalesOrder_CustomerId]
    ON [sales].[SalesOrder] ([CustomerId])
    INCLUDE ([OrderStatusId], [OrderDate]);
GO

CREATE NONCLUSTERED INDEX [IX_SalesOrder_OrderDate]
    ON [sales].[SalesOrder] ([OrderDate] DESC);
GO
