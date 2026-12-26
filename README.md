# Kafka on Kubernetes, and six ways to break it

A small Kafka cluster with clients outside of it. They connect encrypted, each has a password of its own, and each may do only what it needs. Six drills then break something on purpose and show what a client notices.

The example is an online shop: the shop writes orders, the warehouse reads them, and an auditor counts. It all runs on one computer, in four containers that play four servers. Every name, password and certificate is made up or created on the spot.

## What the drills showed

| | What goes wrong | What came out |
| --- | --- | --- |
| 1 | A server freezes | Kafka puts other brokers in charge after about ten seconds. A client with default settings waits 60 and gives up on 10 to 119 of 6,000 messages. If it waits ten seconds at most, every message gets through, and the longest wait is 11 to 12 seconds. |
| 2 | It wakes up again | For a moment it thinks it's still in charge. With `acks=1`, 29 to 248 messages that Kafka had confirmed are gone. With `acks=all`, none. |
| 3 | Every broker restarts | No message is refused or lost. The longest wait is between half a second and 11 seconds. Where all three copies have to confirm, it's 13 to 19 seconds. |
| 4 | The certificate runs out | Kubernetes still says that everything is ready, and the warehouse can't connect. The check from outside finds it. With a new certificate, all brokers are back within two minutes. |
| 5 | A reader tries more than it may | The warehouse can read orders. It can't write to them, read customers, or take another reader's place. |
| 6 | An old client logs in | The password is right. Kafka 3.9.0 lets it in, Kafka 4 turns it away. |

These numbers come from the first runs of each drill, on 26 December 2026, on a laptop and on [GitHub's servers](https://github.com/olandodeflexy/kafka-on-kubernetes/actions). Yours will differ, and so will later runs there.

## Try it

You need Docker with about 6 GB of memory, `kubectl` and Python 3. The lab brings its own Kubernetes and keeps away from any cluster you already use.

```sh
make up       # about 4 minutes
make drills   # about 9 minutes; or one at a time: drills/2-it-wakes-up-again.sh
make down
```

## Settings worth taking with you

| Setting | Why |
| --- | --- |
| Three copies, and `min.insync.replicas: 2` | With 3, a single broker that restarts stops all writing. |
| `acks=all` in every client that writes | With `acks=1`, Kafka confirms messages that it can still lose. |
| `socket.timeout.ms=10000` in clients built on librdkafka | A frozen server doesn't hang up, and by default the client waits a minute for it. On a slow network, give it more. |
| A certificate check from outside, on every broker's port | Kubernetes never looks at that certificate. `client/check-certificate.sh` does. |
| librdkafka 2.6.1 or newer before you go to Kafka 4 | Older ones can't log in with SCRAM any more, and the error blames the password. |

The last one is easy to walk into. Kafka's [plan for version 4](https://cwiki.apache.org/confluence/x/K5sODg) names librdkafka 1.8.2 as the version to have, but it's about something else: old versions of the protocol. The mistake in the login was [fixed in 2.6.1](https://github.com/confluentinc/librdkafka/releases/tag/v2.6.1).

## What is where

| | |
| --- | --- |
| `cluster/` | The four servers |
| `kafka/` | The brokers, the topics, and who may do what |
| `client/` | A client that lives outside the cluster, writes numbered messages and counts what arrived; and the certificate check |
| `drills/` | The six drills |
| `scripts/` | Building the lab, its certificates, and removing it |

The first three drills count messages. One counts as lost if Kafka confirmed it and it isn't there afterwards. That the count can find a loss at all, you see in drill 2.

## What it doesn't show

- Four containers on one computer share a disk and a network. Slow disks, broken networks and a whole site going dark aren't in here.
- It says nothing about speed. The drills write a few hundred small messages a second.
- There is no monitoring and no backup in it, and no upgrade from one Kafka version to the next.

Built with [Strimzi](https://strimzi.io) 1.4.0, Kafka 4.4.0 and [kind](https://kind.sigs.k8s.io). MIT licence.
