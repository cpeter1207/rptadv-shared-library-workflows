ARG BASE
FROM ${BASE} AS rust-cache
RUN apt-get update -qq && apt-get install -y --no-install-recommends sccache && rm -rf /var/lib/apt/lists/*
ENV RUSTC_WRAPPER=/usr/bin/sccache \
    SCCACHE_DIR=/workspace/target/.sccache \
    SCCACHE_CACHE_SIZE=512M

# The FFmpeg bridge invokes CC directly. cc-rs already uses RUSTC_WRAPPER
# for C compilation and must resolve the original compiler on PATH.
FROM rust-cache AS direct-cc-cache
RUN set -eu; compiler=$(command -v cc); \
    printf '#!/bin/sh\nexec /usr/bin/sccache "%s" "$@"\n' "$compiler" > /usr/local/bin/rpt-cached-cc; \
    chmod 0755 /usr/local/bin/rpt-cached-cc
ENV CC=/usr/local/bin/rpt-cached-cc
