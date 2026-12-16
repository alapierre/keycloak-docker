#!/usr/bin/env bash
# Resolve the official release, never accept a URL from a dispatch input.
release_json() {
    local auth=()
    if [[ -n ${GH_TOKEN:-} ]]; then auth=(-H "Authorization: Bearer $GH_TOKEN"); fi
    curl -fsS --retry 3 "${auth[@]}" "https://api.github.com/repos/keycloak/keycloak/releases/$1"
}

resolve_upstream() {
    local requested=${1:-} release
    local semver='^[0-9]+\.[0-9]+\.[0-9]+$'
    if [[ -n $requested && ! $requested =~ $semver ]]; then
        echo 'Expected a stable Keycloak version in X.Y.Z format' >&2
        return 1
    fi
    release=$(release_json latest)
    latest=$(jq -er 'select(.draft == false and .prerelease == false) | .tag_name' <<< "$release")
    [[ $latest =~ $semver ]]
    KEYCLOAK_VERSION=${requested:-$latest}
    if [[ $KEYCLOAK_VERSION != "$latest" ]]; then
        release=$(release_json "tags/$KEYCLOAK_VERSION")
    fi
    KEYCLOAK_SHA256=$(jq -er --arg version "$KEYCLOAK_VERSION" '
        select(.tag_name == $version and .draft == false and .prerelease == false)
        | .assets[] | select(.name == ("keycloak-" + $version + ".tar.gz"))
        | .digest | select(test("^sha256:[0-9a-f]{64}$")) | ltrimstr("sha256:")
    ' <<< "$release")
    [[ $KEYCLOAK_SHA256 =~ ^[0-9a-f]{64}$ ]]
}

resolve_java() {
    local digest
    digest=$(digest_of lapierre/java-alpine:25)
    BASE="lapierre/java-alpine@$digest"
    verify_release "$BASE" 25 alapierre/java-alpine
}
