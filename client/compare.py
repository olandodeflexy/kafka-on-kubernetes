"""Compares what Kafka confirmed with what is really there."""

from collections import Counter


def compare(confirmed, found):
    there = Counter(found)
    return {
        "confirmed": len(confirmed),
        "lost": sum(1 for number in confirmed if number not in there),
        "doubled": sum(1 for times in there.values() if times > 1),
    }
