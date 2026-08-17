#!/usr/bin/env bash
#
# One entry point for every SqlPackage invocation in this repo.
#
# The pipeline calls this script. A developer calls this script. That is the
# point: if CI runs a command nobody can run locally, nobody can reproduce a
# failed release. There is exactly one place where SqlPackage arguments are
# assembled, so "what did the deploy actually do" has one answer.
#
# Usage
#   scripts/sql-deploy.sh --action report  --env dev --server <fqdn> --database <db> [options]
#   scripts/sql-deploy.sh --action publish --env dev --server <fqdn> --database <db> [options]
#
# Actions
#   report   Read-only. Produces a deploy report (XML) and the deployment script
#            (SQL) without changing anything. This is what runs on a pull request.
#   publish  Applies the change.
#
# Options
#   --dacpac PATH          default: src/Contoso.Sales.Database/bin/Release/Contoso.Sales.Database.dacpac
#   --profile PATH         default: src/Contoso.Sales.Database/publish/<env>.publish.xml
#   --out-dir PATH         default: artifacts/<env>
#   --auth MODE            managed-identity (default) | access-token | interactive
#   --client-id GUID       user-assigned managed identity client id (auth=managed-identity)
#   --command-timeout SEC  default: 120
#   --allow-data-loss      turn OFF BlockOnPossibleDataLoss. Refused for env=prod.
#
set -euo pipefail

ACTION=""
ENV_NAME=""
SERVER=""
DATABASE=""
DACPAC=""
PROFILE=""
OUT_DIR=""
AUTH="managed-identity"
CLIENT_ID=""
COMMAND_TIMEOUT="120"
ALLOW_DATA_LOSS="false"

die() { echo "ERROR: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --action)           ACTION="$2"; shift 2 ;;
    --env)              ENV_NAME="$2"; shift 2 ;;
    --server)           SERVER="$2"; shift 2 ;;
    --database)         DATABASE="$2"; shift 2 ;;
    --dacpac)           DACPAC="$2"; shift 2 ;;
    --profile)          PROFILE="$2"; shift 2 ;;
    --out-dir)          OUT_DIR="$2"; shift 2 ;;
    --auth)             AUTH="$2"; shift 2 ;;
    --client-id)        CLIENT_ID="$2"; shift 2 ;;
    --command-timeout)  COMMAND_TIMEOUT="$2"; shift 2 ;;
    --allow-data-loss)  ALLOW_DATA_LOSS="true"; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$ACTION"   ]] || die "--action is required (report|publish)"
[[ -n "$ENV_NAME" ]] || die "--env is required"
[[ -n "$SERVER"   ]] || die "--server is required"
[[ -n "$DATABASE" ]] || die "--database is required"

case "$ACTION" in report|publish) ;; *) die "--action must be report or publish" ;; esac

# Allowlist the environment before it reaches a file path or a SQLCMD variable.
case "$ENV_NAME" in
  dev|test|prod) ;;
  *) die "--env must be dev, test or prod (got '$ENV_NAME')" ;;
esac

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DACPAC="${DACPAC:-$REPO_ROOT/src/Contoso.Sales.Database/bin/Release/Contoso.Sales.Database.dacpac}"
PROFILE="${PROFILE:-$REPO_ROOT/src/Contoso.Sales.Database/publish/$ENV_NAME.publish.xml}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/artifacts/$ENV_NAME}"

[[ -f "$DACPAC"  ]] || die "DACPAC not found: $DACPAC (run scripts/build.sh first)"
[[ -f "$PROFILE" ]] || die "publish profile not found: $PROFILE"

# Refusing this in production is the whole safety story. A release that needs to
# drop a populated column goes through the expand/contract sequence in
# docs/05-safe-schema-changes.md, not through a flag.
if [[ "$ALLOW_DATA_LOSS" == "true" && "$ENV_NAME" == "prod" ]]; then
  die "--allow-data-loss is refused for env=prod. See docs/05-safe-schema-changes.md."
fi

mkdir -p "$OUT_DIR"

# --- connection ---------------------------------------------------------------
# Encrypt=Mandatory and no TrustServerCertificate: certificate validation stays on.
CONN="Server=tcp:${SERVER},1433;Database=${DATABASE};Encrypt=Mandatory;TrustServerCertificate=False;Connect Timeout=60;"

AUTH_ARGS=()
case "$AUTH" in
  managed-identity)
    # The agent VM's identity. Nothing secret is passed anywhere - preferred.
    CONN="${CONN}Authentication=Active Directory Managed Identity;"
    [[ -n "$CLIENT_ID" ]] && CONN="${CONN}User Id=${CLIENT_ID};"
    ;;
  access-token)
    # For agents with no managed identity (e.g. Microsoft-hosted). Requires an
    # az login first; the pipeline's AzureCLI task does that.
    #
    # CAVEAT: SqlPackage only accepts the token as a command-line argument, so it
    # is visible in the process list for the life of the call. On a shared agent
    # prefer managed-identity.
    command -v az >/dev/null || die "auth=access-token requires the Azure CLI"
    TOKEN="$(az account get-access-token --resource https://database.windows.net/ --query accessToken -o tsv)"
    [[ -n "$TOKEN" ]] || die "could not acquire an Azure SQL access token"
    AUTH_ARGS+=("/AccessToken:${TOKEN}")
    ;;
  interactive)
    # A developer at a workstation, with MFA.
    CONN="${CONN}Authentication=Active Directory Interactive;"
    ;;
  *) die "--auth must be managed-identity, access-token or interactive" ;;
esac

# --- assemble -----------------------------------------------------------------
# CommandTimeout is set here rather than in the publish profile because the
# profile format does not carry it - DacFx drops it on save and ignores it on
# load. Verified against DacFx 170.4.83.
COMMON_ARGS=(
  "/SourceFile:${DACPAC}"
  "/Profile:${PROFILE}"
  "/TargetConnectionString:${CONN}"
  "/p:CommandTimeout=${COMMAND_TIMEOUT}"
)

if [[ "$ALLOW_DATA_LOSS" == "true" ]]; then
  echo "WARNING: BlockOnPossibleDataLoss is being turned OFF for env=$ENV_NAME."
  COMMON_ARGS+=("/p:BlockOnPossibleDataLoss=False")
fi

SQLPACKAGE=(dotnet sqlpackage)

echo "=============================================================="
echo " action    : $ACTION"
echo " env       : $ENV_NAME"
echo " server    : $SERVER"
echo " database  : $DATABASE"
echo " dacpac    : $DACPAC"
echo " profile   : $PROFILE"
echo " auth      : $AUTH"
echo " data loss : $([[ "$ALLOW_DATA_LOSS" == "true" ]] && echo "ALLOWED" || echo "blocked")"
echo "=============================================================="

cd "$REPO_ROOT"

if [[ "$ACTION" == "report" ]]; then
  echo "--> generating deploy report (read-only)"
  "${SQLPACKAGE[@]}" /Action:DeployReport \
    "${COMMON_ARGS[@]}" "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}" \
    "/OutputPath:${OUT_DIR}/deploy-report.xml"

  echo "--> generating deployment script (read-only)"
  "${SQLPACKAGE[@]}" /Action:Script \
    "${COMMON_ARGS[@]}" "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}" \
    "/OutputPath:${OUT_DIR}/deploy-script.sql"

  echo "--> wrote ${OUT_DIR}/deploy-report.xml and ${OUT_DIR}/deploy-script.sql"
else
  # Always produce the report alongside the publish, so the record of what a
  # release did is captured even when nobody looked at the PR.
  echo "--> generating deploy report for the record"
  "${SQLPACKAGE[@]}" /Action:DeployReport \
    "${COMMON_ARGS[@]}" "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}" \
    "/OutputPath:${OUT_DIR}/deploy-report.xml" || true

  echo "--> publishing"
  "${SQLPACKAGE[@]}" /Action:Publish \
    "${COMMON_ARGS[@]}" "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}"

  echo "--> publish complete"
fi
