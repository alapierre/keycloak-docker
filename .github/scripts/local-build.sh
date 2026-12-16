#!/usr/bin/env bash
set -euo pipefail
source .github/scripts/registry.sh
source .github/scripts/upstream.sh

resolve_upstream "$KEYCLOAK_VERSION"
resolve_java
context=$(mktemp -d)
trap 'rm -rf "$context"' EXIT
export KEYCLOAK_VERSION KEYCLOAK_SHA256
bash .github/scripts/fetch.sh "$context"
docker buildx build --load --pull -f Dockerfile \
    --build-arg "BASE_IMAGE=$BASE" --build-arg KEYCLOAK_VERSION --build-arg KEYCLOAK_SHA256 \
    -t "$IMAGE_NAME:$IMAGE_VERSION" -t "$IMAGE_NAME:dev" "$context"
