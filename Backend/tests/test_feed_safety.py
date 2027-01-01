import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from fastapi.testclient import TestClient
from app import community, review

spec = importlib.util.spec_from_file_location('operator_console',
    Path(__file__).resolve().parents[2]/'deploy/native/moderate.py')
console = importlib.util.module_from_spec(spec)
with patch.dict(sys.modules, community=community, review=review):
    spec.loader.exec_module(console)


class FeedSafetyTests(unittest.TestCase):
    def test_operator(self):
        for text in ['@example', 'contact@example.test', '+7 (000) 000-00-00',
                     'www.example.test', 'ｈｔｔｐｓ://example.test', 'код из смс',
                     'сдо\u200bхни', 'text\u202ereversed']:
            self.assertTrue(console.warnings(text))
        self.assertNotIn('\x1b',console.plain('text\x1b[2J'))
        self.assertFalse(console.warnings('Завтра в 15:00 встреча. Переживаю.'))
        with patch("builtins.input",return_value='YES'),patch("builtins.print"):
            self.assertFalse(console.confirm_approval("@example",False))
            self.assertFalse(console.confirm_approval("test",True))
        with patch("builtins.input",return_value=''),patch("builtins.print"):
            self.assertFalse(console.confirm_approval("test",False))

    def test_report_hides_comment_then_thread_for_third_reader(self):
        tmp=self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, COMMUNITY_DB=os.path.join(tmp,"test.sqlite")))
        client=self.enterContext(TestClient(community.app))
        author,reporter,reader=({"X-Owner-Key":s*64} for s in "abc")
        post=client.post('/posts',headers=author,json={'text':'test'}).json()['id']
        review.review('approve',post)
        thread='/posts/'+post
        path=thread+'/replies'
        comment=client.post(path,headers=author,json={'text':'reply'}).json()['id']
        self.assertEqual(len(client.get(path,headers=reader).json()),1)
        before=client.get(path,headers=reader)
        self.assertEqual(len(before.json()),1)
        self.assertEqual(client.post('/posts/'+comment+'/report',headers=reporter).status_code,204)
        result=client.get(path,headers={**reader,'If-None-Match':before.headers['etag']})
        self.assertEqual(result.status_code,200)
        self.assertEqual(result.json(),[])
        self.assertEqual(client.get('/posts',headers=reader).json()[0]['replyCount'],0)
        self.assertEqual(client.post(thread+'/report',headers=reporter).status_code,204)
        self.assertEqual(client.get('/posts',headers=reader).json(),[])
        self.assertEqual(client.get(path,headers=reader).status_code,404)


class InstantCommentTests(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, COMMUNITY_DB=os.path.join(tmp,"thread.sqlite")))
        self.client = self.enterContext(TestClient(community.app))
        self.a, self.b = ({"X-Owner-Key": c * 64} for c in "ab")
        post = self.client.post('/posts',headers=self.a,json={'text':'test'}).json()
        self.assertTrue(post['pending'])
        review.review('approve',post['id'])
        self.path='/posts/'+post['id']+'/replies'

    def test_instant_reply_visible_to_other_reader(self):
        c = self.client.post(self.path,headers=self.b,json={'text':'Согласен. Мне тоже помогла прогулка!'}).json()
        self.assertFalse(c['pending'])
        other = self.client.get(self.path,headers=self.a).json()[0]
        self.assertFalse(other['owned'])
        self.assertEqual(other['id'],c['id'])
        answer = self.client.post(self.path,headers=self.a,json={'text':'Thank you!', 'replyTo':c['id']})
        self.assertFalse(answer.json()['pending'])
        self.assertEqual(self.client.get(self.path,headers=self.b).json()[-1]['replyTo'],c['id'])
        with community.database() as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM pending').fetchone()[0],0)

    def test_refuse_without_saving_or_echoing(self):
        for body,reason in [('test@example.org','contact'),('https://example.org','contact'),
                            ('+7 (000) 000-00-00','contact'),('т ы и д и о т','conduct'),
                            ('kill yourself','conduct'),('сдoхни','conduct'),('abc\u202eabc','format'),
                            ('код из смс','spam'),('send money','spam'),('t.me/test','contact')]:
            with self.subTest(reason=reason):
                r=self.client.post(self.path,headers=self.b,json={'text':body})
                self.assertEqual((r.status_code,r.json()),(422,{'detail':reason}))
        self.assertEqual(self.client.get(self.path,headers=self.b).json(),[])
        with community.database() as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM messages').fetchone()[0],1)

    def test_check_unavailable(self):
        with patch.object(community,'rejection',side_effect=RuntimeError('sensitive')):
            r=self.client.post(self.path,headers=self.b,json={'text':'draft'})
        self.assertEqual((r.status_code,r.json()),(503,{'detail':'check_unavailable'}))
        self.assertEqual(self.client.get(self.path,headers=self.a).json(),[])

    def test_ordinary_text(self):
        for t in ['Сейчас 17:00. Выйду в 18:00.', 'I had a hard day. It helped to talk.',
                  'Спасибо за поддержку ❤️', 'Есть идея 👩‍💻', 'Как ты?', 'Мне сейчас очень тяжело']:
            self.assertIsNone(community.rejection(t))


class WithdrawalTests(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, COMMUNITY_DB=os.path.join(tmp, "reports.sqlite")))
        self.client = self.enterContext(TestClient(community.app))
        self.owner = {"X-Owner-Key": "x"*64}
        self.a, self.b = ({"X-Owner-Key": c*64, "X-Report-Receipt": str(community.uuid4())} for c in "ab")
        self.post = self.client.post("/posts", headers=self.owner, json={"text":"Example"}).json()["id"]
        self.flag = "/posts/"+self.post+"/report"
        review.review("approve", self.post)

    def test_only_own_receipt_and_only_last_withdrawal_restores(self):
        for headers in (self.a, self.a, self.b):
            self.assertEqual(self.client.post(self.flag, headers=headers).status_code, 204)
        wrong = dict(self.b, **{"X-Report-Receipt":self.a["X-Report-Receipt"]})
        self.assertEqual(self.client.delete(self.flag, headers=wrong).status_code, 404)
        self.assertEqual(self.client.delete(self.flag, headers=self.owner).status_code, 422)
        self.assertEqual(self.client.delete(self.flag, headers=self.a).status_code, 204)
        self.assertEqual(self.client.get("/posts").json(), [])
        self.assertEqual(self.client.delete(self.flag, headers=self.b).status_code, 204)
        self.assertEqual(len(self.client.get("/posts").json()), 1)

    def test_existing_reports_and_manual_queue_stay_hidden(self):
        with community.database() as db:
            db.execute("INSERT INTO reports VALUES (?)", (self.post,))
        self.client.post(self.flag, headers=self.a)
        self.assertEqual(self.client.delete(self.flag, headers=self.a).status_code, 204)
        self.assertEqual(self.client.get("/posts").json(), [])
        review.review("approve", self.post)
        with community.database() as db:
            db.execute("INSERT INTO pending VALUES (?)", (self.post,))
        self.client.post(self.flag, headers=self.a)
        self.assertEqual(self.client.delete(self.flag, headers=self.a).status_code, 204)
        self.assertEqual(self.client.get("/posts").json(), [])

    def test_comment_and_moderator_actions(self):
        path = "/posts/"+self.post+"/replies"
        comment = self.client.post(path, headers=self.owner, json={"text":"Comment"}).json()["id"]
        flag = "/posts/"+comment+"/report"
        self.client.post(flag, headers=self.a)
        self.assertEqual(self.client.get(path).json(), [])
        self.assertEqual(self.client.delete(flag, headers=self.a).status_code, 204)
        self.assertEqual(self.client.get("/posts").json()[0]["replyCount"], 1)
        self.client.post(flag, headers=self.a)
        review.review("remove", comment)
        self.assertEqual(self.client.delete(flag, headers=self.a).status_code, 404)
        self.assertEqual(self.client.get(path).json(), [])
        with community.database() as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM report_claims").fetchone()[0], 0)
