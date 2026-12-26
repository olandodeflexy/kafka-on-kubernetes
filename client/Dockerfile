ARG BASE=python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0
FROM ${BASE}
ARG LIBRARY=2.16.2
RUN pip install --no-cache-dir --disable-pip-version-check --root-user-action=ignore confluent-kafka==${LIBRARY}
WORKDIR /client
COPY *.py check-certificate.sh ./
ENTRYPOINT ["python", "client.py"]
