import os
import secrets
import sqlite3
from datetime import datetime, timezone
from urllib.parse import urlencode

import requests
from dotenv import load_dotenv
from flask import Flask, redirect, render_template, request, session, url_for

load_dotenv()

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET_KEY") or secrets.token_hex(32)
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    SESSION_COOKIE_SECURE=os.environ.get("COOKIE_SECURE", "true").lower() == "true",
)

CLIENT_ID = os.environ.get("DISCORD_CLIENT_ID", "")
CLIENT_SECRET = os.environ.get("DISCORD_CLIENT_SECRET", "")
REDIRECT_URI = os.environ.get("DISCORD_REDIRECT_URI", "")
BOT_PERMISSIONS = os.environ.get("BOT_PERMISSIONS", "2048")
DATABASE_PATH = os.environ.get("DATABASE_PATH", "installs.db")


def init_db():
    with sqlite3.connect(DATABASE_PATH) as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS installs (
                guild_id TEXT PRIMARY KEY,
                installed_at TEXT NOT NULL
            )
            """
        )


def save_install(guild_id):
    with sqlite3.connect(DATABASE_PATH) as conn:
        conn.execute(
            "INSERT OR REPLACE INTO installs (guild_id, installed_at) VALUES (?, ?)",
            (guild_id, datetime.now(timezone.utc).isoformat()),
        )


def install_count():
    try:
        with sqlite3.connect(DATABASE_PATH) as conn:
            return conn.execute("SELECT COUNT(*) FROM installs").fetchone()[0]
    except sqlite3.Error:
        return 0


@app.get("/")
def index():
    return render_template(
        "index.html",
        configured=bool(CLIENT_ID and CLIENT_SECRET and REDIRECT_URI),
        install_count=install_count(),
    )


@app.get("/invite")
def invite():
    guild_id = request.args.get("guild_id", "").strip()
    if not guild_id.isdigit():
        return render_template("error.html", message="Enter a valid numeric Discord server ID."), 400
    if not (CLIENT_ID and CLIENT_SECRET and REDIRECT_URI):
        return render_template("error.html", message="The app is not configured. Check the .env file."), 500

    state = secrets.token_urlsafe(32)
    session["oauth_state"] = state
    session["guild_id"] = guild_id

    params = {
        "client_id": CLIENT_ID,
        "permissions": BOT_PERMISSIONS,
        "scope": "bot applications.commands",
        "guild_id": guild_id,
        "disable_guild_select": "true",
        "redirect_uri": REDIRECT_URI,
        "response_type": "code",
        "state": state,
    }
    return redirect("https://discord.com/oauth2/authorize?" + urlencode(params))


@app.get("/callback")
def callback():
    if request.args.get("error"):
        return render_template("error.html", message="Authorization was cancelled."), 400

    state = request.args.get("state", "")
    expected_state = session.pop("oauth_state", None)
    guild_id = session.pop("guild_id", None)

    if not expected_state or not secrets.compare_digest(state, expected_state):
        return render_template("error.html", message="Invalid OAuth state. Please try again."), 400

    code = request.args.get("code", "")
    if not code or not guild_id:
        return render_template("error.html", message="Missing authorization code."), 400

    response = requests.post(
        "https://discord.com/api/oauth2/token",
        data={
            "client_id": CLIENT_ID,
            "client_secret": CLIENT_SECRET,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": REDIRECT_URI,
        },
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        timeout=15,
    )

    if response.status_code != 200:
        return render_template("error.html", message="Discord rejected the authorization. Please try again."), 400

    save_install(guild_id)
    return render_template("success.html", guild_id=guild_id)


@app.get("/healthz")
def healthz():
    return {"status": "ok"}, 200


init_db()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8000")), debug=False)
