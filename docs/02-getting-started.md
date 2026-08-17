# 2. Getting started — baselining an existing database

You already have the schema. It is in production. **Do not retype it.** Extract
it, prove the extract is faithful, commit it, and treat that commit as the line
before which history is unknown and after which every change is reviewed.

## Prerequisites

```bash
dotnet --version          # 8.0 or later
dotnet tool restore       # installs the pinned SqlPackage from .config/dotnet-tools.json
```

That is the entire toolchain. No SSDT, no Visual Studio, no Windows. An editor
with T-SQL support helps — VS Code with the **SQL Database Projects** extension
gives you build, schema compare and publish from the editor.

Everything below also works with `sqlpackage` installed as a global tool; this
repo pins it locally so every machine and agent runs the identical version.

## Step 1 — Extract

Extract from **production**, not dev. Dev is the environment most likely to have
drifted, and your baseline needs to match the thing you must not break.

```bash
./scripts/baseline-existing-database.sh \
    --server sql-contoso-prod.database.windows.net \
    --database sqldb-contoso-sales-prod \
    --out src/Contoso.Sales.Database \
    --name Contoso.Sales.Database \
    --auth interactive
```

The important flag is `/p:ExtractTarget=SchemaObjectType`, which writes **one
file per object**, foldered by schema and type. The alternative — a single
`.dacpac` or one enormous `.sql` — is useless in a pull request.

You need at least `VIEW DEFINITION` on everything you are extracting;
`db_owner` is simplest for a one-off.

## Step 2 — Get it building

An extracted legacy database usually does not compile first time. Every error is
a real finding — the compiler is checking things nobody has checked before.

**Unresolved reference to another database** (`SQL71501`) — something does
`SELECT ... FROM OtherDb.dbo.Thing`. Options, best first:

1. Add the other database as a **database reference**. Build it as its own
   project, then:
   ```xml
   <ItemGroup>
     <ArtifactReference Include="../Contoso.Reference.Database/bin/Release/Contoso.Reference.Database.dacpac">
       <DatabaseSqlCmdVariable>ReferenceDb</DatabaseSqlCmdVariable>
     </ArtifactReference>
   </ItemGroup>
   ```
2. If you do not own it, extract a **stub** — schema only — and reference that.
3. Last resort, suppress the warning on that file and write down why.

**Reference to something that does not exist** — a procedure selecting a dropped
column. This is a latent bug that has been in production for years. Fix it or
delete the object; do not suppress it.

**Unsupported feature for the DSP** — check `<DSP>` matches the real target.
Azure SQL Database is `SqlAzureV12DatabaseSchemaProvider`; SQL Server 2022 is
`Sql160DatabaseSchemaProvider`.

Start with warnings tolerated, then tighten:

```xml
<TreatTSqlWarningsAsErrors>false</TreatTSqlWarningsAsErrors>
```

Get it green, drive the warning count to zero, then set this to `true` so it can
never regress.

## Step 3 — Prove the baseline is faithful

**Do not skip this.** The extract is a hypothesis: "this project describes
production." Test it before trusting it.

```bash
./scripts/build.sh

./scripts/sql-deploy.sh --action report --env prod \
    --server sql-contoso-prod.database.windows.net \
    --database sqldb-contoso-sales-prod \
    --auth interactive

python3 scripts/analyze-deploy-report.py artifacts/prod/deploy-report.xml
```

This is **read-only**. You want exactly this:

```
## Deployment plan
**No changes.** The target database already matches the model.
```

Anything else is a difference between your project and production. Fix the
*project* until the report is empty — you are not trying to change production,
you are trying to describe it.

Common causes of a non-empty report at this stage:

| Report says | Usually means |
|---|---|
| `Alter` on many tables | Wrong `<ModelCollation>`, or wrong DSP |
| `Create` for users/logins | Excluded object types not set — see [07](07-publish-profiles.md) |
| `Alter` on every procedure | Whitespace/line-ending noise; harmless but fix `.gitattributes` |
| `Drop` of real objects | The extract missed them — check permissions on the extract account |

Repeat for test and dev. **Those reports will not be empty**, and that is your
first honest measurement of drift. Keep it — it is the most persuasive artifact
you will have when explaining why this work matters.

## Step 4 — Commit the baseline

```bash
git add src/Contoso.Sales.Database
git commit -m "Baseline sqldb-contoso-sales-prod as at 2026-08-17"
```

Commit the baseline **on its own**, with no behavioural change mixed in. It is
the reference point for every future diff.

## Step 5 — Turn on drift detection, and nothing else yet

Register `pipelines/drift-check.yml` as a scheduled pipeline with
`failOnDrift: false`. It is read-only; it cannot break anything.

Leave it running for **two weeks before automating any deployment**. You get:

- a daily measurement of how far apart your environments really are
- a list of everything changed outside the process, while the process is still
  manual
- evidence for the adoption conversation

Only then wire up `azure-pipelines.yml`. See
[09-adoption-plan.md](09-adoption-plan.md).

## Starting fresh instead

If this is a new database, skip all of the above:

```bash
mkdir -p src/My.Database && cd src/My.Database
cat > My.Database.sqlproj <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<Project Sdk="Microsoft.Build.Sql/2.2.0">
  <PropertyGroup>
    <Name>My.Database</Name>
    <DSP>Microsoft.Data.Tools.Schema.Sql.SqlAzureV12DatabaseSchemaProvider</DSP>
    <ModelCollation>1033, CI</ModelCollation>
  </PropertyGroup>
</Project>
EOF
dotnet build
```

Add `.sql` files anywhere beneath the project; the SDK globs `**/*.sql`
automatically. There is no project file to edit when you add a table — which is
also why you will never get a merge conflict in it.

---

Next: [03 — Developer workflow](03-developer-workflow.md)
