"""Private product feedback for the public storefront."""
import os
import sqlite3
from contextlib import asynccontextmanager, closing
from typing import Literal

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, ConfigDict, Field


class Feedback(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    need: str = Field(min_length=1, max_length=1200)
    price: Literal["", "free", "1-3", "4-7", "8+", "unsure"] = ""
    website: str = Field(default="", max_length=2048)


def connect():
    return sqlite3.connect(os.environ.get("FEEDBACK_DB", "feedback.sqlite"), timeout=5)


@asynccontextmanager
async def lifespan(app):
    with closing(connect()) as db, db:
        db.execute("""CREATE TABLE IF NOT EXISTS feedback (
            id INTEGER PRIMARY KEY,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            need TEXT NOT NULL,
            price TEXT NOT NULL
        )""")
        db.execute("""CREATE TABLE IF NOT EXISTS interest (
            email TEXT PRIMARY KEY COLLATE NOCASE,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        )""")
        db.execute("CREATE INDEX IF NOT EXISTS feedback_time ON feedback(created_at)")
    yield


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


@app.post("/api/feedback", status_code=201)
def submit(feedback: Feedback):
    if not feedback.website:
        with closing(connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            # Bound write bursts without storing a visitor ID or address.
            count = db.execute("""
                SELECT COUNT(*) FROM feedback WHERE created_at > datetime('now', '-1 minute')
            """).fetchone()[0]
            if count >= 60:
                raise HTTPException(429, "Please try again in a minute.", headers={"Retry-After": "60"})
            db.execute("INSERT INTO feedback (need, price) VALUES (?, ?)", (feedback.need, feedback.price))
    return {"ok": True}

class PilotInterest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    email: str = Field(max_length=254, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
    website: str = Field(default="", max_length=2048)


@app.post("/api/feedback/pilot", status_code=201)
def register(interest: PilotInterest):
    if not interest.website:
        with closing(connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            count = db.execute("SELECT COUNT(*) FROM interest WHERE created_at > datetime('now','-1 minute')").fetchone()[0]
            if count >= 60:
                raise HTTPException(429, "Please try again in a minute.")
            db.execute("INSERT OR IGNORE INTO interest(email) VALUES (?)", (interest.email,))
    return {"ok": True}
