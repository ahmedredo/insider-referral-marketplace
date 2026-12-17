# AWS deployment (prolinkcareers.com)

One EC2 server in Frankfurt (eu-central-1) runs `docker-compose.prod.yml` + `docker-compose.aws.yml`:
Caddy (HTTPS for the site, `www.` and `files.`), nginx + Angular (plus the Flutter app for browsers at `/app`), the
backend, PostgreSQL and MinIO.

| Piece | Name |
|---|---|
| Server | EC2 `prolink-server` (t3.small, Ubuntu 24.04, 30 GB encrypted disk), fixed IP 63.182.245.207 |
| Access | AWS Systems Manager only (no SSH; firewall `prolink-web` opens 80 and 443) |
| Backups | Data Lifecycle Manager: disk snapshot every night 02:00 UTC, last 7 kept |
| DNS | Route 53 zone for prolinkcareers.com (site, www, files, SES DKIM/SPF/DMARC) |
| Email | Amazon SES, domain verified; SMTP user `prolink-ses-smtp` |
| Deploy files | private bucket `prolink-deploy-983216004108` (`releases/`, `config/prolink.env`) |
| Settings | `prolink.env` kept outside git on the developer PC and in the bucket's `config/` |

## Release a new version

```bash
R=$(git rev-parse --short HEAD)
./deploy/build-web-app.sh   # the Flutter app for browsers (prolinkcareers.com/app) -> web/app-dist
# the server is amd64: on an Apple Silicon Mac the images must be built for it
docker build --platform linux/amd64 -t prolink-app:$R ./backend && docker build --platform linux/amd64 -t prolink-web:$R ./web
docker save prolink-app:$R prolink-web:$R | gzip -1 > images-$R.tar.gz
tar --force-local -czf stack-$R.tar.gz docker-compose.prod.yml docker-compose.aws.yml deploy/Caddyfile
aws s3 cp images-$R.tar.gz s3://prolink-deploy-983216004108/releases/
aws s3 cp stack-$R.tar.gz s3://prolink-deploy-983216004108/releases/
aws s3 cp deploy/server-deploy.sh s3://prolink-deploy-983216004108/releases/server-deploy.sh
aws ssm send-command --instance-ids i-0f1d9b2773292fb07 --document-name AWS-RunShellScript \
  --parameters "commands=[\"export AWS_DEFAULT_REGION=eu-central-1\",\"aws s3 cp s3://prolink-deploy-983216004108/releases/server-deploy.sh /opt/prolink/server-deploy.sh\",\"bash /opt/prolink/server-deploy.sh $R\"]"
```

To change a setting: edit `prolink.env`, upload it to `config/prolink.env`, and run `server-deploy.sh` with the current
release. The backend needs about 2 minutes to start on this server.

Push notifications: upload the Firebase service-account key (Firebase project `prolink-fe85f` → Project settings →
Service accounts) to `config/fcm.json`, set `PUSH_PROVIDER=fcm` in `prolink.env`, and run `server-deploy.sh` with the
current release; it copies the key to `secrets/fcm.json`.

Shell on the server: `aws ssm start-session --target i-0f1d9b2773292fb07` (needs the Session Manager plugin).
