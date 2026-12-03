import os

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from sqlalchemy import select, text

from . import models as m
from .config import settings
from .db import Base, SessionLocal, engine
from .routers import academic, auth, comms, platform, school_admin, sync
from .security import DEFAULT_ROLE_PERMISSIONS, PERMISSIONS, ROLES

from contextlib import asynccontextmanager


@asynccontextmanager
async def lifespan(_app):
    init_db()
    yield


app = FastAPI(lifespan=lifespan, title="School Administration Assistant API — مساعد الإدارة المدرسية والمعلم المتميز",
              version="1.0.0", docs_url="/api/docs", openapi_url="/api/openapi.json")
app.add_middleware(GZipMiddleware, minimum_size=800)  # low-bandwidth friendly
app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["*"], allow_headers=["*"])


@app.middleware("http")
async def security_headers(request: Request, call_next):
    resp = await call_next(request)
    resp.headers["X-Content-Type-Options"] = "nosniff"
    resp.headers["X-Frame-Options"] = "DENY"
    resp.headers["Referrer-Policy"] = "no-referrer"
    if settings.env == "production":
        resp.headers["Strict-Transport-Security"] = "max-age=31536000"
    return resp


for r in (auth.router, platform.router, school_admin.router, academic.router, comms.router, sync.router):
    app.include_router(r)


@app.get("/api/health")
def health():
    try:
        with engine.connect() as c:
            c.execute(text("SELECT 1"))
        db_ok = True
    except Exception:
        db_ok = False
    return JSONResponse({"status": "ok" if db_ok else "degraded", "database": db_ok, "env": settings.env,
                         "demo_mode": settings.demo_mode, "server_time": m.now().isoformat()},
                        status_code=200 if db_ok else 503)


def seed_reference_data(db):
    for code, (ar, en) in ROLES.items():
        if not db.get(m.Role, code):
            db.add(m.Role(code=code, name_ar=ar, name_en=en))
    for code, desc in PERMISSIONS.items():
        if not db.get(m.Permission, code):
            db.add(m.Permission(code=code, description=desc))
    db.flush()
    for role, perms in DEFAULT_ROLE_PERMISSIONS.items():
        for p in perms:
            if not db.scalar(select(m.RolePermission).where(m.RolePermission.school_id.is_(None),
                             m.RolePermission.role_code == role, m.RolePermission.permission_code == p)):
                db.add(m.RolePermission(role_code=role, permission_code=p, allowed=True))
    db.commit()


def init_db(create_tables: bool = True):
    if create_tables and os.getenv("AUTO_CREATE_TABLES", "true") == "true":
        Base.metadata.create_all(engine)  # production should use `alembic upgrade head`
    with SessionLocal() as db:
        seed_reference_data(db)
        if settings.demo_mode:
            from .seed_demo import seed_demo
            seed_demo(db)
        elif settings.env == "production":
            # Safety: refuse to run with demo accounts present in production.
            demo = db.scalar(select(m.User).where(m.User.is_demo.is_(True), m.User.status == "active"))
            if demo:
                raise RuntimeError("Demo accounts exist in a production database. Run `python -m app.cli purge-demo`.")


_admin_dir = os.getenv("ADMIN_DASHBOARD_DIR", os.path.join(os.path.dirname(__file__), "..", "..", "admin_dashboard"))
if os.path.isdir(_admin_dir):
    app.mount("/admin", StaticFiles(directory=_admin_dir, html=True), name="admin")

    @app.get("/")
    def root():
        return RedirectResponse("/admin/")
