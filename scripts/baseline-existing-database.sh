#!/usr/bin/env bash
#
# Day one: turn an EXISTING database into an SDK-style SQL project.
#
# A team doing manual database development already has the schema - it is in
# production. You do not rewrite it by hand. You extract it, commit it as the
# baseline, and from that commit forward every change goes through a pull
# request. The first deploy after baselining should report ZERO changes; that is
# how you prove the project is a faithful copy of production before you trust it.
#
# Usage
#   scripts/baseline-existing-database.sh \
#       --server sql-contoso-prod.database.windows.net \
#       --database sqldb-contoso-sales-prod \
#       --out src/Contoso.Sales.Database \
#       [--name Contoso.Sales.Database] \
#       [--auth managed-identity|interactive]
#
# Extract from PRODUCTION, not from dev. Dev is the environment most likely to
# have drifted, and the baseline needs to match what you must not break.
#
set -euo pipefail

SERVER=""; DATABASE=""; OUT_DIR=""; PROJ_NAME=""; AUTH="interactive"

die() { echo "ERROR: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server)   SERVER="$2"; shift 2 ;;
    --database) DATABASE="$2"; shift 2 ;;
    --out)      OUT_DIR="$2"; shift 2 ;;
    --name)     PROJ_NAME="$2"; shift 2 ;;
    --auth)     AUTH="$2"; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$SERVER"   ]] || die "--server is required"
[[ -n "$DATABASE" ]] || die "--database is required"
[[ -n "$OUT_DIR"  ]] || die "--out is required"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
PROJ_NAME="${PROJ_NAME:-$(basename "$OUT_DIR")}"

CONN="Server=tcp:${SERVER},1433;Database=${DATABASE};Encrypt=Mandatory;TrustServerCertificate=False;Connect Timeout=60;"
case "$AUTH" in
  managed-identity) CONN="${CONN}Authentication=Active Directory Managed Identity;" ;;
  interactive)      CONN="${CONN}Authentication=Active Directory Interactive;" ;;
  *) die "--auth must be managed-identity or interactive" ;;
esac

if [[ -e "$OUT_DIR" ]] && [[ -n "$(ls -A "$OUT_DIR" 2>/dev/null)" ]]; then
  die "$OUT_DIR already exists and is not empty. Extract to a new directory and diff, rather than overwriting work."
fi

dotnet tool restore

echo "--> extracting $DATABASE into $OUT_DIR"
#
# ExtractTarget=SchemaObjectType writes one file per object, foldered by schema
# and object type - the layout the SDK expects and a reviewer can read. The
# alternative (a single .dacpac or one giant .sql) is useless in a pull request.
#
# ExtractApplicationScopedObjectsOnly leaves out server-level objects (logins,
# server roles) that a database project cannot own.
#
# VerifyExtraction makes SqlPackage prove the extracted model still compiles;
# without it you can get a folder of files that will not build.
#
dotnet sqlpackage /Action:Extract \
  "/SourceConnectionString:${CONN}" \
  "/TargetFile:${OUT_DIR}" \
  /p:ExtractTarget=SchemaObjectType \
  /p:ExtractApplicationScopedObjectsOnly=true \
  /p:IgnoreUserLoginMappings=true \
  /p:IgnorePermissions=false \
  /p:VerifyExtraction=true \
  /p:ExtractAllTableData=false

PROJ_FILE="${OUT_DIR}/${PROJ_NAME}.sqlproj"
if [[ ! -f "$PROJ_FILE" ]]; then
  echo "--> writing $PROJ_FILE"
  cat > "$PROJ_FILE" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<Project Sdk="Microsoft.Build.Sql/2.2.0">
  <PropertyGroup>
    <Name>${PROJ_NAME}</Name>
    <DSP>Microsoft.Data.Tools.Schema.Sql.SqlAzureV12DatabaseSchemaProvider</DSP>
    <ModelCollation>1033, CI</ModelCollation>
    <!-- Start permissive. An extracted legacy database almost always emits
         warnings (unresolved cross-database references, deprecated syntax).
         Get it building first, then drive the warning count to zero, then
         set this to true so it can never regress. -->
    <TreatTSqlWarningsAsErrors>false</TreatTSqlWarningsAsErrors>
  </PropertyGroup>
</Project>
EOF
fi

echo "--> building the extracted project"
if dotnet build -c Release "$PROJ_FILE"; then
  echo
  echo "=============================================================="
  echo " Baseline extracted and building."
  echo
  echo " Next, and do not skip this - prove the baseline is faithful:"
  echo
  echo "   scripts/sql-deploy.sh --action report --env prod \\"
  echo "       --server $SERVER --database $DATABASE"
  echo "   python3 scripts/analyze-deploy-report.py artifacts/prod/deploy-report.xml"
  echo
  echo " It must report NO CHANGES. Anything it wants to alter is a difference"
  echo " between your project and production - fix the project, not production,"
  echo " until the report is empty. Only then commit and wire up the pipeline."
  echo "=============================================================="
else
  echo
  echo "=============================================================="
  echo " Extract succeeded but the project does not build yet."
  echo
  echo " This is normal and expected for a legacy database. The usual causes:"
  echo "   - references to another database or a linked server"
  echo "       -> add a database reference, or a stub, see docs/02-getting-started.md"
  echo "   - objects referencing something that no longer exists"
  echo "       -> a real latent bug, now visible for the first time"
  echo "   - CLR assemblies or filestream features not in the chosen DSP"
  echo
  echo " Work the list down; each fix is a genuine finding."
  echo "=============================================================="
  exit 1
fi
