#!/usr/bin/env bash
# Starts the databases the test suite uses, on a Debian/Ubuntu machine run as root (a cloud session or a dev box):
# PostgreSQL 16 with pgvector on localhost:5432 (user postgres, password postgres) and SQL Server 2025 in Docker on
# localhost:1433 (sa, Graphiti_dev_Passw0rd), the defaults the tests read. Idempotent: run it again after a restart.
# Installs postgresql-16-pgvector if missing. Starts dockerd if it isn't running. Exits non-zero if either database
# doesn't come up.
set -euo pipefail

if [[ ! -f /usr/lib/postgresql/16/lib/vector.so ]]; then
  apt-get install -y -q postgresql-16-pgvector >/dev/null 2>&1 \
    || { apt-get update -q >/dev/null && apt-get install -y -q postgresql-16-pgvector >/dev/null; }
fi
if ! pg_isready -q -h localhost; then
  service postgresql start >/dev/null
fi
for _ in $(seq 1 30); do pg_isready -q -h localhost && break; sleep 1; done
su postgres -c "psql -qc \"ALTER USER postgres PASSWORD 'postgres'\"" >/dev/null
echo "postgres up"

if ! docker info >/dev/null 2>&1; then
  (nohup dockerd >/var/log/dockerd.log 2>&1 &)
  for _ in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
fi
if [[ -z "$(docker ps -q -f name='^mssql$')" ]]; then
  if [[ -n "$(docker ps -aq -f name='^mssql$')" ]]; then
    docker start mssql >/dev/null
  else
    docker run -d --name mssql -e ACCEPT_EULA=Y -e MSSQL_SA_PASSWORD='Graphiti_dev_Passw0rd' \
      -p 1433:1433 mcr.microsoft.com/mssql/server:2025-latest >/dev/null
  fi
fi
for _ in $(seq 1 90); do
  docker logs mssql 2>&1 | grep -q "SQL Server is now ready" && break
  sleep 2
done
docker logs mssql 2>&1 | grep -q "SQL Server is now ready" || { echo "sqlserver did not start" >&2; exit 1; }
echo "sqlserver up"
