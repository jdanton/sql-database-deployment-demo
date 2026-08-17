#!/usr/bin/env bash
#
# Build the SQL project to a DACPAC.
#
# This is the entire build. There is no Visual Studio step, no Windows
# requirement, and no manual "generate script" stage - which is what makes the
# same command work on a developer laptop and on a build agent.
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

CONFIG="${1:-Release}"

echo "--> restoring pinned tools (sqlpackage)"
dotnet tool restore

echo "--> building SQL project ($CONFIG)"
dotnet build -c "$CONFIG" src/Contoso.Sales.Database/Contoso.Sales.Database.sqlproj

DACPAC="src/Contoso.Sales.Database/bin/$CONFIG/Contoso.Sales.Database.dacpac"
if [[ ! -f "$DACPAC" ]]; then
  echo "ERROR: expected DACPAC not produced at $DACPAC" >&2
  exit 1
fi

echo "--> built $DACPAC"
