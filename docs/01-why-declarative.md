# 1. Why declarative, and what actually changes

## The problem with the current process

Manual database development is not careless. It is usually careful people
compensating, by hand, for the absence of a mechanism. The failure modes are
structural, not personal:

- **Nobody can say what is in an environment.** The only authority on the shape
  of production is production. Test and prod diverge quietly, and the divergence
  is discovered during a release.
- **The script is written against an assumption.** A deployment script is
  authored against the environment the author last looked at. If prod differs —
  a hotfix, an index a DBA added at 2am, a column added for a report — the script
  meets a database it was not written for.
- **Review is shallow by construction.** A reviewer reading `ALTER TABLE ...` can
  check the syntax and the intent. They cannot check the *effect*, because the
  effect depends on the current state of a database that is not in front of them.
- **There is no history.** "When did this column change, and why?" has no answer
  outside somebody's memory or a ticket that describes intent rather than change.
- **Rollback is a story.** It is rarely tested, and it is written by the same
  person, under the same assumptions, at the same time.

None of these are fixed by being more careful. They are fixed by moving the
source of truth out of the database and into version control.

## The declarative model

You maintain a **description of the desired end state**: one file per object,
each containing a `CREATE` statement for that object as it should be.

```
Tables/sales.Customer.sql          CREATE TABLE [sales].[Customer] (...)
Views/sales.vw_OrderSummary.sql    CREATE VIEW  [sales].[vw_OrderSummary] ...
```

You never write `ALTER`. To add a column, you edit the `CREATE TABLE` to include
it. The diff in the pull request is the change:

```diff
     [CreditLimit]    DECIMAL(19, 4) NOT NULL CONSTRAINT [DF_Customer_CreditLimit] DEFAULT (0),
+    [Segment]        VARCHAR(20)    NULL,
     [IsActive]       BIT            NOT NULL CONSTRAINT [DF_Customer_IsActive] DEFAULT (1),
```

At build time these files compile into a **DACPAC** — a validated model of the
whole database. Compiling is a real compile: every reference is resolved, so a
procedure that selects a misspelled column fails the build rather than
production.

At deploy time `SqlPackage` connects to the target, reads its actual current
schema, compares it to the model, and generates the exact script needed for
*that* database. The script is derived from reality, not from an assumption.

## What this gives you that a script cannot

**A deployment plan, before deploying.** `SqlPackage /Action:DeployReport` is
read-only and answers "what would you do to this database?" This runs on every
pull request in this repo. The reviewer sees the operations their change causes
against a real database.

**Correct ordering, for free.** Drop and recreate a table type and every
dependent procedure must be dropped and recreated in the right order. The tool
derives this from the model. Humans get it wrong, especially under pressure.

**Environments that converge.** Publishing the same DACPAC to dev, test and prod
drives all three toward the same state. Drift becomes visible and correctable
instead of accumulating.

**A real history.** `git log Tables/sales.Customer.sql` is the history of that
table, with author, date, reviewer and linked work item.

## The honest trade-offs

This is not free, and the objections below are the real ones.

**Some changes cannot be expressed as an end state.** "Split `FullName` into
`FirstName` and `LastName`, moving the data" is a data transformation. The
declarative model handles the schema; you write the data movement yourself in a
pre/post-deploy script or a separate migration. See
[06-reference-data-and-scripts.md](06-reference-data-and-scripts.md).

**The tool cannot read intent.** A renamed column looks exactly like "drop one
column, add another" unless you record that it was a rename. That single gap is
responsible for most of the horror stories about DACPAC deployments — and it is
solvable ([05](05-safe-schema-changes.md)).

**Generated scripts can be inefficient on large tables.** DacFx sometimes
rebuilds a table where a targeted `ALTER` would do. On a billion-row table that
is the difference between a second and an outage. You review the generated
script for large tables; for the worst cases you write the migration by hand and
make the model catch up.

**Baselining a legacy database is real work.** The extract usually does not
compile first time, because it surfaces problems that were already there. That
is a benefit disguised as a cost, but it is still a cost, and it lands before any
value does.

## "Why not migrations?" (Flyway, Liquibase, DbUp, EF)

Migration tools take the opposite approach: an ordered list of scripts, each
applied once and recorded in a tracking table.

| | Declarative (DACPAC) | Migrations |
|---|---|---|
| Source of truth | Desired end state | Ordered history of changes |
| Review shows | The object as it will be | The change that was written |
| Handles drift | Detects and corrects it | Breaks, or silently skips |
| Data transformations | Awkward; needs custom scripts | Natural |
| Ordering/dependencies | Computed by the tool | Author's responsibility |
| Preview against real target | Built in | Usually not |

Neither is universally correct. Declarative is the stronger fit here because:

- **Drift is the main problem to solve.** A migration runner assumes it is the
  only thing that has ever changed the database. That assumption is false in an
  environment coming off manual deployment — and when it is false, migrations
  fail confusingly or record success while doing nothing.
- **Programmable objects dominate.** Procedures, views and functions are
  naturally described by their current definition. In a migration world every
  procedure edit is another `ALTER PROCEDURE` file and the current definition is
  reconstructed by replaying history.
- **The team is already on Azure SQL and Microsoft tooling**, where DacFx is
  first-class and free.

Note that the two are not mutually exclusive: the declarative model owns schema,
and pre/post-deploy scripts cover the data transformations migrations are good
at. That is the arrangement this repo uses.

## What changes for the team

| Today | After |
|---|---|
| Change the database in SSMS, then write a script | Change the file, commit, open a PR |
| Review a script | Review a diff **and** a generated plan against a real DB |
| Deploy by running a script while watching | Merge; the pipeline deploys, approvals gate test and prod |
| "What is in prod?" — connect and look | `git log` on `main` |
| Drift found during a release | Drift found by the nightly check |
| Rollback = a script somebody wrote | Roll forward from a known-good commit |

The hardest part is not the tooling. It is the rule that **the database is
changed by merging a pull request, and by nothing else.** Every exception
re-creates drift. [09-adoption-plan.md](09-adoption-plan.md) covers how to get
there without stopping delivery.

---

Next: [02 — Getting started](02-getting-started.md)
