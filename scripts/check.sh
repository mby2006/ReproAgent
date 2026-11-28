#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

uv run ruff check .
uv run pytest
uv run pytest scripts/test_audit_legacy_consumers.py scripts/test_smoke_live_v2.py scripts/test_verify_v2_acceptance.py
uv run python scripts/audit_legacy_consumers.py --format json --output _bmad-output/acceptance/v2/legacy-consumers.json
uv run python scripts/audit_legacy_consumers.py --check-migrations
node --input-type=module -e "const v = await import('./apps/web/scripts/verify-artifact.mjs'); const a = await v.verifyArchive('apps/web/public'); console.log('Source archive run ' + a.run + ': verifiedFiles: ' + a.verifiedFiles);"
pnpm lint:web
pnpm --filter web test
pnpm --filter web exec tsc --noEmit
pnpm build:web
pnpm verify:web:live
pnpm build:web:static
pnpm verify:web:static
for script in scripts/*.sh; do bash -n "$script"; done
