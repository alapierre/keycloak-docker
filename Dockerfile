ARG BASE_IMAGE=lapierre/java-alpine:25
FROM --platform=$BUILDPLATFORM ${BASE_IMAGE} AS build
ARG KEYCLOAK_VERSION
ARG KEYCLOAK_SHA256

# The build context contains only the distribution verified by fetch.sh.
COPY keycloak.tar.gz /tmp/keycloak.tar.gz
RUN echo "$KEYCLOAK_SHA256  /tmp/keycloak.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/keycloak.tar.gz -C /opt \
    && mv "/opt/keycloak-$KEYCLOAK_VERSION" /opt/keycloak \
    && mkdir -p /opt/keycloak/data \
    && chmod -R g+rwX /opt/keycloak

FROM ${BASE_IMAGE}
LABEL org.opencontainers.image.authors="Adrian Lapierre <al@alapierre.io>"
ENV LANG=en_US.UTF-8

RUN apk add --no-cache --upgrade bash tzdata expat \
    && echo "keycloak:x:0:root" >> /etc/group \
    && echo "keycloak:x:1000:0:keycloak user:/opt/keycloak:/sbin/nologin" >> /etc/passwd

COPY --from=build --chown=1000:0 /opt/keycloak /opt/keycloak
USER 1000
EXPOSE 8080 8443
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
