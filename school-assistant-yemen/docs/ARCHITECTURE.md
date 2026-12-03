# Architecture

```
 Android app (Flutter)                Central server (Docker)                Desktop
 ┌────────────────────┐   HTTPS/JSON  ┌───────────────────────────┐          ┌──────────────┐
 │ UI (AR/EN, RTL)    │◀────────────▶ │ FastAPI  /api/*           │◀────────▶│ Admin web UI │
 │ Repo (offline-1st) │   gzip        │  auth · RBAC · tenancy    │  HTTPS   │ /admin/      │
 │ SQLite + op queue  │               │  sync push/pull · audit   │          └──────────────┘
 │ SyncEngine         │               │ PostgreSQL · file storage │
 └────────────────────┘               └───────────────────────────┘
```

## Decisions
| Decision | Why |
|---|---|
| Flutter (Dart) for Android | Native rendering, good Arabic/RTL support, one codebase; not a WebView |
| FastAPI + SQLAlchemy 2 + Alembic | Small, fast, typed, auto OpenAPI docs, cheap to host |
| PostgreSQL (SQLite for demo/tests) | Robust relational DB with composite foreign keys for tenant isolation |
| UUID string primary keys | Devices create records offline without collisions |
| Composite FKs `(id, school_id)` | The DATABASE refuses cross-school references (tested) |
| Desktop = responsive web app served by the backend | Works on any Windows PC with a browser; no install; prints Arabic A4 via the browser |
| Single generic local `records` table + `pending_ops` queue on device | Simple, durable, indexed by entity/class/ref/day |
| Server is the authority | Every pushed operation is re-validated (permissions, ranges, versions) |

## Multi-tenancy
Every school-owned table has `school_id`. Every school endpoint is `/api/schools/{school_id}/…`; the dependency `school_ctx` verifies an active membership + active school, computes permissions (role defaults + per-school overrides) and the teacher's assignment scope. Super admins are not members of schools, so they cannot read student records by default.

## «البعد الرابع» integration layer (to be verified)
The specification's desktop environment could not be identified with certainty. The documented REST API (`docs/openapi.json`) and CSV/Excel import/export are the integration surface. Before committing to it, verify: exact product name and version, ability to call HTTPS/REST APIs, external DB connectivity (ODBC to PostgreSQL), import/export formats, printing, Windows compatibility. Microsoft Access must not be used as the shared internet database; if Access is required locally, it should import/export through the API or CSV only.
