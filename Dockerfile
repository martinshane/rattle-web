# syntax=docker/dockerfile:1.7
# SPDX-License-Identifier: Apache-2.0

ARG TOOLCHAIN=ghcr.io/martinshane/rattle-toolchain:3237c1496bb7566637d2bacf51c67d8c984d4e56

FROM ${TOOLCHAIN} AS source

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

ARG PROOFS=recheck

WORKDIR /opt/site

RUN test "$(cat /opt/rattle-revision)" = \
        "3237c1496bb7566637d2bacf51c67d8c984d4e56" \
    && case "$PROOFS" in recheck|prechecked) ;; *) exit 2 ;; esac

COPY MODULE.bazel* .bazelversion .bazelrc LICENSE ./
COPY pages/ ./pages/

FROM source AS pages-test

RUN bazel --batch test \
        --config="${PROOFS}" \
        --config=small \
        //pages:pages_test

FROM source AS build

COPY http/ ./http/
COPY site/ ./site/
COPY tests/ ./tests/

RUN bazel --batch test \
        --config="${PROOFS}" \
        --config=small \
        //pages:pages_test \
        //http:http_test \
    && bazel --batch build \
        --config="${PROOFS}" \
        --config=small \
        //site:site \
    && install -Dm755 bazel-bin/site/site /out/site \
    && readelf -hW /out/site \
    && readelf -lW /out/site > /tmp/program-headers \
    && readelf -dW /out/site > /tmp/dynamic-tags \
    && ! grep -q INTERP /tmp/program-headers \
    && ! grep -q NEEDED /tmp/dynamic-tags

RUN --network=none bash tests/curl.sh

FROM scratch AS runtime

COPY --from=build /out/site /site
COPY --from=build /opt/licenses/runtime/ /licenses/
COPY --from=build /opt/site/LICENSE /licenses/rattle-web/LICENSE

USER 65532:65532

ENV PORT=8080

EXPOSE 8080

ENTRYPOINT ["/site"]
