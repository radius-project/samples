#!/bin/bash

# ------------------------------------------------------------
# Copyright 2026 The Radius Authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# ------------------------------------------------------------

# Tests release-samples.sh against a fake gh on PATH and a temporary samples checkout.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
TEST_ROOT="$(mktemp -d)"
readonly TEST_ROOT
trap 'rm -rf "${TEST_ROOT}"' EXIT

declare -rx RELEASE_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
declare -rx OTHER_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
declare -rx PUBLISHED_SHA=dddddddddddddddddddddddddddddddddddddddd

mkdir -p "${TEST_ROOT}/bin"
cat >"${TEST_ROOT}/bin/gh" <<'EOF'
#!/bin/bash
set -euo pipefail

[[ "$1" == api ]] || exit 1
shift
method=""
endpoint=""
fields=""
input=false
while [[ $# -gt 0 ]]; do
  case "$1" in
  --method) method="$2"; shift 2 ;;
  --input) [[ "$2" == - ]]; input=true; shift 2 ;;
  --jq) shift 2 ;;
  --silent) shift ;;
  -f | -F) fields+="$2"$'\n'; shift 2 ;;
  *) [[ -z "${endpoint}" ]]; endpoint="$1"; shift ;;
  esac
done
# Like gh, default to POST when the request has fields or a body.
if [[ -z "${method}" ]]; then
  if [[ -n "${fields}" || "${input}" == true ]]; then method=POST; else method=GET; fi
fi
printf '%s %s\n' "${method}" "${endpoint}" >>"${REQUEST_LOG}"
payload=""
if [[ "${input}" == true ]]; then payload="$(cat)"; fi

case "${method} ${endpoint}" in
"POST graphql")
  [[ "${fields}" == *$'owner=radius-project\n'* && "${fields}" == *$'name=samples\n'* ]]
  [[ "${fields}" == *$'ref=refs/heads/v0.99\n'* && "${fields}" == *'signature { isValid }'* ]]
  if [[ "${SCENARIO}" == lookup-error ]]; then
    echo "injected branch lookup failure" >&2
    exit 42
  fi
  # The published tip matches when its only parent is the checkout, its tree is the staged
  # release configuration, and GitHub verified its signature.
  parents="[\"$(git rev-parse HEAD)\"]" tree="$(git write-tree)" signature='{"isValid":true}'
  case "${SCENARIO}" in
  published) ;;
  published-unverified) signature='{"isValid":false}' ;;
  published-unsigned) signature=null ;;
  existing | published-other-parent) parents="[\"${OTHER_SHA}\"]" ;;
  published-two-parents) parents="[\"$(git rev-parse HEAD)\",\"${OTHER_SHA}\"]" ;;
  published-other-tree) tree=cccccccccccccccccccccccccccccccccccccccc ;;
  lookup-incomplete) echo '{"data":{"repository":null}}'; exit 0 ;;
  *) echo '{"data":{"repository":{"ref":null}}}'; exit 0 ;;
  esac
  jq --null-input --compact-output --arg oid "${PUBLISHED_SHA}" --arg tree "${tree}" \
    --argjson parents "${parents}" --argjson signature "${signature}" \
    '{data: {repository: {ref: {target: {oid: $oid, tree: {oid: $tree},
      parents: {nodes: ($parents | map({oid: .}))}, signature: $signature}}}}}'
  ;;
"POST repos/radius-project/samples/git/blobs")
  jq --exit-status '.encoding == "base64"' <<<"${payload}" >/dev/null
  jq --raw-output .content <<<"${payload}" | base64 --decode | git hash-object -w --stdin
  ;;
"POST repos/radius-project/samples/git/trees")
  jq --exit-status --arg base "$(git rev-parse 'HEAD^{tree}')" \
    --argjson count "$(git diff --cached --name-only | wc -l)" \
    '.base_tree == $base and (.tree | length) == $count' <<<"${payload}" >/dev/null
  while read -r path sha; do
    [[ "$(git rev-parse ":${path}")" == "${sha}" ]]
  done < <(jq --raw-output '.tree[] | "\(.path) \(.sha)"' <<<"${payload}")
  if [[ "${SCENARIO}" == wrong-tree ]]; then echo eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee; else git write-tree; fi
  ;;
"POST repos/radius-project/samples/git/commits")
  jq --exit-status --arg parent "$(git rev-parse HEAD)" --arg tree "$(git write-tree)" \
    --arg message "$(printf 'Update samples for v0.99\n\nSigned-off-by: %s <%s>' "${BOT_NAME}" "${BOT_EMAIL}")" '
    keys == ["message", "parents", "tree"] and .message == $message and .tree == $tree and .parents == [$parent]
  ' <<<"${payload}" >/dev/null
  verified=true reason=valid
  if [[ "${SCENARIO}" == unsigned ]]; then verified=false reason=unsigned; fi
  jq --null-input --arg sha "${RELEASE_SHA}" --arg reason "${reason}" --argjson verified "${verified}" \
    '{sha: $sha, verification: {verified: $verified, reason: $reason}}'
  ;;
"GET repos/radius-project/samples/git/ref/heads/v0.99")
  [[ "${SCENARIO}" != create ]]
  ;;
"POST repos/radius-project/samples/git/refs")
  [[ "${fields}" == *$'ref=refs/heads/v0.99\n'* && "${fields}" == *$"sha=${RELEASE_SHA}"$'\n'* ]]
  ;;
"PATCH repos/radius-project/samples/git/refs/heads/v0.99")
  [[ "${fields}" == *$'force=false\n'* && "${fields}" == *$"sha=${RELEASE_SHA}"$'\n'* ]]
  if [[ "${SCENARIO}" == published-* ]]; then
    echo "non-fast-forward branch update rejected" >&2
    exit 42
  fi
  ;;
*)
  echo "Unexpected API request: ${method} ${endpoint}" >&2
  exit 1
  ;;
esac
EOF
chmod +x "${TEST_ROOT}/bin/gh"

CASES=0

run_case() {
  local scenario="$1"
  local expected="$2"
  local root="${TEST_ROOT}/${scenario}"
  local repo="${root}/samples"
  local requests="${root}/requests"
  local before status=0 output

  mkdir -p "${repo}/.github/scripts"
  cp "${SCRIPT_DIR}"/release-* "${SCRIPT_DIR}/validate_semver.py" "${repo}/.github/scripts/"
  # Keep publication tests offline. A verified rerun must not need the registry.
  cat >"${repo}/.github/scripts/verify_release_bicep_refs.py" <<'EOF'
import os
import sys

sys.exit(1 if os.environ["SCENARIO"] == "published" else 0)
EOF
  git -C "${repo}" init -q -b edge
  git -C "${repo}" config user.name "Release fixture"
  git -C "${repo}" config user.email fixture@example.test
  git -C "${repo}" config commit.gpgsign false
  git -C "${repo}" config core.autocrlf false
  # Both registry forms keep the fixture valid while the release configuration moves from
  # azurecr.io to GHCR.
  cat >"${repo}/bicepconfig.json" <<'EOF'
{
  "experimentalFeaturesEnabled": {
    "ociEnabled": true
  },
  "extensions": {
    "radius": "br:ghcr.io/radius-project/bicep-types-radius:edge",
    "radiusLegacy": "br:biceptypes.azurecr.io/radius:latest"
  }
}
EOF
  git -C "${repo}" add .
  git -C "${repo}" commit -qm fixture
  before="$(git -C "${repo}" rev-parse HEAD)"
  : >"${requests}"

  output="$(
    cd "${root}"
    PATH="${TEST_ROOT}/bin:${PATH}" GH_TOKEN=fixture-token GITHUB_REPOSITORY=radius-project/samples \
      BOT_NAME=radius-release BOT_EMAIL='294554884+radius-release[bot]@users.noreply.github.com' \
      REQUEST_LOG="${requests}" SCENARIO="${scenario}" \
      bash "${SCRIPT_DIR}/release-samples.sh" 0.99.0 2>&1
  )" || status=$?

  fail() {
    echo "FAIL: ${scenario}: $1" >&2
    echo "--- requests" >&2
    cat "${requests}" >&2
    echo "--- output" >&2
    echo "${output}" >&2
    return 1
  }

  if [[ "${expected}" == success ]]; then
    [[ "${status}" == 0 ]] || fail "exited with ${status}"
  else
    [[ "${status}" != 0 ]] || fail "unexpectedly succeeded"
    if grep -Fq 'already has verified release commit' <<<"${output}"; then
      fail "reported an existing release"
    fi
  fi

  case "${scenario}" in
  create)
    grep -Fxq 'POST repos/radius-project/samples/git/refs' "${requests}" || fail "did not create the branch"
    ! grep -Fq 'PATCH ' "${requests}" || fail "updated a missing branch"
    ;;
  existing)
    grep -Fxq 'PATCH repos/radius-project/samples/git/refs/heads/v0.99' "${requests}" || fail "did not fast-forward the branch"
    ! grep -Fxq 'POST repos/radius-project/samples/git/refs' "${requests}" || fail "created an existing branch"
    ;;
  published)
    grep -Fq "v0.99 already has verified release commit ${PUBLISHED_SHA} for ${before}" <<<"${output}" ||
      fail "did not report the published release"
    [[ "$(<"${requests}")" == 'POST graphql' ]] || fail "made requests after the lookup"
    ;;
  published-unverified | published-unsigned)
    grep -Fq "v0.99 tip ${PUBLISHED_SHA} matches this release, but GitHub has not verified its signature" <<<"${output}" ||
      fail "did not report the unverified tip"
    [[ "$(<"${requests}")" == 'POST graphql' ]] || fail "made requests after the lookup"
    ;;
  lookup-error | lookup-incomplete)
    grep -Fq 'Could not look up v0.99' <<<"${output}" || fail "did not report the failed lookup"
    [[ "$(<"${requests}")" == 'POST graphql' ]] || fail "made requests after the lookup"
    ;;
  published-other-parent | published-two-parents | published-other-tree)
    # The tip is not reused: the script creates its own commit, and the fast-forward-only update fails.
    grep -Fxq 'POST repos/radius-project/samples/git/commits' "${requests}" || fail "did not create a release commit"
    grep -Fxq 'PATCH repos/radius-project/samples/git/refs/heads/v0.99' "${requests}" || fail "did not try the fast-forward update"
    ! grep -Fxq 'POST repos/radius-project/samples/git/refs' "${requests}" || fail "created an existing branch"
    ;;
  unsigned)
    grep -Fq "GitHub did not verify commit ${RELEASE_SHA}" <<<"${output}" || fail "did not report the unverified commit"
    [[ "$(tail -n 1 "${requests}")" == 'POST repos/radius-project/samples/git/commits' ]] || fail "continued after verification failed"
    ;;
  wrong-tree)
    grep -Fq 'does not match the local changes' <<<"${output}" || fail "did not report the tree mismatch"
    ! grep -Fq '/git/commits' "${requests}" || fail "created a commit from an unexpected tree"
    ;;
  *) fail "unknown scenario" ;;
  esac

  [[ "$(git -C "${repo}" rev-parse HEAD)" == "${before}" ]] || fail "moved HEAD"
  [[ "$(git -C "${repo}" branch --show-current)" == edge ]] || fail "changed branch"
  CASES=$((CASES + 1))
  printf 'PASS: %s\n' "${scenario}"
}

run_case create success
run_case existing success
run_case published success
run_case published-unverified failure
run_case published-unsigned failure
run_case published-other-parent failure
run_case published-two-parents failure
run_case published-other-tree failure
run_case lookup-error failure
run_case lookup-incomplete failure
run_case unsigned failure
run_case wrong-tree failure

echo "Samples release script tests passed (${CASES} cases)."
