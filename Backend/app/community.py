"""Standalone anonymous discussion API. Run under a TLS reverse proxy."""
import hashlib
import hmac
import os
import secrets
import sqlite3
import time
import threading
from collections import Counter, deque
from contextlib import contextmanager, asynccontextmanager
from typing import Literal
from uuid import UUID, uuid4

from fastapi import FastAPI, Header, HTTPException, Request, Response
from fastapi.responses import JSONResponse
from fastapi.exceptions import RequestValidationError
from pydantic import BaseModel, ConfigDict, Field

if __package__:
    from .comment_safety import rejection
else:
    from comment_safety import rejection

SCHEMA = """
CREATE TABLE IF NOT EXISTS messages (
 id TEXT UNIQUE NOT NULL, parent TEXT REFERENCES messages(id) ON DELETE CASCADE,
 text TEXT NOT NULL, intent TEXT NOT NULL, owner TEXT
);
CREATE INDEX IF NOT EXISTS message_parent ON messages(parent);
CREATE TABLE IF NOT EXISTS reports (
 id TEXT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS report_claims (
 id TEXT NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
 claim TEXT NOT NULL, PRIMARY KEY(id,claim)
);
CREATE TABLE IF NOT EXISTS targets (
 comment TEXT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
 target TEXT REFERENCES messages(id) ON DELETE SET NULL
);
CREATE TABLE IF NOT EXISTS pending (
 id TEXT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS blocks (
 reader TEXT NOT NULL, blocked TEXT NOT NULL, PRIMARY KEY(reader,blocked)
);

"""


class Message(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    text: str = Field(min_length=1, max_length=2000)
    intent: Literal["discussion"] = "discussion"
    replyTo: str | None = Field(default=None, min_length=1, max_length=36)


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
        # Forget legacy throttling records. These contained no message data.
        if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='activity'").fetchone():
            db.execute("DELETE FROM activity")
    app.state.throttle = Throttle()
    yield


app = FastAPI(title="Inner community", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


@app.get("/health")
def health():
    return {"service": "community", "review": "required", "comments": "automatic"}


@app.middleware("http")
async def private_responses(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "private, no-store"
    return response


@app.exception_handler(RequestValidationError)
async def invalid_message(request, exc):
    # FastAPI validation details can echo private input or header values.
    return JSONResponse({"detail": "Invalid message"}, status_code=422)


class Throttle:
    """One process per service. Never persist addresses or their fingerprints."""
    def __init__(self):
        self.lock = threading.Lock()
        self.salt = secrets.token_bytes(32)
        self.recent = deque()
        self.counts = Counter()

    def check(self, host):
        actor = hmac.digest(self.salt, host.encode(), "sha256")
        with self.lock:
            now = time.monotonic()
            while self.recent and self.recent[0][0] <= now - 60:
                _, old = self.recent.popleft()
                self.counts[old] -= 1
                if not self.counts[old]:
                    del self.counts[old]
            if self.counts[actor] >= 12 or len(self.recent) >= 50000:
                raise HTTPException(429, "Please wait before posting again", headers={"Retry-After": "60"})
            self.recent.append((now, actor))
            self.counts[actor] += 1


def rate_limit(request):
    request.app.state.throttle.check(request.client.host if request.client else "unknown")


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
    if not owner:
        raise HTTPException(403, "A deletion key is required")
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        if parent:
            original = fetch_message(db, parent, root_only=True)
            if not visible(db, original, owner) or held(db, parent):
                raise HTTPException(404, "Thread unavailable")
        if message.replyTo:
            target = fetch_message(db, message.replyTo)
            if not parent or target["parent"] != parent or held(db, message.replyTo) or not visible(db, target, owner):
                raise HTTPException(404, "Comment unavailable")
        rate_limit(request)
        if parent is not None:
            try:
                reason = rejection(message.text)
            except Exception:
                # Do not log a draft or store it on a failed check.
                raise HTTPException(503, "check_unavailable") from None
            if reason is not None:
                raise HTTPException(422, reason)
        db.execute("INSERT INTO messages VALUES (?, ?, ?, ?, ?)",
                   (identifier, parent, message.text, message.intent, owner))
        if message.replyTo:
            db.execute("INSERT INTO targets VALUES (?,?)", (identifier, message.replyTo))
        if parent is None:
            db.execute("INSERT INTO pending VALUES (?)", (identifier,))
    return {"id": identifier, "owned": owner is not None, "pending": parent is None, "replyCount": 0, **message.model_dump()}


def held(db, identifier):
    return db.execute("SELECT id FROM pending WHERE id=? UNION SELECT id FROM reports WHERE id=?",
                      (identifier, identifier)).fetchone() is not None


def visible(db, row, reader):
    if reader and row["owner"] == reader:
        return True
    if held(db, row["id"]):
        return False
    return not db.execute("SELECT 1 FROM blocks WHERE reader=? AND blocked=?", (reader, row["owner"])).fetchone()


def listing(db, parent, reader, count):
    rows = db.execute("""
        SELECT m.id, m.text, m.intent, m.owner, t.target,
               (SELECT count(*) FROM messages child
                WHERE child.parent=m.id
                AND NOT EXISTS (SELECT 1 FROM pending WHERE id=child.id)
                AND NOT EXISTS (SELECT 1 FROM reports WHERE id=child.id)
                AND NOT EXISTS (SELECT 1 FROM blocks WHERE reader=? AND blocked=child.owner)) AS replies,
               (p.id IS NOT NULL OR r.id IS NOT NULL) AS pending
        FROM messages m
        LEFT JOIN targets t ON t.comment=m.id
        LEFT JOIN pending p ON p.id=m.id
        LEFT JOIN reports r ON r.id=m.id
        LEFT JOIN blocks b ON b.reader=? AND b.blocked=m.owner
        WHERE m.parent IS ? AND b.blocked IS NULL
          AND ((p.id IS NULL AND r.id IS NULL) OR m.owner=?)
        ORDER BY m.rowid DESC LIMIT ?
    """, (reader, reader, parent, reader, count))
    return [dict(public_message(row, reader), pending=bool(row["pending"]), replyTo=row["target"], replyCount=row["replies"]) for row in rows]


def feed_response(request, entries):
    # Hash only this reader's visible page, including review state and reply counts.
    response = JSONResponse(entries)
    tag = '"' + hashlib.sha256(response.body).hexdigest() + '"'
    headers = {"ETag": tag, "Vary": "X-Owner-Key"}
    if request.headers.get("if-none-match") == tag:
        return Response(status_code=304, headers=headers)
    response.headers.update(headers)
    return response


@app.get("/posts")
def posts(request: Request, x_owner_key: str | None = Header(None)):
    with database() as db:
        return feed_response(request, listing(db, None, owner_hash(x_owner_key), 100))


@app.post("/posts", status_code=201)
def create_post(message: Message, request: Request, x_owner_key: str | None = Header(None)):
    return publish(message, request, x_owner_key)


@app.get("/posts/{identifier}/replies")
def replies(identifier: str, request: Request, x_owner_key: str | None = Header(None)):
    owner = owner_hash(x_owner_key)
    with database() as db:
        original = fetch_message(db, identifier, root_only=True)
        if not visible(db, original, owner):
            raise HTTPException(404, "Thread unavailable")
        return feed_response(request, list(reversed(listing(db, identifier, owner, 200))))


@app.post("/posts/{identifier}/block", status_code=204)
def block(identifier: str, request: Request, x_owner_key: str = Header()):
    reader = owner_hash(x_owner_key)
    with database() as db:
        row = fetch_message(db, identifier)
        if not row["owner"] or row["owner"] == reader:
            raise HTTPException(409, "Cannot block")
        rate_limit(request)
        db.execute("INSERT OR IGNORE INTO blocks VALUES (?,?)", (reader, row["owner"]))
    return Response(status_code=204)


@app.delete("/me", status_code=204)
def erase_installation(x_owner_key: str = Header()):
    owner = owner_hash(x_owner_key)
    with database() as db:
        db.execute("DELETE FROM messages WHERE owner=?", (owner,))
        db.execute("DELETE FROM blocks WHERE reader=?", (owner,))
    return Response(status_code=204)


@app.post("/posts/{identifier}/replies", status_code=201)
def reply(identifier: str, message: Message, request: Request, x_owner_key: str | None = Header(None)):
    return publish(message, request, x_owner_key, identifier)


def report_claim(identifier, owner, receipt):
    # A fresh receipt scopes withdrawal to one action. No stable reporter ID.
    return hmac.digest(owner.encode(), f"{identifier}/{receipt}".encode(), "sha256").hex()


@app.post("/posts/{identifier}/report", status_code=204)
def report(identifier: str, request: Request, x_owner_key: str | None = Header(None),
           x_report_receipt: UUID | None = Header(None)):
    claim = "legacy"
    if x_report_receipt is not None:
        owner = owner_hash(x_owner_key)
        if not owner:
            raise HTTPException(403, "Ownership key required")
        claim = report_claim(identifier, owner, x_report_receipt)
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        fetch_message(db, identifier)
        rate_limit(request)
        added = db.execute("INSERT OR IGNORE INTO reports VALUES (?)", (identifier,))
        if not added.rowcount:
            # Protect reports filed before this feature, including after a rollback.
            db.execute("""INSERT INTO report_claims SELECT ?, 'legacy'
                          WHERE NOT EXISTS (SELECT 1 FROM report_claims WHERE id=?)""",
                       (identifier, identifier))
        db.execute("INSERT OR IGNORE INTO report_claims VALUES (?,?)", (identifier, claim))
    return Response(status_code=204)


@app.delete("/posts/{identifier}/report", status_code=204)
def withdraw_report(identifier: str, x_owner_key: str = Header(), x_report_receipt: UUID = Header()):
    claim = report_claim(identifier, owner_hash(x_owner_key), x_report_receipt)
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        removed = db.execute("DELETE FROM report_claims WHERE id=? AND claim=?", (identifier, claim))
        if not removed.rowcount:
            raise HTTPException(404, "Report no longer active")
        # A separate pending post or any other report still keeps the message hidden.
        db.execute("""DELETE FROM reports WHERE id=? AND NOT EXISTS
                      (SELECT 1 FROM report_claims WHERE id=?)""", (identifier, identifier))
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
