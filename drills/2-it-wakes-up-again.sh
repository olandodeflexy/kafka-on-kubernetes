#!/usr/bin/env bash
# The frozen server wakes up before the clients gave up on it. By then Kafka has put
# others in charge, but for a moment the old leader doesn't know that.
source "$(dirname "$0")/lib.sh"
title "2. It wakes up and thinks it's still in charge"
all_copies_up_to_date

broker=$(leader orders); server=$(server_of "$broker")
trap 'docker unpause "$server" >/dev/null 2>&1 || true' EXIT
start_writing one --topic orders --seconds 30 --acks 1     # the leader alone confirms
start_writing all --topic orders --seconds 30 --acks all   # the leader waits for enough copies
sleep 5
docker pause "$server" >/dev/null
sleep 18
docker unpause "$server" >/dev/null
note "froze $server, where broker $broker runs, and woke it 18 seconds later"
finish_writing one; finish_writing all

nothing_lost all "acks=all"
note "acks=1: $(client verify --run one | get lost) of $(field one confirmed) confirmed messages are gone"
done_with
