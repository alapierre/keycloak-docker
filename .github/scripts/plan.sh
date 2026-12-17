#!/usr/bin/env bash
set -euo pipefail
source .github/scripts/registry.sh
source .github/scripts/upstream.sh

resolve_upstream "${FORCE_VERSION:-}"
resolve_java
promote_latest=false
if [[ $KEYCLOAK_VERSION == "$latest" ]]; then promote_latest=true; fi

# Show up to five upgrades from the first platform that triggered the build.
apk_reason() {
    awk -v platform="$1" '
        BEGIN { printf "APK updates available on `%s`", platform }
        NF == 3 && $1 ~ /^[A-Za-z0-9._+~-]+$/ && $3 ~ /^[A-Za-z0-9._+~-]+$/ && shown < 5 {
            printf "%s`%s` → `%s`", (shown++ ? ", " : " — "), $1, $3
        }
        END { if (NR > shown) printf " (+%d more)", NR - shown }
    '
}

# A version can be rebuilt many times on newer signed Java images. Do not
# execute the legacy unsigned Keycloak image during the first release.
reason="Build validation"
if [[ $GITHUB_EVENT_NAME == workflow_dispatch ]]; then
    reason="Manual rebuild of Keycloak $KEYCLOAK_VERSION"
fi
if [[ $GITHUB_EVENT_NAME == schedule ]]; then
    tags=$(git tag --list '*-b*' | sed -nE 's/^([0-9]+\.[0-9]+\.[0-9]+)-b[0-9]+\.[0-9]+$/\1/p' | sort -Vu)
    highest=$(tail -1 <<< "$tags")
    if [[ -n $highest && $(printf '%s\n' "$highest" "$latest" | sort -V | tail -1) != "$latest" ]]; then
        echo "Upstream latest is older than released version $highest" >&2
        exit 1
    fi
    reason="First release of Keycloak $KEYCLOAK_VERSION"
    if [[ -n $highest ]]; then
        reason="New upstream Keycloak release \`$highest\` → \`$KEYCLOAK_VERSION\`"
    fi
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
            reason="Update latest Keycloak image from \`$previous\` to \`$latest\`"
        else
            reason=""
            base_digest=${BASE##*@}
            previous_base=$(jq -r '.annotations["org.opencontainers.image.base.digest"] // ""' <<< "$index")
            revision=$(jq -r '.annotations["org.opencontainers.image.revision"] // ""' <<< "$index")
            previous_dist=$(jq -r '.annotations["io.keycloak.distribution.sha256"] // ""' <<< "$index")
            if [[ $base_digest != "$previous_base" ]]; then
                reason="Java 25 base image changed"
                if [[ $previous_base =~ ^sha256:[0-9a-f]{64}$ ]]; then
                    reason+=" \`${previous_base:7:12}\` → \`${base_digest:7:12}\`"
                fi
            fi
            if [[ $GITHUB_SHA != "$revision" ]]; then
                reason+="${reason:+. }Source commit changed"
                if [[ $revision =~ ^[0-9a-f]{40}$ ]]; then
                    reason+=" \`${revision:0:12}\` → \`${GITHUB_SHA:0:12}\`"
                fi
            fi
            if [[ $KEYCLOAK_SHA256 != "$previous_dist" ]]; then
                reason+="${reason:+. }Keycloak distribution SHA-256 changed"
            fi
        fi
        if [[ -z $reason ]]; then
            for platform in ${PLATFORMS//,/ }; do
                manifest_digest=$(platform_digest "$platform" <<< "$index")
                updates=$(docker run --rm --platform "$platform" --pull=always --user 0 \
                    --entrypoint /bin/sh "$IMAGE@$manifest_digest" -ec 'apk update >/dev/null; apk version -l "<"' |
                    awk '$2 == "<" {print}')
                if [[ -n $updates ]]; then
                    echo "$updates"
                    reason=$(apk_reason "$platform" <<< "$updates")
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
    echo "reason=$reason"
    echo "latest=$promote_latest"
} >> "$GITHUB_OUTPUT"
echo "Keycloak $KEYCLOAK_VERSION on $BASE — ${reason:-no changes}" | tee -a "$GITHUB_STEP_SUMMARY"
