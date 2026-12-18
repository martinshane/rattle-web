# syntax=docker/dockerfile:1.7
# SPDX-License-Identifier: Apache-2.0

ARG UBUNTU_DIGEST

FROM ubuntu:24.04@${UBUNTU_DIGEST} AS base

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

ENV DEBIAN_FRONTEND=noninteractive \
    LC_ALL=C \
    HOME=/root

RUN test "$(dpkg --print-architecture)" = amd64 \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        bash \
        build-essential \
        ca-certificates \
        coreutils \
        curl \
        diffutils \
        file \
        findutils \
        gawk \
        git \
        grep \
        gzip \
        pkg-config \
        python3 \
        sed \
        tar \
        unzip \
        xz-utils \
        zip \
    && rm -rf /var/lib/apt/lists/*

# Fetch the exact upstream revision once.
# git archive preserves the repository's relative symlinks.

FROM base AS source

ARG RATTLE_REV=3237c1496bb7566637d2bacf51c67d8c984d4e56

WORKDIR /opt/rattle

RUN mkdir -p /tmp/upstream \
    && git -C /tmp/upstream init -q \
    && git -C /tmp/upstream fetch --depth=1 \
        https://github.com/anthropics/rattle.git "${RATTLE_REV}" \
    && test "$(git -C /tmp/upstream rev-parse FETCH_HEAD)" = "${RATTLE_REV}" \
    && git -C /tmp/upstream archive FETCH_HEAD | tar -x -C /opt/rattle \
    && rm -rf /tmp/upstream \
    && test -L rattle/antt/lib \
    && test -d rattle/antt/lib/src \
    && test -f x86-model/x86/NOTICE \
    && test -f antt/mathlib/NOTICE.md \
    && test "$(cat rattle/.bazelversion)" = 9.3.1

# Assemble upstream licensing files for redistribution with applications.
# Preserve directory names so notices can refer to their original paths.

RUN mkdir -p /opt/licenses/runtime/upstream \
    && find . -type f \
        \( -iname 'LICENSE*' \
        -o -iname 'LICENCE*' \
        -o -iname 'NOTICE*' \
        -o -iname '*.NOTICE' \
        -o -iname 'COPYING*' \
        -o -iname 'COPYRIGHT*' \
        -o -iname 'AUTHORS*' \
        -o -iname 'UNLICENSE*' \) \
        -exec cp --parents -t /opt/licenses/runtime/upstream {} + \
    && test -s /opt/licenses/runtime/upstream/LICENSE \
    && test -s /opt/licenses/runtime/upstream/NOTICE

# Download the exact Bazel executable for the distributed toolchain.

FROM base AS bazel_binary

ARG BAZEL_VERSION=9.3.1
ARG BAZEL_SHA256=7f775b54bbec487efaf0f49ccda1d2ed02cd34f582edfdd6aeeec76e39ef585c

RUN test "${BAZEL_VERSION}" = 9.3.1 \
    && [[ "${BAZEL_SHA256}" =~ ^[a-f0-9]{64}$ ]] \
    && curl --fail --silent --show-error --location \
        --proto '=https' \
        --retry 4 \
        "https://releases.bazel.build/${BAZEL_VERSION}/release/bazel-${BAZEL_VERSION}-linux-x86_64" \
        -o /tmp/bazel \
    && printf '%s  %s\n' "${BAZEL_SHA256}" /tmp/bazel | sha256sum -c - \
    && install -m 755 /tmp/bazel /usr/local/bin/bazel \
    && mkdir -p /opt/licenses/bazel \
    && bazel --batch license > /opt/licenses/bazel/LICENSE \
    && test -s /opt/licenses/bazel/LICENSE \
    && bazel --version

# Rust and Bazelisk exist only in the bootstrap stage.

FROM source AS bootstrap

ARG RUSTUP_VERSION=1.29.3
ARG RUSTUP_SHA256=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55

ARG BAZELISK_VERSION=v1.31.0
ARG BAZELISK_SHA256=37c6c243a5a0d2cb6a16a74012c108c47ae9eb5c0455251881e66e7f393a4ce1

ARG BAZEL_SHA256=7f775b54bbec487efaf0f49ccda1d2ed02cd34f582edfdd6aeeec76e39ef585c
ARG BOOTSTRAP_JOBS=6

ENV PATH=/root/.cargo/bin:/usr/local/bin:/usr/bin:/bin \
    RUSTUP_HOME=/root/.rustup \
    CARGO_HOME=/root/.cargo

RUN curl --fail --silent --show-error --location \
        --proto '=https' \
        --retry 4 \
        "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init" \
        -o /tmp/rustup-init \
    && printf '%s  %s\n' "${RUSTUP_SHA256}" /tmp/rustup-init | sha256sum -c - \
    && chmod 755 /tmp/rustup-init \
    && /tmp/rustup-init -y \
        --profile minimal \
        --default-toolchain none \
        --no-modify-path \
    && rm /tmp/rustup-init

RUN curl --fail --silent --show-error --location \
        --proto '=https' \
        --retry 4 \
        "https://github.com/bazelbuild/bazelisk/releases/download/${BAZELISK_VERSION}/bazelisk-linux-amd64" \
        -o /tmp/bazelisk \
    && printf '%s  %s\n' "${BAZELISK_SHA256}" /tmp/bazelisk | sha256sum -c - \
    && install -m 755 /tmp/bazelisk /usr/local/bin/bazel \
    && rm /tmp/bazelisk

WORKDIR /opt/rattle/antt

RUN rustup toolchain install nightly-2026-08-15 \
        --profile minimal \
        --component clippy,rustfmt,rust-docs \
        --target x86_64-unknown-linux-musl \
        --no-self-update \
    && rustc --version \
    && cargo --version \
    && test -f "$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html"

WORKDIR /opt/rattle/rattle

ENV BAZELISK_VERIFY_SHA256=${BAZEL_SHA256}

RUN [[ "${BAZELISK_VERIFY_SHA256}" =~ ^[a-f0-9]{64}$ ]] \
    && bazel --version

# Fail early if upstream's license collector cannot assemble the notices.
# It needs Cargo metadata, the installed Rust target and network access.

RUN ./bootstrap/notices.sh \
    && test -s build/notices/README.md \
    && test -f build/notices/rattle/bootstrap/LICENSE-MUSL \
    && test -f build/notices/rattle/bootstrap/LICENSE-LIBUNWIND

# This is the expensive source bootstrap.
# Stage 1 can use approximately 4 GiB per concurrent job.

RUN JOBS="${BOOTSTRAP_JOBS}" ./bootstrap.sh \
    && test -x build/rattle

# Produce upstream's own checked proof distribution.

RUN ./bootstrap/pack-checked.sh \
    && test -s build/checked.tar.gz \
    && tar -xzf build/checked.tar.gz -C build \
    && test -d build/checked \
    && cd build \
    && sha256sum rattle checked/*.tar > SHA256SUMS \
    && sha256sum checked.tar.gz > checked.tar.gz.sha256 \
    && sha256sum -c SHA256SUMS

# The distributed image starts again from the pristine checkout.
# Bootstrap stages, Rust toolchains and mutable prover caches stay behind.

FROM source AS toolchain

ARG RATTLE_REV=3237c1496bb7566637d2bacf51c67d8c984d4e56

LABEL org.opencontainers.image.title="Rattle toolchain" \
      org.opencontainers.image.description="Prebuilt Rattle compiler and upstream proof pack for Linux amd64" \
      org.opencontainers.image.licenses="Apache-2.0" \
      io.github.martinshane.rattle.upstream-revision="${RATTLE_REV}"

COPY --from=bazel_binary /usr/local/bin/bazel /usr/local/bin/bazel
COPY --from=bazel_binary /opt/licenses/bazel/ /opt/licenses/bazel/

COPY --from=bootstrap \
    /opt/rattle/rattle/build/rattle \
    /opt/rattle/rattle/build/rattle

COPY --from=bootstrap \
    /opt/rattle/rattle/build/checked/ \
    /opt/rattle/rattle/build/checked/

COPY --from=bootstrap \
    /opt/rattle/rattle/build/notices/ \
    /opt/rattle/rattle/build/notices/

COPY --from=bootstrap \
    /opt/rattle/rattle/build/SHA256SUMS \
    /opt/rattle/rattle/build/SHA256SUMS

COPY --from=bootstrap \
    /opt/rattle/rattle/build/checked.tar.gz.sha256 \
    /opt/rattle/rattle/build/checked.tar.gz.sha256

ENV PATH=/opt/rattle/rattle/build:/usr/local/bin:/usr/bin:/bin \
    RATTLE_HOME=/opt/rattle/rattle

RUN cd /opt/rattle/rattle/build \
    && sha256sum -c SHA256SUMS \
    && test -x rattle \
    && test -s notices/README.md \
    && test -s /opt/licenses/bazel/LICENSE \
    && printf '%s\n' "${RATTLE_REV}" > /opt/rattle-revision

WORKDIR /opt/site

CMD ["/bin/bash"]
