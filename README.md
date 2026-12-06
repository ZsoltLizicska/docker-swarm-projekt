# Feladatkezelő – Docker Swarm projekt

**Tárgy:** Felhőszámítás / Cloud Computing – Docker Swarm projektfeladat
**Készítette:** Lizicska Zsolt
**Nyilvános URL:** `https://<AKTUÁLIS-CÍM>.trycloudflare.com` *(a bemutató előtt frissítendő)*

## 1. Az alkalmazás célja

Egyszerű webes feladatkezelő (to-do lista). A felhasználó a böngészőben
- új feladatot vehet fel,
- listázhatja a feladatokat,
- késznek jelölheti őket (vagy visszavonhatja),
- törölheti őket.

Az adatok PostgreSQL-adatbázisban, tartós Docker volume-on tárolódnak. A felület azt is
kiírja, hogy **melyik backend- és frontend-replika** szolgálta ki a kérést, így a
terheléselosztás és a skálázás a böngészőből is látható.

## 2. Architektúra

```
          Internet (mobilnet / másik hálózat)
                       │  HTTPS
                       ▼
        ┌─────────────────────────────────┐
        │ Cloudflare Quick Tunnel          │  cloudflared tunnel --url http://localhost:8080
        └──────────────┬──────────────────┘
                       │ http://localhost:8080   (egyetlen publikált port, ingress)
 ┌─────────────────────┼─────────── Docker Swarm (1 manager node) ───────────────────┐
 │                     ▼                                                              │
 │   ┌──────────────────────────────┐                                                 │
 │   │ frontend  (Nginx) × 2        │  statikus felület + /api/ fordított proxy       │
 │   └──────────────┬───────────────┘                                                 │
 │                  │ http://backend:5000   (Swarm DNS + VIP terheléselosztás)        │
 │                  ▼                                                                 │
 │   ┌──────────────────────────────┐                                                 │
 │   │ backend  (Flask+Gunicorn) ×2 │  REST API, állapotmentes → skálázható           │
 │   └──────────────┬───────────────┘                                                 │
 │                  │ db:5432                                                         │
 │                  ▼                                                                 │
 │   ┌──────────────────────────────┐      ┌──────────────────────┐                   │
 │   │ db  (PostgreSQL 16) × 1      │─────▶│ volume: dbdata       │                   │
 │   └──────────────────────────────┘      └──────────────────────┘                   │
 │                                                                                    │
 │   Minden szolgáltatás az "appnet" overlay hálózaton van.                           │
 │   A DB-jelszó Docker secret (db_password), a fájlrendszerben: /run/secrets/…       │
 └────────────────────────────────────────────────────────────────────────────────────┘
```

| Szolgáltatás | Image | Replika | Publikált port | Szerep |
|---|---|---|---|---|
| `frontend` | `lizicskazsolt/taskapp-frontend:1.0` *(saját)* | 2 | **8080 → 80** | Webes felület, HTTP belépési pont, proxy |
| `backend` | `lizicskazsolt/taskapp-backend:1.0` *(saját)* | 2 (skálázható) | – | Üzleti logika, REST API |
| `db` | `postgres:16.4-alpine` | 1 | – | Tartós adattárolás |

### API-végpontok

| Metódus | Útvonal | Leírás |
|---|---|---|
| GET | `/api/health` | Életjel (healthcheck) |
| GET | `/api/info` | Kiszolgáló replika neve, DB-állapot, feladatok száma |
| GET | `/api/tasks` | Feladatok listája |
| POST | `/api/tasks` | Új feladat: `{"title": "..."}` |
| PATCH | `/api/tasks/<id>` | Kész / nincs kész váltása |
| DELETE | `/api/tasks/<id>` | Törlés |

## 3. Megfelelés a követelményeknek

| Követelmény | Megvalósítás |
|---|---|
| ≥ 3 különböző szolgáltatás | `frontend`, `backend`, `db` |
| Saját Dockerfile és image | `backend/Dockerfile`, `frontend/Dockerfile` → Docker Hub |
| Rögzített image-verziók | `python:3.12.7-slim`, `nginx:1.27.2-alpine`, `postgres:16.4-alpine`, saját: `:1.0` |
| Swarm-stackfájl | `stack.yml`, telepítés: `docker stack deploy` |
| Overlay hálózat | `appnet` (`driver: overlay`) |
| Tartós volume | `dbdata` → `/var/lib/postgresql/data` |
| Név alapú kommunikáció | `http://backend:5000`, `db:5432` (Swarm DNS) |
| Csak a szükséges port publikált | csak a `frontend` 8080-as portja |
| Állapotmentes szolgáltatás ≥ 2 replikával | `backend` (2), `frontend` (2) |
| Healthcheck | mindhárom szolgáltatáson |
| Újraindítási szabály | `restart_policy: condition: any` |
| Titokkezelés | Docker secret (`db_password`), a repóban nincs jelszó |
| Nyilvános elérés | Cloudflare Quick Tunnel (TryCloudflare) |

## 4. Előfeltételek

- Docker Engine 24+ (itt: Docker Desktop + WSL2 Ubuntu, Docker 29.x)
- Docker Hub-fiók (`docker login`)
- `cloudflared` a nyilvános eléréshez
- `git`, `curl`

## 5. Telepítés lépésről lépésre

```bash
# 0) Repó letöltése
git clone https://github.com/ZsoltLizicska/docker-swarm-projekt.git
cd docker-swarm-projekt
chmod +x scripts/*.sh

# 1) Swarm létrehozása (egyszer)
docker swarm init
docker node ls

# 2) Saját image-ek buildelése és feltöltése a Docker Hubra
docker login
./scripts/build_push.sh 1.0

# 3) Adatbázis-jelszó Docker secretként (a jelszót a terminál kéri be)
./scripts/create_secret.sh

# 4) Stack telepítése
docker stack deploy -c stack.yml projekt      # vagy: ./scripts/deploy.sh
docker stack services projekt
docker stack ps projekt

# 5) Ellenőrzés
curl http://localhost:8080/api/info
# böngészőben: http://localhost:8080

# 6) Nyilvános elérés (külön terminálban, futva kell hagyni)
cloudflared tunnel --url http://localhost:8080
```

### Frissítés új verzióra
```bash
./scripts/build_push.sh 1.1
# stack.yml-ben az image-tag átírása 1.1-re, majd:
docker stack deploy -c stack.yml projekt      # rolling update (start-first)
```

### Leállítás
```bash
docker stack rm projekt          # a dbdata volume megmarad
# teljes törlés adatokkal együtt:
# docker volume rm projekt_dbdata && docker secret rm db_password
```

## 6. Tesztelés

Az összes kötelező teszt egy szkripttel végigfuttatható (lépésenként megáll):

```bash
./scripts/tests.sh 2>&1 | tee teszt_kimenet.txt
```

| Teszt | Parancs | Elvárt eredmény |
|---|---|---|
| Funkcionális | böngésző / `curl -X POST …/api/tasks` + `GET` | a feladat megjelenik a listában |
| Skálázás | `docker service scale projekt_backend=3` | `REPLICAS 3/3` |
| Hibatűrés | `docker rm -f <backend konténer>` | a Swarm új taskot indít, újra `3/3` |
| Perzisztencia | `docker rm -f <db konténer>` | új DB-konténer, a feladatok megmaradnak |
| Külső elérés | TryCloudflare URL mobilnetről | a felület betölt, adat rögzíthető |

**Teszteredmények:** *(ide kerülnek a képernyőképek / parancskimenetek)*

## 7. Biztonság

- A DB-jelszó **Docker secret**, a konténerben fájlként érhető el (`/run/secrets/db_password`), környezeti változóban és a repóban nem szerepel.
- Csak a frontend portja publikált; a backend és az adatbázis kívülről nem érhető el.
- A backend nem root felhasználóként fut (`USER appuser`).
- A felület a feladatok címét `textContent`-tel jeleníti meg (XSS ellen), az SQL-lekérdezések paraméterezettek (SQL injection ellen).
- A tunnel a bemutató után leállítandó (`Ctrl+C`).

## 8. Ismert korlátozások

- **Egyetlen Swarm-node:** a hibatűrés teszt task-szintű; node kiesése ellen nem véd.
- **Az adatbázis egy példányban fut**, a volume a manager node-hoz kötött (placement constraint). Több node esetén megosztott tároló vagy DB-replikáció kellene.
- **A TryCloudflare URL ideiglenes:** minden indításkor új címet kap, és csak addig él, amíg a gép és a `cloudflared` fut.
- Nincs felhasználókezelés / bejelentkezés; demonstrációs célú alkalmazás.
