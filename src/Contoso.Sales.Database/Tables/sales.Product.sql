CREATE TABLE [sales].[Product]
(
    [ProductId] INT            IDENTITY (1, 1) NOT NULL,
    [Sku]       VARCHAR(40)    NOT NULL,
    [Name]      NVARCHAR(200)  NOT NULL,
    [UnitPrice] DECIMAL(19, 4) NOT NULL,
    [IsActive]  BIT            NOT NULL CONSTRAINT [DF_Product_IsActive] DEFAULT (1),

    CONSTRAINT [PK_Product]            PRIMARY KEY CLUSTERED ([ProductId]),
    CONSTRAINT [UQ_Product_Sku]        UNIQUE NONCLUSTERED ([Sku]),
    CONSTRAINT [CK_Product_UnitPrice]  CHECK ([UnitPrice] >= 0)
);
