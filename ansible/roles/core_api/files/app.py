"""API du cœur bancaire : lit les comptes avec des identifiants PostgreSQL fournis par Vault."""

import json
import os
import threading
import time
import urllib.request

import psycopg2
from flask import Flask, jsonify

VAULT_ADDR = os.environ["VAULT_ADDR"]
DB_HOST = os.environ["DB_HOST"]
IDENTITY_URL = (
    "http://169.254.169.254/metadata/identity/oauth2/token"
    "?api-version=2018-02-01&resource=https://management.azure.com/"
)

app = Flask(__name__)
lock = threading.Lock()
credentials = {"expires": 0}


def request_json(url, headers=None, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, headers=headers or {})
    with urllib.request.urlopen(request, timeout=10) as response:
        return json.load(response)


def database_credentials():
    """Demande de nouveaux identifiants à Vault aux deux tiers de leur durée de vie."""
    with lock:
        if time.time() < credentials["expires"]:
            return credentials
        # L'identité de la machine Azure remplace tout secret stocké.
        identity = request_json(IDENTITY_URL, {"Metadata": "true"})["access_token"]
        login = request_json(f"{VAULT_ADDR}/v1/auth/azure/login", body={"role": "core-api", "jwt": identity})
        lease = request_json(
            f"{VAULT_ADDR}/v1/database/creds/core-api", {"X-Vault-Token": login["auth"]["client_token"]}
        )
        credentials.update(lease["data"], expires=time.time() + lease["lease_duration"] * 2 / 3)
        return credentials


@app.get("/accounts")
def accounts():
    login = database_credentials()
    connection = psycopg2.connect(
        host=DB_HOST,
        dbname="corebank",
        user=login["username"],
        password=login["password"],
        sslmode="require",
        connect_timeout=5,
    )
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT holder, kind, balance::text FROM accounts ORDER BY id")
            rows = [dict(zip(("holder", "kind", "balance"), row)) for row in cursor]
    finally:
        connection.close()
    return jsonify(accounts=rows, database_user=login["username"])


@app.get("/healthz")
def healthz():
    return jsonify(status="ok")
