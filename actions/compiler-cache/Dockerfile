ARG BASE
FROM ${BASE}
RUN apt-get update -qq && apt-get install -y --no-install-recommends sccache && rm -rf /var/lib/apt/lists/*
ENV RUSTC_WRAPPER=/usr/bin/sccache \
    SCCACHE_DIR=/workspace/target/.sccache \
    SCCACHE_CACHE_SIZE=512M
