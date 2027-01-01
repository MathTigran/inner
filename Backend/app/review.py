"""Operator-only CLI. Never exposed as an HTTP route."""
import argparse
import json
from uuid import UUID

if __package__:
    from .community import database
else:
    from community import database


def review(action, identifier):
    with database() as db:
        if action == "list":
            rows = db.execute("""
                SELECT m.id, m.parent, m.text, r.id IS NOT NULL AS reported
                FROM messages m
                LEFT JOIN reports r ON r.id=m.id
                LEFT JOIN pending p ON p.id=m.id
                WHERE p.id IS NOT NULL OR r.id IS NOT NULL ORDER BY m.rowid
            """)
            for row in rows:
                print(json.dumps(dict(row), ensure_ascii=False))
            return
        if not identifier:
            raise ValueError("Provide the reviewed message UUID")
        if action == "remove":
            db.execute("DELETE FROM messages WHERE id=?", (str(identifier),))
        elif action == "approve":
            db.execute("DELETE FROM pending WHERE id=?", (str(identifier),))
            db.execute("DELETE FROM reports WHERE id=?", (str(identifier),))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["list","approve","remove"])
    parser.add_argument("identifier", type=UUID, nargs="?")
    args = parser.parse_args()
    review(args.action, args.identifier)
