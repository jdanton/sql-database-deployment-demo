-- Schemas are objects like any other: declared in source, created by the deploy.
-- Splitting reference data (`ref`) from transactional data (`sales`) also gives
-- you a clean permission boundary later.

CREATE SCHEMA [sales] AUTHORIZATION [dbo];
GO

CREATE SCHEMA [ref] AUTHORIZATION [dbo];
GO
