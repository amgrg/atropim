# AtroPIM on Railway

Deploy [AtroPIM](https://github.com/atrocore/atropim) — the open-source Product
Information Management (PIM) system built on AtroCore — to
[Railway](https://railway.com) from this repository.

This repo contains only the deployment recipe. At build time it pulls the
official AtroCore + PIM modules from the
[`skeleton-pim-no-demo`](https://github.com/atrocore/skeleton-pim-no-demo)
project via Composer, so you always get an up-to-date AtroPIM without vendoring
its source here.

## What's in here

| File | Purpose |
| --- | --- |
| `Dockerfile` | Builds a PHP 8.4 + Apache image and installs AtroPIM from the official skeleton. |
| `docker/entrypoint.sh` | Binds Apache to Railway's `$PORT`, persists data on a volume, writes the DB config, starts cron + Apache. |
| `docker/configure-db.php` | Writes the PostgreSQL connection into `data/config.php` from the injected environment. |
| `docker/atrocore.conf` | Apache virtual host for the app. |
| `railway.json` | Tells Railway to build from the `Dockerfile`. |
| `.env.example` | The variables to map from the Railway PostgreSQL service. |

## Requirements

AtroCore is resource-hungry — the project recommends **2 vCPU / 4 GB RAM**
minimum. On Railway that means a paid plan for anything beyond a quick trial;
the free/trial tier may OOM during the schema build.

## Deploy (web UI)

1. **Push this repo to GitHub** (or use the Railway CLI, below).
2. In Railway: **New Project → Deploy from GitHub repo**, and pick this repo.
   Railway detects `railway.json` and builds the `Dockerfile`. The first build
   takes a few minutes (Composer resolves AtroCore + all modules).
3. **Add a database:** in the project, **New → Database → PostgreSQL**.
4. **Give the web service the DB credentials.** Open the AtroPIM service →
   **Variables** and add either the single URL:

   ```
   DATABASE_URL = ${{Postgres.DATABASE_URL}}
   ```

   …or the discrete variables:

   ```
   DB_HOST     = ${{Postgres.PGHOST}}
   DB_PORT     = ${{Postgres.PGPORT}}
   DB_NAME     = ${{Postgres.PGDATABASE}}
   DB_USER     = ${{Postgres.PGUSER}}
   DB_PASSWORD = ${{Postgres.PGPASSWORD}}
   ```

   (`${{Postgres.*}}` are Railway
   [reference variables](https://docs.railway.com/guides/variables#reference-variables) —
   change `Postgres` if you named the database service differently.)
5. **Add a persistent volume** (recommended): AtroPIM service →
   **Settings → Volumes → Add**, mount path `/var/lib/atrocore`. This keeps
   `data/` (config, cache) and `upload/` (product images and files) across
   redeploys. Without it those are wiped on every deploy.
6. **Expose the app:** AtroPIM service → **Settings → Networking → Generate
   Domain**. Railway sets `$PORT`; the container binds Apache to it
   automatically.
7. **Finish setup in the browser.** Open the generated URL. Because the DB
   connection is pre-filled from your variables, AtroCore's installer only needs
   you to create the **admin account**, then it builds the schema. Log in and
   start using AtroPIM.

## Deploy (Railway CLI)

```bash
npm i -g @railway/cli
railway login
railway init                       # create a project
railway add --database postgres    # provision PostgreSQL
# map the DB variables on the service (Dashboard → Variables), then:
railway up                         # build & deploy this repo
railway domain                     # get a public URL
```

## How it works

- **Build:** the `Dockerfile` installs the PHP extensions AtroCore needs
  (`pdo_pgsql`, `gd`, `intl`, `zip`, `ldap`, `imagick`, …), clones the PIM
  skeleton, and runs Composer to pull AtroCore, PIM, Import and Export modules.
- **Runtime:** `entrypoint.sh` rewrites Apache's port to `$PORT`, relocates
  `data/`, `upload/` and `custom/` onto the volume, writes the DB connection
  from your environment (see `configure-db.php`), starts the AtroCore scheduler
  via `cron` (`php console.php cron`), and runs Apache in the foreground.
- **Config is regenerated safely:** on each boot the DB block in
  `data/config.php` is refreshed from the environment while the installer's
  `isInstalled` flag and other settings are preserved, so redeploys and Postgres
  credential rotation don't force a reinstall.

## Configuration reference

| Variable | Default | Notes |
| --- | --- | --- |
| `PORT` | set by Railway | Apache listen port. |
| `DATABASE_URL` | — | `postgres://user:pass@host:port/db`. Used if `DB_*`/`PG*` are unset. |
| `DB_HOST` / `PGHOST` | — | Database host. |
| `DB_PORT` / `PGPORT` | `5432` | Database port. |
| `DB_NAME` / `PGDATABASE` | — | Database name. |
| `DB_USER` / `PGUSER` | — | Database user. |
| `DB_PASSWORD` / `PGPASSWORD` | — | Database password. |
| `DATA_VOLUME` | `/var/lib/atrocore` | Mount a Railway volume here to persist data. |

You can build **with demo data** instead by setting the build arg
`SKELETON_VARIANT=pim` (Railway service → Settings → Build → Build args), which
uses the `skeleton-pim` project.

## Notes & caveats

- **PostgreSQL only.** This recipe wires up Postgres (AtroCore's recommended
  database), matching the official Docker image.
- **First build is slow** and memory-heavy because Composer resolves the whole
  module tree — this is expected.
- If `imagick` fails to compile for PHP 8.4 during the build, the image logs a
  warning and continues with GD; image handling still works.
- This is a community deployment recipe, not an official AtroCore product. For
  production hardening see the
  [AtroCore installation docs](https://help.atrocore.com/installation-and-maintenance/installation).
