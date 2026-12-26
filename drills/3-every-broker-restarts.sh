#!/usr/bin/env bash
# An update: the operator restarts every broker while the shop keeps writing.
source "$(dirname "$0")/lib.sh"
title "3. Every broker restarts"
all_copies_up_to_date

pods()  { kubectl -n kafka get pods -l strimzi.io/pool-name=broker -o jsonpath="{range .items[*]}{$1}{\"\\n\"}{end}"; }
ready() { pods '.status.conditions[?(@.type=="Ready")].status' | grep -c True || true; }
before=$(pods .metadata.uid)
old_ones() { pods .metadata.uid | grep -cF "$before" || true; }
start_writing update --topic orders --seconds 900 --answer-within 10
start_writing update-strict --topic orders-strict --seconds 900 --answer-within 10
kubectl -n kafka annotate strimzipodset lab-broker strimzi.io/manual-rolling-update=true --overwrite >/dev/null
note "asked the operator to restart all three brokers"

fewest=3
for _ in $(seq 600); do
  now=$(ready); [ "$now" -lt "$fewest" ] && fewest=$now
  [ "$now" = 3 ] && [ "$(old_ones)" = 0 ] && break
  sleep 1
done
check "all three are new" 0 "$(old_ones)"
check "never more than one was away" 2 "$fewest"
all_copies_up_to_date
stop_writing update; stop_writing update-strict

check "no message was refused" 0 "$(field update refused)"
nothing_lost update "two copies have to confirm"
nothing_lost update-strict "three copies have to confirm"
note "two have to confirm:   longest wait $(field update longest_wait) s, $(field update sent) messages"
note "three have to confirm: longest wait $(field update-strict longest_wait) s, $(field update-strict refused) refused"
done_with
