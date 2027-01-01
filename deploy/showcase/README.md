# Publish theinner.online

For a local preview use Open The Inner.command. The deployment script below publishes the English and Russian pages, feedback and pilot request endpoints, and the separate community API for iOS. It does not copy local databases. Form responses and community data use separate persistent volumes. Arrange [moderation](../../Backend/COMMUNITY.md) and review data retention before enabling this deployment. There is no automatic invitation email service.

1. In the VPS provider dashboard copy the public IPv4 address. In the domain DNS zone set an A record for the root (@) to that address. Update an existing parking A record if present. If an AAAA record exists, make sure it points to this site's IPv6 address too.
2. On the VPS, allow inbound TCP 80 and 443 and make sure Docker Engine with Compose is available to the SSH user. This configuration binds both ports. If they already serve other sites, route this domain through the existing reverse proxy before deploying.
3. From the project root on your Mac run the following, replacing YOUR_SSH_LOGIN with the VPS login such as user@host or a configured SSH alias.

```sh
bash Scripts/deploy-showcase.sh YOUR_SSH_LOGIN
```

Open https://theinner.online, try a prompt and submit a test response. To review responses privately through SSH, run the following on the VPS.

```sh
cd ~/theinner-showcase
docker compose exec feedback python -c 'import sqlite3; print(*sqlite3.connect("/data/feedback.sqlite").execute("SELECT created_at, need, price FROM feedback ORDER BY id DESC LIMIT 50"), sep="\n")'
```

Redeploy with the same script. Docker Compose keeps the responses and certificates across service restarts. Back up the responses volume before server maintenance.
