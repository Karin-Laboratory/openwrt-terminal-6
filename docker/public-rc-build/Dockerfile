FROM ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

COPY config/public-rc-build-environment.json /tmp/public-rc-build-environment.json
COPY scripts/setup-public-rc-build-environment.sh /tmp/setup-public-rc-build-environment.sh

RUN bash /tmp/setup-public-rc-build-environment.sh \
    /tmp/public-rc-build-environment.json \
 && rm -f /tmp/public-rc-build-environment.json /tmp/setup-public-rc-build-environment.sh

ENV HOME=/home/air6builder \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SOURCE_DATE_EPOCH=0 \
    KBUILD_BUILD_TIMESTAMP="Thu Jan  1 00:00:00 UTC 1970" \
    KBUILD_BUILD_USER=openwrt \
    KBUILD_BUILD_HOST=reproducible

USER 1001:1001
WORKDIR /workspace
