#!/usr/bin/env bash
# Stamps backend-java-oracle onto quickstart-openshift main, builds the native
# image, and runs an end-to-end TCPS smoke test in Podman/Docker using a local
# Oracle Free container behind a socat TLS listener + certextractor init step.
#
# Note: this proves the stamp + native build + certextractor + tcps:// JDBC
# wiring locally; it does not replace testing against a real cluster Oracle 19c
# TCPS listener.
#
# Usage: scripts/test-oracle-tcps.sh
set -euo pipefail

modules_root="$(cd "$(dirname "$0")/.." && pwd)"
runtime="${CONTAINER_RUNTIME:-podman}"
port="${PORT:-3004}"
certextractor_version="${CERTEXTRACTOR_VERSION:-0.3.143}"
suffix="$$"

workdir="$(mktemp -d "${TMPDIR:-/tmp}/oracle-tcps-test.XXXXXX")"
net_name="oracle-tcps-net-${suffix}"
vol_name="oracle-tcps-cert-${suffix}"
db_ctr="oracle-tcps-db-${suffix}"
proxy_ctr="oracle-tcps-proxy-${suffix}"
app_ctr="oracle-tcps-app-${suffix}"
image_tag="${IMAGE_TAG:-localhost/backend-java-oracle-tcps:${suffix}}"
keep_image="${KEEP_IMAGE:-0}"
built_image=0

cleanup() {
  "${runtime}" rm -f "${app_ctr}" "${proxy_ctr}" "${db_ctr}" >/dev/null 2>&1 || true
  "${runtime}" volume rm -f "${vol_name}" >/dev/null 2>&1 || true
  "${runtime}" network rm "${net_name}" >/dev/null 2>&1 || true
  if [ "${keep_image}" != "1" ] && [ "${built_image}" = "1" ]; then
    "${runtime}" rmi -f "${image_tag}" >/dev/null 2>&1 || true
  fi
  rm -rf "${workdir}"
}
trap cleanup EXIT

echo "1. Stamping backend-java-oracle onto quickstart-openshift main..."
"${modules_root}/scripts/stamp.sh" backend-java-oracle "${workdir}/stamped"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  echo "2. Building native container image (${image_tag})..."
  "${runtime}" build --memory=4g -t "${image_tag}" "${workdir}/stamped/backend"
  built_image=1
else
  echo "2. Skipping build (using ${image_tag})..."
fi

echo "3. Starting Oracle Free and TLS proxy..."
"${runtime}" network create "${net_name}" >/dev/null
"${runtime}" volume create "${vol_name}" >/dev/null

"${runtime}" run -d --name "${db_ctr}" --network "${net_name}" \
  --cpus=2 --memory=2g \
  -e ORACLE_PASSWORD=default \
  docker.io/gvenzl/oracle-free:slim >/dev/null

healthy=0
for _ in $(seq 1 45); do
  if "${runtime}" exec "${db_ctr}" healthcheck.sh >/dev/null 2>&1; then
    healthy=1
    break
  fi
  sleep 2
done
[ "${healthy}" -eq 1 ] || {
  "${runtime}" logs --tail=40 "${db_ctr}" >&2 || true
  echo "Error: Oracle Free failed to become healthy" >&2
  exit 1
}

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "${workdir}/key.pem" \
  -out "${workdir}/cert.pem" \
  -days 1 -subj "/CN=${proxy_ctr}" 2>/dev/null
cat "${workdir}/key.pem" "${workdir}/cert.pem" > "${workdir}/server.pem"
cert_sha256="$(openssl x509 -in "${workdir}/cert.pem" -noout -fingerprint -sha256 | cut -d= -f2)"

"${runtime}" run -d --name "${proxy_ctr}" --network "${net_name}" \
  --cpus=1 --memory=256m --security-opt label=disable \
  -v "${workdir}/server.pem:/server.pem:ro" \
  docker.io/library/alpine:3.21 \
  sh -c "apk add --no-cache socat >/dev/null && exec socat OPENSSL-LISTEN:1543,reuseaddr,fork,cert=/server.pem,verify=0 TCP:${db_ctr}:1521" >/dev/null

# Wait briefly for socat to install and bind port 1543
proxy_ready=0
for _ in $(seq 1 15); do
  if "${runtime}" run --rm --network "${net_name}" --cpus=1 --memory=128m \
    docker.io/library/alpine:3.21 sh -c "nc -z ${proxy_ctr} 1543" >/dev/null 2>&1; then
    proxy_ready=1
    break
  fi
  sleep 1
done
[ "${proxy_ready}" -eq 1 ] || {
  "${runtime}" logs --tail=40 "${proxy_ctr}" >&2 || true
  echo "Error: TLS proxy failed to bind port 1543" >&2
  exit 1
}

echo "4. Extracting and pinning listener certificate via certextractor:${certextractor_version}..."
# --user 1001:0 avoids "unable to find user app" in rootless Podman (OpenShift assigns a UID automatically).
cert_mount="${vol_name}:/cert"
if [ "${runtime##*/}" = "podman" ]; then
  cert_mount="${vol_name}:/cert:U"
else
  "${runtime}" run --rm --cpus=1 --memory=128m -v "${vol_name}:/cert" \
    docker.io/library/alpine:3.21 chown 1001:0 /cert >/dev/null
fi
"${runtime}" run --rm --user 1001:0 --network "${net_name}" \
  --cpus=1 --memory=512m \
  -v "${cert_mount}" \
  -e ORACLEDB_HOST="${proxy_ctr}" \
  -e ORACLEDB_PORT=1543 \
  -e ORACLEDB_SECRET=changeit \
  -e ORACLEDB_CERT_SHA256="${cert_sha256}" \
  "ghcr.io/bcgov/nr-forest-client-commons/certextractor:${certextractor_version}" \
  sh -ec '
    sh /app/startup.sh
    actual="$(openssl x509 -in "/cert/$ORACLEDB_HOST.pem" -noout -fingerprint -sha256 | cut -d= -f2)"
    if [ "$actual" != "$ORACLEDB_CERT_SHA256" ]; then
      echo "Listener certificate SHA-256 $actual does not match oracle-cert-sha256" >&2
      exit 1
    fi
    test -s /cert/jssecacerts
  '

echo "5. Starting stamped native backend and verifying TCPS endpoints..."
"${runtime}" run -d --name "${app_ctr}" --network "${net_name}" \
  --cpus=2 --memory=1g \
  -p "127.0.0.1:${port}:3000" \
  -v "${vol_name}:/cert:ro" \
  -e ORACLEDB_HOST="${proxy_ctr}" \
  -e ORACLEDB_PORT=1543 \
  -e ORACLEDB_SERVICENAME=FREEPDB1 \
  -e ORACLEDB_USER=system \
  -e ORACLEDB_PASSWORD=default \
  -e ORACLEDB_SECRET=changeit \
  "${image_tag}" >/dev/null

ready=0
for _ in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:${port}/q/health/ready" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
if [ "${ready}" -ne 1 ]; then
  "${runtime}" logs --tail=40 "${app_ctr}" >&2 || true
  echo "Error: backend failed readiness check" >&2
  exit 1
fi

health_json="$(curl -fsS "http://127.0.0.1:${port}/q/health/ready")"
time_json="$(curl -fsS "http://127.0.0.1:${port}/v1/oracle/time")"
echo "Readiness: ${health_json}"
echo "Oracle time: ${time_json}"

grep -q '"UP"' <<< "${health_json}"
grep -q '"time"' <<< "${time_json}"
echo "TCPS smoke test passed."
