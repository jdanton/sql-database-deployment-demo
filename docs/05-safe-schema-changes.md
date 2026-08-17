# 5. Safe schema changes

The most important document here. Declarative deployment makes routine changes
trivial and makes a small set of changes *dangerous in a specific, predictable
way*. Knowing which is which is the whole skill.

## Always safe on a populated table

Additive, and nothing existing depends on them:

- Adding a **nullable** column
- Adding a column with a `DEFAULT` **and** `NOT NULL` (SQL Server writes metadata
  only for most types — near-instant even on large tables)
- Adding a new table, view, procedure, function
- Adding a nonclustered index (use `ONLINE = ON` on large tables — see below)
- Widening a type: `VARCHAR(50)` → `VARCHAR(100)`, `INT` → `BIGINT`
- Making a `NOT NULL` column nullable

## Always dangerous

These destroy data or take the table offline. `BlockOnPossibleDataLoss=True`
stops the first group; the second group deploys silently and hurts at scale.

| Change | What actually happens |
|---|---|
| Drop a column | Data gone. Blocked. |
| Narrow a type (`VARCHAR(200)`→`(50)`) | Truncation or failure. Blocked. |
| Change type incompatibly (`VARCHAR`→`INT`) | Blocked. |
| `NULL` → `NOT NULL` with existing NULLs | Deploy fails mid-flight. |
| **Undeclared rename** | Drop + add. Data gone. Blocked — see below. |
| Change a `PERSISTED` computed column | Column dropped and recreated. |
| Change the clustered index / PK | Full table rebuild; every nonclustered index rebuilt too. |
| Add a `NOT NULL` column, no default | Fails on a populated table. |

## The rename trap

This is the single most important thing in this document.

A rename is indistinguishable from "drop one column, add another" unless you
record that it was a rename. **Measured from this repo** — renaming
`sales.Customer.Name` to `CustomerName`, identical source change both times:

| | Operations | Data-loss alerts | Effect |
|---|---|---|---|
| Rename **declared** | 3 | 0 | `sp_rename` — metadata only |
| Rename **not declared** | 11 | 3 | `TableRebuild`, drops the column and its data |

Without the declaration the generated script contains:

```sql
ALTER TABLE [sales].[Customer] DROP COLUMN [Name];   -- data gone
ALTER TABLE [sales].[Customer] ADD [CustomerName] NVARCHAR(200) NOT NULL;
```

With it:

```sql
EXECUTE sp_rename @objname = N'[sales].[Customer].[Name]',
                  @newname = N'CustomerName', @objtype = N'COLUMN';
```

### How to declare a rename

The record lives in a **`.refactorlog`** file. SSDT and the VS Code SQL Database
Projects extension write it for you when you use their rename refactoring. If
you edit files by hand you must write it by hand.

**The SDK does not pick it up automatically.** Unlike `.sql` files, a
`.refactorlog` is not globbed — you must declare it in the `.sqlproj`:

```xml
<ItemGroup>
  <RefactorLog Include="Contoso.Sales.Database.refactorlog" />
</ItemGroup>
```

A column rename entry:

```xml
<?xml version="1.0" encoding="utf-8"?>
<Operations Version="1.0" xmlns="http://schemas.microsoft.com/sqlserver/dac/Serialization/2012/02">
  <Operation Name="Rename Refactor" Key="8f1e0c2a-5d3b-4a71-9f2e-6c8b1d4a7e30"
             ChangeDateTime="2026-08-17T12:00:00.0000000Z">
    <Property Name="ElementName"       Value="[sales].[Customer].[Name]" />
    <Property Name="ElementType"       Value="SqlSimpleColumn" />
    <Property Name="ParentElementName" Value="[sales].[Customer]" />
    <Property Name="ParentElementType" Value="SqlTable" />
    <Property Name="NewName"           Value="[CustomerName]" />
  </Operation>
</Operations>
```

`Key` must be a GUID unique to the operation. Deployment records applied
operations in `dbo.__RefactorLog` on the target, so each runs once per database.

Rules:

- **Never edit or delete an existing entry.** Append only. Editing one that has
  already run on some environments makes those environments diverge permanently.
- `Key` is the identity. A duplicate key means the second rename never runs.
- Verify with a deploy report before merging: you want `Rename`, not `Drop`.

**If in doubt, don't rename.** A column with a slightly wrong name is a cosmetic
problem. Confirm the plan says `Rename` before you merge.

## Expand / contract

The pattern for any change that cannot be made in one safe step. Three releases,
each independently deployable and independently revertible.

Example: `sales.Customer.Email` must become `NOT NULL`.

**Release 1 — expand.** Add the new shape, still optional. Backfill.

```sql
-- Scripts/PreDeployment.sql, guarded so it becomes a no-op once done
IF EXISTS (SELECT 1 FROM sys.columns
           WHERE object_id = OBJECT_ID(N'[sales].[Customer]')
             AND name = N'Email' AND is_nullable = 1)
BEGIN
    UPDATE [sales].[Customer]
    SET [Email] = LOWER([CustomerNumber]) + N'@placeholder.invalid'
    WHERE [Email] IS NULL;
END;
```

Deploy. Verify no NULLs remain. Applications keep working.

**Release 2 — migrate.** Applications updated to always supply the value. Deploy
and let it soak.

**Release 3 — contract.** Now tighten the schema:

```diff
-    [Email]  NVARCHAR(256)  NULL,
+    [Email]  NVARCHAR(256)  NOT NULL,
```

The backfill guarantees this succeeds. Once deployed everywhere, delete the
pre-deploy block.

The same three steps cover splitting a column, changing a type incompatibly, and
moving data between tables: **add new → dual-write and backfill → remove old.**
Slower than one release. It is also the only version that can be stopped halfway
without an outage.

## Large tables

The deploy report tells you *what* will happen, not *how long*. On a large table,
read the generated script.

**`TableRebuild`** — the whole table is copied into a new one. Duration scales
with size; the table is locked throughout. Triggered by clustered index changes,
some column type changes, adding a column in a specific position without
`IgnoreColumnOrder=True` (this repo sets it `True`).

**Index creation.** Offline by default. On Azure SQL (all current service tiers
support online index operations):

```sql
CREATE NONCLUSTERED INDEX [IX_SalesOrder_OrderDate]
    ON [sales].[SalesOrder] ([OrderDate] DESC)
    WITH (ONLINE = ON, RESUMABLE = ON);
```

`RESUMABLE = ON` lets you pause a long build and resume it rather than starting
over.

**Constraint validation.** Adding a `CHECK` or `FOREIGN KEY` scans the whole
table to validate. For a very large table, add it `WITH NOCHECK` by hand, clean
the data, then validate out-of-hours — accepting that an unvalidated constraint
is not trusted by the optimiser.

**When generated SQL is not good enough:** write the migration by hand as a
pre-deploy script that performs the change efficiently and idempotently, then
update the model to match. The next deploy report shows no changes — the model
and the database already agree. Use this sparingly; it is the escape hatch, not
the pattern.

## When the gate fires

The build failed with data-loss warnings. Work through this in order:

**1. Is it a rename?** Almost always, if you renamed something. Add the
refactorlog entry and rebuild.

**2. Is the loss intentional?** Dropping a genuinely dead column is fine — once
you have confirmed it is dead. Check application code, reports, Power BI models,
ETL. "No one uses it" is a hypothesis; verify it.

**3. Can it be expand/contract instead?** Usually yes, and usually should be.

**4. Is the target drifted?** If the plan wants to drop something you never had
in the project, the target has an object the project does not model. Add it to
the project rather than letting the deployment remove it.

Only when you have an answer:

- **dev/test:** re-run with `allowDataLossInDevTest: true`.
- **prod:** there is no flag. Do the expand/contract, or perform the destructive
  step as a reviewed, scheduled, backed-up operational task and update the model
  to match. That friction is intentional.

## Quick reference

| I want to... | Do this |
|---|---|
| Add a column | Nullable, or `NOT NULL` with a `DEFAULT` |
| Drop a column | Confirm it is unused; expand/contract; drop in a later release |
| Rename anything | Add a `.refactorlog` entry; verify the plan says `Rename` |
| Change a type (widening) | Just do it |
| Change a type (narrowing) | Expand/contract via a new column |
| Make a column `NOT NULL` | Backfill in pre-deploy, tighten in a later release |
| Add an index to a big table | `WITH (ONLINE = ON, RESUMABLE = ON)` |
| Change a primary key | Expect a full rebuild; plan a window |
| Add a `FK` to a big table | Consider `WITH NOCHECK`, then validate out-of-hours |
| Move data between tables | Pre/post-deploy script, idempotent and guarded |

---

Next: [06 — Reference data and scripts](06-reference-data-and-scripts.md)
