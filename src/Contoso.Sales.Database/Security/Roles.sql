-- ROLES are in the model. USERS are not.
--
-- A role and its grants are the same in every environment, so they belong in
-- source control where a reviewer can see a permission change in a PR diff.
--
-- Users are environment-specific (different Entra principals per environment)
-- and are created in Scripts/PostDeployment.sql instead. That split is why the
-- publish profiles set DropObjectsNotInSource=false and
-- DropPermissionsNotInSource=false - see docs/07-publish-profiles.md.

CREATE ROLE [sales_app] AUTHORIZATION [dbo];
GO

CREATE ROLE [sales_reader] AUTHORIZATION [dbo];
GO

-- The application reaches data through procedures only - no direct table DML.
-- Ownership chaining lets the procedures read the tables without the caller
-- holding SELECT on them.
GRANT EXECUTE ON SCHEMA::[sales] TO [sales_app];
GO

GRANT SELECT ON SCHEMA::[ref] TO [sales_app];
GO

-- Reporting/BI consumers get the curated view, not the base tables.
GRANT SELECT ON OBJECT::[sales].[vw_OrderSummary] TO [sales_reader];
GO

GRANT SELECT ON SCHEMA::[ref] TO [sales_reader];
GO
