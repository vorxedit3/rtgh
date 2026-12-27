# Discord Bot Installer

A complete Flask web app that lets Discord server administrators install your bot through Discord's official OAuth2 flow.

## Important limitation

Discord bots cannot accept normal `discord.gg` invite links. The bot is added through OAuth2, and a server administrator must explicitly approve the installation. This project does not automate user accounts or scrape invite links.

## Included files

- `app.py` - Flask application and OAuth2 callback handling
- `templates/` - web interface pages
- `static/style.css` - responsive styling
- `install.sh` - one-command VPS installer
- `Dockerfile` and `docker-compose.yml` - container deployment
- `.env.example` - configuration template
- `requirements.txt` - Python dependencies
- `README.md` - setup and deployment guide

## Discord setup

1. Create an application at https://discord.com/developers/applications
2. Open **Bot** and create the bot user.
3. Copy the **Application ID** and **Client Secret**.
4. Open **OAuth2 > General** and add this redirect:
   `https://your-domain.com/callback`
5. Keep the bot's name fixed in the application settings.

## Install on a VPS

Upload the project to the server, then run:

```bash
cd discord-oauth-installer
chmod +x install.sh
sudo bash install.sh
```

The installer checks the project files, installs Docker if needed, asks for your Discord credentials, generates a secure Flask key, creates `.env`, builds the container, and waits for the health check.

## Manual Docker install

```bash
cp .env.example .env
nano .env
docker compose up -d --build
```

The app listens on port `8000`.

## Environment variables

| Variable | Purpose |
|---|---|
| `DISCORD_CLIENT_ID` | Discord application ID |
| `DISCORD_CLIENT_SECRET` | Discord application client secret |
| `DISCORD_REDIRECT_URI` | Public callback URL ending in `/callback` |
| `FLASK_SECRET_KEY` | Long random session-signing key |
| `BOT_PERMISSIONS` | Discord permission integer; `2048` is Send Messages |
| `DATABASE_PATH` | SQLite path; use `/data/installs.db` in Docker |
| `COOKIE_SECURE` | Keep `true` behind HTTPS |
| `PORT` | Local Flask port when not using Gunicorn |

## Put it behind HTTPS

Use Nginx or Caddy as a reverse proxy to `http://127.0.0.1:8000`, then enable TLS. The public callback URL in Discord must exactly match `DISCORD_REDIRECT_URI`.

Example Nginx configuration:

```nginx
server {
    listen 80;
    server_name your-domain.com;

    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
```

Then run `certbot --nginx` to enable HTTPS.

## Endpoints

- `/` - installation form
- `/invite` - validates server ID and redirects to Discord OAuth2
- `/callback` - exchanges the code and records the install
- `/healthz` - container health check

## Security

- OAuth `state` protects the callback from CSRF.
- The client secret stays server-side.
- Server IDs are validated as numeric.
- `.env` is excluded from Git and Docker images.
- The bot only joins servers after administrator approval.

## Troubleshooting

View logs:

```bash
docker compose logs -f web
```

Restart:

```bash
docker compose restart web
```

Rebuild after changing code:

```bash
docker compose up -d --build
```
