# Runtime libraries for the processor tests. The compiler and development
# headers must come from Bazel's declared dependencies.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
RUN apt-get update && apt-get install -y --no-install-recommends libfontconfig1 \
    && test -z "$(ls -A /usr/include)" && ! command -v pkg-config
