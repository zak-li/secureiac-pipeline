"""Portail client : interroge le cœur bancaire par le VPN et compte les visites dans sa propre base."""

import json
import os
import urllib.request

import psycopg2
from flask import Flask, jsonify, render_template

CORE_API = os.environ["CORE_API"]
DB_HOST = os.environ["DB_HOST"]
CREDENTIALS_FILE = os.environ.get("CREDENTIALS_FILE", "/vault/secrets/db.json")

app = Flask(__name__)


def record_visit():
    # Relu à chaque connexion : Vault renouvelle ce fichier sans redémarrer l'application.
    with open(CREDENTIALS_FILE, encoding="utf-8") as file:
        login = json.load(file)
    connection = psycopg2.connect(
        host=DB_HOST, dbname="portal", user=login["username"], password=login["password"], connect_timeout=5
    )
    try:
        with connection, connection.cursor() as cursor:
            cursor.execute("INSERT INTO visits DEFAULT VALUES")
            cursor.execute("SELECT count(*) FROM visits")
            return cursor.fetchone()[0], login["username"]
    finally:
        connection.close()


def core_accounts():
    with urllib.request.urlopen(f"{CORE_API}/accounts", timeout=10) as response:
        return json.load(response)


@app.get("/")
def home():
    context = {"accounts": [], "core_user": None, "visits": None, "portal_user": None, "errors": []}
    try:
        core = core_accounts()
        context.update(accounts=core["accounts"], core_user=core["database_user"])
    except OSError:
        app.logger.exception("Cœur bancaire injoignable")
        context["errors"].append("Le cœur bancaire est injoignable.")
    try:
        context["visits"], context["portal_user"] = record_visit()
    except (OSError, psycopg2.Error):
        app.logger.exception("Base du portail indisponible")
        context["errors"].append("La base du portail est indisponible.")
    return render_template("index.html", **context), 503 if context["errors"] else 200


@app.get("/healthz")
def healthz():
    return jsonify(status="ok")


@app.after_request
def security_headers(response):
    response.headers["Content-Security-Policy"] = "default-src 'none'; style-src 'self'; frame-ancestors 'none'"
    response.headers["Strict-Transport-Security"] = "max-age=31536000"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response
