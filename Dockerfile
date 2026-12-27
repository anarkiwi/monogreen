# SPDX-License-Identifier: GPL-3.0-only
FROM debian:trixie-slim AS fetch
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git
ADD https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2025-05-23/oss-cad-suite-linux-x64-20250523.tgz /tmp/oss.tgz
RUN tar -xzf /tmp/oss.tgz -C /opt
RUN git init -q /opt/videomancer-sdk && cd /opt/videomancer-sdk \
    && git fetch -q --depth 1 https://github.com/lzxindustries/videomancer-sdk c99513519b2d7e78f9be62008a9dd9194cd344ad \
    && git checkout -q FETCH_HEAD

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends g++ make perl python3 python3-numpy python3-pytest \
    python3-pytest-xdist python3-pil python3-tomli && rm -rf /var/lib/apt/lists/*
COPY --from=fetch /opt/oss-cad-suite /opt/oss-cad-suite
COPY --from=fetch /opt/videomancer-sdk /opt/videomancer-sdk
ENV SDK=/opt/videomancer-sdk OSS=/opt/oss-cad-suite HOME=/tmp
WORKDIR /work
