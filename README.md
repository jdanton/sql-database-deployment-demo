# Database CI/CD for Azure SQL — SDK-style SQL projects + SqlPackage

A working reference implementation and a set of guidance documents for moving a
team from **manual database development** to **reviewed, repeatable, automated
database deployment** on Azure SQL Database, using Azure DevOps.

Everything here builds and runs. The demo project compiles to a DACPAC, the
pipelines are valid Azure DevOps YAML, and the safety gate has been verified
against real DacFx output.

---

## The one-paragraph version

You stop writing deployment scripts. You describe what the database *should look
like* — one file per table, view and procedure, in Git — and a tool works out
the script needed to get any given database from where it is to that state. The
tool is `SqlPackage`; the description compiles into a single file called a
**DACPAC**. Because the tool computes the change, it can also *tell you what the
change would be before you run it*, which is what turns a database release from
an act of faith into something a reviewer can approve.

---

## Why this matters more than the tooling

The most common objection is "we already have a process — a DBA reviews the
script." The difference is not automation. It is **what a reviewer is looking
at**.

Reviewing a hand-written script tells you what the author *intended* to do to
the database they *believed* they were targeting. Reviewing a generated deploy
report tells you what *will* happen to the database as it *actually is right
now*. Those differ exactly when it matters most — when an environment has
drifted, which is precisely the situation manual processes create.

Here is that difference, measured from this repo. A developer renames the column
`sales.Customer.Name` to `CustomerName`. Same source change, both times:

| | Operations | Data-loss alerts | What it does to the table |
|---|---|---|---|
| Rename **declared** (refactorlog) | 3 | 0 | `sp_rename` — metadata only |
| Rename **not declared** | 11 | 3 | Full table rebuild; drops the old column and its data |

Nobody writes "drop the customer names" in a pull request. The second row is
what a rename *silently becomes* when the tool is not told it was a rename. The
pipeline in this repo catches it and fails the build before it reaches an
environment. See [05-safe-schema-changes.md](docs/05-safe-schema-changes.md).

---

## Where to start

**Read in order** if you are new to this:

| Doc | What it covers |
|---|---|
| [01 — Why declarative](docs/01-why-declarative.md) | The model, and how it differs from migration scripts. Read this first. |
| [02 — Getting started](docs/02-getting-started.md) | Baselining your *existing* production database into a project. Day one. |
| [03 — Developer workflow](docs/03-developer-workflow.md) | What a schema change looks like day to day. |
| [04 — Pipeline design](docs/04-pipeline-design.md) | Azure DevOps setup: agents, identity, environments, approvals. |
| [05 — Safe schema changes](docs/05-safe-schema-changes.md) | The hard part. Data loss, renames, `NOT NULL`, big tables. |
| [06 — Reference data & scripts](docs/06-reference-data-and-scripts.md) | Pre/post-deploy scripts, seed data, one-off fixes. |
| [07 — Publish profiles](docs/07-publish-profiles.md) | Every setting that decides what a deployment may do. |
| [08 — Troubleshooting](docs/08-troubleshooting.md) | Errors you will hit, including ones we hit building this. |
| [09 — Adoption plan](docs/09-adoption-plan.md) | A staged rollout that does not require a big bang. |

---

## What is in the box

```
src/Contoso.Sales.Database/     the demo SQL project (builds to a DACPAC)
  Tables/  Views/  Types/       one object per file
  Programmability/              procedures and functions
  Security/                     schemas and roles
  Scripts/                      pre/post-deploy, reference data
  publish/                      dev/test/prod deployment policy

pipelines/
  azure-pipelines.yml           build once -> dev -> test -> prod
  drift-check.yml               scheduled read-only drift detection
  templates/                    build and deploy stage templates

scripts/
  build.sh                      build the DACPAC
  sql-deploy.sh                 the single SqlPackage entry point (report/publish)
  analyze-deploy-report.py      renders + gates the deployment plan
  baseline-existing-database.sh day-one extract of an existing database

global.json                     pins the .NET SDK
.config/dotnet-tools.json       pins SqlPackage 170.4.83
```

## Try it locally

```bash
./scripts/build.sh
# -> src/Contoso.Sales.Database/bin/Release/Contoso.Sales.Database.dacpac
```

That is the whole build. No Visual Studio, no SSDT, no Windows.

Against a real dev database — read-only, changes nothing:

```bash
./scripts/sql-deploy.sh --action report --env dev \
    --server sql-contoso-dev.database.windows.net \
    --database sqldb-contoso-sales-dev \
    --auth interactive

python3 scripts/analyze-deploy-report.py artifacts/dev/deploy-report.xml
```

Then read `artifacts/dev/deploy-script.sql` — the exact T-SQL that would run.

## Versions

Pinned deliberately; see [08-troubleshooting.md](docs/08-troubleshooting.md) for
why the SDK version matters more than it looks.

| Component | Version |
|---|---|
| `Microsoft.Build.Sql` | 2.2.0 |
| `microsoft.sqlpackage` | 170.4.83 |
| .NET SDK | 8.0 (LTS) |
| Target | Azure SQL Database (`SqlAzureV12`) |

## Adapting this to a real database

1. Rename `Contoso.Sales.Database` throughout (project file, pipelines, scripts).
2. Replace the demo objects with your baseline — see
   [02-getting-started.md](docs/02-getting-started.md); do **not** retype your
   schema by hand.
3. Set the server/database names in `pipelines/azure-pipelines.yml`.
4. Create the three Azure DevOps Environments and add approvers.
5. Turn on `drift-check.yml` **first**, in report-only mode, and leave it running
   for a couple of weeks before you automate any deployment.
