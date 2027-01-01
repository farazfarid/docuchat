#!/bin/bash
# Automatisch verwaltet durch repo-autoupdate.
# Installiert alle Pakete und laesst typecheck, test und build laufen.
# Zugangsdaten gibt es hier nicht. Der Build bekommt Platzhalter, Tests laufen zuerst ohne.
set -uo pipefail
root=$PWD; fail=0
export CI=1 NEXT_TELEMETRY_DISABLED=1
platz=(OPENAI_API_KEY=sk-platzhalter)
while read -r k; do
  case "$k" in NODE_ENV|CI|PORT|HOME|PATH|NEXT_RUNTIME|NEXT_TELEMETRY_DISABLED|VERCEL*|DEMO*) continue;; esac
  [ -n "${!k:-}" ] && continue
  case "$k" in
    *SUPABASE_URL|*_API_BASE) v=http://127.0.0.1:9;;
    *SITE_URL|*BASE_URL|*APP_URL|*_ORIGIN) v=https://example.com;;
    *RESEND_API_KEY) v=re_platzhalter;;
    *STRIPE_SECRET_KEY) v=sk_test_platzhalter;;
    *SANITY_DATASET) v=production;;
    *SUPABASE*KEY|*SECRET|*TOKEN|*API_KEY|*PASSWORD|*DATABASE_URL) v=platzhalterplatzhalterplatzhalter0000;;
    *) continue;;
  esac
  platz+=("$k=$v")
done < <(git ls-files '*.ts' '*.tsx' '*.js' '*.mjs' '*.py' | xargs grep -hoE "process\.env\.[A-Z][A-Z0-9_]+|environ(\.get\(|\[)[\"'][A-Z][A-Z0-9_]+" 2>/dev/null | grep -oE '[A-Z][A-Z0-9_]+$' | sort -u)
run() { echo "::group::$d: $*"; "$@"; local c=$?; echo "::endgroup::"; if [ $c -ne 0 ]; then echo "::error::$d: '$*' fehlgeschlagen"; fail=1; fi; return $c; }
has() { node -e 'process.exit((require("./package.json").scripts||{})[process.argv[1]]?0:1)' "$1"; }
# Die Lockfiles entstehen auf einem Mac mit legacy-peer-deps=true, streng passt manches nicht
installieren() {
  npm ci --no-audit --no-fund && return 0
  echo "zweiter Versuch mit legacy-peer-deps"; npm ci --legacy-peer-deps --no-audit --no-fund
}
# Systemprogramme, die die App laut Dockerfile/nixpacks.toml braucht (feste Liste)
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  apt=(); for x in potrace ghostscript ffmpeg; do grep -qsw "$x" Dockerfile nixpacks.toml && apt+=("$x"); done
  [ ${#apt[@]} -gt 0 ] && sudo apt-get update -qq && sudo apt-get install -y -qq --no-install-recommends "${apt[@]}" >/dev/null
fi
# BUILD_NODE: Node-Version, mit der die App live gebaut wird
bauen() { PATH="${BUILD_NODE:+$BUILD_NODE:}$PATH" env "${platz[@]}" "$@"; }
found=0
while read -r lock; do
  d=$(dirname "$lock"); cd "$root/$d" || exit 1; [ -f package.json ] || continue; found=1
  case "$lock" in
    *pnpm-lock.yaml) pm=pnpm; corepack enable >/dev/null 2>&1; run pnpm install --frozen-lockfile || continue;;
    *) pm=npm; installieren || { echo "::error::$d: npm ci fehlgeschlagen"; fail=1; continue; };;
  esac
  for s in test build typecheck; do
    has $s || continue
    if [ $s = build ] && ! bauen $pm run build; then
      # Manche Seiten brauchen echte Daten. Dann zaehlt: kompiliert der Code?
      if grep -q '"next"' package.json; then run bauen npx next build --experimental-build-mode compile; else echo "::error::$d: build fehlgeschlagen"; fail=1; fi
    elif [ $s != build ]; then $pm run $s || run env "${platz[@]}" $pm run $s; fi
  done
done < <(git ls-files | grep -E '(^|/)(package-lock\.json|pnpm-lock\.yaml)$')
cd "$root"
if [ -f requirements.txt ] && [ -f app.py ]; then
  d=.; found=1; run pip install -q -r requirements.txt && run env "${platz[@]}" python -c 'import app'
fi
[ $found = 1 ] || { echo "::error::nichts zu pruefen"; fail=1; }
exit $fail
