# syntax=docker/dockerfile:1.7
# SPDX-License-Identifier: Apache-2.0

ARG TOOLCHAIN=ghcr.io/martinshane/rattle-toolchain:3237c1496bb7566637d2bacf51c67d8c984d4e56

FROM ${TOOLCHAIN} AS source

WORKDIR /opt/site

COPY MODULE.bazel* .bazelversion .bazelrc ./
COPY pages/ ./pages/

# This stage permits independent HTML work before the server exists.

FROM source AS pages-test

RUN bazel --batch test \
        --config=prechecked \
        --config=small \
        //pages:pages_test

# The application stage becomes available when the HTTP crate
# and the server binary have been implemented.

FROM source AS build

COPY http/ ./http/
COPY site/ ./site/
COPY LICENSE ./LICENSE

RUN bazel --batch test \
        --config=prechecked \
        --config=small \
        //pages:pages_test \
    && bazel --batch build \
        --config=prechecked \
        --config=small \
        //site:site \
    && mkdir -p /out \
    && install -m 755 bazel-bin/site/site /out/site \
    && readelf -h /out/site \
    && ! readelf -l /out/site | grep -q INTERP

FROM scratch AS runtime

COPY --from=build /out/site /site
COPY --from=build /opt/licenses/runtime/ /licenses/
COPY --from=build /opt/site/LICENSE /licenses/rattle-web/LICENSE

USER 65532:65532

ENV PORT=8080

EXPOSE 8080

ENTRYPOINT ["/site"]
