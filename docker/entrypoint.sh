#!/usr/bin/env bash
# AtroPIM container entrypoint for Railway.
#
#   1. Bind Apache to Railway's dynamic $PORT
#   2. Relocate data/ + upload/ onto a persistent volume (if one is mounted)
#   3. Write the DB connection from the injected environment
#   4. Start cron (AtroCore scheduler) and Apache in the foreground
set -euo pipefail

APP_DIR="${APP_DIR:-/var/www/html}"
PORT="${PORT:-8080}"
DATA_VOLUME="${DATA_VOLUME:-/var/lib/atrocore}"

# ---------------------------------------------------------------------------
# 1. Bind Apache to $PORT
# ---------------------------------------------------------------------------
sed -ri "s/^Listen[[:space:]]+[0-9]+/Listen ${PORT}/" /etc/apache2/ports.conf
sed -ri "s/\*:[0-9]+/*:${PORT}/" /etc/apache2/sites-available/atrocore.conf

# ---------------------------------------------------------------------------
# 2. Persist data/ and upload/ on the mounted volume (falls back to
#    container-local storage when no Railway volume is attached).
# ---------------------------------------------------------------------------
mkdir -p "${DATA_VOLUME}"
for dir in data upload custom; do
    target="${DATA_VOLUME}/${dir}"
    mkdir -p "${target}"
    if [ ! -L "${APP_DIR}/${dir}" ]; then
        # Seed the volume from the image's copy on first boot only.
        if [ -d "${APP_DIR}/${dir}" ] && [ -z "$(ls -A "${target}" 2>/dev/null)" ]; then
            cp -a "${APP_DIR}/${dir}/." "${target}/" 2>/dev/null || true
        fi
        rm -rf "${APP_DIR}/${dir}"
        ln -s "${target}" "${APP_DIR}/${dir}"
    fi
done
chown -R www-data:www-data "${DATA_VOLUME}"

# ---------------------------------------------------------------------------
# 3. Configure the database connection from the environment
# ---------------------------------------------------------------------------
php /usr/local/bin/configure-db.php || echo "[entrypoint] DB configuration step skipped."

# Make sure the writable trees are owned by the web user.
chown -R www-data:www-data "${APP_DIR}/data" "${APP_DIR}/upload" "${APP_DIR}/custom" 2>/dev/null || true
chown -R www-data:www-data "${APP_DIR}/client" 2>/dev/null || true

# ---------------------------------------------------------------------------
# 4. Cron (AtroCore scheduler) + Apache
# ---------------------------------------------------------------------------
cat > /etc/cron.d/atrocore <<CRON
* * * * * www-data cd ${APP_DIR} && php console.php cron >> /proc/1/fd/1 2>&1
CRON
chmod 0644 /etc/cron.d/atrocore
crontab -u www-data /etc/cron.d/atrocore 2>/dev/null || true
service cron start 2>/dev/null || cron || true

echo "[entrypoint] AtroPIM starting — Apache listening on :${PORT}"
exec apache2-foreground
