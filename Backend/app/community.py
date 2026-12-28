"""Standalone anonymous discussion API. Run under a TLS reverse proxy."""
import hashlib
import hmac
import os
import secrets
import sqlite3
import time
from contextlib import contextmanager, asynccontextmanager
from typing import Literal
from uuid import uuid4

from fastapi import FastAPI, Header, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field

SCHEMA = """
CREATE TABLE IF NOT EXISTS messages (
 id TEXT UNIQUE NOT NULL, parent TEXT REFERENCES messages(id) ON DELETE CASCADE,
 text TEXT NOT NULL, intent TEXT NOT NULL, owner TEXT
);
CREATE INDEX IF NOT EXISTS message_parent ON messages(parent);
CREATE TABLE IF NOT EXISTS reports (
 id TEXT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS activity (actor TEXT, created INTEGER);
CREATE INDEX IF NOT EXISTS activity_time ON activity(created);
CREATE TABLE IF NOT EXISTS config (name TEXT PRIMARY KEY, value TEXT NOT NULL);
"""


class Message(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    text: str = Field(min_length=1, max_length=2000)
    intent: Literal["discussion"] = "discussion"


@contextmanager
def database():
    connection = sqlite3.connect(os.environ.get("COMMUNITY_DB", "community.sqlite"), timeout=5)
    connection.row_factory = sqlite3.Row
    try:
        connection.execute("PRAGMA foreign_keys=ON")
        with connection:
            yield connection
    finally:
        connection.close()


@asynccontextmanager
async def lifespan(app):
    with database() as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.executescript(SCHEMA)
        db.execute("INSERT OR IGNORE INTO config VALUES ('salt', ?)", (secrets.token_hex(32),))
    yield


app = FastAPI(title="Inner community", lifespan=lifespan)


@app.middleware("http")
async def private_responses(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "private, no-store"
    return response


def rate_limit(db, request):
    now = int(time.time())
    salt = db.execute("SELECT value FROM config WHERE name='salt'").fetchone()[0]
    host = request.client.host if request.client else "unknown"
    actor = hmac.new(salt.encode(), host.encode(), hashlib.sha256).hexdigest()
    db.execute("DELETE FROM activity WHERE created <= ?", (now - 60,))
    count = db.execute("SELECT COUNT(*) FROM activity WHERE actor = ?", (actor,)).fetchone()[0]
    if count >= 12:
        raise HTTPException(429, "Please wait before posting again", headers={"Retry-After": "60"})
    db.execute("INSERT INTO activity VALUES (?, ?)", (actor, now))


def fetch_message(db, identifier, root_only=False):
    row = db.execute("SELECT * FROM messages WHERE id = ?", (identifier,)).fetchone()
    if not row or (root_only and row["parent"] is not None):
        raise HTTPException(404, "Message unavailable")
    return row


def owner_hash(key):
    if key is None:
        return None
    if not 32 <= len(key) <= 256:
        raise HTTPException(422, "Invalid ownership key")
    return hashlib.sha256(key.encode()).hexdigest()


def public_message(row, owner):
    return {"id": row["id"], "text": row["text"], "intent": row["intent"],
            "owned": bool(owner and hmac.compare_digest(row["owner"] or "", owner))}


def publish(message, request, key, parent=None):
    identifier = str(uuid4())
    owner = owner_hash(key)
    with database() as db:
        rate_limit(db, request)
        if parent:
            fetch_message(db, parent, root_only=True)
        db.execute("INSERT INTO messages VALUES (?, ?, ?, ?, ?)",
                   (identifier, parent, message.text, message.intent, owner))
    return {"id": identifier, "owned": owner is not None, **message.model_dump()}


@app.get("/posts")
def posts(x_owner_key: str | None = Header(None)):
    owner = owner_hash(x_owner_key)
    with database() as db:
        rows = db.execute("SELECT id, text, intent, owner FROM messages WHERE parent IS NULL ORDER BY rowid DESC LIMIT 100")
        return [public_message(row, owner) for row in rows]


@app.post("/posts", status_code=201)
def create_post(message: Message, request: Request, x_owner_key: str | None = Header(None)):
    return publish(message, request, x_owner_key)


@app.get("/posts/{identifier}/replies")
def replies(identifier: str, x_owner_key: str | None = Header(None)):
    owner = owner_hash(x_owner_key)
    with database() as db:
        fetch_message(db, identifier, root_only=True)
        rows = db.execute("SELECT id, text, intent, owner FROM messages WHERE parent = ? ORDER BY rowid DESC LIMIT 200",
                          (identifier,)).fetchall()
        return [public_message(r, owner) for r in reversed(rows)]


@app.post("/posts/{identifier}/replies", status_code=201)
def reply(identifier: str, message: Message, request: Request, x_owner_key: str | None = Header(None)):
    return publish(message, request, x_owner_key, identifier)


@app.post("/posts/{identifier}/report", status_code=204)
def report(identifier: str, request: Request):
    with database() as db:
        rate_limit(db, request)
        fetch_message(db, identifier)
        db.execute("INSERT OR IGNORE INTO reports VALUES (?)", (identifier,))
    return Response(status_code=204)


@app.delete("/posts/{identifier}", status_code=204)
def delete(identifier: str, x_owner_key: str | None = Header(None)):
    owner = owner_hash(x_owner_key)
    with database() as db:
        row = fetch_message(db, identifier)
        if not owner or not hmac.compare_digest(row["owner"] or "", owner):
            raise HTTPException(403, "Ownership key required")
        db.execute("DELETE FROM messages WHERE id = ?", (identifier,))
    return Response(status_code=204)
