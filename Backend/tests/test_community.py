import os
import tempfile
import unittest
from unittest.mock import patch
from fastapi.testclient import TestClient
from app.community import app, database


class CommunityTests(unittest.TestCase):
    def setUp(self):
        temp = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, COMMUNITY_DB=os.path.join(temp, "community.sqlite")))
        self.client = self.enterContext(TestClient(app))

    def test_thread(self):
        headers = {"X-Owner-Key": "a" * 32}
        post = self.client.post("/posts", json={"text": " One "}, headers=headers).json()
        self.assertEqual(post["text"], "One")
        path = "/posts/" + post["id"]
        replies = path + "/replies"
        self.assertEqual(self.client.post(replies, json={"text": "Two"}).status_code, 201)
        child = self.client.get(replies).json()[0]
        self.assertEqual(self.client.get("/posts", headers=headers).json(), [post])
        self.assertEqual(self.client.post("/posts/" + child["id"] + "/report").status_code, 204)
        self.assertFalse(self.client.get("/posts").json()[0]["owned"])
        self.assertEqual(self.client.delete(path).status_code, 403)
        self.assertEqual(self.client.delete(path, headers=headers).status_code, 204)
        self.assertEqual(self.client.get(replies).status_code, 404)
        with database() as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM reports").fetchone()[0], 0)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM messages").fetchone()[0], 0)

    def test_validation_and_limits(self):
        for text in ["  ", "x" * 2001]:
            self.assertEqual(self.client.post("/posts", json={"text": text}).status_code, 422)
        self.assertEqual(self.client.post("/posts/missing/replies", json={"text": "hey"}).status_code, 404)
        for i in range(12):
            self.assertEqual(self.client.post("/posts", json={"text": str(i)}).status_code, 201)
        self.assertEqual(self.client.post("/posts", json={"text": "again"}).status_code, 429)
        self.assertEqual(self.client.get("/posts").json()[0]["text"], "11")
