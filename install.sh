#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="/opt/titanhost"
SITE_DIR="$BASE_DIR/site"
BOT_DIR="$BASE_DIR/bot"
SITE_REPO="github.com/panchalgarvit/titanhost-site.git"
BOT_REPO="github.com/panchalgarvit/titanhost-bot.git"

if [ "$(id -u)" -ne 0 ]; then
  echo "[!] Please run as root (e.g. sudo bash install.sh)"
  exit 1
fi

if [ ! -e /dev/tty ]; then
  echo "[!] Interactive TTY not found; set GH_TOKEN, ADMIN_PASSWORD, etc. via environment variables."
fi

ask() {
  local prompt="$1" default="${2:-}" var=""
  if [ -e /dev/tty ]; then
    if [ -n "$default" ]; then
      printf "%s [%s]: " "$prompt" "$default" > /dev/tty
    else
      printf "%s: " "$prompt" > /dev/tty
    fi
    IFS= read -r var < /dev/tty || true
  fi
  printf "%s" "${var:-$default}"
}

ask_secret() {
  local prompt="$1" var=""
  if [ -e /dev/tty ]; then
    printf "%s: " "$prompt" > /dev/tty
    IFS= read -rs var < /dev/tty || true
    printf "\n" > /dev/tty
  fi
  printf "%s" "$var"
}

printf "\n==============================================\n"
printf "   TITAN HOST - Website + Discord Bot Setup\n"
printf "==============================================\n\n"

wait_for_apt() {
  local waited=0
  while pgrep -f 'unattended-upgrade([[:space:]]|$)|apt\.systemd\.daily|(/usr/bin/| )apt-get([[:space:]]|$)|(/usr/bin/| )dpkg([[:space:]]|$)' >/dev/null 2>&1; do
    if [ "$waited" -eq 0 ]; then
      echo "==> Waiting for Ubuntu background update (unattended-upgrade) to finish..."
    fi
    sleep 3
    waited=$((waited + 3))
    [ "$waited" -ge 120 ] && break
  done
}

echo "==> Installing system packages (curl, git, nginx)..."
export DEBIAN_FRONTEND=noninteractive
wait_for_apt
apt-get -o DPkg::Lock::Timeout=180 update -y >/dev/null
apt-get -o DPkg::Lock::Timeout=180 install -y curl ca-certificates gnupg git nginx >/dev/null

NODE_MAJOR=0
if command -v node >/dev/null 2>&1; then
  NODE_MAJOR="$(node -v | sed -E 's/^v([0-9]+).*/\1/')"
fi
if [ "$NODE_MAJOR" -lt 18 ]; then
  echo "==> Installing Node.js 22 LTS..."
  wait_for_apt
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null
  apt-get -o DPkg::Lock::Timeout=180 install -y nodejs >/dev/null
fi

if ! command -v pm2 >/dev/null 2>&1; then
  echo "==> Installing PM2..."
  npm install -g pm2 >/dev/null
fi

mkdir -p "$BASE_DIR"

GH_TOKEN="${GH_TOKEN:-}"
if [ -z "$GH_TOKEN" ] && { [ ! -d "$SITE_DIR/.git" ] || [ ! -d "$BOT_DIR/.git" ]; }; then
  echo "Your website & bot repositories are private."
  GH_TOKEN="$(ask_secret "Enter GitHub Personal Access Token (ghp_...)")"
fi

clone_or_pull() {
  local repo="$1" dir="$2" label="$3"
  if [ -d "$dir/.git" ]; then
    echo "==> Updating $label in $dir..."
    if [ -n "$GH_TOKEN" ]; then
      git -C "$dir" remote set-url origin "https://panchalgarvit:${GH_TOKEN}@${repo}"
    fi
    git -C "$dir" pull --ff-only || true
    git -C "$dir" remote set-url origin "https://${repo}"
  else
    if [ -z "$GH_TOKEN" ]; then
      echo "[!] GitHub token required to clone private repo $repo"
      exit 1
    fi
    echo "==> Cloning $label..."
    rm -rf "$dir"
    git clone "https://panchalgarvit:${GH_TOKEN}@${repo}" "$dir"
    git -C "$dir" remote set-url origin "https://${repo}"
  fi
}

clone_or_pull "$SITE_REPO" "$SITE_DIR" "Website"
clone_or_pull "$BOT_REPO" "$BOT_DIR" "Discord Bot"
unset GH_TOKEN

mkdir -p "$SITE_DIR/data/blobs" "$BOT_DIR/data"

echo "==> Installing website dependencies..."
cd "$SITE_DIR"
npm install --omit=dev --no-audit

echo "==> Installing Discord bot dependencies..."
cd "$BOT_DIR"
npm install --omit=dev --no-audit

# Configure site/.env
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
GEMINI_API_KEY="${GEMINI_API_KEY:-}"
if [ ! -f "$SITE_DIR/.env" ]; then
  echo ""
  echo "--- Website Environment (.env) ---"
  [ -z "$ADMIN_PASSWORD" ] && ADMIN_PASSWORD="$(ask_secret "Admin Panel Password (used by site & bot)")"
  [ -z "$GEMINI_API_KEY" ] && GEMINI_API_KEY="$(ask_secret "Gemini API Key for TITAN AI chatbot (optional, Enter to skip)")"
  cat > "$SITE_DIR/.env" <<EOF
PORT=3000
HOST=0.0.0.0
ADMIN_PASSWORD=$ADMIN_PASSWORD
GEMINI_API_KEY=$GEMINI_API_KEY
DATA_DIR=./data/blobs
EOF
  chmod 600 "$SITE_DIR/.env"
else
  ADMIN_PASSWORD="$(grep -E '^ADMIN_PASSWORD=' "$SITE_DIR/.env" | head -n1 | cut -d= -f2- || true)"
fi

# Configure bot/.env
if [ ! -f "$BOT_DIR/.env" ]; then
  echo ""
  echo "--- Discord Bot Environment (.env) ---"
  DISCORD_TOKEN="${DISCORD_TOKEN:-$(ask_secret "Discord Bot Token (Enter to configure later)")}"
  DISCORD_CLIENT_ID="${DISCORD_CLIENT_ID:-$(ask "Discord Application Client ID" "")}"
  DISCORD_GUILD_ID="${DISCORD_GUILD_ID:-$(ask "Discord Server (Guild) ID" "")}"
  STAFF_ROLE_ID="${STAFF_ROLE_ID:-$(ask "Staff Role ID (optional)" "")}"
  CLIENT_ROLE_ID="${CLIENT_ROLE_ID:-$(ask "Client Role ID (optional)" "")}"
  PENDING_ORDERS_CHANNEL_ID="${PENDING_ORDERS_CHANNEL_ID:-$(ask "Pending Orders Channel ID (optional)" "")}"
  TICKET_CATEGORY_ID="${TICKET_CATEGORY_ID:-$(ask "Ticket Category ID (optional)" "")}"
  TICKET_LOGS_CHANNEL_ID="${TICKET_LOGS_CHANNEL_ID:-$(ask "Ticket Logs Channel ID (optional)" "")}"
  VOUCHES_CHANNEL_ID="${VOUCHES_CHANNEL_ID:-$(ask "Vouches Channel ID (optional)" "")}"
  DEALS_CHANNEL_ID="${DEALS_CHANNEL_ID:-$(ask "Deals Channel ID (optional)" "")}"
  AI_SUPPORT_CHANNEL_ID="${AI_SUPPORT_CHANNEL_ID:-$(ask "AI Support Channel ID (optional)" "")}"
  MOD_LOGS_CHANNEL_ID="${MOD_LOGS_CHANNEL_ID:-$(ask "Mod Logs Channel ID (optional)" "")}"

  cat > "$BOT_DIR/.env" <<EOF
DISCORD_TOKEN=$DISCORD_TOKEN
DISCORD_CLIENT_ID=$DISCORD_CLIENT_ID
DISCORD_GUILD_ID=$DISCORD_GUILD_ID
AUTO_DEPLOY_COMMANDS=true
SITE_URL=http://127.0.0.1:3000
PUBLIC_URL=${PUBLIC_URL:-https://titanhost.rainyclouds.sryze.cc}
ADMIN_PASSWORD=$ADMIN_PASSWORD
STAFF_ROLE_ID=$STAFF_ROLE_ID
CLIENT_ROLE_ID=$CLIENT_ROLE_ID
PENDING_ORDERS_CHANNEL_ID=$PENDING_ORDERS_CHANNEL_ID
TICKET_CATEGORY_ID=$TICKET_CATEGORY_ID
TICKET_LOGS_CHANNEL_ID=$TICKET_LOGS_CHANNEL_ID
VOUCHES_CHANNEL_ID=$VOUCHES_CHANNEL_ID
DEALS_CHANNEL_ID=$DEALS_CHANNEL_ID
AI_SUPPORT_CHANNEL_ID=$AI_SUPPORT_CHANNEL_ID
MOD_LOGS_CHANNEL_ID=$MOD_LOGS_CHANNEL_ID
ALLOWED_INVITE_CODES=u4xCAfDEB
ORDER_POLL_INTERVAL_SEC=30
EOF
  chmod 600 "$BOT_DIR/.env"
else
  if grep -q '^SITE_URL=' "$BOT_DIR/.env"; then
    sed -i 's|^SITE_URL=.*|SITE_URL=http://127.0.0.1:3000|' "$BOT_DIR/.env"
  else
    echo "SITE_URL=http://127.0.0.1:3000" >> "$BOT_DIR/.env"
  fi
fi

cp "$SITE_DIR/deploy/ecosystem.config.cjs" "$BASE_DIR/ecosystem.config.cjs"

DOMAIN="${DOMAIN:-$(ask "Domain name for HTTPS (or press Enter to use VPS IP only)" "")}"
SERVER_NAME="${DOMAIN:-_}"
if [ -n "$DOMAIN" ]; then
  for envf in "$SITE_DIR/.env" "$BOT_DIR/.env"; do
    if [ -f "$envf" ]; then
      if grep -q '^PUBLIC_URL=' "$envf"; then
        sed -i "s|^PUBLIC_URL=.*|PUBLIC_URL=https://$DOMAIN|" "$envf"
      else
        echo "PUBLIC_URL=https://$DOMAIN" >> "$envf"
      fi
    fi
  done
fi

echo "==> Configuring Nginx..."
cat > /etc/nginx/sites-available/titanhost <<EOF
server {
    listen 80;
    server_name $SERVER_NAME;
    client_max_body_size 2M;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

ln -sf /etc/nginx/sites-available/titanhost /etc/nginx/sites-enabled/titanhost
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable nginx
systemctl restart nginx

if [ -n "$DOMAIN" ]; then
  echo "==> Configuring HTTPS with Certbot for $DOMAIN..."
  wait_for_apt
  apt-get -o DPkg::Lock::Timeout=180 install -y certbot python3-certbot-nginx >/dev/null
  certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email --redirect || true
fi

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow 80/tcp || true
  ufw allow 443/tcp || true
  ufw allow 3000/tcp || true
fi

echo "==> Starting processes with PM2..."
cd "$BASE_DIR"
pm2 delete titanhost-site titanhost-bot >/dev/null 2>&1 || true

BOT_TOKEN_VAL="$(grep -E '^DISCORD_TOKEN=' "$BOT_DIR/.env" | head -n1 | cut -d= -f2- || true)"
if [ -n "$BOT_TOKEN_VAL" ] && [ "$BOT_TOKEN_VAL" != "your_bot_token_here" ]; then
  pm2 start "$BASE_DIR/ecosystem.config.cjs"
else
  pm2 start "$BASE_DIR/ecosystem.config.cjs" --only titanhost-site
  echo ""
  echo "[!] DISCORD_TOKEN not set yet — only titanhost-site was started."
  echo "    Fill /opt/titanhost/bot/.env then run:"
  echo "    pm2 start /opt/titanhost/ecosystem.config.cjs --only titanhost-bot && pm2 save"
fi

pm2 startup systemd -u root --hp /root >/dev/null 2>&1 || true
pm2 save

sleep 2
VPS_IP="$(curl -fsS -4 https://ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')"
printf "\n==> API Health: "
curl -fsS http://127.0.0.1:3000/api/health || echo "Starting..."
printf "\n"
pm2 status
printf "\n==============================================\n"
if [ -n "$DOMAIN" ]; then
  printf " Website Live: https://%s\n" "$DOMAIN"
else
  printf " Website Live: http://%s\n" "${VPS_IP:-YOUR_VPS_IP}"
fi
printf " Logs: pm2 logs\n"
printf "==============================================\n"
