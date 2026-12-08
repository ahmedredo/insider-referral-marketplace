#!/bin/bash
# Runs ON the AWS server (through AWS Systems Manager): fetches a release from the deploy bucket and starts it.
# Usage: server-deploy.sh <release>   (the image tag, e.g. a git commit like 47a4bf8)
set -euo pipefail
RELEASE="$1"
BUCKET=prolink-deploy-983216004108
export AWS_DEFAULT_REGION=eu-central-1
cd /opt/prolink
aws s3 cp "s3://$BUCKET/releases/stack-$RELEASE.tar.gz" - | tar xz
aws s3 cp "s3://$BUCKET/config/prolink.env" .env --only-show-errors
sed -i "s/^RELEASE=.*/RELEASE=$RELEASE/" .env
chmod 600 .env
mkdir -p secrets
# push notifications (PUSH_PROVIDER=fcm in prolink.env): the Firebase service-account key, when it's in the bucket
if aws s3 ls "s3://$BUCKET/config/fcm.json" >/dev/null 2>&1; then
  aws s3 cp "s3://$BUCKET/config/fcm.json" secrets/fcm.json --only-show-errors
  chown 10001 secrets/fcm.json && chmod 600 secrets/fcm.json # only the app container's user (uid 10001, backend/Dockerfile)
fi
aws s3 cp "s3://$BUCKET/releases/images-$RELEASE.tar.gz" - | gunzip | docker load
docker compose -f docker-compose.prod.yml -f docker-compose.aws.yml up -d --no-build --remove-orphans
docker image prune -f >/dev/null
docker compose -f docker-compose.prod.yml -f docker-compose.aws.yml ps
