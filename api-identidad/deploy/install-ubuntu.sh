#!/usr/bin/env bash
# Instala api-identidad en Ubuntu y lo deja escuchando en el puerto 4600.
# Uso (en el servidor, desde la carpeta api-identidad):
#   sudo bash deploy/install-ubuntu.sh
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Ejecuta con sudo: sudo bash deploy/install-ubuntu.sh"
  exit 1
fi

SRC="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="${APP_DIR:-/opt/crediapp/api-identidad}"
SERVICE_NAME="crediapp-api-identidad"

if ! command -v node >/dev/null 2>&1; then
  echo "No hay Node. En Ubuntu 22.04/24.04:"
  echo "  sudo apt-get update && sudo apt-get install -y nodejs npm"
  echo "Hace falta Node 18 o superior (node -v)."
  exit 1
fi

NODE_MAJOR="$(node -p "process.versions.node.split('.')[0]")"
if [[ "${NODE_MAJOR}" -lt 18 ]]; then
  echo "Node $(node -v) es muy viejo. Instala Node 18 o superior."
  exit 1
fi

if ! id crediapp >/dev/null 2>&1; then
  useradd --system --home /opt/crediapp --shell /usr/sbin/nologin crediapp
fi

mkdir -p /opt/crediapp
mkdir -p "${APP_DIR}"

if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete \
    --exclude node_modules \
    --exclude .env \
    "${SRC}/" "${APP_DIR}/"
else
  cp -a "${SRC}/." "${APP_DIR}/"
  rm -rf "${APP_DIR}/node_modules"
fi

if [[ ! -f "${APP_DIR}/.env" ]]; then
  cp "${APP_DIR}/.env.example" "${APP_DIR}/.env"
fi

# El servicio de producción queda fijo en 4600.
if grep -q '^PORT=' "${APP_DIR}/.env"; then
  sed -i 's/^PORT=.*/PORT=4600/' "${APP_DIR}/.env"
else
  echo 'PORT=4600' >> "${APP_DIR}/.env"
fi
if grep -q '^HOST=' "${APP_DIR}/.env"; then
  sed -i 's/^HOST=.*/HOST=0.0.0.0/' "${APP_DIR}/.env"
else
  echo 'HOST=0.0.0.0' >> "${APP_DIR}/.env"
fi

NODE_BIN="$(command -v node)"
sed "s|^ExecStart=.*|ExecStart=${NODE_BIN} src/index.js|" \
  "${APP_DIR}/deploy/crediapp-api-identidad.service" \
  > "/etc/systemd/system/${SERVICE_NAME}.service"

cd "${APP_DIR}"
npm ci --omit=dev

chown -R crediapp:crediapp /opt/crediapp
chmod 640 "${APP_DIR}/.env"

systemctl daemon-reload
systemctl enable --now "${SERVICE_NAME}"

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q 'Status: active'; then
  ufw allow 4600/tcp
fi

echo
echo "Servicio ${SERVICE_NAME} activo."
echo "Prueba: curl http://127.0.0.1:4600/health"
echo "Estado: systemctl status ${SERVICE_NAME} --no-pager"
