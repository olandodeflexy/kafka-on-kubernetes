#!/usr/bin/env bash
# The certificate for the outside runs out. Who notices, and how long does the repair take?
source "$(dirname "$0")/lib.sh"
title "4. The certificate runs out"
all_copies_up_to_date

look() { # what a client sees on all four ports; fails if one lasts less than 30 days, or as many as asked for
  outside -e CA=/run/lab/tls/ca.crt --entrypoint ./check-certificate.sh "$CLIENT_IMAGE" "${1:-30}" \
    kafka.example.test:31094 kafka.example.test:31095 kafka.example.test:31096 kafka.example.test:31097
}
read_orders() { client attempt read --topic orders | get answer; }
trap 'scripts/certificate.sh good' EXIT

check "all four ports show a certificate with 30 days or more" 0 "$(look >/dev/null; echo $?)"
check "asked for 120 days, the check already warns" 1 "$(look 120 >/dev/null; echo $?)"
check "the warehouse can read" OK "$(read_orders)"

scripts/certificate.sh expired
for _ in $(seq 300); do [ "$(look | grep -c 'has expired')" = 4 ] && break; sleep 2; done
all=$(kubectl -n kafka get kafka lab -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
check "Kubernetes says that Kafka is ready" True "$all"
check "Kubernetes says that every broker is ready" 3 \
  "$(kubectl -n kafka get pods -l strimzi.io/pool-name=broker -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' | grep -c True)"
check "but the warehouse can't connect" _SSL "$(read_orders)"
check "and the check from outside finds it" 1 "$(look >/dev/null; echo $?)"
look | sed 's/^/      /' || true

scripts/certificate.sh good; since=$(date +%s)
for _ in $(seq 300); do look >/dev/null && break; sleep 2; done
check "after the repair all four ports show the new one" 0 "$(look >/dev/null; echo $?)"
check "and the warehouse can read again" OK "$(read_orders)"
note "from the new certificate to the last broker: $(( $(date +%s) - since )) s"
done_with
