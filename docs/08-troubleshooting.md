# 8. Drift and troubleshooting

## Drift detection

Drift is any difference between what source control says a database should be
and what it actually is. For a team coming off manual deployment it is not an
edge case — it is the starting condition.

`pipelines/drift-check.yml` builds the DACPAC from `main` and runs a **read-only**
deploy report against each environment. Any pending operation is a finding:

```bash
python3 scripts/analyze-deploy-report.py artifacts/prod/deploy-report.xml \
    --title "Drift: prod" --fail-on-change
```

A clean environment reports:

```
**No changes.** The target database already matches the model.
```

**Turn this on first**, before any automated deployment, with `failOnDrift:
false`. It is read-only and cannot break anything, and it produces the honest
measurement that makes the case for everything else.

### Reading the findings

A finding is not automatically a mistake:

| Finding | Usual cause | Action |
|---|---|---|
| Index you did not add | DBA added it for performance | Add it to the project |
| Column you did not add | Emergency fix not back-ported | Back-port it |
| Procedure differs | Hand-edited in production | Diff carefully, then reconcile |
| Objects the project never had | Out of scope | Exclude deliberately, write down why |
| Everything differs | Wrong DSP or collation | Fix the project settings |

The correct response is almost always **make the project match reality**, then
decide separately whether reality should change. Do not let a deployment quietly
delete somebody's emergency fix.

### Why not `/Action:DriftReport`?

SqlPackage has a native `DriftReport`, but it only works against a database
registered as a data-tier application (`RegisterDataTierApplication=True`), and it
compares to the *registered snapshot* rather than to your current source. The
deploy-report approach compares against `main`, which is the question you
actually want answered, and needs no registration.

---

## Errors you will actually hit

### `You must install or update .NET to run this application`

Running `sqlpackage` fails with something like:

```
Framework: 'Microsoft.NETCore.App', version '10.0.8' (arm64)
The following frameworks were found:
  8.0.x at [...]
```

**Cause.** The `microsoft.sqlpackage` package ships **both** `net8.0` and
`net10.0` assets, and `dotnet tool restore` picks the one matching the SDK in
use. Restore with a .NET 10 SDK and the tool wants a .NET 10 runtime — which may
not be installed, or may be an older patch than required.

**Fix.** Pin the SDK. `global.json` in this repo pins 8.0 (with
`rollForward: latestMajor` so a newer-SDK machine can still build), and the
pipeline installs 8.0 explicitly via `UseDotNet@2`. If you hit this locally,
either install the matching runtime or pin your SDK to match the asset.

### `SQL71501: unresolved reference to object [OtherDb].[dbo].[Thing]`

The model cannot see another database. Add a database reference, or a schema-only
stub project. See [02-getting-started.md](02-getting-started.md).

### `SQL71561` on a cross-database reference with a variable

The referenced database is a SQLCMD variable but no value was supplied. Add the
variable to the `.sqlproj` and set it in each publish profile.

### `Rows were detected. The schema update is terminating because data loss might occur`

`BlockOnPossibleDataLoss` did its job. Do **not** reach for the override — go to
[05-safe-schema-changes.md](05-safe-schema-changes.md) and work out which case it
is. Nine times out of ten it is an undeclared rename.

### `Login failed for user '<token-identified principal>'`

The deployment identity has no user in the target database.

```sql
CREATE USER [vm-contoso-agent] FROM EXTERNAL PROVIDER;
ALTER ROLE db_owner ADD MEMBER [vm-contoso-agent];
```

### `Principal '<name>' could not be found or this principal type is not supported`

`CREATE USER ... FROM EXTERNAL PROVIDER` requires the **SQL logical server's**
managed identity to hold the Entra **Directory Readers** role. See
[04-pipeline-design.md](04-pipeline-design.md). The post-deploy script warns and
skips rather than failing the deployment; it self-heals once the role is granted.

### Deployment hangs, then times out

Something is blocking. Look for a long-running transaction or an open SSMS
window holding a lock:

```sql
SELECT session_id, blocking_session_id, wait_type, wait_time, last_wait_type
FROM sys.dm_exec_requests WHERE blocking_session_id <> 0;
```

DacFx often needs a schema-modification lock. A single idle SSMS session with an
open transaction will stall the whole release.

### Deployment succeeded but the application broke

Almost always permissions. The schema deployed; the application's user has no
`EXECUTE` on the new procedure.

Grant to **roles** in the model (`Security/Roles.sql`), and make the application
user a member in post-deploy. Then permissions deploy with the schema instead of
being remembered.

A post-deploy smoke check that connects as the application identity and executes
one representative procedure catches this class of failure before users do.

### `SQL71610` — temporal table with computed columns

DacFx rejects system-versioned temporal tables that have computed columns.
Declare the history table **explicitly** in the same file, with the computed
columns materialised as plain columns — this is the standard workaround and
matches how SQL Server snapshots computed values into history.

### The build passes locally and fails in CI

Usually one of:

- Different SDK — pinned by `global.json`, so check the agent honours it.
- **Case-sensitive file paths.** A Linux agent cares that `:r ./ReferenceData/x.sql`
  matches the real casing; macOS and Windows do not.
- Stale `obj/` or `bin/` locally masking a missing file that was never committed.
  Test with `git clean -xdf` before blaming the agent.

### `:r` include did not do what I expected

Unzip the DACPAC and read the generated scripts. This is the fastest way to
settle any question about pre/post-deploy behaviour:

```bash
unzip -o bin/Release/Contoso.Sales.Database.dacpac -d /tmp/dac
less /tmp/dac/postdeploy.sql
```

Check especially that environment-gated content is **inside** its `IF` block — a
`GO` in an included file breaks out of it. See
[06-reference-data-and-scripts.md](06-reference-data-and-scripts.md).

---

## Useful commands

```bash
# What would this do? (read-only)
dotnet sqlpackage /Action:DeployReport /SourceFile:x.dacpac \
    /TargetConnectionString:"..." /OutputPath:report.xml

# The exact T-SQL, without running it
dotnet sqlpackage /Action:Script /SourceFile:x.dacpac \
    /TargetConnectionString:"..." /OutputPath:deploy.sql

# Compare two builds offline, no database needed
dotnet sqlpackage /Action:DeployReport /SourceFile:new.dacpac \
    /TargetFile:old.dacpac /OutputPath:report.xml

# Snapshot a database as a DACPAC
dotnet sqlpackage /Action:Extract /SourceConnectionString:"..." \
    /TargetFile:snapshot.dacpac

# Inspect a DACPAC
unzip -l x.dacpac        # model.xml, predeploy.sql, postdeploy.sql, refactor.xml
```

The offline dacpac-to-dacpac comparison is worth knowing: it answers "what
changed between these two releases?" with no database and no credentials.

---

Next: [09 — Adoption plan](09-adoption-plan.md)
