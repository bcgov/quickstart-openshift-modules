# backend-java-oracle

Quarkus (Java) backend for apps that read from a legacy Oracle database over an encrypted (TCPS) listener. It overlays onto `backend/` of a `quickstart-openshift` checkout, like the other modules (see [OVERLAY.md](../OVERLAY.md)).

Unlike `backend-java`, there is no Postgres and no Flyway: the Oracle schema already exists and is not migrated by this app.

## How the encrypted connection works

1. An init container (`ghcr.io/bcgov/nr-forest-client-commons/certextractor`) connects to the listener, extracts its certificate and writes a trust store to `/cert/jssecacerts`, then fails unless the certificate matches the pinned `oracle-cert-sha256`.
2. The app's JDBC URL (`application.properties`) points at `tcps://` and uses that trust store.
3. The `Dockerfile` re-enables the TLS_RSA cipher suites and SHA-1 signatures that Oracle 19c TCPS needs and the JDK disables by default.

## Configuration

Secret `${NAME}-${ZONE}-oracle` with keys `oracle-host`, `oracle-service`, `oracle-user`, `oracle-password`, `oracle-secret` (the trust store password) and `oracle-cert-sha256` (the listener certificate's SHA-256 fingerprint, `AA:BB:...` as printed by `openssl x509 -fingerprint -sha256`). The init container refuses to start the app if the presented certificate doesn't match, so update that key when the listener's certificate rotates. `ORACLEDB_PORT` is a template parameter (default `1543`).

## Endpoints

- `GET /v1/oracle/time`: runs `SELECT ... FROM DUAL` over the connection. Replace it with real queries.
- `GET /q/health/ready`: readiness, includes a database check.

## Local development and tests

`docker-compose.yml` at the repo root has `database-oracle` and `backend-java-oracle` under the `oracle` profile. Local Oracle is plain text (port 1521).

```shell
podman compose --profile oracle up -d database-oracle
ORACLEDB_HOST=localhost ORACLEDB_PORT=1521 ORACLEDB_SERVICENAME=FREEPDB1 ORACLEDB_USER=system ORACLEDB_PASSWORD=default ./mvnw test
```

To smoke-test the stamped native image, `certextractor` init step, and `tcps://` JDBC wiring locally in Podman (against `gvenzl/oracle-free:slim` behind a `socat` TLS proxy), run:

```shell
scripts/test-oracle-tcps.sh
```

This does not replace verifying against a real OpenShift/BCGov Oracle 19c TCPS listener.
