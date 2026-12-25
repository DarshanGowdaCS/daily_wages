#!/bin/sh
# Starts a single-node replica set with authentication. Transactions need a
# replica set, and a replica set with auth needs an internal key file.
set -e
KEY=/data/configdb/keyfile
if [ ! -s "$KEY" ]; then
  openssl rand -base64 756 > "$KEY"
fi
chown mongodb:mongodb "$KEY"
chmod 400 "$KEY"
exec docker-entrypoint.sh mongod --replSet rs0 --keyFile "$KEY" --bind_ip_all
