"""Run a synthetic fixture on the Mac loopback interface for simulator UI tests."""
import os
import tempfile
from pathlib import Path
import sys
import uvicorn
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Backend"))
from app.community import app
from app.review import review

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as test_dir:
        os.environ["COMMUNITY_DB"] = str(Path(test_dir) / "fixture.sqlite")
        with TestClient(app) as client:
            response = client.post("/posts", json={"text":"Fictional story. My one free evening turned into a list of chores. How do you switch off?"},
                                   headers={"X-Owner-Key":"fixture-only-" * 4})
            response.raise_for_status()
            post = response.json()["id"]
            review("approve", post)
            comment = client.post("/posts/"+post+"/replies", json={"text":"I try to leave one hour unplanned."},
                                  headers={"X-Owner-Key":"reply-only-" * 4})
            review("approve", comment.json()["id"])
        uvicorn.run(app, host="127.0.0.1", port=18742, access_log=False)
