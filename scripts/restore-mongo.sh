#!/bin/sh
# Restores a MongoDB backup into a database. Destructive for the target
# database, so it needs an explicit confirmation word.
# Usage: scripts/restore-mongo.sh backups/<stamp>/mongo.archive.gz <target-db> RESTORE
set -eu
cd "$(dirname "$0")/.."
archive=${1:?archive path}
target=${2:?target database, for example zludo_dev or zludo_restore_check}
[ "${3:-}" = "RESTORE" ] || { echo "Add the word RESTORE as the third argument to confirm."; exit 2; }
[ -f "$archive" ] || { echo "No such file: $archive"; exit 2; }
docker compose exec -T mongo sh -c \
  "mongorestore --quiet --archive --gzip --drop -u zludo_root -p \"\$MONGO_INITDB_ROOT_PASSWORD\" --authenticationDatabase admin --nsFrom 'zludo_dev.*' --nsTo '$target.*'" \
  < "$archive"
echo "Restored into $target."
