import os
import sqlite3
import tempfile
import unittest
from contextlib import closing
from unittest.mock import patch

from fastapi.testclient import TestClient

from app.feedback import app


class FeedbackTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = os.path.join(tmp.name, "feedback.sqlite")
        env = patch.dict(os.environ, FEEDBACK_DB=self.path)
        env.start()
        self.addCleanup(env.stop)
        self.client = TestClient(app).__enter__()
        self.addCleanup(self.client.__exit__, None, None, None)

    def test_interest_is_separate_and_private(self):
        path = "/api/feedback/pilot"
        for email in ["alex@example.test","Alex@example.test"]:
            self.assertEqual(self.client.post(path,json={"email":email}).status_code,201)
        self.assertEqual(self.client.get(path).status_code,405)
        self.assertEqual(self.client.post(path,json={"email":"bad"}).status_code,422)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual(db.execute("SELECT count(*) FROM interest").fetchone()[0],1)
            self.assertEqual(db.execute("SELECT count(*) FROM feedback").fetchone()[0],0)

    def test_submit_private_feedback(self):
        payload = {"need": " Offline prompts ", "price": "4-7", "website": ""}
        self.assertEqual(self.client.post("/api/feedback", json=payload).status_code, 201)
        self.assertEqual(self.client.get("/api/feedback").status_code, 405)
        with closing(sqlite3.connect(self.path)) as db, db:
            self.assertEqual(db.execute("SELECT need,price FROM feedback").fetchall(),
                             [("Offline prompts", "4-7")])

    def test_validation_and_honeypot(self):
        for payload in [{"need": " "}, {"need": "x"*1201}, {"need": "idea", "price": "invalid"}]:
            self.assertEqual(self.client.post("/api/feedback", json=payload).status_code, 422)
        self.assertEqual(self.client.post("/api/feedback", json={"need": "a", "website": "spam"}).status_code, 201)
        self.assertEqual(self.client.post("/api/feedback", json={"need": "optional price"}).status_code, 201)
        with closing(sqlite3.connect(self.path)) as db, db:
            self.assertEqual(db.execute("SELECT need, price FROM feedback").fetchall(), [("optional price", "")])

    def test_burst_limit(self):
        with closing(sqlite3.connect(self.path)) as db, db:
            db.executemany("INSERT INTO feedback(need,price) VALUES('test','')", [()] * 60)
        response = self.client.post("/api/feedback", json={"need": "next"})
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.headers["Retry-After"], "60")
