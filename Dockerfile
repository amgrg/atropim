# AtroPIM on Railway
#
# Builds an AtroPIM (AtroCore + PIM module) image from the official
# "skeleton-pim-no-demo" project, mirroring the upstream atrocore/docker
# build but adapted for Railway (single web service + managed PostgreSQL,
# dynamic $PORT, DB credentials injected at runtime).
#
# Upstream reference: https://github.com/atrocore/docker
FROM php:8.4-apache-bookworm

# ---------------------------------------------------------------------------
# System packages + PHP extensions required by AtroCore/AtroPIM
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        git \
        cron \
        zip \
        unzip \
        ca-certificates \
        postgresql-client \
        libpng-dev \
        libjpeg62-turbo-dev \
        libfreetype6-dev \
        libwebp-dev \
        libzip-dev \
        libonig-dev \
        libicu-dev \
        libldap2-dev \
        libpq-dev \
        libmagickwand-dev \
    && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
    && docker-php-ext-configure ldap --with-libdir=lib/"$(uname -m)"-linux-gnu \
    && docker-php-ext-install -j"$(nproc)" \
        pdo_pgsql \
        pgsql \
        gd \
        zip \
        exif \
        ftp \
        sockets \
        mbstring \
        bcmath \
        intl \
        opcache \
        ldap \
    # imagick is best-effort: PECL builds against PHP 8.4 can be flaky and
    # AtroCore falls back to GD, so a failure here must not break the image.
    && (pecl install imagick && docker-php-ext-enable imagick \
        || echo "WARNING: imagick could not be installed; continuing with GD only") \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# PHP runtime configuration (PIM datasets and imports need generous limits)
# ---------------------------------------------------------------------------
RUN { \
        echo "memory_limit = -1"; \
        echo "max_execution_time = 0"; \
        echo "max_input_time = -1"; \
        echo "upload_max_filesize = 512M"; \
        echo "post_max_size = 512M"; \
        echo "date.timezone = UTC"; \
    } > /usr/local/etc/php/conf.d/zz-atrocore.ini \
    && cp /usr/local/etc/php/php.ini-production /usr/local/etc/php/php.ini

# ---------------------------------------------------------------------------
# Apache configuration
# ---------------------------------------------------------------------------
# Force exactly one MPM: mod_php requires prefork, and the image can end up
# with both mpm_prefork and mpm_event loaded ("More than one MPM loaded").
RUN a2dismod mpm_event mpm_worker 2>/dev/null || true \
    && a2enmod mpm_prefork rewrite headers \
    && a2dissite 000-default
COPY docker/atrocore.conf /etc/apache2/sites-available/atrocore.conf
RUN a2ensite atrocore

# ---------------------------------------------------------------------------
# Build the AtroPIM application from the official skeleton
# ---------------------------------------------------------------------------
ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_MEMORY_LIMIT=-1 \
    APP_DIR=/var/www/html

# Clone the PIM skeleton (no demo data) and pull in AtroCore + the PIM/import/
# export modules via the composer.phar that ships with the skeleton.
# SKELETON_VARIANT can be overridden at build time, e.g. "pim" for demo data.
# NOTE: work from /var/www (the parent), because removing /var/www/html while
# it is the current working directory breaks the shell ("Unable to read
# current working directory").
ARG SKELETON_VARIANT=pim-no-demo
WORKDIR /var/www
RUN rm -rf /var/www/html && \
    git clone --depth 1 "https://github.com/atrocore/skeleton-${SKELETON_VARIANT}.git" html && \
    cd html && \
    (php composer.phar self-update 2>/dev/null || true) && \
    php composer.phar update --no-interaction --no-progress
WORKDIR /var/www/html

# ---------------------------------------------------------------------------
# Entrypoint + DB configuration helper
# ---------------------------------------------------------------------------
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY docker/configure-db.php /usr/local/bin/configure-db.php
RUN chmod +x /usr/local/bin/entrypoint.sh

# File ownership so the web server and CLI/cron can write to data/ and upload/
RUN chown -R www-data:www-data /var/www/html

EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
