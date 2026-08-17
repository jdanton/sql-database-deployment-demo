-- One object per file, named <schema>.<object>.sql. This is a convention, not a
-- requirement - but it is the convention `sqlpackage /p:ExtractTarget=SchemaObjectType`
-- produces when you baseline an existing database, so matching it keeps a
-- re-extract diffable against what you already have in source control.

CREATE TABLE [sales].[Customer]
(
    [CustomerId]     INT            IDENTITY (1, 1) NOT NULL,
    [CustomerNumber] VARCHAR(20)    NOT NULL,
    [Name]           NVARCHAR(200)  NOT NULL,
    [Email]          NVARCHAR(256)  NULL,
    [CreditLimit]    DECIMAL(19, 4) NOT NULL CONSTRAINT [DF_Customer_CreditLimit] DEFAULT (0),
    [IsActive]       BIT            NOT NULL CONSTRAINT [DF_Customer_IsActive]    DEFAULT (1),
    [CreatedUtc]     DATETIME2(3)   NOT NULL CONSTRAINT [DF_Customer_CreatedUtc]  DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT [PK_Customer]           PRIMARY KEY CLUSTERED ([CustomerId]),
    CONSTRAINT [UQ_Customer_Number]    UNIQUE NONCLUSTERED ([CustomerNumber]),
    CONSTRAINT [CK_Customer_CreditLimit] CHECK ([CreditLimit] >= 0)
);
GO

-- Indexes live in the same file as their table. They are part of how the table
-- performs, and keeping them together means one file review covers one change.
CREATE NONCLUSTERED INDEX [IX_Customer_IsActive_Name]
    ON [sales].[Customer] ([IsActive], [Name]);
GO
