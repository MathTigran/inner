"""Serve the product page and local forms on loopback. Never publishes files."""
from pathlib import Path
import os
import sys
import uvicorn
from contextlib import asynccontextmanager
from fastapi import FastAPI, Request
from fastapi.staticfiles import StaticFiles
from fastapi.responses import RedirectResponse,Response
from fastapi.middleware.trustedhost import TrustedHostMiddleware

root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root / "Backend"))
os.umask(0o077)
data = root/".inner-pilot"/"local-preview"
data.mkdir(parents=True,exist_ok=True)
os.environ["FEEDBACK_DB"] = str(data/"feedback.sqlite")
os.environ["COMMUNITY_DB"] = str(data/"community.sqlite")
from app.feedback import app as feedback, lifespan as feedback_lifespan
from app.community import app as community, lifespan as community_lifespan

@asynccontextmanager
async def startup(app):
    async with feedback_lifespan(feedback), community_lifespan(community):
        yield

app = FastAPI(lifespan=startup,docs_url=None,redoc_url=None,openapi_url=None)
app.mount("/api/community",community)
app.include_router(feedback.router)

app.add_middleware(TrustedHostMiddleware, allowed_hosts=["127.0.0.1","localhost"])

@app.middleware("http")
async def local(request: Request, call_next):
    if request.headers.get("origin") not in (None,"http://127.0.0.1:8765","http://localhost:8765"):
        return Response(status_code=403)
    result = await call_next(request)
    result.headers["Cache-Control"]="no-store"
    result.headers["Referrer-Policy"]="no-referrer"
    result.headers["X-Frame-Options"]="DENY"
    result.headers["X-Robots-Tag"]="noindex"
    return result

@app.get("/site/")
def previous_path():
    return RedirectResponse("/")

@app.get("/preview-status")
def status():
    return {"site":"inner-showcase"}

app.mount("/", StaticFiles(directory=root/"docs",html=True))

if __name__ == "__main__":
    uvicorn.run(app,host="127.0.0.1",port=8765,access_log=False,proxy_headers=False)
