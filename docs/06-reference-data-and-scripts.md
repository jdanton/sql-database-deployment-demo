# 6. Reference data and deployment scripts

The declarative model covers schema. Everything else — seed rows, environment
principals, data fixes — goes through pre- and post-deployment scripts. These
are the part most likely to be misused, so the rules matter.

## The two scripts

Declared in the `.sqlproj`, inlined into the generated deployment script:

```xml
<ItemGroup>
  <PreDeploy  Include="Scripts/PreDeployment.sql" />
  <PostDeploy Include="Scripts/PostDeployment.sql" />
</ItemGroup>
```

| | Runs | Use for |
|---|---|---|
| **Pre-deployment** | Before any schema change | Safety guards; data preparation that must precede a schema change |
| **Post-deployment** | After all schema changes | Reference data; environment-specific principals |

## The one rule: idempotent, forever

Both scripts run on **every publish to every environment, for the life of the
database**. Not once. Every time.

So every statement must be safe to run against an empty database (first deploy),
a current one (hundredth deploy), and one halfway through a migration.

`MERGE`, not `INSERT`. Guards on anything conditional:

```sql
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE [name] = N'$(AppUserName)')
BEGIN
    ...
END;
```

## Reference data

Lookup rows the schema contract depends on — the ones code references by code
value. Seed them, do not insert them by hand:

```sql
MERGE INTO [ref].[OrderStatus] AS target
USING (VALUES
    (1,  'NEW',       N'New',       0, 10),
    (99, 'CANCELLED', N'Cancelled', 1, 99)
) AS source ([OrderStatusId], [Code], [Name], [IsTerminal], [SortOrder])
    ON target.[OrderStatusId] = source.[OrderStatusId]
WHEN MATCHED AND (target.[Code] <> source.[Code] OR target.[Name] <> source.[Name])
    THEN UPDATE SET [Code] = source.[Code], [Name] = source.[Name]
WHEN NOT MATCHED BY TARGET
    THEN INSERT (...) VALUES (...);
```

**Note what is deliberately absent: `WHEN NOT MATCHED BY SOURCE THEN DELETE`.**
Deleting a status row that an order still references fails the foreign key
mid-deploy. Retire a lookup row with a flag, not a delete.

The `WHEN MATCHED AND (...)` guard means unchanged rows are not rewritten — which
keeps the row count in the log meaningful and avoids pointless writes.

## Splitting scripts up

Keep one file per logical concern and include them with `:r`:

```sql
:r ./ReferenceData/OrderStatus.sql
:r ./ReferenceData/PaymentTerms.sql
```

`:r` is resolved at **build** time — the content is inlined into the DACPAC, so
the package stays self-contained and the referenced files never ship separately.

Exclude them from the model, or the build fails (they contain DML, which is not
valid in a database model):

```xml
<ItemGroup>
  <Build Remove="Scripts/**/*.sql" />
  <None  Include="Scripts/ReferenceData/**/*.sql" />
</ItemGroup>
```

## Environment-specific behaviour with SQLCMD variables

Declare in the `.sqlproj`:

```xml
<ItemGroup>
  <SqlCmdVariable Include="EnvName">
    <DefaultValue>dev</DefaultValue>
    <Value>$(SqlCmdVar__EnvName)</Value>
  </SqlCmdVariable>
</ItemGroup>
```

Set per environment in the publish profile, and use in a script:

```sql
IF N'$(EnvName)' IN (N'dev', N'test')
BEGIN
    :r ./ReferenceData/DevSampleData.sql
END;
```

### The `GO` trap

**`:r` is a textual include, and `GO` is a batch separator.** If an included file
contains `GO`, it splits the batch and *breaks out of the enclosing `IF` block* —
so the "dev only" sample data would run in production. The generated script still
looks plausible, which is what makes this dangerous.

Rules:

- A file included **inside** an `IF ... BEGIN ... END` must contain **no `GO`**.
- Say so in a comment at the top of that file, because the constraint is
  invisible to whoever edits it next.
- Verify by unzipping the DACPAC and reading `postdeploy.sql`:

  ```bash
  unzip -o bin/Release/Contoso.Sales.Database.dacpac -d /tmp/dac
  less /tmp/dac/postdeploy.sql
  ```

  The gate is real only if the seed statements sit inside the `IF` block.

For the same reason, `IF ... BEGIN EXEC sp_executesql N' :r ./File.sql ' END`
does **not** work — the include is inlined into a string literal at build time
and the file's own quotes break it.

## Environment principals

Application identities cannot be in the model: the principal differs per
environment, and `CREATE USER ... FROM EXTERNAL PROVIDER` is not something DacFx
can diff. Create them in post-deploy:

```sql
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE [name] = N'$(AppUserName)')
BEGIN
    BEGIN TRY
        EXEC sp_executesql N'CREATE USER [$(AppUserName)] FROM EXTERNAL PROVIDER;';
    END TRY
    BEGIN CATCH
        PRINT '  WARNING: could not create [$(AppUserName)]: ' + ERROR_MESSAGE();
    END CATCH
END;
```

The `TRY/CATCH` is not laziness. This statement needs the SQL server's managed
identity to hold the Entra **Directory Readers** role, and a schema deployment
should not be blocked by a missing directory permission. It warns, skips, and
self-heals on the next publish once the role is granted.

Because these users are not in the model, the publish profiles must set
`DropObjectsNotInSource=False` and `DropPermissionsNotInSource=False` — otherwise
the next deployment removes them. See [07](07-publish-profiles.md).

Role **membership** is applied separately from creation, so it is repaired on
every publish even if the user already existed (created by hand during an
incident, say).

## One-off data fixes

A correction to bad data is **not** part of every future deployment. It does not
belong in post-deploy.

Run it as a reviewed ad-hoc script, and record it:

```
ops/2026-08-17-fix-duplicate-customer-numbers.sql
```

Committed for the audit trail, executed deliberately, never wired into the
pipeline. If the fix must accompany a schema change, put it in pre-deploy with a
guard that makes it a no-op afterwards — then delete it once it has run
everywhere.

**Prune both scripts on a schedule.** A pre-deploy script that has accumulated
three years of guarded one-offs is slow and nobody dares touch it. Once a block
has run in every environment, delete it. The guard makes it a no-op; the code is
still a liability.

## Safety guards in pre-deploy

The cheapest real safety win in this repo — refusing to deploy to a target that
disagrees with the environment the pipeline thinks it is deploying to:

```sql
DECLARE @db SYSNAME = DB_NAME();
DECLARE @claimed NVARCHAR(50) = N'$(EnvName)';
DECLARE @actual NVARCHAR(50) = NULL;

IF      @db LIKE N'%[-_]dev'  SET @actual = N'dev';
ELSE IF @db LIKE N'%[-_]test' SET @actual = N'test';
ELSE IF @db LIKE N'%[-_]prod' SET @actual = N'prod';

IF @actual IS NOT NULL AND @actual <> @claimed
    THROW 51000, 'Refusing to deploy: EnvName does not match the target database.', 1;
```

This catches the classic manual-deployment error — the right script against the
wrong connection — at the one moment it can still be stopped.

---

Next: [07 — Publish profiles](07-publish-profiles.md)
