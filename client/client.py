"""A Kafka client that lives outside the cluster and counts what Kafka confirms."""

import argparse
import json
import os
import signal
import sys
import time
from collections import Counter
from pathlib import Path

from confluent_kafka import Consumer, KafkaError, KafkaException, Producer, TopicPartition

from compare import compare

LAB = Path(os.environ.get("LAB", "/run/lab"))
SERVER = os.environ.get("SERVER", "kafka.example.test:31094")


def settings(user, password=None):
    """How this user connects: encrypted, with the lab's own authority, and a password."""
    return {
        "bootstrap.servers": SERVER,
        "security.protocol": "SASL_SSL",
        "ssl.ca.location": str(LAB / "tls/ca.crt"),
        "sasl.mechanism": "SCRAM-SHA-512",
        "sasl.username": user,
        "sasl.password": password or (LAB / "passwords" / user).read_text().strip(),
        "log_level": 2,
    }


def ends(consumer, topic):
    """The position after the newest message of every partition."""
    found = consumer.list_topics(topic, timeout=20).topics[topic]
    if found.error:
        raise KafkaException(found.error)
    return {p: consumer.get_watermark_offsets(TopicPartition(topic, p), timeout=20)[1] for p in found.partitions}


def write(args):
    """Writes numbered messages and remembers which ones Kafka confirmed."""
    auditor = Consumer({**settings("auditor"), "group.id": "audit-ends"})
    start = ends(auditor, args.topic)
    auditor.close()

    producer = Producer({
        **settings("shop"),
        "acks": args.acks,
        "enable.idempotence": args.acks == "all",
        "message.timeout.ms": args.give_up * 1000,
        "socket.timeout.ms": args.answer_within * 1000,
        "linger.ms": 5,
    })
    confirmed, refused = [], Counter()
    longest = 0.0

    def answer(error, message):
        nonlocal longest
        if error:
            refused[error.name()] += 1
            return
        longest = max(longest, message.latency())
        confirmed.append(int(message.value().split(b":")[1]))

    enough = []
    signal.signal(signal.SIGTERM, lambda *_: enough.append(True))
    print("started", file=sys.stderr, flush=True)
    began, number = time.monotonic(), 0
    while not enough and (elapsed := time.monotonic() - began) < args.seconds:
        while number < elapsed * args.rate:
            try:
                producer.produce(args.topic, key=str(number % 97), value=f"{args.run}:{number}", on_delivery=answer)
            except BufferError:
                break
            number += 1
        producer.poll(0.005)
    producer.flush(args.give_up + 5)

    result = {"topic": args.topic, "sent": number, "confirmed": len(confirmed), "refused": dict(refused),
              "longest_wait": round(longest, 1)}
    (LAB / f"{args.run}.json").write_text(json.dumps({**result, "start": start, "numbers": confirmed}))
    return result


def verify(args):
    """Reads the topic again and compares it with the list of confirmed messages."""
    run = json.loads((LAB / f"{args.run}.json").read_text())
    consumer = Consumer({**settings("auditor"), "group.id": "audit-verify", "enable.auto.commit": False,
                         "enable.partition.eof": False})
    end = ends(consumer, run["topic"])
    waiting = {p for p, offset in end.items() if offset > run["start"][str(p)]}
    consumer.assign([TopicPartition(run["topic"], p, run["start"][str(p)]) for p in waiting])
    found, deadline = [], time.monotonic() + 60
    while waiting and time.monotonic() < deadline:
        for message in consumer.consume(5000, timeout=1.0):
            if message.error():
                raise KafkaException(message.error())
            name, number = message.value().split(b":")
            if name.decode() == args.run:
                found.append(int(number))
            if message.offset() + 1 >= end[message.partition()]:
                waiting.discard(message.partition())
    consumer.close()
    if waiting:
        raise SystemExit(f"stopped reading before the end of partitions {sorted(waiting)}")
    return compare(run["numbers"], found)


def replicas(args):
    """How many copies of the topic are up to date, in the worst partition."""
    consumer = Consumer({**settings("auditor"), "group.id": "audit-replicas"})
    data = consumer.list_topics(args.topic, timeout=20)
    consumer.close()
    parts = data.topics[args.topic].partitions.values()
    return {"up_to_date": min(len(p.isrs) for p in parts), "leaders": dict(Counter(str(p.leader) for p in parts)),
            "brokers": {str(b.id): f"{b.host}:{b.port}" for b in data.brokers.values()}}


def attempt(args):
    """Tries one thing as one user, and says what Kafka answered."""
    trouble = []

    def remember(error):
        # For a reader without a group it doesn't matter that the group isn't allowed.
        if error and (args.group or error.code() != KafkaError.GROUP_AUTHORIZATION_FAILED):
            trouble.append(error)

    config = {**settings(args.user, args.password), "error_cb": remember}
    found = False
    if args.what == "write":
        producer = Producer({**config, "message.timeout.ms": 8000})
        producer.produce(args.topic, value="attempt:0", on_delivery=lambda error, message: remember(error))
        producer.flush(10)
        found = True
    elif args.what == "login":
        consumer = Consumer({**config, "group.id": "none"})
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline and not found and not trouble:
            consumer.poll(0.5)  # hands over what went wrong so far
            try:
                consumer.list_topics(timeout=2)
                found = True
            except KafkaException:
                pass
        consumer.close()
    else:
        consumer = Consumer({**config, "group.id": args.group or "none", "auto.offset.reset": "earliest",
                             "enable.auto.commit": False})
        if args.group:
            consumer.subscribe([args.topic])
        else:
            consumer.assign([TopicPartition(args.topic, 0, 0)])
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline and not found and not trouble:
            message = consumer.poll(0.5)
            if message is not None:
                remember(message.error())
                found = not message.error()
        consumer.close()
    if trouble:
        return {"answer": trouble[0].name(), "says": trouble[0].str()}
    return {"answer": "OK" if found else "NOTHING"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True)

    c = commands.add_parser("write", help=write.__doc__)
    c.add_argument("--topic", default="orders")
    c.add_argument("--run", required=True, help="a name for this run")
    c.add_argument("--seconds", type=int, default=30)
    c.add_argument("--rate", type=int, default=200, help="messages a second")
    c.add_argument("--acks", default="all", choices=["all", "1"])
    c.add_argument("--give-up", type=int, default=60, help="seconds before a message counts as refused")
    c.add_argument("--answer-within", type=int, default=60,
                   help="seconds a server may stay silent before the client tries another (60 is the library's default)")
    c.set_defaults(do=write)

    c = commands.add_parser("verify", help=verify.__doc__)
    c.add_argument("--run", required=True)
    c.set_defaults(do=verify)

    c = commands.add_parser("replicas", help=replicas.__doc__)
    c.add_argument("--topic", default="orders")
    c.set_defaults(do=replicas)

    c = commands.add_parser("attempt", help=attempt.__doc__)
    c.add_argument("what", choices=["read", "write", "login"])
    c.add_argument("--user", default="warehouse")
    c.add_argument("--password", help="instead of the right one")
    c.add_argument("--topic", default="orders")
    c.add_argument("--group", default="warehouse-lab", help="empty: read without a group")
    c.set_defaults(do=attempt)

    args = parser.parse_args()
    try:
        print(json.dumps(args.do(args)))
    except KafkaException as error:
        print(json.dumps({"answer": error.args[0].name()}))
        sys.exit(1)


if __name__ == "__main__":
    main()
