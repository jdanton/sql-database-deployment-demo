# 7. Publish profiles

A publish profile is **deployment policy as source-controlled configuration**.
Its value is that the settings deciding whether a deployment may destroy data
are reviewed in a pull request, rather than typed into a dialog at 11pm.

One per environment, in `src/Contoso.Sales.Database/publish/`.

## Same policy everywhere

`diff dev.publish.xml prod.publish.xml` should return only the target name and
the SQLCMD variables. If dev deploys under different rules than prod, the plan
you validated in dev is not the plan prod will run — which defeats the purpose
of a pipeline.

Production's extra protection comes from the **pipeline** — an approval and a
reviewed plan — not from different DacFx options.

## The settings that matter

### `BlockOnPossibleDataLoss` — `True`

The single most important line. Abort rather than run an operation DacFx
believes can destroy data.

Leave it `True` in dev too. Dev is where you *want* to discover that a change is
destructive, at the point it costs nothing. The escape hatch is an explicit
pipeline parameter for dev/test, refused for prod.

### `DropObjectsNotInSource` — `False`

Do not delete things that exist in the database but not in the project.

Non-negotiable for a team moving off manual deployment: those databases contain
years of objects nobody has modelled yet, and the first automated publish must
not drop them. Related:

```xml
<DropPermissionsNotInSource>False</DropPermissionsNotInSource>
<DropRoleMembersNotInSource>False</DropRoleMembersNotInSource>
<DropStatisticsNotInSource>False</DropStatisticsNotInSource>
```

`DropStatisticsNotInSource` defaults to `True` — auto-created and DBA-created
statistics are not in your project, and dropping them is a silent performance
regression. Turn it off.

Revisit `DropObjectsNotInSource` only once the drift check runs clean for a
sustained period, and understand what you are turning on: the project becomes
authoritative, and anything not in it is removed.

### `GenerateSmartDefaults` — `False`

When `True`, adding a `NOT NULL` column to a populated table silently invents a
default (`0`, `''`) so the deploy succeeds.

Keep it `False`. The failure is the feature: it forces the developer to decide
what existing rows should contain, in a reviewed change, instead of discovering
next quarter that ten million rows say zero.

### `IgnoreColumnOrder` — `True`

Column order is not a meaningful difference, but treating it as one causes a full
table rebuild when someone adds a column in the middle of a `CREATE TABLE`.

### `ScriptDatabaseOptions` — `False`

Do not emit `ALTER DATABASE` for collation, recovery model, compatibility level.
Those belong to the platform team's infrastructure code, and several cannot be
set this way on Azure SQL.

### `AllowIncompatiblePlatform` — `False`

Refuse to publish an Azure SQL DACPAC to a SQL Server target or vice versa.
Catches a wrong service connection before it does damage.

### `VerifyDeployment` — `True`

Re-check the model against the target after deploying.

### Excluding object types — mind the syntax

Users and logins are environment-specific Entra principals created by the
post-deploy script; the model must not manage them.

**The combined form does not work:**

```xml
<!-- WRONG - silently ignored -->
<ExcludeObjectTypes>Users;Logins;ServerRoleMembership;Credentials</ExcludeObjectTypes>
```

DacFx parses **one boolean per object type**. The combined element reads
plausibly in review and does nothing at deploy time:

```xml
<!-- CORRECT -->
<ExcludeUsers>True</ExcludeUsers>
<ExcludeLogins>True</ExcludeLogins>
<ExcludeServerRoleMembership>True</ExcludeServerRoleMembership>
<ExcludeCredentials>True</ExcludeCredentials>
```

Verified against DacFx 170.4.83 by round-tripping a profile through
`DacProfile.Save` — which emits exactly the second form.

### `CommandTimeout` — not in the profile at all

**The publish profile format does not carry `CommandTimeout`.** DacFx drops it on
save and ignores it on load, so a `<CommandTimeout>600</CommandTimeout>` element
looks correct and has no effect.

Pass it on the command line instead:

```bash
sqlpackage /Action:Publish ... /p:CommandTimeout=600
```

`scripts/sql-deploy.sh` takes `--command-timeout` and does this; the prod stage
passes `600`. This is a per-statement timeout, not a total deployment budget.

### `RegisterDataTierApplication` — `False`

Registering writes deployment metadata into the target, enabling
`sqlpackage /Action:DriftReport`. It also makes the database refuse some
out-of-band changes, which is disruptive for a team still stabilising.

This repo detects drift with a `DeployReport` instead — same signal, no
registration required. See [08](08-troubleshooting.md).

## Verifying a profile does what it says

Because unknown and unsupported elements are ignored silently, check rather than
assume. Generate a report against a real database and confirm the plan matches
the policy — e.g. with `DropObjectsNotInSource=False` no `Drop` operations should
appear for objects you never modelled.

```bash
./scripts/sql-deploy.sh --action report --env dev --server ... --database ...
python3 scripts/analyze-deploy-report.py artifacts/dev/deploy-report.xml
```

## Full reference

`sqlpackage /Action:Publish /?` lists every supported property, and the
[SqlPackage publish documentation](https://learn.microsoft.com/sql/tools/sqlpackage/sqlpackage-publish)
documents them. When a setting matters, verify it took effect rather than
trusting the element name.

---

Next: [08 — Troubleshooting](08-troubleshooting.md)
