/*
 Sample data for hands-on environments only.

 IMPORTANT - this file contains NO `GO`. It is included with `:r` inside an
 `IF ... BEGIN ... END` block in PostDeployment.sql, and `:r` is a textual
 include resolved at build time. A `GO` here would split the batch and break
 out of the environment gate, so the sample data would land in production.
 Keep this file to a single batch.
*/

PRINT '  seeding dev sample data';

MERGE INTO [sales].[Customer] AS target
USING
(
    VALUES
        ('C-1001', N'Northwind Trading',   N'ap@northwind.invalid',   50000.00),
        ('C-1002', N'Contoso Facilities',  N'ap@contoso.invalid',    250000.00),
        ('C-1003', N'Fabrikam Janitorial', NULL,                      10000.00)
)
AS source ([CustomerNumber], [Name], [Email], [CreditLimit])
    ON target.[CustomerNumber] = source.[CustomerNumber]
WHEN NOT MATCHED BY TARGET
    THEN INSERT ([CustomerNumber], [Name], [Email], [CreditLimit])
         VALUES (source.[CustomerNumber], source.[Name], source.[Email], source.[CreditLimit]);

MERGE INTO [sales].[Product] AS target
USING
(
    VALUES
        ('SKU-100', N'Nitrile gloves, box of 100',  18.4500),
        ('SKU-200', N'Bleach concentrate, 1 gal',    9.9900),
        ('SKU-300', N'Microfiber cloth, 12 pack',   14.2500),
        ('SKU-400', N'Trash liner, 45 gal, 100ct',  32.0000)
)
AS source ([Sku], [Name], [UnitPrice])
    ON target.[Sku] = source.[Sku]
WHEN NOT MATCHED BY TARGET
    THEN INSERT ([Sku], [Name], [UnitPrice])
         VALUES (source.[Sku], source.[Name], source.[UnitPrice]);
