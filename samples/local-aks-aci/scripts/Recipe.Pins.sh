#!/usr/bin/env bash
bicep_extension_matches_repository() {
    local root=$1
    jq -e --slurpfile repository "$root/../../bicepconfig.json" '
        $repository[0].extensions.radius as $expected |
        if ($expected | type == "string" and
            test("^br:ghcr\\.io/radius-project/bicep-types-radius(:[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}|@sha256:[a-f0-9]{64})$")) and
            $repository[0].experimentalFeaturesEnabled.ociEnabled == true
        then .extensions.radius == $expected and .experimentalFeaturesEnabled.ociEnabled == true
        else error("The repository root must define a canonical Radius GHCR extension with OCI enabled")
        end
    ' "$root/bicepconfig.json" >/dev/null
}

kubernetes_recipe_commit() {
    local root=$1 radius_version=$2
    jq -er --arg version "$radius_version" '
        if type == "object" and .radiusVersion == $version and
            (.sourceCommit | type == "string" and test("^[a-f0-9]{40}$"))
        then .sourceCommit
        else error("kubernetes-recipes.lock.json must bind the Radius release to a full upstream source commit")
        end
    ' "$root/kubernetes-recipes.lock.json"
}
