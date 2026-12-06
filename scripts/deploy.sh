#!/usr/bin/env bash
# Telepíti (vagy frissíti) a stacket a Swarmra. Manager node-on kell futtatni.
set -euo pipefail
cd "$(dirname "$0")/.."

STACK="${STACK:-projekt}"

if ! docker secret inspect db_password >/dev/null 2>&1; then
  echo "Hiányzik a db_password secret – előbb futtasd: ./scripts/create_secret.sh" >&2
  exit 1
fi

docker stack deploy -c stack.yml "$STACK"

echo
echo ">>> Várakozás az indulásra (30 mp)…"
sleep 30
docker stack services "$STACK"
echo
docker stack ps "$STACK" --no-trunc --format "table {{.Name}}\t{{.Image}}\t{{.CurrentState}}\t{{.Error}}"
echo
echo "Az alkalmazás: http://localhost:8080"
