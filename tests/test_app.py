"""Unit tests: the Flask routes with an in-memory store, no database needed."""
import pytest

from app import HEADING, create_app
from app.store import MemoryNoteStore


@pytest.fixture
def store():
    return MemoryNoteStore()


@pytest.fixture
def client(store):
    app = create_app(store)
    app.config["APP_VERSION"] = "3f9c1e2"
    return app.test_client()


def test_home_page_shows_the_heading_and_version(client):
    response = client.get("/")
    assert response.status_code == 200
    assert f"<h1>{HEADING}</h1>" in response.text
    assert "<code>3f9c1e2</code>" in response.text


def test_heading_is_my_notes():
    # The live demo changes this heading; update this test together with it.
    assert HEADING == "Cloud Notes"


def test_add_note_redirects_and_shows_the_note(client, store):
    response = client.post("/notes", data={"body": "buy milk"})
    assert response.status_code == 303
    assert len(store.notes) == 1
    assert "buy milk" in client.get("/").text


def test_newest_note_comes_first(client):
    client.post("/notes", data={"body": "first"})
    client.post("/notes", data={"body": "second"})
    page = client.get("/").text
    assert page.index("second") < page.index("first")


@pytest.mark.parametrize("body", ["", "   ", "x" * 501])
def test_invalid_note_is_rejected(client, store, body):
    assert client.post("/notes", data={"body": body}).status_code == 400
    assert store.notes == []


def test_note_is_html_escaped(client):
    client.post("/notes", data={"body": "<script>alert(1)</script>"})
    page = client.get("/").text
    assert "<script>alert(1)</script>" not in page
    assert "&lt;script&gt;" in page


def test_delete_note(client, store):
    client.post("/notes", data={"body": "temporary"})
    note_id = store.notes[0].id
    assert client.post(f"/notes/{note_id}/delete").status_code == 303
    assert store.notes == []


def test_healthz_ok_when_database_answers(client):
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.text == "ok\n"


def test_healthz_fails_when_database_is_down():
    client = create_app(MemoryNoteStore(healthy=False)).test_client()
    assert client.get("/healthz").status_code == 503


def test_version_endpoint_returns_the_version(client):
    response = client.get("/version")
    assert response.status_code == 200
    assert response.text.strip() == "3f9c1e2"


def test_unknown_path_is_404(client):
    assert client.get("/nope").status_code == 404
