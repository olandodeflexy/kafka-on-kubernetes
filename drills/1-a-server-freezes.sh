#!/usr/bin/env bash
# One of the three servers stops answering while the shop writes orders. Its
# connections stay open, so nothing tells the client that it's gone.
source "$(dirname "$0")/lib.sh"
title "1. A server freezes"
all_copies_up_to_date
check "the three brokers run on three servers" 3 \
  "$(for b in 0 1 2; do server_of $b; echo; done | sort -u | wc -l | tr -d ' ')"

broker=$(leader orders); server=$(server_of "$broker")
trap 'docker unpause "$server" >/dev/null 2>&1 || true' EXIT
start_writing default --topic orders --seconds 30                      # a silent server gets 60 seconds to answer
start_writing quicker --topic orders --seconds 30 --answer-within 10   # here it gets 10
start_writing strict  --topic orders-strict --seconds 30 --answer-within 10 --give-up 20
sleep 5
docker pause "$server" >/dev/null
note "froze $server, where broker $broker runs"
finish_writing quicker; finish_writing strict; finish_writing default
docker unpause "$server" >/dev/null

check "a client that waits 10 seconds for an answer: no message is refused" 0 "$(field quicker refused)"
nothing_lost quicker "the same client"
nothing_lost default "a client with default settings"
check "if all three copies have to confirm, messages are refused" yes "$([ "$(field strict refused)" -gt 0 ] && echo yes || echo no)"
nothing_lost strict "even then"
note "waits 10 seconds:  $(field quicker refused) of $(field quicker sent) refused, longest wait $(field quicker longest_wait) s"
note "default settings:  $(field default refused) of $(field default sent) refused, longest wait $(field default longest_wait) s"
note "three must confirm: $(field strict refused) of $(field strict sent) refused"
done_with
