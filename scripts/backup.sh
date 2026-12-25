#!/bin/sh
# Backs up both databases and the media volume into ./backups/<timestamp>/.
# Read-only for the databases; nothing is stopped or changed.
# Usage: scripts/backup.sh
set -eu
cd "$(dirname "$0")/.."
stamp=$(date -u +%Y%m%dT%H%M%SZ)
dir="backups/$stamp"
mkdir -p "$dir"
umask 077

echo "PostgreSQL (legacy) -> $dir/postgres.dump"
docker compose exec -T postgres pg_dump -U zludo_dev -Fc zludo_dev > "$dir/postgres.dump"

echo "MongoDB -> $dir/mongo.archive.gz"
docker compose exec -T mongo sh -c \
  'mongodump --quiet --archive --gzip -u zludo_root -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --db zludo_dev' \
  > "$dir/mongo.archive.gz"

echo "Media files -> $dir/media.tar.gz"
docker compose run --rm --no-deps -T --entrypoint sh api -c 'tar -C /data/media -czf - .' > "$dir/media.tar.gz"

( cd "$dir" && shasum -a 256 * > SHA256SUMS )
echo "Done. Checksums in $dir/SHA256SUMS"
