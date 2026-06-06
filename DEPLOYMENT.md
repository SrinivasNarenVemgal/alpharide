# AlphaRide — AWS Production Deployment Guide
## Alphanuilders HQ

---

## Architecture

```
Internet
    │
[Route 53] ── DNS
    │
[ALB] ── Application Load Balancer (HTTPS termination)
    │
[EC2 t3.medium] ── App Server (Docker)
    │           ├── Nginx (port 80/443)
    │           ├── Spring Boot API (port 8080)
    │           └── Redis (port 6379)
    │
[RDS PostgreSQL] ── db.t3.medium, Multi-AZ
```

---

## 1. RDS PostgreSQL Setup

```bash
# Create RDS instance via AWS CLI
aws rds create-db-instance \
  --db-instance-identifier alpharide-prod \
  --db-instance-class db.t3.medium \
  --engine postgres \
  --engine-version 16.2 \
  --master-username alpharide_user \
  --master-user-password "YOUR_STRONG_PASSWORD" \
  --allocated-storage 100 \
  --storage-type gp3 \
  --multi-az \
  --publicly-accessible false \
  --db-name alpharide \
  --backup-retention-period 7 \
  --deletion-protection \
  --tags Key=Project,Value=AlphaRide Key=Company,Value=AlphanuildersHQ
```

---

## 2. EC2 Instance Setup

```bash
# Launch EC2 t3.medium with Amazon Linux 2023
# Then SSH in and run:

# Install Docker
sudo dnf install docker -y
sudo systemctl enable --now docker
sudo usermod -aG docker ec2-user

# Install Docker Compose
sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" \
  -o /usr/local/bin/docker-compose
sudo chmod +x /usr/local/bin/docker-compose

# Create deployment directory
sudo mkdir -p /opt/alpharide
sudo chown ec2-user:ec2-user /opt/alpharide

# Copy docker-compose.yml (production version)
cd /opt/alpharide
```

---

## 3. Production docker-compose (EC2)

Create `/opt/alpharide/docker-compose.yml`:

```yaml
version: "3.9"
services:
  redis:
    image: redis:7-alpine
    restart: always
    command: redis-server --appendonly yes --requirepass "${REDIS_PASSWORD}"
    volumes:
      - redis_data:/data

  app:
    image: ghcr.io/YOUR_GITHUB_ORG/alpharide-api:latest
    restart: always
    depends_on: [redis]
    env_file: .env
    ports:
      - "8080:8080"
    volumes:
      - app_logs:/app/logs

  nginx:
    image: nginx:1.25-alpine
    restart: always
    depends_on: [app]
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./nginx/nginx.conf:/etc/nginx/nginx.conf:ro
      - ./nginx/certs:/etc/nginx/certs:ro

volumes:
  redis_data:
  app_logs:
```

---

## 4. SSL with Let's Encrypt (Certbot)

```bash
sudo dnf install certbot python3-certbot-nginx -y

# Obtain certificate
sudo certbot certonly --standalone \
  -d api.alpharide.alphanuilders.com \
  --email dev@alphanuilders.com \
  --agree-tos --non-interactive

# Copy certs to nginx dir
sudo cp /etc/letsencrypt/live/api.alpharide.alphanuilders.com/fullchain.pem /opt/alpharide/nginx/certs/
sudo cp /etc/letsencrypt/live/api.alpharide.alphanuilders.com/privkey.pem   /opt/alpharide/nginx/certs/

# Auto-renew (add to crontab)
echo "0 3 * * * certbot renew --quiet && docker compose -f /opt/alpharide/docker-compose.yml restart nginx" \
  | sudo crontab -
```

---

## 5. Stripe Webhook Configuration

In [Stripe Dashboard](https://dashboard.stripe.com/webhooks):
- Endpoint URL: `https://api.alpharide.alphanuilders.com/api/webhooks/stripe`
- Events to listen:
  - `payment_intent.succeeded`
  - `payment_intent.payment_failed`
  - `charge.refunded`

---

## 6. GitHub Actions Secrets

Add these in **GitHub → Settings → Secrets → Actions**:

| Secret | Value |
|--------|-------|
| `EC2_HOST` | Your EC2 public IP / domain |
| `EC2_USER` | `ec2-user` |
| `EC2_SSH_KEY` | Private SSH key (PEM content) |
| `DB_URL` | `jdbc:postgresql://RDS_ENDPOINT:5432/alpharide` |
| `DB_USERNAME` | RDS master username |
| `DB_PASSWORD` | RDS master password |
| `REDIS_HOST` | `localhost` (Redis on same EC2) |
| `JWT_SECRET` | 64+ char random string |
| `GOOGLE_CLIENT_ID` | Google OAuth client ID |
| `GOOGLE_CLIENT_SECRET` | Google OAuth client secret |
| `GOOGLE_MAPS_API_KEY` | Google Maps API key |
| `STRIPE_SECRET_KEY` | `sk_live_*` key |
| `STRIPE_WEBHOOK_SECRET` | `whsec_*` from Stripe |
| `MAIL_HOST` | SMTP host |
| `MAIL_USERNAME` | Email address |
| `MAIL_PASSWORD` | Email app password |

---

## 7. Security Group (Firewall) Rules

**EC2 Inbound:**
| Port | Protocol | Source |
|------|----------|--------|
| 22 | TCP | Your IP only |
| 80 | TCP | 0.0.0.0/0 |
| 443 | TCP | 0.0.0.0/0 |

**RDS Inbound:**
| Port | Protocol | Source |
|------|----------|--------|
| 5432 | TCP | EC2 Security Group only |

---

## 8. Monitoring

- **Health check**: `GET https://api.alpharide.alphanuilders.com/api/actuator/health`
- **Metrics**: `GET /api/actuator/metrics`
- Integrate with **AWS CloudWatch** or **Grafana + Prometheus** for dashboards.
- Set up **CloudWatch Alarms** for CPU > 80%, memory > 85%, 5xx error rate > 1%.

---

## 9. First Deploy Checklist

- [ ] RDS instance created and accessible from EC2
- [ ] Flyway migrations ran successfully (check app logs)
- [ ] `ROLE_ADMIN`, `ROLE_RIDER`, `ROLE_DRIVER` rows exist in `roles` table
- [ ] Fare configs inserted in `fare_config` table
- [ ] Stripe webhook endpoint registered and verified
- [ ] Google OAuth redirect URI added in Cloud Console
- [ ] SSL certificate obtained and Nginx serving HTTPS
- [ ] GitHub Actions secrets all set
- [ ] Health check returns `{"status":"UP"}`
- [ ] Swagger UI accessible at `/api/swagger-ui.html`
