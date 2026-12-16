#!/usr/bin/env bash
set -euo pipefail
source .github/scripts/registry.sh
source .github/scripts/upstream.sh

resolve_upstream "${FORCE_VERSION:-}"
resolve_java
promote_latest=false
if [[ $KEYCLOAK_VERSION == "$latest" ]]; then promote_latest=true; fi

# A version can be rebuilt many times on newer signed Java images. Do not
# execute the legacy unsigned Keycloak image during the first release.
reason="requested build"
if [[ $GITHUB_EVENT_NAME == schedule ]]; then
    tags=$(git tag --list '*-b*' | sed -nE 's/^([0-9]+\.[0-9]+\.[0-9]+)-b[0-9]+\.[0-9]+$/\1/p' | sort -Vu)
    highest=$(tail -1 <<< "$tags")
    if [[ -n $highest && $(printf '%s\n' "$highest" "$latest" | sort -V | tail -1) != "$latest" ]]; then
        echo "Upstream latest is older than released version $highest" >&2
        exit 1
    fi
    reason="new upstream release"
    if [[ $highest == "$KEYCLOAK_VERSION" ]]; then
        digest=$(digest_of "$IMAGE:latest")
        current="$IMAGE@$digest"
        index=$(docker buildx imagetools inspect --raw "$current")
        previous=$(jq -er '.annotations["org.opencontainers.image.version"]' <<< "$index")
        [[ $previous =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
        verify_release "$current" "$previous" "$GITHUB_REPOSITORY" check-and-build.yaml
        if [[ $previous != "$latest" ]]; then
            [[ $(printf '%s\n' "$previous" "$latest" | sort -V | tail -1) == "$latest" ]] || {
                echo "Refusing an automatic downgrade from $previous to $latest"
                exit 1
            }
        elif ! jq -e --arg base "${BASE##*@}" --arg sha "$GITHUB_SHA" --arg dist "$KEYCLOAK_SHA256" '
            .annotations | .["org.opencontainers.image.base.digest"] == $base
              and .["org.opencontainers.image.revision"] == $sha
              and .["io.keycloak.distribution.sha256"] == $dist
        ' <<< "$index" >/dev/null; then
            reason="changed base, source or archive"
        else
            reason=""
            for platform in ${PLATFORMS//,/ }; do
                updates=$(docker run --rm --platform "$platform" --pull=always --user 0 \
                    --entrypoint /bin/sh "$current" -ec 'apk update >/dev/null; apk version -l "<"' |
                    awk '$2 == "<" {print}')
                if [[ -n $updates ]]; then
                    echo "$updates"
                    reason="package updates for $platform"
                    break
                fi
            done
        fi
    fi
fi
build=false
if [[ -n $reason ]]; then build=true; fi
{
    echo "version=$KEYCLOAK_VERSION"
    echo "sha256=$KEYCLOAK_SHA256"
    echo "base=$BASE"
    echo "build=$build"
    echo "latest=$promote_latest"
} >> "$GITHUB_OUTPUT"
echo "Keycloak $KEYCLOAK_VERSION on $BASE — ${reason:-no changes}" | tee -a "$GITHUB_STEP_SUMMARY"
