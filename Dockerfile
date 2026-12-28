# Imagen base: PHP 7.4 con PHP-FPM sobre Alpine Linux (liviano)
# La variante Debian (php:7.4-fpm) ya no se puede construir:
# Debian 11 terminó su soporte y sus paquetes de seguridad dan 404.
FROM php:7.4-fpm-alpine

# 1) Librerías que PHP necesita para FUNCIONAR (se quedan en la imagen)
# 2) Herramientas para COMPILAR las extensiones (se borran al final con apk del)
RUN apk add --no-cache \
        git unzip \
        libpq libpng libjpeg-turbo freetype libzip icu-libs icu-data-full oniguruma \
    && apk add --no-cache --virtual .build-deps $PHPIZE_DEPS \
        postgresql-dev libpng-dev libjpeg-turbo-dev freetype-dev libzip-dev icu-dev oniguruma-dev \
    && docker-php-ext-configure gd --with-freetype --with-jpeg \
    && docker-php-ext-install -j$(nproc) pdo_pgsql pgsql gd zip intl mbstring bcmath opcache \
    && apk del .build-deps

# Composer: la misma versión que usas en la PC y en el servidor
COPY --from=composer:2.10.3 /usr/bin/composer /usr/bin/composer

# Configuración propia de PHP
COPY docker/php/php.ini /usr/local/etc/php/conf.d/zz-app.ini

WORKDIR /var/www/html