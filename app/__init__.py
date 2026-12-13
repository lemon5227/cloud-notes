"""Cloud Notes: a small notes web application.

Routes:
  GET  /                    the page: form + saved notes, newest first
  POST /notes               save a note, then redirect to /
  POST /notes/<id>/delete   delete a note, then redirect to /
  GET  /healthz             "ok" if the app AND the database answer, else 503
  GET  /version             the version (Git commit SHA) baked into the image

gunicorn starts it with `app:create_app()` (see the Dockerfile).
"""
import os

from flask import Flask, abort, redirect, render_template, request, url_for

from .store import MAX_LENGTH, PostgresNoteStore, conninfo_from_env

HEADING = "Cloud Notes"


def create_app(store=None):
    app = Flask(__name__)
    app.config["APP_VERSION"] = os.getenv("APP_VERSION", "dev")

    if store is None:
        store = PostgresNoteStore(conninfo_from_env())
        store.init_schema()
    app.config["STORE"] = store

    @app.get("/")
    def index():
        return render_template(
            "index.html",
            heading=HEADING,
            notes=store.list_notes(),
            version=app.config["APP_VERSION"],
            max_length=MAX_LENGTH,
        )

    @app.post("/notes")
    def add_note():
        body = request.form.get("body", "").strip()
        if not body or len(body) > MAX_LENGTH:
            abort(400, f"A note must have 1 to {MAX_LENGTH} characters.")
        store.add_note(body)
        # Post/Redirect/Get: refreshing the page does not submit the form again.
        return redirect(url_for("index"), code=303)

    @app.post("/notes/<int:note_id>/delete")
    def delete_note(note_id):
        store.delete_note(note_id)
        return redirect(url_for("index"), code=303)

    @app.get("/healthz")
    def healthz():
        if store.ping():
            return "ok\n", 200, {"Content-Type": "text/plain; charset=utf-8"}
        return "database unavailable\n", 503, {"Content-Type": "text/plain; charset=utf-8"}

    @app.get("/version")
    def version():
        return app.config["APP_VERSION"] + "\n", 200, {"Content-Type": "text/plain; charset=utf-8"}

    return app
