#!/usr/bin/env bash
# certificate.sh good      a certificate for kafka.example.test that lasts 90 days
# certificate.sh expired   the same one, but it ran out yesterday
#
# Signs it with a throwaway authority of its own and hands it to Kafka.
set -euo pipefail
cd "$(dirname "$0")/.." && source scripts/settings.sh

case "${1:-}" in
  good)    from="-1 hour";  to="+90 days" ;;
  expired) from="-91 days"; to="-1 day" ;;
  *) echo "usage: scripts/certificate.sh good|expired" >&2; exit 2 ;;
esac

mkdir -p "$RUN/tls"
docker run --rm --user "$(id -u):$(id -g)" -v "$RUN/tls:/tls" -w /tls --entrypoint bash "$CLIENT_IMAGE" -euc '
  key="-newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes"
  [ -f ca.crt ] || openssl req -x509 $key -days 3650 -subj "/CN=Kafka lab authority" -keyout ca.key -out ca.crt 2>/dev/null
  openssl req $key -subj "/CN=kafka.example.test" -addext "subjectAltName=DNS:kafka.example.test" -keyout tls.key -out tls.csr 2>/dev/null
  openssl x509 -req -in tls.csr -CA ca.crt -CAkey ca.key -copy_extensions copy -out tls.crt \
    -not_before "$(date -u -d "$1" +%Y%m%d%H%M%SZ)" -not_after "$(date -u -d "$2" +%Y%m%d%H%M%SZ)" 2>/dev/null
  rm tls.csr
' make-certificate "$from" "$to"

kubectl -n kafka create secret generic outside-certificate \
  --from-file=tls.crt="$RUN/tls/tls.crt" --from-file=tls.key="$RUN/tls/tls.key" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
