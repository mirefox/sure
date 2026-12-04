#!/usr/bin/env bash
# Sunucuyu mirefox/sure (tahsin dalı) imajına geçirir. Sunucuda: sudo bash sunucu-guncelle.sh
set -euo pipefail
cd /opt/sure
IMAGE="ghcr.io/mirefox/sure:tahsin"

echo "==> Yedek alınıyor"
docker compose run --rm backup create || echo "UYARI: yedek alınamadı, devam ediliyor"

echo "==> compose.override.yml güncelleniyor"
cat > compose.override.yml <<YML
services:
  web:
    image: ${IMAGE}
    ports: !override
      - "127.0.0.1:3000:3000"
    environment:
      RAILS_ASSUME_SSL: "true"
      ONBOARDING_STATE: \${ONBOARDING_STATE:-open}
  worker:
    image: ${IMAGE}
    environment:
      RAILS_ASSUME_SSL: "true"
      ONBOARDING_STATE: \${ONBOARDING_STATE:-open}
  backup:
    image: ${IMAGE}
YML

echo "==> Yeni imaj çekiliyor ve başlatılıyor (veritabanı göçleri otomatik)"
docker compose pull web worker
docker compose up -d
docker compose --profile backup up -d backup

for i in $(seq 1 60); do
  if curl -fsS -o /dev/null http://127.0.0.1:3000/up 2>/dev/null; then echo "    Sure çalışıyor."; break; fi; sleep 5; done
docker compose ps
docker compose exec -T web bin/rails runner 'puts "Faiz alanları: " + Depository.column_names.grep(/interest/).join(", ")'
echo "TAMAM"
