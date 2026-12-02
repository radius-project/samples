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

import json
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request


REFERENCE = re.compile(
    r"br:ghcr\.io/(radius-project/bicep-types-(?:radius|aws)):"
    r"([A-Za-z0-9_][A-Za-z0-9_.-]{0,127})"
)
ROLLING = {
    f"br:ghcr.io/radius-project/bicep-types-{extension}:edge"
    for extension in ("radius", "aws")
}
PROVIDER_CONFIG = "application/vnd.ms.bicep.provider.config.v1+json"


def git_output(*args):
    return subprocess.run(
        ["git", *args], check=True, capture_output=True, text=True
    ).stdout


def rewritten_references():
    paths = git_output(
        "diff", "--cached", "--name-only", "--no-renames", "-z", "HEAD", "--",
        "bicepconfig.json", "samples/**/bicepconfig.json",
    ).split("\0")
    references = set()
    for path in filter(None, paths):
        before = json.loads(git_output("show", f"HEAD:{path}"))
        after = json.loads(git_output("show", f":{path}"))
        if not isinstance(before, dict) or not isinstance(after, dict):
            raise ValueError(f"{path}: expected a JSON configuration object")
        previous = before.get("extensions", {})
        current = after.get("extensions", {})
        if not isinstance(previous, dict) or not isinstance(current, dict):
            raise ValueError(f"{path}: expected an extensions object")
        for alias, original in previous.items():
            if not isinstance(original, str) or original not in ROLLING:
                continue
            rewritten = current.get(alias)
            if rewritten == original:
                continue
            match = REFERENCE.fullmatch(rewritten) if isinstance(rewritten, str) else None
            if not match or match[1] != REFERENCE.fullmatch(original)[1]:
                raise ValueError(f"{path}: unexpected rewrite for extension {alias}")
            references.add(rewritten)
    if not references:
        raise ValueError("No rewritten public Bicep extension references are staged")
    return sorted(references)


def verify_anonymous_manifest(reference):
    match = REFERENCE.fullmatch(reference)
    if not match:
        raise ValueError(f"Not a canonical public extension reference: {reference}")
    repository, tag = match.groups()
    query = urllib.parse.urlencode({
        "service": "ghcr.io",
        "scope": f"repository:{repository}:pull",
    })
    # Request a public pull token; never use GH_TOKEN or local registry credentials.
    with urllib.request.urlopen(f"https://ghcr.io/token?{query}", timeout=30) as response:
        authorization = json.load(response)
    token = authorization.get("token") if isinstance(authorization, dict) else None
    if not isinstance(token, str) or not token:
        raise ValueError(f"{reference}: GHCR did not return an anonymous pull token")
    request = urllib.request.Request(
        f"https://ghcr.io/v2/{repository}/manifests/{tag}",
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.oci.image.manifest.v1+json",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        manifest = json.load(response)
    if (
        not isinstance(manifest, dict)
        or not isinstance(manifest.get("config"), dict)
        or manifest["config"].get("mediaType") != PROVIDER_CONFIG
    ):
        raise ValueError(f"{reference}: the public manifest is not a Bicep extension")


def main():
    reference = None
    try:
        for reference in rewritten_references():
            verify_anonymous_manifest(reference)
            print(f"Verified anonymous Bicep extension: {reference}")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        if isinstance(error, urllib.error.HTTPError):
            error.close()
        subject = reference or "staged release configurations"
        print(f"Error: Cannot verify {subject}: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
