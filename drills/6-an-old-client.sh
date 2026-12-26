#!/usr/bin/env bash
# The right password, and still no way in. librdkafka, the library behind many clients
# that aren't written in Java, makes a small mistake in every SCRAM login before 2.6.1.
# Kafka 3.9 lets it pass. Kafka 4 doesn't, and it blames the password.
source "$(dirname "$0")/lib.sh"
title "6. An old client with the right password"

for library in 2.6.0 2.6.1; do
  docker build -q -t "$CLIENT_IMAGE:$library" --build-arg "BASE=$OLD_PYTHON" --build-arg "LIBRARY=$library" client >/dev/null
done

# Kafka 3.9.0 beside the cluster: one broker with the same name, certificate, user and password.
umask 077
cat "$RUN/tls/tls.key" "$RUN/tls/tls.crt" > "$RUN/tls/key-and-certificate.pem"
cat > "$RUN/old-kafka.properties" <<END
process.roles=broker,controller
node.id=1
controller.quorum.voters=1@localhost:9093
controller.listener.names=CONTROLLER
listeners=OUTSIDE://:31094,CONTROLLER://:9093
advertised.listeners=OUTSIDE://kafka.example.test:31094
listener.security.protocol.map=OUTSIDE:SASL_SSL,CONTROLLER:PLAINTEXT
inter.broker.listener.name=OUTSIDE
sasl.enabled.mechanisms=SCRAM-SHA-512
sasl.mechanism.inter.broker.protocol=SCRAM-SHA-512
listener.name.outside.scram-sha-512.sasl.jaas.config=org.apache.kafka.common.security.scram.ScramLoginModule required username="warehouse" password="$(cat "$RUN/passwords/warehouse")";
ssl.keystore.type=PEM
ssl.keystore.location=/run/lab/tls/key-and-certificate.pem
ssl.truststore.type=PEM
ssl.truststore.location=/run/lab/tls/ca.crt
offsets.topic.replication.factor=1
log.dirs=/tmp/kafka
END
trap 'docker stop lab-old-kafka >/dev/null 2>&1 || true' EXIT
docker run -d --rm --name lab-old-kafka --network kind --add-host kafka.example.test:127.0.0.1 --user "$(id -u):$(id -g)" \
  --memory 700m -e KAFKA_HEAP_OPTS=-Xmx256m -e LOG_DIR=/tmp/logs -v "$RUN:/run/lab:ro" --entrypoint bash "$OLD_KAFKA" -c '
    cd /opt/kafka/bin &&
    ./kafka-storage.sh format -t "$(./kafka-storage.sh random-uuid)" -c /run/lab/old-kafka.properties \
      --add-scram "SCRAM-SHA-512=[name=warehouse,password=$(cat /run/lab/passwords/warehouse)]" &&
    exec ./kafka-server-start.sh /run/lab/old-kafka.properties' >/dev/null
for _ in $(seq 60); do grep -q 'Kafka Server started' <<<"$(docker logs lab-old-kafka 2>&1)" && break; sleep 1; done

old_kafka() { DOOR=lab-old-kafka IMAGE="$CLIENT_IMAGE:$1" client attempt login "${@:2}"; }
cluster()   { IMAGE="$CLIENT_IMAGE:$1" client attempt login "${@:2}"; }
check "library 2.6.0 gets into Kafka 3.9.0"         OK              "$(old_kafka 2.6.0 | get answer)"
check "but not into the cluster, which is newer"    _AUTHENTICATION "$(cluster 2.6.0 | get answer)"
check "library 2.6.1 gets into Kafka 3.9.0"         OK              "$(old_kafka 2.6.1 | get answer)"
check "and into the cluster"                        OK              "$(cluster 2.6.1 | get answer)"
check "with a wrong password, nobody gets into 3.9.0" _AUTHENTICATION "$(old_kafka 2.6.0 --password wrong | get answer)"
note "what the cluster tells the old one: $(cluster 2.6.0 | get says | sed 's/.*: Authentication/Authentication/; s/ (after.*//')"
done_with
