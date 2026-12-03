"""Operational commands.

python -m app.cli create-superadmin <username> "<full name>"   -> prints a one-time activation code
python -m app.cli purge-demo                                    -> deletes ALL demo schools/users/data
"""
import sys

from sqlalchemy import delete, select

from . import models as m
from .db import Base, SessionLocal, engine
from .main import seed_reference_data
from .routers.platform import create_pending_user


def create_superadmin(username: str, full_name: str):
    with SessionLocal() as db:
        seed_reference_data(db)
        u, code = create_pending_user(db, username, full_name)
        u.is_super = True
        db.commit()
        print(f"Super admin '{username}' created. One-time activation code: {code}")


def purge_demo():
    with SessionLocal() as db:
        demo_schools = [s.id for s in db.scalars(select(m.School).where(m.School.is_demo.is_(True)))]
        demo_users = [u.id for u in db.scalars(select(m.User).where(m.User.is_demo.is_(True)))]
        lib_items = [i.id for i in db.scalars(select(m.LibraryItem).where(m.LibraryItem.school_id.in_(demo_schools)))]
        db.execute(delete(m.LibraryFile).where(m.LibraryFile.item_id.in_(lib_items)))
        db.execute(delete(m.AnnouncementRead).where(m.AnnouncementRead.user_id.in_(demo_users)))
        for t in reversed(Base.metadata.sorted_tables):
            cols = t.c.keys()
            if "school_id" in cols:
                db.execute(t.delete().where(t.c.school_id.in_(demo_schools)))
            for uc in ("user_id", "teacher_user_id", "sender_id", "recipient_id"):
                if uc in cols:
                    db.execute(t.delete().where(t.c[uc].in_(demo_users)))
        db.execute(delete(m.User).where(m.User.id.in_(demo_users)))
        db.execute(delete(m.School).where(m.School.id.in_(demo_schools)))
        db.commit()
        print(f"Removed {len(demo_schools)} demo schools and {len(demo_users)} demo users.")


if __name__ == "__main__":
    Base.metadata.create_all(engine)
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "create-superadmin" and len(sys.argv) >= 4:
        create_superadmin(sys.argv[2], sys.argv[3])
    elif cmd == "purge-demo":
        purge_demo()
    else:
        print(__doc__)
