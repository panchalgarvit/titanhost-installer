# TITAN HOST VPS Installer

One-command Ubuntu / Debian installer for **TITAN HOST** (Standalone Website + TITAN AI Chatbot + Discord Bot with PM2 & Nginx).

## Quick Install

Run as `root` on Ubuntu 22.04 / 24.04 or Debian 12:

```bash
curl -fsSL https://raw.githubusercontent.com/panchalgarvit/titanhost-installer/main/install.sh | bash
```

Or with process substitution:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/panchalgarvit/titanhost-installer/main/install.sh)
```

## What It Sets Up

- **Node.js 22 LTS**, **PM2** (auto-restart & boot persistence), and **Nginx** reverse proxy (plus optional free **Let's Encrypt HTTPS** if you enter a domain)
- **Website (`/opt/titanhost/site`)** on port `3000` proxied to port `80` with local disk JSON persistence (`/api/orders`, `/api/deals`, `/api/chat`)
- **Discord Bot (`/opt/titanhost/bot`)** wired directly to `http://127.0.0.1:3000`

## Useful Commands After Install

```bash
pm2 status
pm2 logs titanhost-site
pm2 logs titanhost-bot
curl http://127.0.0.1:3000/api/health
```
