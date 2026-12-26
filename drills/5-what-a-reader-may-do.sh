#!/usr/bin/env bash
# The warehouse may read one topic, and nothing else.
source "$(dirname "$0")/lib.sh"
title "5. What a reader may do"
try() { client attempt "$@" | get answer; }

check "the warehouse can read orders"               OK                         "$(try read  --topic orders)"
check "it can't write to orders"                    TOPIC_AUTHORIZATION_FAILED "$(try write --topic orders)"
check "it can't read customers"                     TOPIC_AUTHORIZATION_FAILED "$(try read  --topic customers)"
check "it can't take the place of another reader"   GROUP_AUTHORIZATION_FAILED "$(try read  --topic orders --group audit-verify)"
check "a wrong password gets it nowhere"            _AUTHENTICATION            "$(try read  --topic orders --password wrong)"
check "the shop can write to orders"                OK                         "$(try write --user shop --topic orders)"
# Without a group, so that only the topic's own rule can say no.
check "but it can't read them"                      TOPIC_AUTHORIZATION_FAILED "$(try read  --user shop --topic orders --group '')"
done_with
