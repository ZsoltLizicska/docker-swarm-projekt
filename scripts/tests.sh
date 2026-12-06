#!/usr/bin/env bash
# A kiírás 6. pontjában kért kötelező tesztek, egymás után.
# A kimenetet érdemes elmenteni a dokumentációhoz:
#   ./scripts/tests.sh 2>&1 | tee teszt_kimenet.txt
set -uo pipefail

STACK="${STACK:-projekt}"
URL="${URL:-http://localhost:8080}"

title() { echo; echo "=================================================="; echo ">>> $*"; echo "=================================================="; }
pause() { echo; read -rp "[Enter] a folytatáshoz…" _; }

wait_converge() {
  # Megvárja, amíg a service minden replikája fut
  local svc="$1"
  for _ in $(seq 1 30); do
    local r; r=$(docker service ls --filter "name=$svc" --format '{{.Replicas}}')
    if [ "${r%%/*}" = "${r##*/}" ]; then echo "  -> $svc: $r"; return 0; fi
    sleep 2
  done
  echo "  -> $svc még nem állt helyre: $(docker service ls --filter "name=$svc" --format '{{.Replicas}}')"
}

# ------------------------------------------------------------------
title "0. Swarm és a stack állapota"
docker node ls
docker stack services "$STACK"
pause

# ------------------------------------------------------------------
title "1. FUNKCIONÁLIS TESZT – adat rögzítése és visszaolvasása"
NEW_TITLE="Teszt feladat $(date +%H:%M:%S)"
echo "POST $URL/api/tasks  {\"title\": \"$NEW_TITLE\"}"
curl -s -X POST "$URL/api/tasks" -H 'Content-Type: application/json' \
     -d "{\"title\": \"$NEW_TITLE\"}"; echo
echo
echo "GET $URL/api/tasks"
curl -s "$URL/api/tasks"; echo
echo
echo "Terheléselosztás – melyik backend-replika válaszol (5 kérés):"
for i in 1 2 3 4 5; do
  curl -s "$URL/api/info"; echo
done
pause

# ------------------------------------------------------------------
title "2. SKÁLÁZÁS – backend 2 -> 3 replika"
docker service scale "${STACK}_backend=3"
docker service ls --filter "name=${STACK}_backend"
docker service ps "${STACK}_backend" --filter desired-state=running
pause

# ------------------------------------------------------------------
title "3. HIBATŰRÉS – egy backend-konténer leállítása"
CID=$(docker ps --filter "name=${STACK}_backend" --format '{{.ID}}' | head -n1)
echo "Leállítandó konténer: $CID"
docker ps --filter "name=${STACK}_backend"
docker rm -f "$CID"
echo
echo "Azonnal utána:"
docker service ls --filter "name=${STACK}_backend"
echo "Várakozás a Swarm általi pótlásra…"
sleep 10
wait_converge "${STACK}_backend"
docker service ps "${STACK}_backend"
echo "(A 'Shutdown'/'Failed' sor a leállított task, a 'Running' sorok közt van az új pótlás.)"
echo "Megjegyzés: egyetlen node esetén ez task-szintű, nem node-szintű hibatűrés."
pause

# ------------------------------------------------------------------
title "4. PERZISZTENCIA – az adatbázis-konténer újralétrehozása"
echo "Feladatok száma ELŐTTE:"
curl -s "$URL/api/info"; echo
DB_CID=$(docker ps --filter "name=${STACK}_db" --format '{{.ID}}' | head -n1)
echo "DB-konténer törlése: $DB_CID"
docker rm -f "$DB_CID"
echo "Várakozás az új DB-konténerre…"
sleep 15
wait_converge "${STACK}_db"
docker service ps "${STACK}_db"
sleep 5
echo
echo "Feladatok száma UTÁNA (meg kell egyeznie):"
curl -s "$URL/api/info"; echo
curl -s "$URL/api/tasks"; echo
echo
echo "A tartós volume:"
docker volume ls --filter "name=${STACK}_dbdata"
pause

# ------------------------------------------------------------------
title "5. Visszaskálázás 2 replikára"
docker service scale "${STACK}_backend=2"
docker stack services "$STACK"

echo
echo "Külső elérés: indítsd el a tunnelt egy MÁSIK terminálban:"
echo "  cloudflared tunnel --url http://localhost:8080"
echo "és nyisd meg a kapott https://….trycloudflare.com címet mobilnetről."
