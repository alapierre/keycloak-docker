#!/usr/bin/env bash
set -euo pipefail

context=$(mktemp -d)
trap 'rm -rf "$context"' EXIT
bash .github/scripts/fetch.sh "$context"
mkdir -p candidate reports
docker buildx build --platform "$PLATFORMS" --pull --no-cache -f Dockerfile \
    --build-arg "BASE_IMAGE=$BASE" --build-arg KEYCLOAK_VERSION --build-arg KEYCLOAK_SHA256 \
    --annotation "index:org.opencontainers.image.base.digest=${BASE##*@}" \
    --annotation "index:org.opencontainers.image.revision=$GITHUB_SHA" \
    --annotation "index:org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" \
    --annotation "index:org.opencontainers.image.version=$KEYCLOAK_VERSION" \
    --annotation "index:io.keycloak.distribution.sha256=$KEYCLOAK_SHA256" \
    --provenance=mode=max --output type=oci,dest=candidate/image.tar "$context"

skopeo inspect --raw oci-archive:candidate/image.tar > reports/index.json
sha256sum reports/index.json | cut -d' ' -f1 > candidate/digest
echo "$KEYCLOAK_VERSION-b$GITHUB_RUN_ID.$GITHUB_RUN_ATTEMPT" > candidate/tag
cp candidate/{digest,tag} reports/
failed=0
for platform in ${PLATFORMS//,/ }; do
    arch=${platform#linux/}
    archive="$RUNNER_TEMP/$arch.tar"
    image="local/check:$arch"
    skopeo --override-os linux --override-arch "$arch" copy \
        oci-archive:candidate/image.tar "docker-archive:$archive:$image"
    docker load --input "$archive"
    [[ $(docker image inspect "$image" --format '{{.Architecture}}/{{.Config.User}}') == "$arch/1000" ]]
    output=$(docker run --rm --network none --platform "$platform" "$image" --version)
    echo "$output"
    grep -Fxq "Keycloak $KEYCLOAK_VERSION" <<< "$output"
    grep -Eq '^JVM: 25\.' <<< "$output"
    # Produce both reports even if a platform fails the CVE gate.
    bash .github/scripts/scan.sh "$archive" "$arch" || failed=1
done
exit "$failed"
