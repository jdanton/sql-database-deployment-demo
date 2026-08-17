# 4. Pipeline design (Azure DevOps)

## Shape

```
                    ┌──────────┐
                    │  build   │   dotnet build -> DACPAC (once)
                    └────┬─────┘
                         │  artifact: dacpac + publish profiles
        ┌────────────────┼────────────────┐
        │                │                │
   pull request      merge to main
        │                │
  ┌─────▼──────┐   ┌─────▼─────┐   ┌──────────┐   ┌───────────┐
  │  validate  │   │    dev    │──▶│   test   │──▶│   prod    │
  │ report only│   │  auto     │   │ approval │   │ approval  │
  └────────────┘   └───────────┘   └──────────┘   └───────────┘
```

Two principles do most of the work.

**Build once.** The DACPAC is produced in `build` and every environment deploys
*that artifact*. If test and prod each rebuilt from source they could differ — a
NuGet resolution, an SDK patch, a rebased branch — and "it worked in test" would
guarantee nothing.

**Report before publish, always.** Every deployment generates a plan first,
gates on it, and only then applies. Pull-request validation is the same template
with `publish: false`.

## One-time setup

### 1. Environments and approvals

Create three Environments (**Pipelines → Environments**):

| Environment | Approvers |
|---|---|
| `sqldb-dev` | none |
| `sqldb-test` | QA lead / data lead |
| `sqldb-prod` | DBA + one other |

Approvals are configured **on the Environment, not in YAML**. This is
deliberate: a pull request can edit the pipeline file, but it cannot edit away
its own approval gate.

Add a **Business Hours** check on `sqldb-prod` if you want to prevent Friday
evening deployments structurally rather than by convention.

### 2. Agent pool

Azure SQL behind a Private Endpoint is **not reachable from a Microsoft-hosted
agent**. You need a self-hosted agent inside (or peered to) the VNet holding the
private endpoint.

```yaml
parameters:
- name: pool
  default:
    name: 'contoso-selfhosted-linux'
```

A small Linux VM is enough — these jobs are short and IO-bound. Install the
Azure Pipelines agent, `dotnet`, and `python3`.

If your database allows public network access, a Microsoft-hosted agent works:

```yaml
    default: { vmImage: 'ubuntu-latest' }
```

with `authMode: access-token`, plus a firewall rule for the agent's IP. Adding
and removing firewall rules per run is a documented pattern but a poor one — the
window is real and the cleanup step can be skipped on cancellation. Prefer the
self-hosted agent.

### 3. Deployment identity

Two supported modes, set by `authMode`.

**`managed-identity` (recommended).** The agent VM's own managed identity.
Nothing secret exists anywhere — no service principal secret, no connection
string, nothing to rotate or leak.

```
Server=tcp:<fqdn>,1433;Database=<db>;Authentication=Active Directory Managed Identity;Encrypt=Mandatory;
```

Grant it in each database:

```sql
CREATE USER [vm-contoso-agent] FROM EXTERNAL PROVIDER;
ALTER ROLE db_owner ADD MEMBER [vm-contoso-agent];
```

Or make it a member of the server's Entra admin group — which it needs anyway if
your post-deploy script creates users `FROM EXTERNAL PROVIDER`.

**`access-token`.** For agents with no managed identity. An `AzureCLI@2` task
authenticates a service connection (use **workload identity federation**, not a
secret), and the token is passed to SqlPackage.

Caveat, stated plainly: SqlPackage only accepts the token as a command-line
argument, so it is visible in the process list for the life of the call. On a
shared agent, prefer managed identity.

### 4. Directory Readers (only if you create Entra users)

`CREATE USER ... FROM EXTERNAL PROVIDER` requires the **SQL logical server's**
managed identity to hold the Entra **Directory Readers** role, so the server can
resolve Entra principals. Without it that statement fails.

The post-deploy script in this repo wraps it in `TRY/CATCH` and logs a warning
rather than failing the deployment — a schema release should not be blocked by a
missing directory permission. It self-heals on the next publish once granted.

```bash
az rest --method POST \
  --uri "https://graph.microsoft.com/v1.0/directoryRoles/roleTemplateId=88d8e3e3-8f55-4a1e-953a-9b9898b8876b/members/\$ref" \
  --body '{"@odata.id":"https://graph.microsoft.com/v1.0/directoryObjects/<server-identity-principal-id>"}'
```

### 5. Branch policy

On `main`: require a pull request, require the build to pass, require at least
one reviewer. Without this the gates are advisory.

## How the gate works

`scripts/analyze-deploy-report.py` parses the deploy report, renders it into the
build summary, and sets the exit code:

| Exit | Meaning |
|---|---|
| 0 | No gate violated |
| 2 | Data-loss alerts present, `--fail-on-data-loss` set |
| 3 | Any pending operation, `--fail-on-change` set (drift checks) |
| 4 | Report unreadable |

Deployments use `--fail-on-data-loss`. The drift check uses `--fail-on-change`,
because there any pending operation *is* the finding.

## Defence in depth on production

Four independent things must hold before a data-loss operation can reach prod:

1. `BlockOnPossibleDataLoss=True` in `prod.publish.xml` — SqlPackage refuses.
2. `--fail-on-data-loss` in the pipeline — the stage fails before publishing.
3. `scripts/sql-deploy.sh` **hard-refuses** `--allow-data-loss` when
   `--env prod`, so the escape hatch cannot be enabled by pipeline parameter.
4. The `sqldb-prod` Environment approval — a human.

The dev/test escape hatch (`allowDataLossInDevTest`) exists because those
databases are disposable. It has no effect on prod even if someone sets it.

## What this pipeline deliberately does not do

**No automated rollback.** Rolling a schema change backwards is not generally
safe — a dropped column's data is gone, and a re-added column is empty. The
recovery model is *roll forward*: revert the commit, and the next deploy brings
the database back to the previous known-good state. For genuine disasters, Azure
SQL point-in-time restore is the tool, and it is a decision a human makes.

**No production data in lower environments.** Copying prod data to dev is a
separate problem with a compliance dimension. Reference data is seeded from the
post-deploy script; sample data is synthetic.

**No schema drift auto-correction.** The drift check reports; it never
"corrects" production on a schedule. What it finds needs a human, because a
change made outside the process may have been necessary.

---

Next: [05 — Safe schema changes](05-safe-schema-changes.md)
