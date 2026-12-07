"""Where the notes live.

Two implementations of the same small interface:

- PostgresNoteStore: the real one, used in the container. Plain SQL with
  psycopg 3, one short connection per operation.
- MemoryNoteStore: a list in memory, used by the unit tests so that they
  need no database.
"""
import os
from dataclasses import dataclass
from datetime import datetime, timezone

import psycopg

# Runs at start-up. IF NOT EXISTS makes it safe to run on every deployment:
# the table and its rows survive, a new container only reconnects to them.
SCHEMA = """
CREATE TABLE IF NOT EXISTS notes (
    id         SERIAL PRIMARY KEY,
    body       TEXT        NOT NULL CHECK (length(body) BETWEEN 1 AND 500),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
)
"""

MAX_LENGTH = 500


@dataclass
class Note:
    id: int
    body: str
    created_at: datetime


def conninfo_from_env(env=os.environ):
    """Build the connection string from the variables Compose passes in.

    The password comes from db.env on the VM (written there by OpenTofu's
    cloud-init), never from the image or the Git repository.
    """
    return psycopg.conninfo.make_conninfo(
        host=env.get("POSTGRES_HOST", "localhost"),
        port=env.get("POSTGRES_PORT", "5432"),
        dbname=env.get("POSTGRES_DB", "notes"),
        user=env.get("POSTGRES_USER", "notes"),
        password=env.get("POSTGRES_PASSWORD", ""),
        connect_timeout=5,
    )


class PostgresNoteStore:
    def __init__(self, conninfo):
        self.conninfo = conninfo

    def _connect(self):
        # The `with` block commits on success and closes the connection.
        return psycopg.connect(self.conninfo)

    def init_schema(self):
        with self._connect() as conn:
            conn.execute(SCHEMA)

    def list_notes(self, limit=100):
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT id, body, created_at FROM notes "
                "ORDER BY created_at DESC, id DESC LIMIT %s",
                (limit,),
            ).fetchall()
        return [Note(*row) for row in rows]

    def add_note(self, body):
        # %s placeholders: psycopg sends the value separately from the SQL
        # text, so a note cannot inject SQL.
        with self._connect() as conn:
            row = conn.execute(
                "INSERT INTO notes (body) VALUES (%s) RETURNING id, body, created_at",
                (body,),
            ).fetchone()
        return Note(*row)

    def delete_note(self, note_id):
        with self._connect() as conn:
            conn.execute("DELETE FROM notes WHERE id = %s", (note_id,))

    def ping(self):
        """True if the database answers; used by /healthz."""
        try:
            with self._connect() as conn:
                conn.execute("SELECT 1")
            return True
        except psycopg.Error:
            return False


class MemoryNoteStore:
    """Same interface as PostgresNoteStore, kept in a list (tests only)."""

    def __init__(self, healthy=True):
        self.notes = []
        self.healthy = healthy

    def init_schema(self):
        pass

    def list_notes(self, limit=100):
        return sorted(self.notes, key=lambda n: (n.created_at, n.id), reverse=True)[:limit]

    def add_note(self, body):
        note = Note(len(self.notes) + 1, body, datetime.now(timezone.utc))
        self.notes.append(note)
        return note

    def delete_note(self, note_id):
        self.notes = [n for n in self.notes if n.id != note_id]

    def ping(self):
        return self.healthy
