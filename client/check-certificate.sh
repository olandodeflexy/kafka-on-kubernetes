#!/usr/bin/env bash
# check-certificate.sh DAYS HOST:PORT...
#
# Connects like a client from outside, and fails if a certificate can't be trusted
# or lasts less than DAYS days. Name every broker: a client starts at the first
# address, but Kafka then sends it on to the others.
set -uo pipefail
need=$1; shift
failed=0
for address in "$@"; do
  name=${address%:*}
  answer=$(timeout 10 openssl s_client -connect "$address" -servername "$name" -verify_hostname "$name" \
    -CAfile "${CA:-/etc/ssl/certs/ca-certificates.crt}" </dev/null 2>/dev/null)
  end=$(openssl x509 -noout -enddate <<<"$answer" 2>/dev/null | cut -d= -f2)
  if [ -z "$end" ]; then echo "$address  no answer"; failed=1; continue; fi
  trust=$(sed -n 's/^ *Verify return code: [0-9]* (\(.*\))$/\1/p' <<<"$answer" | tail -1)
  days=$(( ($(date -d "$end" +%s) - $(date +%s)) / 86400 ))
  if [ "$trust" != ok ]; then echo "$address  $trust"; failed=1
  elif [ "$days" -lt "$need" ]; then echo "$address  only $days days left"; failed=1
  else echo "$address  $days days left"; fi
done
exit "$failed"
