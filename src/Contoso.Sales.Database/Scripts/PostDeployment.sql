/*
================================================================================
 POST-DEPLOYMENT
================================================================================
 Runs INSIDE the generated deployment script, AFTER all schema changes.

 What belongs here:
   - Reference / lookup data the schema contract depends on (MERGE, idempotent).
   - Environment-specific principals that cannot live in the model (Entra users).
   - Environment-gated sample data for non-production.

 What does NOT belong here:
   - Schema. Put it in the model.
   - One-off data corrections. Those are a run-once operational task, not part
     of every future deployment. Run them as a reviewed ad-hoc script and record
     them - see docs/06-reference-data-and-scripts.md.

 `:r` includes are inlined at BUILD time, so the DACPAC is self-contained; the
 referenced files never ship separately.
================================================================================
*/

SET NOCOUNT ON;
GO

PRINT '--------------------------------------------------------------';
PRINT 'Post-deployment starting (EnvName = $(EnvName))';
PRINT '--------------------------------------------------------------';
GO

-- 1. Reference data ----------------------------------------------------------
:r ./ReferenceData/OrderStatus.sql

-- 2. Sample data - non-production only ---------------------------------------
-- The gate is here, in the caller, so there is exactly one place to audit.
-- This works only because DevSampleData.sql contains no `GO`: `:r` is a textual
-- include, and a batch separator inside it would escape this IF block.
IF N'$(EnvName)' IN (N'dev', N'test')
BEGIN
    :r ./ReferenceData/DevSampleData.sql
END
ELSE
BEGIN
    PRINT '  environment is $(EnvName): skipping sample data';
END;
GO

/*
 3. Application principal ----------------------------------------------------

 The app's managed identity needs a contained database user. It cannot be in the
 model: the principal name differs per environment, and CREATE USER ... FROM
 EXTERNAL PROVIDER is not something DacFx can diff.

 This is wrapped in TRY/CATCH on purpose. `FROM EXTERNAL PROVIDER` requires the
 SQL logical server's own managed identity to hold the Entra **Directory Readers**
 role. Until that one-time grant is in place the call fails - and a schema deploy
 should not be blocked by a missing directory permission. So: warn, skip, and
 self-heal on the next publish once the role is granted.
*/
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE [name] = N'$(AppUserName)')
BEGIN
    BEGIN TRY
        EXEC sp_executesql N'CREATE USER [$(AppUserName)] FROM EXTERNAL PROVIDER;';
        PRINT '  created contained user [$(AppUserName)]';
    END TRY
    BEGIN CATCH
        PRINT '  WARNING: could not create [$(AppUserName)]: ' + ERROR_MESSAGE();
        PRINT '           Grant the SQL server managed identity the Entra';
        PRINT '           "Directory Readers" role, then re-run the pipeline.';
    END CATCH
END;
GO

-- Role membership is applied separately so it is repaired on every publish even
-- if the user already existed (e.g. created by hand during an incident).
IF EXISTS (SELECT 1 FROM sys.database_principals WHERE [name] = N'$(AppUserName)')
BEGIN
    IF IS_ROLEMEMBER(N'sales_app', N'$(AppUserName)') = 0
    BEGIN
        EXEC sp_executesql N'ALTER ROLE [sales_app] ADD MEMBER [$(AppUserName)];';
        PRINT '  added [$(AppUserName)] to role [sales_app]';
    END
END;
GO

PRINT '--------------------------------------------------------------';
PRINT 'Post-deployment complete';
PRINT '--------------------------------------------------------------';
GO
