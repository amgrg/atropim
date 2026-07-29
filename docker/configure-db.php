<?php
/**
 * Writes the PostgreSQL connection into AtroCore's data/config.php from the
 * environment that Railway injects, mirroring upstream's prepare-pim.php but:
 *   - reading credentials from env (Railway's managed Postgres) instead of a
 *     hard-coded "db" host, and
 *   - preserving any existing config (e.g. the isInstalled flag and admin
 *     settings written by the web installer) across redeploys.
 *
 * Credential resolution order:
 *   1. Explicit DB_HOST / DB_PORT / DB_NAME / DB_USER / DB_PASSWORD
 *   2. Railway Postgres defaults: PGHOST / PGPORT / PGDATABASE / PGUSER / PGPASSWORD
 *   3. DATABASE_URL (postgres://user:pass@host:port/dbname)
 *
 * If none are present the script exits quietly and AtroCore's web installer
 * will collect the database details interactively on first visit.
 */

$appDir = getenv('APP_DIR') ?: '/var/www/html';

function firstEnv(array $names): ?string
{
    foreach ($names as $name) {
        $value = getenv($name);
        if ($value !== false && $value !== '') {
            return $value;
        }
    }
    return null;
}

$host = firstEnv(['DB_HOST', 'PGHOST']);
$port = firstEnv(['DB_PORT', 'PGPORT']);
$name = firstEnv(['DB_NAME', 'PGDATABASE']);
$user = firstEnv(['DB_USER', 'PGUSER']);
$password = firstEnv(['DB_PASSWORD', 'PGPASSWORD']);

// Fall back to a single DATABASE_URL if the discrete vars are not set.
if ($host === null) {
    $url = firstEnv(['DATABASE_URL', 'DATABASE_PRIVATE_URL']);
    if ($url !== null) {
        $parts = parse_url($url);
        if ($parts !== false) {
            $host = $parts['host'] ?? null;
            $port = isset($parts['port']) ? (string) $parts['port'] : $port;
            $user = isset($parts['user']) ? rawurldecode($parts['user']) : $user;
            $password = isset($parts['pass']) ? rawurldecode($parts['pass']) : $password;
            if (!empty($parts['path'])) {
                $name = ltrim($parts['path'], '/');
            }
        }
    }
}

if ($host === null || $name === null || $user === null) {
    fwrite(STDERR, "[configure-db] No database env vars found; the web installer will ask for them.\n");
    exit(0);
}

require_once $appDir . '/vendor/autoload.php';
chdir($appDir);
set_include_path($appDir);

$app = new \Atro\Core\Application();
$config = $app->getContainer()->get('config');

$config->set('database', [
    'driver' => 'pdo_pgsql',
    'host' => $host,
    'port' => $port ?? '5432',
    'charset' => 'utf8',
    'dbname' => $name,
    'user' => $user,
    'password' => $password ?? '',
]);

// Chrome/Chromium runs unprivileged inside the container.
$config->set('useChromeNoSandbox', true);

$config->save();

fwrite(STDERR, "[configure-db] Database configuration written for host '{$host}', db '{$name}'.\n");
