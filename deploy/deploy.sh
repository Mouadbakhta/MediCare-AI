#!/usr/bin/env bash
# Runs ON the EC2 instance (called by GitHub Actions through SSM).
# Needs: IMAGE_TAG, ECR_REGISTRY, AWS_REGION in the environment.
set -euo pipefail
cd /opt/medicare

: "${IMAGE_TAG:?}" "${ECR_REGISTRY:?}" "${AWS_REGION:?}"
PARAM_PATH="${PARAM_PATH:-/medicare/prod}"

echo ">> Building .env from SSM Parameter Store ($PARAM_PATH)"
aws ssm get-parameters-by-path --region "$AWS_REGION" --path "$PARAM_PATH" \
  --with-decryption --query 'Parameters[*].[Name,Value]' --output text \
  | while IFS=$'\t' read -r name value; do
      printf '%s=%s\n' "${name##*/}" "$value"
    done > .env.tmp
{
  cat .env.tmp
  echo "IMAGE_TAG=$IMAGE_TAG"
  echo "ECR_REGISTRY=$ECR_REGISTRY"
} > .env
rm -f .env.tmp
chmod 600 .env

echo ">> ECR login"
aws ecr get-login-password --region "$AWS_REGION" \
  | docker login --username AWS --password-stdin "$ECR_REGISTRY"

COMPOSE="docker compose -p medicare -f docker-compose.prod.yml --env-file .env"
if [[ "${WITH_ML:-false}" == "true" ]]; then
  COMPOSE="$COMPOSE --profile ml"
  sed -i '/^ML_MODE=/d' .env && echo "ML_MODE=remote" >> .env
else
  # No ML image for this commit: run the backend with the placeholder model.
  sed -i '/^ML_MODE=/d' .env && echo "ML_MODE=static" >> .env
fi

echo ">> Backup database before switching versions"
if $COMPOSE ps --status running postgres | grep -q postgres; then
  mkdir -p backups
  $COMPOSE exec -T postgres pg_dump -U medicare medicare | gzip > "backups/pre-$IMAGE_TAG.sql.gz"
  ls -1t backups/*.sql.gz | tail -n +8 | xargs -r rm --   # keep last 7
fi

echo ">> Pull and start $IMAGE_TAG"
$COMPOSE pull
if ! $COMPOSE up -d --remove-orphans --wait --wait-timeout 420; then
  echo "!! Deployment unhealthy, logs:"
  $COMPOSE ps -a
  $COMPOSE logs --tail=80 backend ml nutrition frontend
  if [[ -f .last-good-tag ]]; then
    read -r PREV PREV_ML < .last-good-tag
    echo "!! Rolling back to $PREV (ml=$PREV_ML)"
    sed -i "s/^IMAGE_TAG=.*/IMAGE_TAG=$PREV/" .env
    sed -i '/^ML_MODE=/d' .env
    ROLLBACK="docker compose -p medicare -f docker-compose.prod.yml --env-file .env"
    if [[ "$PREV_ML" == "true" ]]; then
      ROLLBACK="$ROLLBACK --profile ml"; echo "ML_MODE=remote" >> .env
    else
      echo "ML_MODE=static" >> .env
    fi
    $ROLLBACK up -d --remove-orphans --wait --wait-timeout 420 || echo "!! Rollback also failed"
  else
    echo "!! No previous good version to roll back to"
  fi
  exit 1
fi

echo "$IMAGE_TAG ${WITH_ML:-false}" > .last-good-tag
docker image prune -af --filter "until=168h" >/dev/null || true
$COMPOSE ps
echo ">> Deployed $IMAGE_TAG"
