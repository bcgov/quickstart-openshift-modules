# backend-java-oracle

Quarkus (Java) backend for apps that read from a legacy Oracle database over an encrypted (TCPS) listener. It overlays onto `backend/` of a `quickstart-openshift` checkout, like the other modules (see [OVERLAY.md](../OVERLAY.md)).

Unlike `backend-java`, there is no Postgres and no Flyway: the Oracle schema already exists and is not migrated by this app.

## How the encrypted connection works

1. An init container (`ghcr.io/bcgov/nr-forest-client-commons/certextractor`) connects to the listener, extracts its certificate and writes a trust store to `/cert/jssecacerts`. Port `1521` is treated as plain text and skipped.
2. The app's JDBC URL (`application.properties`) points at `tcps://` and uses that trust store.
3. The `Dockerfile` re-enables the TLS_RSA cipher suites and SHA-1 signatures that Oracle 19c TCPS needs and the JDK disables by default.

## Configuration

Secret `${NAME}-${ZONE}-oracle` with keys `oracle-host`, `oracle-service`, `oracle-user`, `oracle-password` and `oracle-secret` (the trust store password). `ORACLEDB_PORT` is a template parameter (default `1543`).

## Endpoints

- `GET /v1/oracle/time`: runs `SELECT ... FROM DUAL` over the connection. Replace it with real queries.
- `GET /q/health/ready`: readiness, includes a database check.

## Local development and tests

`docker-compose.yml` at the repo root has `database-oracle` and `backend-java-oracle` under the `oracle` profile. Local Oracle is plain text (port 1521); the TCPS path is covered by the deployment, not by local tests.

```shell
podman compose --profile oracle up -d database-oracle
ORACLEDB_HOST=localhost ORACLEDB_PORT=1521 ORACLEDB_SERVICENAME=FREEPDB1 ORACLEDB_USER=system ORACLEDB_PASSWORD=default ./mvnw test
```
