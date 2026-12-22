import os
import unittest
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)
body = dict(operation="analyze", lang="en", text="example")
headers = {"Authorization": "Bearer test"}


@patch.dict(os.environ, PROXY_TOKEN="test", OPENAI_API_KEY="dummy")
class ProxyTests(unittest.TestCase):
    def test_denied(self):
        self.assertEqual(client.post("/reflect", json=body).status_code, 401)

    def test_validation(self):
        result = client.post("/reflect", headers=headers, json=dict(body, lang="xx"))
        self.assertEqual(result.status_code, 422)
        self.assertNotIn("example", result.text)

    @patch("httpx.AsyncClient.post")
    def test_bad_output(self, post):
        post.return_value = httpx.Response(200, json={}, request=httpx.Request("POST", "https://example.com"))
        self.assertEqual(client.post("/reflect", headers=headers, json=body).status_code, 502)

    @patch("httpx.AsyncClient.post")
    def test_safety(self, post):
        import json
        answer = dict(summary="help", action="a", observation="", memory="m",
                      danger=True, category=4, question="")
        result = {"choices": [{"message": {"content": json.dumps(answer)}}]}
        post.return_value = httpx.Response(200, json=result, request=httpx.Request("POST", "https://example.com"))
        response = client.post("/reflect", headers=headers, json=body)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["memory"], "")
        self.assertFalse(post.call_args.kwargs["json"]["store"])
