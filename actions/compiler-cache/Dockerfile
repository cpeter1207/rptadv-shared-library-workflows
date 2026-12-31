ARG BASE
FROM ${BASE}
RUN apt-get update -qq && apt-get install -y --no-install-recommends sccache && rm -rf /var/lib/apt/lists/*
# Cargo build scripts may invoke CC as a single executable. Keep the base
# compiler selection and forward every argument through the cache.
RUN set -eu; mkdir -p /opt/rpt-compiler-cache/bin; \
    for name in cc c++ gcc g++; do \
        compiler=$(command -v "$name") || continue; \
        printf '#!/bin/sh\nexec /usr/bin/sccache "%s" "$@"\n' "$compiler" > "/opt/rpt-compiler-cache/bin/$name"; \
        chmod 0755 "/opt/rpt-compiler-cache/bin/$name"; \
    done
ENV PATH="/opt/rpt-compiler-cache/bin:${PATH}"
ENV RUSTC_WRAPPER=/usr/bin/sccache \
    SCCACHE_DIR=/workspace/target/.sccache \
    SCCACHE_CACHE_SIZE=512M
