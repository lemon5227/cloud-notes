"""Integration tests: the real SQL against a real PostgreSQL.

They run when TEST_DATABASE_URL is set (the CI `test` job starts a
PostgreSQL service container and sets it). Locally, without it, they are
skipped, unless REQUIRE_DB=1, which turns the skip into a failure so that CI
can never pass silently without them.
"""
import os

import psycopg
import pytest

from app.store import PostgresNoteStore

URL = os.getenv("TEST_DATABASE_URL")

if not URL:
    if os.getenv("REQUIRE_DB") == "1":
        raise RuntimeError("REQUIRE_DB=1 but TEST_DATABASE_URL is not set")
    pytest.skip("TEST_DATABASE_URL not set", allow_module_level=True)


@pytest.fixture
def store():
    with psycopg.connect(URL) as conn:
        conn.execute("DROP TABLE IF EXISTS notes")
    store = PostgresNoteStore(URL)
    store.init_schema()
    return store


def test_add_and_list(store):
    store.add_note("first")
    store.add_note("second")
    assert [n.body for n in store.list_notes()] == ["second", "first"]


def test_notes_survive_a_new_store_and_schema_init(store):
    # What a redeployment does: a new process connects and runs the schema
    # again. CREATE TABLE IF NOT EXISTS must keep the existing rows.
    store.add_note("keep me")
    new_store = PostgresNoteStore(URL)
    new_store.init_schema()
    assert [n.body for n in new_store.list_notes()] == ["keep me"]


def test_delete(store):
    note = store.add_note("bye")
    store.delete_note(note.id)
    assert store.list_notes() == []


def test_database_rejects_empty_note(store):
    with pytest.raises(psycopg.errors.CheckViolation):
        store.add_note("")


def test_sql_injection_is_stored_as_text(store):
    store.add_note("x'); DROP TABLE notes; --")
    assert store.list_notes()[0].body == "x'); DROP TABLE notes; --"


def test_ping(store):
    assert store.ping() is True
    assert PostgresNoteStore("host=127.0.0.1 port=1 connect_timeout=1").ping() is False
