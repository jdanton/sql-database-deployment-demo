-- Lookup table. The rows are part of the schema contract (code depends on them),
-- so they are seeded idempotently from Scripts/ReferenceData/OrderStatus.sql
-- rather than being inserted by hand in each environment.

CREATE TABLE [ref].[OrderStatus]
(
    [OrderStatusId] TINYINT       NOT NULL,
    [Code]          VARCHAR(20)   NOT NULL,
    [Name]          NVARCHAR(50)  NOT NULL,
    [IsTerminal]    BIT           NOT NULL CONSTRAINT [DF_OrderStatus_IsTerminal] DEFAULT (0),
    [SortOrder]     TINYINT       NOT NULL CONSTRAINT [DF_OrderStatus_SortOrder]  DEFAULT (0),

    CONSTRAINT [PK_OrderStatus]      PRIMARY KEY CLUSTERED ([OrderStatusId]),
    CONSTRAINT [UQ_OrderStatus_Code] UNIQUE NONCLUSTERED ([Code])
);
