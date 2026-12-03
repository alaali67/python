import os
import sys
import tempfile

_tmp = tempfile.mkdtemp()
os.environ["APP_ENV"] = "test"
os.environ["DATABASE_URL"] = os.environ.get("TEST_DATABASE_URL", f"sqlite:///{_tmp}/test.db")
os.environ["STORAGE_DIR"] = f"{_tmp}/files"
os.environ["DEMO_MODE"] = "true"
os.environ["SECRET_KEY"] = "test-secret-key-not-for-production"
from cryptography.fernet import Fernet  # noqa: E402
os.environ["BACKUP_KEY"] = Fernet.generate_key().decode()
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.security import login_limiter  # noqa: E402

PW = "Demo@2026"


@pytest.fixture(scope="session")
def client():
    with TestClient(app) as c:
        yield c


@pytest.fixture(autouse=True)
def _no_rate_limit():
    login_limiter.reset()


def login(client, username, device="dev-1"):
    r = client.post("/api/auth/login", json={"username": username, "password": PW, "device_id": device})
    assert r.status_code == 200, r.text
    data = r.json()
    return {"Authorization": f"Bearer {data['access_token']}"}, data


@pytest.fixture(scope="session")
def ids(client):
    h, d = login(client, "math_teacher")
    school_a = d["schools"][0]["id"]
    hb, db_ = login(client, "arabic_teacher")
    school_b = db_["schools"][0]["id"]
    return {"A": school_a, "B": school_b}
