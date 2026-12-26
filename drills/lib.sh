# shellcheck shell=bash
# What every drill uses.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." && source scripts/settings.sh
failed=0

title() { printf '\n== %s\n' "$*"; }
note()  { printf '      %s\n' "$*"; }
check() { # check "what should be true" EXPECTED ACTUAL
  if [ "$2" = "$3" ]; then printf ' ok   %s\n' "$1"; else printf 'FAIL  %s (expected %s, got %s)\n' "$1" "$2" "$3"; failed=1; fi
}
done_with() { [ "$failed" = 0 ] || { echo "This drill failed." >&2; exit 1; }; }

# The client runs in a container next to the cluster, not in it. The first server is its way in.
address() { docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' "$1"; }
door()    { address "${DOOR:-kafka-lab-control-plane}"; }
outside() { docker run --rm --network kind --user "$(id -u):$(id -g)" -v "$RUN:/run/lab" --add-host "kafka.example.test:$(door)" "$@"; }
client()  { outside "${IMAGE:-$CLIENT_IMAGE}" "$@"; }
get()     { python3 -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1]))' "$1"; }

# Writing goes on in the background: start_writing NAME [options], then finish_writing NAME.
start_writing() {
  local name=$1; shift
  outside --name "lab-$name" "$CLIENT_IMAGE" write --run "$name" "$@" > "$RUN/$name.log" 2>&1 &
  echo $! > "$RUN/$name.pid"
  for _ in $(seq 60); do grep -q '^started' "$RUN/$name.log" && return; sleep 0.5; done
  cat "$RUN/$name.log" >&2; echo "the client didn't start" >&2; exit 1
}
stop_writing()   { docker kill --signal TERM "lab-$1" >/dev/null; finish_writing "$1"; }
finish_writing() { wait "$(cat "$RUN/$1.pid")" || { cat "$RUN/$1.log" >&2; exit 1; }; }

# What came of it: sent, confirmed, refused and longest_wait, as the client saw it.
field() { python3 -c 'import json,sys; v=json.load(open(sys.argv[1]))[sys.argv[2]]; print(sum(v.values()) if isinstance(v,dict) else v)' "$RUN/$1.json" "$2"; }
# And what is really there: confirmed messages that are lost, or there twice.
nothing_lost() {
  local found; found=$(client verify --run "$1")
  check "$2: no confirmed message is gone" 0 "$(get lost <<<"$found")"
  check "$2: no message arrived twice" 0 "$(get doubled <<<"$found")"
}

# The broker that leads most partitions of a topic right now, and the server it runs on.
leader()    { client replicas --topic "$1" | python3 -c 'import json,sys; l=json.load(sys.stdin)["leaders"]; print(max(sorted(l), key=l.get))'; }
server_of() { kubectl -n kafka get pod "lab-broker-$1" -o jsonpath='{.spec.nodeName}'; }

all_copies_up_to_date() { # waits until every broker has caught up again
  for _ in $(seq 90); do
    [ "$(client replicas --topic orders-strict 2>/dev/null | get up_to_date 2>/dev/null)" = 3 ] &&
      [ "$(client replicas --topic orders 2>/dev/null | get up_to_date 2>/dev/null)" = 3 ] && return
    sleep 2
  done
  echo "the copies didn't catch up" >&2; exit 1
}
