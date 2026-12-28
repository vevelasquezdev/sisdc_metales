# Servidor VPS para dc_mecanica

Guía de cómo se instaló **dc_mecanica** en un VPS con Ubuntu, los problemas que aparecieron y cómo se resolvieron. Sirve para repetir la instalación en otro servidor (por ejemplo, Hostinger) y para alojar más apps en el mismo VPS.

> **Este archivo está en git: nunca escribas aquí contraseñas, claves, el contenido del `.env` ni la IP del servidor.** Donde haga falta, se usa `IP_SERVIDOR` como marcador.

---

## 1. Estado actual (diciembre 2026)

| Dato | Valor |
|---|---|
| Servidor de prueba | Vultr, Santiago (Chile). Plan `vc2-1c-2gb`: 1 vCPU, 2 GB RAM, 55 GB SSD, $10/mes cobrado por hora |
| Nombre del servidor | `compute-vlady-01` |
| URL de prueba | `https://prueba.sdcmetales.com` |
| Dominio principal | `sdcmetales.com`, sigue en **SiteGround** (app en producción, correo y DNS) |
| Pago Vultr | Prepago con PayPal. **Si el saldo se acaba, el servidor se suspende y luego se elimina** |
| Decisión pendiente | Pasar a **Hostinger KVM 2** (2 vCPU, 8 GB, Asheville) para alojar varias apps |

### Versiones

| Componente | Servidor | PC local (Laragon) |
|---|---|---|
| Ubuntu | 22.04 LTS x64 | — |
| PHP | 7.4.33 (ppa:ondrej/php) | 7.4.19 |
| Laravel | 8.35.1 | 8.35.1 |
| PostgreSQL | 18.7 (repositorio oficial PGDG) | 18 |
| Composer | 2.10.3 (versión fija) | 2.10.3 |
| Nginx | el de Ubuntu 22.04 | — |

Que el último número de PHP sea distinto (7.4.33 frente a 7.4.19) no importa: para la compatibilidad cuenta el **7.4**.

---

## 2. Elección del proveedor (resumen)

| Proveedor | Resultado |
|---|---|
| Oracle Cloud Free | Cuenta creada, pero **"Out of host capacity"** en Santiago, tanto para ARM como para AMD Micro. Quedó guardado el stack `dc-mecanica-micro` en Resource Manager para reintentar con **Apply** |
| Google Cloud | Pedía un prepago de S/ 100 y un VPS fijo salía muy caro. Descartado |
| Vultr | **Usado para la prueba.** La tarjeta fue rechazada directamente; se pagó con **PayPal** |
| Hostinger KVM 2 | ~$207 por 24 meses con IGV y cupón, **sin** el backup diario de pago (trae backups semanales gratis). **Renueva a $14.99/mes.** Asheville: ~110 ms desde Arequipa |
| Hetzner | Muy estable, pero en EE. UU. cuesta de 2 a 4 veces más por los mismos recursos |
| Contabo | Barato y no sube el precio al renovar, pero el rendimiento es irregular y el soporte lento |

Latencia medida desde Arequipa: Vultr Santiago **52 ms** de ping (~190 ms al cargar el login). Asheville ~110 ms. Para una app de gestión, la diferencia apenas se nota.

---

## 3. Instalación paso a paso

> Al pegar en la terminal SSH, **pega un comando a la vez**. Si aparecen caracteres como `[200~`, borra la línea con `Ctrl+U` y vuelve a pegar.
> Cuando aparezca la **pantalla morada** de "reiniciar servicios", pulsa **Enter**.

### 3.1 Conectarse por SSH (desde PowerShell en la PC)

```powershell
ssh -o ServerAliveInterval=60 -i "$env:USERPROFILE\.ssh\vultr_dc.key" root@IP_SERVIDOR
```

La clave privada debe tener permisos solo para tu usuario:

```powershell
icacls "$env:USERPROFILE\.ssh\vultr_dc.key" /inheritance:r /grant:r "$($env:USERNAME):(R)"
```

Para salir sin apagar el servidor: `exit`. **Nunca uses `shutdown` ni `poweroff`**: apagado sigue cobrando y la web deja de funcionar.

### 3.2 Sistema base

```bash
apt update && apt upgrade -y
timedatectl set-timezone America/Lima
```

**Swap:** primero revisa si ya existe uno. Vultr traía un `/swapfile` de 5.3 GB.

```bash
free -h
swapon --show
```

Si no hay swap (crea uno de 2 GB):

```bash
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
```

Para que use la RAM primero y el swap solo en emergencias:

```bash
echo 'vm.swappiness=10' >> /etc/sysctl.conf
sysctl -p
```

### 3.3 Firewall

Hay que permitir **OpenSSH antes** de activar el firewall; si no, te quedas fuera del servidor.

```bash
apt install -y software-properties-common curl unzip git ufw
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
ufw status
```

### 3.4 Nginx

```bash
apt install -y nginx
systemctl enable nginx
```

Comprobación: `http://IP_SERVIDOR` debe mostrar "Welcome to nginx!".

### 3.5 PHP 7.4

```bash
add-apt-repository -y ppa:ondrej/php
apt update
apt install -y php7.4-fpm php7.4-cli php7.4-pgsql php7.4-gd php7.4-zip php7.4-mbstring php7.4-xml php7.4-curl php7.4-bcmath php7.4-intl
php -v
```

### 3.6 PostgreSQL 18

```bash
apt install -y postgresql-common
/usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y
apt install -y postgresql-18
sudo -u postgres psql -c "SELECT version();"
```

Base de datos y usuario. La contraseña se escribe solo en el servidor; **no se anota aquí**.

```bash
sudo -u postgres psql -c "CREATE USER dc_user WITH PASSWORD 'CLAVE';"
sudo -u postgres psql -c "CREATE DATABASE dc_mecanica OWNER dc_user;"
```

### 3.7 Composer (versión fija 2.10.3, la misma de la PC)

```bash
cd ~
curl -sS https://getcomposer.org/installer -o composer-setup.php
php composer-setup.php --install-dir=/usr/local/bin --filename=composer --version=2.10.3
rm composer-setup.php
```

**No ejecutes `composer self-update`**: podría instalar una versión que ya no soporte PHP 7.4. Ejecuta Composer como `www-data`, no como root.

### 3.8 Clave de GitHub (deploy key, una por repositorio)

GitHub **no permite usar la misma deploy key en dos repositorios**. Por eso cada app tiene su propia clave y un alias de host.

```bash
ssh-keygen -t ed25519 -C "vps-dc_mecanica" -f ~/.ssh/deploy_dc_mecanica -N ""
cat >> ~/.ssh/config <<'EOF'
Host github-dc_mecanica
    HostName github.com
    User git
    IdentityFile ~/.ssh/deploy_dc_mecanica
    IdentitiesOnly yes
EOF
cat ~/.ssh/deploy_dc_mecanica.pub
```

Copia la clave pública en **GitHub → repositorio → Settings → Deploy keys → Add deploy key**, sin marcar *Allow write access*. Luego prueba la conexión:

```bash
ssh -T git@github-dc_mecanica
```

### 3.9 Descargar el proyecto e instalar dependencias

```bash
git clone git@github-dc_mecanica:vevelasquezdev/sisdc_metales.git /var/www/dc_mecanica
git config --global --add safe.directory /var/www/dc_mecanica
mkdir -p /var/www/.cache /var/www/.config
chown -R www-data:www-data /var/www/dc_mecanica /var/www/.cache /var/www/.config
cd /var/www/dc_mecanica
sudo -u www-data composer install --no-dev --optimize-autoloader
```

### 3.10 Restaurar la base de datos

Sube el backup desde la PC:

```powershell
scp -i "$env:USERPROFILE\.ssh\vultr_dc.key" "C:\ruta\al\archivo.backup" root@IP_SERVIDOR:/root/
```

Restaura **una sola vez**, sobre una base **vacía**:

```bash
sudo -u postgres pg_restore --no-owner --no-privileges --role=dc_user --single-transaction -d dc_mecanica < /root/ARCHIVO.backup
sudo -u postgres psql -d dc_mecanica -c "\dt"
```

- `--no-owner --no-privileges --role=dc_user`: los backups de SiteGround traen dueños (`uxzyu1hcnmnyk`, `root`) que no existen en el VPS. Así todo queda a nombre de `dc_user`.
- `--single-transaction`: o se restaura todo o nada.
- Si sale "already exists", la base no estaba vacía. Bórrala y créala de nuevo (`DROP DATABASE` / `CREATE DATABASE ... OWNER dc_user`) y vuelve a restaurar.

### 3.11 Archivo `.env`

Copia el `.env` de la PC para conservar el **mismo `APP_KEY`** (cifra los códigos de doble factor de Jetstream):

```powershell
scp -i "$env:USERPROFILE\.ssh\vultr_dc.key" "c:\laragon\www\dc_mecanica\.env" root@IP_SERVIDOR:/var/www/dc_mecanica/.env
```

En el servidor (`nano /var/www/dc_mecanica/.env`) cambia solo esto:

```
APP_ENV=production
APP_DEBUG=false
APP_URL=https://prueba.sdcmetales.com
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=dc_mecanica
DB_USERNAME=dc_user
DB_PASSWORD=(la del paso 3.6)
```

**`APP_DEBUG=false` es obligatorio en producción**: con `true`, un error mostraría las contraseñas en pantalla.

```bash
chown www-data:www-data /var/www/dc_mecanica/.env
chmod 640 /var/www/dc_mecanica/.env
sudo -u www-data php artisan migrate:status
```

### 3.12 Preparar Laravel

```bash
cd /var/www/dc_mecanica
chmod -R 775 storage bootstrap/cache
sudo -u www-data php artisan storage:link
sudo -u www-data php artisan config:cache
sudo -u www-data php artisan view:cache
```

Cada vez que cambies el `.env`, vuelve a ejecutar `config:cache`.

**Sobre `storage:link`:** los controladores guardan los archivos con `->move('storage/...')`, una ruta relativa a `public/`. En el servidor, `public/storage` es un **enlace** a `storage/app/public`, así que los archivos subidos terminan en **`storage/app/public`**. En la PC local, `public/storage` es una carpeta normal.

### 3.13 Sitio en Nginx

`/etc/nginx/sites-available/dc_mecanica`:

```nginx
server {
    listen 80;
    server_name prueba.sdcmetales.com;

    root /var/www/dc_mecanica/public;
    index index.php;

    client_max_body_size 20M;
    charset utf-8;

    access_log /var/log/nginx/dc_mecanica.access.log;
    error_log  /var/log/nginx/dc_mecanica.error.log;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php7.4-fpm.sock;
    }

    location ~ /\.(?!well-known) {
        deny all;
    }
}
```

```bash
ln -s /etc/nginx/sites-available/dc_mecanica /etc/nginx/sites-enabled/
rm /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx
```

### 3.14 Subdominio y SSL

1. En **SiteGround → DNS Zone Editor → A → "Crear nueva"**: nombre `prueba`, IPv4 = `IP_SERVIDOR`, TTL de 1 hora.
   **No modifiques los registros existentes** (`sdcmetales.com`, `www`, MX, TXT, `mail`): son el sitio principal y el correo.
2. Cuando el subdominio ya apunte al servidor:

```bash
apt install -y certbot python3-certbot-nginx
certbot --nginx -d prueba.sdcmetales.com
certbot renew --dry-run
```

El certificado dura 90 días y se renueva solo. Certbot agrega también la redirección de http a https.

### 3.15 Ajustes de PHP-FPM (para unos 20 usuarios)

Por defecto PHP-FPM atiende **solo 5 peticiones a la vez**.

```bash
sed -i 's/^pm.max_children = .*/pm.max_children = 12/; s/^pm.start_servers = .*/pm.start_servers = 3/; s/^pm.min_spare_servers = .*/pm.min_spare_servers = 2/; s/^pm.max_spare_servers = .*/pm.max_spare_servers = 5/; s/^;*pm.max_requests = .*/pm.max_requests = 500/' /etc/php/7.4/fpm/pool.d/www.conf
sed -i 's/^upload_max_filesize = .*/upload_max_filesize = 20M/; s/^post_max_size = .*/post_max_size = 20M/; s/^memory_limit = .*/memory_limit = 256M/' /etc/php/7.4/fpm/php.ini
systemctl restart php7.4-fpm
```

`max_children = 12` es para 2 GB de RAM. Con 8 GB y varias apps, usa un pool por app (ver la sección 6).

---

## 4. Backups

### Qué respaldar

| Qué | ¿Backup? | Motivo |
|---|---|---|
| Base de datos | ✅ | Todos los datos |
| `storage` (sin `storage/framework`) | ✅ | Incluye `storage/app/public` = `public/storage`: imágenes de órdenes, cotizaciones, **PDF y planos CAD (.dwg) de productos**, fotos de usuarios, QR de pago. **No están en git ni en la base de datos** (la base solo guarda el nombre del archivo). También incluye los logs |
| `.env` | ✅ | Contraseñas y `APP_KEY`; no está en git |
| Código, `vendor/`, `storage/framework` | ❌ | Están en git o se regeneran |

En el servidor, `public/storage` es un **enlace** a `storage/app/public`. Al respaldar `storage` ya se incluyen esos archivos; no hace falta respaldar `public/storage` aparte.

### Script diario (en el servidor se conservan los 3 últimos)

`/root/backup_dc.sh`:

```bash
#!/bin/bash
set -e
FECHA=$(date +%Y-%m-%d_%H%M)
APP=/var/www/dc_mecanica
DEST=/root/backups
mkdir -p $DEST

# 1. Base de datos
sudo -u postgres pg_dump -Fc dc_mecanica > $DEST/dc_mecanica_db_$FECHA.backup

# 2. Archivos: storage + .env (+ public/storage si es carpeta real y no enlace)
EXTRA=""
if [ -d $APP/public/storage ] && [ ! -L $APP/public/storage ]; then EXTRA="public/storage"; fi
tar -czf $DEST/dc_mecanica_archivos_$FECHA.tar.gz -C $APP --exclude=storage/framework storage .env $EXTRA

# 3. Conservar solo los 3 ultimos de cada tipo
ls -1t $DEST/dc_mecanica_db_*.backup | tail -n +4 | xargs -r rm -f
ls -1t $DEST/dc_mecanica_archivos_*.tar.gz | tail -n +4 | xargs -r rm -f

echo "$(date '+%Y-%m-%d %H:%M') backup OK" >> $DEST/backup.log
```

```bash
chmod 700 /root/backup_dc.sh
/root/backup_dc.sh && ls -lh /root/backups
(crontab -l 2>/dev/null | grep -v backup_dc.sh; echo "0 23 * * * /root/backup_dc.sh >> /root/backups/backup.log 2>&1") | crontab -
crontab -l
```

La hora del cron es la del servidor (America/Lima). `0 23 * * *` = todos los días a las 11:00 p. m. El historial queda en `/root/backups/backup.log`.

### Copia fuera del servidor (desde la PC)

Un backup que solo está dentro del servidor no sirve si el servidor se pierde.

```powershell
New-Item -ItemType Directory -Force "C:\Users\User\Desktop\DC_METALES\backups_vps" | Out-Null
scp -i "$env:USERPROFILE\.ssh\vultr_dc.key" "root@IP_SERVIDOR:/root/backups/*" "C:\Users\User\Desktop\DC_METALES\backups_vps\"
```

En la PC conviene guardar unos 30 días. El `.tar.gz` ya está comprimido y Windows 11 lo abre directamente.

En Hostinger, además, hay **backups semanales gratis** del servidor completo. Restaurar uno devuelve **todas** las apps a esa fecha, así que no reemplaza el backup diario por app.

---

## 5. Actualizar la app en el servidor (después de un `git push`)

```bash
cd /var/www/dc_mecanica
git pull
chown -R www-data:www-data /var/www/dc_mecanica
sudo -u www-data composer install --no-dev --optimize-autoloader
sudo -u www-data php artisan migrate --force
sudo -u www-data php artisan config:cache
sudo -u www-data php artisan view:cache
```

`git pull` se ejecuta como **root**, porque la deploy key está en `/root/.ssh`. Después, `chown` devuelve los archivos a `www-data`.

---

## 6. Varias apps en el mismo VPS (plan)

Apps previstas: `dc_mecanica`, `ocean_sistema`, `mdcc_sistema`, `cevicheria_sistema`.

| Elemento | Organización |
|---|---|
| Carpetas | `/var/www/<app>` |
| Nginx | Un archivo por app en `sites-available`, con su propio subdominio o dominio y su certificado SSL |
| PHP | Varias versiones a la vez con ppa:ondrej (`php7.4-fpm`, `php8.1-fpm`, …). Cada app con su **propio pool de FPM** (usuario, socket, `pm = ondemand`), para que una app sin uso no consuma RAM y una que falle no afecte a las demás |
| Composer | Uno solo; se ejecuta con la versión de PHP de cada app, por ejemplo `php8.1 /usr/local/bin/composer install` |
| PostgreSQL | **Un solo PostgreSQL 18**, con una base de datos y un usuario por app. Ajustar `shared_buffers` de 1 a 2 GB con 8 GB de RAM. No conviene instalar varias versiones de PostgreSQL |
| GitHub | Una deploy key y un alias por repositorio (`github-ocean_sistema`, etc.) |
| Backups | Un script por app (su base y su `storage/app/public`) |

Recursos estimados para las 4 apps: de 3 a 4.5 GB de RAM en uso fuerte. Con 2 vCPU y 8 GB alcanza. Lo que primero se queda corto es la **CPU**, al generar PDF o Excel a la vez. Si el *load average* pasa de 2 de forma sostenida, toca subir de plan.

---

## 7. Migrar el dominio principal `sdcmetales.com` al VPS (checklist)

1. Decidir primero el servidor definitivo (para no migrar dos veces).
2. Probar todo en el subdominio de prueba: login, órdenes, PDF, Excel, QR, boleta PNG, subida de imágenes y planos, y backups.
3. **Un día antes:** bajar a 1 hora el TTL de los registros A de `sdcmetales.com` y `www` en SiteGround. Copiar los archivos subidos (`public/storage` de SiteGround) al VPS.
4. **El día del cambio** (de noche):
   1. Avisar a los usuarios.
   2. Sacar el backup final de la base de datos y de los archivos en SiteGround.
   3. Restaurar en el VPS sobre una base vacía.
   4. Nginx: `server_name sdcmetales.com www.sdcmetales.com;`. `.env`: `APP_URL=https://sdcmetales.com` y luego `config:cache`.
   5. Cambiar **solo** los 2 registros A a la IP del VPS. **No tocar MX, TXT ni `mail`.**
   6. Cuando el dominio ya apunte al VPS: `certbot --nginx -d sdcmetales.com -d www.sdcmetales.com`.
5. Dejar SiteGround intacto 1 o 2 semanas para poder volver atrás. **No cancelar SiteGround** mientras ahí estén el correo y el DNS.

---

## 8. Problemas encontrados y soluciones

| Problema | Causa | Solución |
|---|---|---|
| Oracle: "Out of host capacity" | No había capacidad gratuita en Santiago | Usar otro proveedor. Queda el stack guardado para reintentar |
| Vultr: "Please fund your account" / tarjeta rechazada | Cuenta sin saldo; Vultr rechazaba la tarjeta peruana | Pagar desde Vultr con **PayPal** (misma tarjeta asociada en PayPal) |
| La imagen por defecto era Ubuntu 26.10 | Valor por defecto del formulario | Elegir **22.04 LTS** (PHP 7.4 vía ondrej) |
| `[200~git: command not found` | Caracteres que agrega el pegado en la terminal | Pegar un comando a la vez |
| "Do not run Composer as root" | Composer ejecutado como root | `sudo -u www-data composer ...` |
| `composer install`: "lock file is not up to date" | `setasign/fpdf` y `fpdi` no estaban en `composer.lock`; `intervention/image` se usaba (está en `config/app.php`) pero faltaba en `composer.json` | Se agregaron y se fijaron las versiones (commit `dd1eb53`) |
| Backup de producción y logs subidos a GitHub | `.gitignore` incompleto | Se ampliaron las reglas y se quitaron del repositorio (commit `cdde73a`). **Siguen en el historial de git** |
| `pg_restore`: "already exists" (160 errores) | La restauración se ejecutó dos veces | Borrar y crear la base, y restaurar una sola vez con `--single-transaction` |
| `https://prueba...` no abría | Faltaba el certificado en el VPS (el de SiteGround solo sirve allá) | Certbot |

---

## 9. Comandos útiles

```bash
df -h /                      # espacio en disco
free -h                      # RAM y swap
htop                         # CPU y procesos en vivo (salir con q)
uptime                       # carga promedio (con 1 vCPU, más de 1.0 sostenido = saturado)
tail -n 30 /var/www/dc_mecanica/storage/logs/laravel.log
tail -n 20 /var/log/nginx/dc_mecanica.error.log
systemctl status nginx php7.4-fpm postgresql --no-pager
```

**Cobro en Vultr:** se cobra por cada hora que el servidor **existe**, esté encendido o apagado, con un tope de $10 al mes. Solo deja de cobrar con **Destroy**, que borra todo.

---

## 10. Pendientes

- [ ] Probar todo en `https://prueba.sdcmetales.com` (PDF, Excel, QR, boleta PNG, subidas).
- [ ] Copiar los archivos subidos de SiteGround (`public/storage`) al servidor.
- [ ] Automatizar la copia de los backups a la PC o a Google Drive.
- [ ] Confirmar si el repositorio de GitHub es privado. Si es público, limpiar del historial el backup y los logs (`git filter-repo` + force push).
- [ ] Decidir el proveedor definitivo (Hostinger KVM 2) y la fecha de migración del dominio principal.
- [ ] Al terminar con Vultr: descargar los backups y luego **Destroy**.
- [ ] A futuro: actualizar a PHP 8.1+ y a una versión de Laravel con soporte (PHP 7.4 ya no recibe parches de seguridad).
