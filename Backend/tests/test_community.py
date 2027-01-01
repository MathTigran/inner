import os
import tempfile
import unittest
from unittest.mock import patch
from fastapi.testclient import TestClient
from app.community import app, database
from app.review import review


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
        self.assertEqual(self.client.get("/posts").json(), [])
        self.assertTrue(post["pending"])
        review("approve", post["id"])
        post["pending"] = False
        replies = path + "/replies"
        self.assertEqual(self.client.post(replies, json={"text": "Two"}, headers=headers).status_code, 201)
        self.assertEqual(len(self.client.get(replies).json()), 1)
        child = self.client.get(replies, headers=headers).json()[0]
        self.assertFalse(child["pending"])
        self.assertFalse(self.client.get(replies).json()[0]["pending"])
        post["replyCount"] = 1
        self.assertEqual(self.client.get("/posts", headers=headers).json(), [post])
        self.assertEqual(self.client.post("/posts/" + child["id"] + "/report").status_code, 204)
        self.assertFalse(self.client.get("/posts").json()[0]["owned"])
        self.assertEqual(self.client.delete(path).status_code, 403)
        self.assertEqual(self.client.delete(path, headers=headers).status_code, 204)
        self.assertEqual(self.client.get(replies).status_code, 404)
        with database() as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM reports").fetchone()[0], 0)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM messages").fetchone()[0], 0)

    def test_anonymous_moderated_feed(self):
        a,b = ({"X-Owner-Key": c * 64} for c in "ab")
        self.assertEqual(self.client.post("/posts", json={"text":"missing key"}).status_code,403)
        post = self.client.post("/posts",headers=a,json={"text":"New note"}).json()
        path = "/posts/"+post["id"]
        self.assertEqual(self.client.get(path+"/replies",headers=b).status_code,404)
        review("approve",post["id"])
        other = self.client.get("/posts",headers=b).json()[0]
        self.assertEqual(set(other), {"id","text","intent","pending","owned","replyTo","replyCount"})
        self.assertFalse(other["owned"])
        self.assertEqual(self.client.delete(path,headers=b).status_code,403)
        self.assertEqual(self.client.post(path+"/block",headers=b).status_code,204)
        self.assertEqual(self.client.get("/posts",headers=b).json(),[])
        self.assertEqual(self.client.get(path+"/replies",headers=b).status_code,404)
        self.assertEqual(self.client.post(path+"/report").status_code,204)
        self.assertEqual(self.client.get("/posts").json(),[])
        review("approve",post["id"])
        self.assertEqual(len(self.client.get("/posts").json()),1)
        self.assertEqual(self.client.delete("/me",headers=a).status_code,204)
        self.assertEqual(self.client.get("/posts").json(),[])

    def test_public_comment_and_direct_response(self):
        a,b = ({"X-Owner-Key": c * 64} for c in "ab")
        def post(path, headers, **values):
            result = self.client.post(path, headers=headers, json=values)
            self.assertEqual(result.status_code,201)
            identifier = result.json()["id"]
            if path == "/posts":
                review("approve", identifier)
            return identifier
        one = post("/posts", a, text="Story")
        two = post("/posts", b, text="Different story")
        path = "/posts/"+one+"/replies"
        first = post(path, b, text="Comment")
        post(path, a, text="Public reply", replyTo=first)
        self.assertEqual(self.client.post("/posts/"+two+"/replies",headers=a,
            json={"text":"Wrong thread","replyTo":first}).status_code,404)
        public = self.client.get(path).json()
        self.assertEqual([x["text"] for x in public], ["Comment","Public reply"])
        self.assertEqual(public[1]["replyTo"],first)
        self.assertEqual(self.client.delete("/posts/"+first,headers=b).status_code,204)
        self.assertIsNone(self.client.get(path).json()[0]["replyTo"])

    def test_refresh_does_not_mix_readers_or_stale_comments(self):
        a,b = ({"X-Owner-Key": c * 64} for c in "ab")
        def watch(path):
            result = self.client.get(path, headers=b)
            self.assertEqual(result.status_code, 200)
            return {**b, "If-None-Match": result.headers["etag"]}
        before = watch("/posts")
        post = self.client.post("/posts", headers=a, json={"text":"Test"}).json()["id"]
        unchanged = self.client.get("/posts", headers=before)
        self.assertEqual(unchanged.status_code, 304)
        self.assertEqual(unchanged.content, b"")
        self.assertIn("no-store", unchanged.headers["cache-control"])
        self.assertEqual(self.client.get("/posts", headers={**before, **a}).json()[0]["id"],post)
        review("approve",post)
        self.assertEqual(self.client.get("/posts", headers=before).json()[0]["id"],post)
        root = watch("/posts")
        path = "/posts/"+post+"/replies"
        thread = watch(path)
        comment = self.client.post(path, headers=a, json={"text":"Test reply"}).json()["id"]
        self.assertEqual(self.client.get(path,headers=thread).status_code,200)
        self.assertEqual(self.client.get(path,headers=thread).json()[0]["id"],comment)
        self.assertEqual(self.client.get("/posts",headers=root).json()[0]["replyCount"],1)
        after = watch(path)
        self.client.delete("/posts/"+comment, headers=a)
        self.assertEqual(self.client.get(path,headers=after).json(),[])
        self.client.delete("/posts/"+post, headers=a)
        self.assertEqual(self.client.get(path,headers=after).status_code,404)

    def test_private_identity_and_validation(self):
        a,b = ({"X-Owner-Key": c * 64} for c in "ab")
        bad = self.client.post("/posts",headers=a,json={"text":"private-draft","name":"identity"})
        self.assertEqual(bad.status_code,422)
        self.assertNotIn("private-draft",bad.text)
        self.assertNotIn("identity",bad.text)
        for text in ("One","Two"):
            post = self.client.post("/posts", headers=a, json={"text":text}).json()
            review("approve",post["id"])
        for headers,own in [(a,True),(b,False),({},False)]:
            response = self.client.get("/posts",headers=headers)
            self.assertEqual(len(response.json()),2)
            for item in response.json():
                self.assertEqual(set(item),{"id","text","pending","replyTo","replyCount","intent","owned"})
                self.assertIs(item["owned"],own)
                self.assertNotIn(a["X-Owner-Key"],response.text)
        with database() as db:
            self.assertFalse(db.execute("SELECT 1 FROM sqlite_master WHERE name='activity'").fetchone())
            self.assertNotIn(a["X-Owner-Key"]," ".join(db.iterdump()))

    def test_validation_and_limits(self):
        self.client.headers.update({"X-Owner-Key": "c" * 64})
        for text in ["  ", "x" * 2001]:
            self.assertEqual(self.client.post("/posts", json={"text": text}).status_code, 422)
        self.assertEqual(self.client.post("/posts/missing/replies", json={"text": "hey"}).status_code, 404)
        for i in range(12):
            self.assertEqual(self.client.post("/posts", json={"text": str(i)}).status_code, 201)
        self.assertEqual(self.client.post("/posts", json={"text": "again"}).status_code, 429)
        self.assertEqual(self.client.get("/posts").json()[0]["text"], "11")
