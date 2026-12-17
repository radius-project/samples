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

set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <version> <bicepconfig.json|--all>" >&2
  exit 1
fi

VERSION_NUMBER=$1
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

python3 "${SCRIPT_DIR}/validate_semver.py" "${VERSION_NUMBER}" >&2

CHANNEL="$(printf '%s\n' "${VERSION_NUMBER}" | cut -d '.' -f 1,2)"
if [[ "${VERSION_NUMBER}" =~ ^[0-9]+\.[0-9]+\.[0-9]+- ]]; then
  if [[ "${VERSION_NUMBER}" == *+* ]]; then
    echo "Error: Prerelease build metadata cannot be used in an OCI tag." >&2
    exit 1
  fi
  CHANNEL="${VERSION_NUMBER}"
fi

if [[ "$2" != --all ]]; then
  awk -v CHANNEL="${CHANNEL}" -f "${SCRIPT_DIR}/release-bicepconfig.awk" "$2"
  exit
fi

cd "$(git rev-parse --show-toplevel)"
CONFIG_LIST="$(mktemp)"
UPDATED_CONFIG=''
cleanup() {
  rm -f -- "$CONFIG_LIST"
  if [[ -n "$UPDATED_CONFIG" ]]; then
    rm -f -- "$UPDATED_CONFIG"
  fi
}
trap cleanup EXIT

# Ignore private/untracked configs and test fixtures outside the sample tree.
git ls-files -z -- bicepconfig.json 'samples/**/bicepconfig.json' > "$CONFIG_LIST"
if [[ ! -s "$CONFIG_LIST" ]]; then
  echo "Error: No tracked Bicep configurations found." >&2
  exit 1
fi

while IFS= read -r -d '' CONFIG; do
  if grep -Fq \
    -e '"br:ghcr.io/radius-project/bicep-types-radius:edge"' \
    -e '"br:ghcr.io/radius-project/bicep-types-aws:edge"' -- "$CONFIG"; then
    UPDATED_CONFIG="$(mktemp "${CONFIG}.XXXXXX")"
    cp -p -- "$CONFIG" "$UPDATED_CONFIG"
    awk -v CHANNEL="${CHANNEL}" -f "${SCRIPT_DIR}/release-bicepconfig.awk" "$CONFIG" > "$UPDATED_CONFIG"
    mv -- "$UPDATED_CONFIG" "$CONFIG"
    UPDATED_CONFIG=''
  else
    STATUS=$?
    if [[ "$STATUS" -ne 1 ]]; then
      exit "$STATUS"
    fi
  fi
done < "$CONFIG_LIST"
