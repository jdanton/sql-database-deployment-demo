-- User-defined table type, used as a TVP by sales.usp_CreateOrder.
--
-- Teaching point: SQL Server cannot ALTER a table type. To change this type
-- DacFx must DROP and CREATE it, which forces it to drop and recreate every
-- procedure that references it, in the right order. Doing that by hand is
-- exactly the kind of change manual deployments get wrong; the tool derives
-- the order from the model for free.

CREATE TYPE [sales].[OrderLineType] AS TABLE
(
    [ProductId]   INT            NOT NULL,
    [Quantity]    INT            NOT NULL,
    [DiscountPct] DECIMAL(5, 4)  NOT NULL DEFAULT (0),

    PRIMARY KEY CLUSTERED ([ProductId])
);
