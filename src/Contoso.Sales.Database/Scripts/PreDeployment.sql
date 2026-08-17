/*
================================================================================
 PRE-DEPLOYMENT
================================================================================
 Runs INSIDE the generated deployment script, BEFORE any schema change.

 Two legitimate uses:
   1. Safety guards - refuse to run against the wrong target.
   2. Data preparation that must happen before a schema change can succeed,
      e.g. backfilling a column you are about to make NOT NULL.

 Rules:
   - Must be idempotent. It runs on every publish, forever.
   - Must be safe on an empty database (first deploy) and on a fully migrated
     one (hundredth deploy).
   - Do NOT put schema (CREATE TABLE etc.) here. Schema goes in the model, or
     the tool cannot reason about it.
================================================================================
*/

SET NOCOUNT ON;
GO

PRINT '--------------------------------------------------------------';
PRINT 'Pre-deployment starting';
PRINT '  Database : ' + DB_NAME();
PRINT '  Server   : ' + CONVERT(NVARCHAR(128), SERVERPROPERTY('ServerName'));
PRINT '  Login    : ' + SUSER_SNAME();
PRINT '  EnvName  : $(EnvName)';
PRINT '  UTC time : ' + CONVERT(NVARCHAR(30), SYSUTCDATETIME(), 126);
PRINT '--------------------------------------------------------------';
GO

/*
--------------------------------------------------------------------------------
 GUARD: the EnvName variable must agree with the database we are connected to.

 This catches the single most expensive human error in manual deployment - a
 production connection open in one SSMS tab and a dev script in another. If the
 database name carries a recognisable environment suffix, it must match the
 EnvName passed to the publish.
--------------------------------------------------------------------------------
*/
DECLARE @db      SYSNAME       = DB_NAME();
DECLARE @claimed NVARCHAR(50)  = N'$(EnvName)';
DECLARE @actual  NVARCHAR(50)  = NULL;

IF   @db LIKE N'%[-_]dev'   SET @actual = N'dev';
ELSE IF @db LIKE N'%[-_]test' SET @actual = N'test';
ELSE IF @db LIKE N'%[-_]prod' SET @actual = N'prod';

IF @actual IS NOT NULL AND @actual <> @claimed
BEGIN
    DECLARE @msg NVARCHAR(400) =
        N'Refusing to deploy: publish was invoked with EnvName=''' + @claimed +
        N''' but the target database is ''' + @db + N''' (environment ''' + @actual +
        N'''). Check the pipeline variables and the service connection.';
    THROW 51000, @msg, 1;
END;
GO

/*
--------------------------------------------------------------------------------
 TEMPLATE: data preparation before a breaking schema change.

 Worked example. Say the next release makes sales.Customer.Email NOT NULL.
 Publishing that change against rows with NULL Email fails mid-deploy. The fix
 is to backfill here, in the same transaction-scoped script, one release BEFORE
 (or in) the release that tightens the column:

     IF EXISTS (SELECT 1 FROM sys.columns
                WHERE object_id = OBJECT_ID(N'[sales].[Customer]')
                  AND name = N'Email'
                  AND is_nullable = 1)
     BEGIN
         UPDATE [sales].[Customer]
         SET [Email] = LOWER([CustomerNumber]) + N'@placeholder.invalid'
         WHERE [Email] IS NULL;
     END;

 Note the sys.columns guard: once the column is NOT NULL the block is a no-op,
 so the script stays correct on every future publish. That guard is what makes
 pre-deployment scripts safe to accumulate. Prune them on a schedule anyway -
 see docs/05-safe-schema-changes.md.
--------------------------------------------------------------------------------
*/
GO
