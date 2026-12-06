#!/usr/bin/env bash
# Létrehozza a db_password Docker secretet. A jelszót a terminálban kéri be,
# így az sehol nem kerül fájlba vagy a Git-repóba.
set -euo pipefail

if docker secret inspect db_password >/dev/null 2>&1; then
  echo "A 'db_password' secret már létezik – nincs teendő."
  exit 0
fi

read -rsp "Add meg az adatbázis-jelszót: " PW; echo
read -rsp "Még egyszer: " PW2; echo
if [ "$PW" != "$PW2" ] || [ -z "$PW" ]; then
  echo "A két jelszó nem egyezik, vagy üres." >&2
  exit 1
fi

printf '%s' "$PW" | docker secret create db_password -
echo "Secret létrehozva:"
docker secret ls
