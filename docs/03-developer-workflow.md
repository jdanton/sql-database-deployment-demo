# 3. The developer workflow

What a schema change looks like once this is running. The goal is that changing
a database feels exactly like changing application code.

## The loop

```
branch -> edit .sql files -> build -> (optional: publish to a personal DB)
       -> push -> PR: diff + generated deployment plan -> review -> merge
       -> pipeline: dev -> test (approval) -> prod (approval)
```

## Worked example: add a column

**1. Branch.**

```bash
git checkout -b feature/customer-segment
```

**2. Edit the object's file.** Not an `ALTER` script — the `CREATE TABLE` itself.

```diff
--- a/src/Contoso.Sales.Database/Tables/sales.Customer.sql
+++ b/src/Contoso.Sales.Database/Tables/sales.Customer.sql
     [CreditLimit]    DECIMAL(19, 4) NOT NULL CONSTRAINT [DF_Customer_CreditLimit] DEFAULT (0),
+    [Segment]        VARCHAR(20)    NULL,
     [IsActive]       BIT            NOT NULL CONSTRAINT [DF_Customer_IsActive]    DEFAULT (1),
```

Nullable, so it is safe on a populated table. If it needed to be `NOT NULL`,
read [05-safe-schema-changes.md](05-safe-schema-changes.md) first.

**3. Build.** This is your fast feedback loop — it catches every unresolved
reference in the database, not just in the file you touched.

```bash
./scripts/build.sh
```

If a view or procedure selects `Customer.*` and something no longer resolves,
you find out here, in seconds.

**4. See the plan.** Against a real database, read-only:

```bash
./scripts/sql-deploy.sh --action report --env dev \
    --server sql-contoso-dev.database.windows.net \
    --database sqldb-contoso-sales-dev --auth interactive

python3 scripts/analyze-deploy-report.py artifacts/dev/deploy-report.xml
```

```
**1 operation(s):** Alter 1

### Alter (1)
- `[sales].[Customer]` — SqlTable
```

Read `artifacts/dev/deploy-script.sql` for the literal T-SQL. Get in the habit —
it is the difference between trusting the tool and understanding it.

**5. Push and open a pull request.** The pipeline builds the DACPAC and runs the
deploy report against dev **without applying anything**. The plan appears in the
build summary.

**6. Review.** See below.

**7. Merge.** The pipeline deploys dev, then test (approval), then prod
(approval). The same artifact throughout.

## Reviewing a database pull request

Two things to look at, and the second is the one that catches real problems.

**The diff** — is the change correct and complete?

- Naming and style consistent with neighbouring objects?
- New column: nullable, or does it have a `DEFAULT`? On a populated table
  `NOT NULL` without a default fails the deploy.
- New foreign key: is the referenced column indexed?
- Constraints named explicitly? Auto-generated names differ per environment and
  make future diffs unreadable.
- New table: primary key? Clustered index?
- Procedure change: does anything else depend on the old behaviour?

**The generated plan** — is the *effect* acceptable?

- Any data-loss warnings? The build fails on these; if one appears, the change
  needs the treatment in [05](05-safe-schema-changes.md).
- Any `TableRebuild` on a large table? That is a lock for the duration.
- Any `Drop` you did not expect? Especially indexes — dropping and recreating an
  index on a large table is a long operation.
- More operations than the diff implies? That usually means drift on the target,
  or an undeclared rename.

**Red flags.** `TableRebuild` on a table you did not edit. `Drop` of anything you
did not delete. An operation count in double figures for a one-line diff.

## Personal development databases

The fastest loop is a database per developer. On Azure SQL, a Basic or S0
database per developer costs little and removes the "who broke dev" problem
entirely.

```bash
./scripts/sql-deploy.sh --action publish --env dev \
    --server sql-contoso-dev.database.windows.net \
    --database sqldb-sales-jsmith --auth interactive
```

Because `EnvName` is `dev`, the post-deploy script loads the sample data
(`Scripts/ReferenceData/DevSampleData.sql`), so a fresh database is immediately
usable.

If a personal database gets into a state you do not want to reason about, drop
and republish. That it is disposable is the point.

## Rules that keep this working

**Never change a database outside the pipeline.** Every exception re-creates the
drift this exists to eliminate. When an emergency forces it, the fix is not
finished until it is back-ported to the project and merged — same day. The
nightly drift check will find it if you forget, which is the point.

**One logical change per pull request.** A PR that adds a column *and*
reorganises three procedures produces a plan nobody can review.

**Never edit a deployed object by hand to "fix" a failed deploy.** Fix the
project and redeploy. Hand-fixing makes the next deploy's plan wrong.

**Keep the build green.** A red build blocks everyone, because the DACPAC is a
single compiled model.

---

Next: [04 — Pipeline design](04-pipeline-design.md)
