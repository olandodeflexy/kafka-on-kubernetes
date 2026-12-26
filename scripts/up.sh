#!/usr/bin/env bash
# Builds the whole lab: four servers, the operator, Kafka, its topics and its users.
# Needs Docker and kubectl. Running it again repairs what's missing.
set -euo pipefail
cd "$(dirname "$0")/.." && source scripts/settings.sh
step() { printf '\n%s\n' "$*"; }
mkdir -p "$RUN/bin" "$RUN/passwords"

fetch() { # fetch URL FILE SHA256: keeps the file only if it is the expected one
  if [ -f "$2" ] && echo "$3  $2" | shasum -a 256 -c --status; then return; fi
  curl -fsSL --retry 3 -o "$2.part" "$1"
  echo "$3  $2.part" | shasum -a 256 -c --status || { echo "$1 isn't the file this lab expects" >&2; exit 1; }
  mv "$2.part" "$2"
}

step "1. Tools and the client"
machine="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')"
case "$machine" in
  darwin-arm64) sum=0c8c7dbe5e23594a198b786c4bc13dacc101fa6196b0cb0b23a1ca44e61f4b4f ;;
  darwin-amd64) sum=5a99f26f57246dc9319dd294803313197a0f34d33c525b3ea8b655db5916ece0 ;;
  linux-amd64)  sum=aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d ;;
  linux-arm64)  sum=20022bee6cfcd5086cb7234d218e3454e6090022f2a8f55d1fa7fcf42c3867a2 ;;
  *) echo "no kind for $machine" >&2; exit 1 ;;
esac
fetch "https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-$machine" "$RUN/bin/kind" "$sum"
chmod +x "$RUN/bin/kind"
fetch "https://github.com/strimzi/strimzi-kafka-operator/releases/download/$STRIMZI_VERSION/strimzi-cluster-operator-$STRIMZI_VERSION.yaml" \
  "$RUN/strimzi.yaml" "$STRIMZI_SHA256"
docker build -q -t "$CLIENT_IMAGE" client >/dev/null

step "2. Four servers"
grep -qx kafka-lab <<<"$(kind get clusters 2>/dev/null)" ||
  kind create cluster --config cluster/kind.yaml --image "$NODE_IMAGE" --kubeconfig "$KUBECONFIG" --wait 90s
kind export kubeconfig --name kafka-lab --kubeconfig "$KUBECONFIG" 2>/dev/null

step "3. The operator that runs Kafka"
kubectl create namespace kafka --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# It looks for changes every 30 seconds instead of every two minutes, so that the drills don't take all day.
sed -e 's/namespace: myproject/namespace: kafka/' -e 's/value: "120000"/value: "30000"/' "$RUN/strimzi.yaml" |
  kubectl apply --server-side --force-conflicts -n kafka -f - >/dev/null

step "4. Kafka, its topics and its users (the first start takes a few minutes)"
if [ ! -f "$RUN/tls/ca.crt" ] || ! kubectl -n kafka get secret outside-certificate >/dev/null 2>&1; then
  scripts/certificate.sh good # only if there's none: a new one makes every broker restart
fi
kubectl apply -f kafka/ >/dev/null
kubectl -n kafka wait kafka/lab --for=condition=Ready --timeout=900s
kubectl -n kafka wait kafkatopic,kafkauser --all --for=condition=Ready --timeout=180s >/dev/null

for user in shop warehouse auditor; do
  (umask 077; kubectl -n kafka get secret "$user" -o jsonpath='{.data.password}' | base64 -d > "$RUN/passwords/$user")
done

step "Ready. Now run: make drills"
