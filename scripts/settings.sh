# shellcheck shell=bash disable=SC2034
# Versions and folders, in one place. Every script reads this file.
KIND_VERSION=v0.33.0
NODE_IMAGE=kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5
STRIMZI_VERSION=1.4.0
STRIMZI_SHA256=2d711caa09f0f61a079ecfbdca4389afe9fa68bce07794d1b92ff12781dea370
CLIENT_IMAGE=kafka-lab-client
# For drill 6: an old Kafka, and a Python that still runs the old library.
OLD_KAFKA=apache/kafka:3.9.0@sha256:fbc7d7c428e3755cf36518d4976596002477e4c052d1f80b5b9eafd06d0fff2f
OLD_PYTHON=python:3.12-slim@sha256:df5f432ededef71dda688441d1e57f631b2427541ac6cce5cf65da41745d3f76

RUN="$PWD/.run"                        # everything the lab makes; Git ignores it
export KUBECONFIG="$RUN/kubeconfig"    # so it never touches your own clusters
export PATH="$RUN/bin:$PATH"
