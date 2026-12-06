"""Feladatkezelő REST API (Flask + PostgreSQL).

Végpontok:
  GET    /api/health          -> életjel (healthcheckhez)
  GET    /api/info            -> melyik backend-replika válaszolt + DB-állapot
  GET    /api/tasks           -> feladatok listázása
  POST   /api/tasks           -> új feladat  {"title": "..."}
  PATCH  /api/tasks/<id>      -> kész / nincs kész állapot váltása
  DELETE /api/tasks/<id>      -> feladat törlése
"""
import os
import socket
import time

import psycopg2
from psycopg2.extras import RealDictCursor
from flask import Flask, jsonify, request

HOSTNAME = socket.gethostname()

DB_HOST = os.getenv("DB_HOST", "db")
DB_PORT = int(os.getenv("DB_PORT", "5432"))
DB_NAME = os.getenv("DB_NAME", "tasks")
DB_USER = os.getenv("DB_USER", "appuser")
DB_PASSWORD_FILE = os.getenv("DB_PASSWORD_FILE", "/run/secrets/db_password")


def read_password():
    """A jelszót Docker secretből olvassuk, nem környezeti változóból."""
    try:
        with open(DB_PASSWORD_FILE, encoding="utf-8") as f:
            return f.read().strip()
    except FileNotFoundError:
        # Csak helyi fejlesztéshez
        return os.getenv("DB_PASSWORD", "")


def get_conn():
    return psycopg2.connect(
        host=DB_HOST,
        port=DB_PORT,
        dbname=DB_NAME,
        user=DB_USER,
        password=read_password(),
        connect_timeout=3,
    )


def init_db(retries=30, delay=2):
    """Induláskor létrehozza a táblát. Swarmban nincs depends_on,
    ezért újrapróbálkozunk, amíg az adatbázis el nem indul."""
    for attempt in range(1, retries + 1):
        try:
            with get_conn() as conn, conn.cursor() as cur:
                # Több replika/worker egyszerre indul: zárral kerüljük el az ütközést
                cur.execute("SELECT pg_advisory_xact_lock(424242)")
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS tasks (
                        id          SERIAL PRIMARY KEY,
                        title       VARCHAR(200) NOT NULL,
                        done        BOOLEAN NOT NULL DEFAULT FALSE,
                        created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
                    )
                    """
                )
            print(f"[{HOSTNAME}] Adatbázis kész (próbálkozás: {attempt})", flush=True)
            return
        except psycopg2.Error as exc:
            print(f"[{HOSTNAME}] DB még nem elérhető ({attempt}/{retries}): {exc}", flush=True)
            time.sleep(delay)
    raise RuntimeError("Az adatbázis nem érhető el – a Swarm újraindítja a konténert.")


app = Flask(__name__)
init_db()


@app.after_request
def add_served_by(resp):
    # Látható legyen, melyik replika szolgálta ki a kérést
    resp.headers["X-Served-By"] = HOSTNAME
    return resp


def row_to_dict(row):
    row = dict(row)
    row["created_at"] = row["created_at"].isoformat()
    return row


@app.get("/api/health")
def health():
    return jsonify(status="ok", host=HOSTNAME)


@app.get("/api/info")
def info():
    db_ok, count = True, None
    try:
        with get_conn() as conn, conn.cursor() as cur:
            cur.execute("SELECT COUNT(*) FROM tasks")
            count = cur.fetchone()[0]
    except psycopg2.Error:
        db_ok = False
    return jsonify(backend_host=HOSTNAME, db_ok=db_ok, task_count=count)


@app.get("/api/tasks")
def list_tasks():
    with get_conn() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        cur.execute("SELECT id, title, done, created_at FROM tasks ORDER BY id DESC")
        rows = cur.fetchall()
    return jsonify([row_to_dict(r) for r in rows])


@app.post("/api/tasks")
def create_task():
    data = request.get_json(silent=True) or {}
    title = str(data.get("title", "")).strip()
    if not title:
        return jsonify(error="A 'title' mező kötelező."), 400
    if len(title) > 200:
        return jsonify(error="A cím legfeljebb 200 karakter lehet."), 400
    with get_conn() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        cur.execute(
            "INSERT INTO tasks (title) VALUES (%s) RETURNING id, title, done, created_at",
            (title,),
        )
        row = cur.fetchone()
    return jsonify(row_to_dict(row)), 201


@app.patch("/api/tasks/<int:task_id>")
def toggle_task(task_id):
    with get_conn() as conn, conn.cursor(cursor_factory=RealDictCursor) as cur:
        cur.execute(
            "UPDATE tasks SET done = NOT done WHERE id = %s "
            "RETURNING id, title, done, created_at",
            (task_id,),
        )
        row = cur.fetchone()
    if row is None:
        return jsonify(error="Nincs ilyen feladat."), 404
    return jsonify(row_to_dict(row))


@app.delete("/api/tasks/<int:task_id>")
def delete_task(task_id):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM tasks WHERE id = %s", (task_id,))
        deleted = cur.rowcount
    if not deleted:
        return jsonify(error="Nincs ilyen feladat."), 404
    return "", 204


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
