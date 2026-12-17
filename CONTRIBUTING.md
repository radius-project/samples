# Contributing

Radius is in an early phase of development right now. We welcome feedback in the form of issues that comes from usage and is aligned with the current scope and goals of the project. We also welcome contributions and PRs for bug fixes or security fixes. For new functionality or new samples please open an issue first to discuss the scope and goals of the feature. We will not accept new functionality or samples without an issue first.

The **Sample CI environments** section describes the
[`edge` branch](https://github.com/radius-project/samples/blob/edge/CONTRIBUTING.md#sample-ci-environments),
where its linked template lives. Release branches retain their version-specific CI.

## How to contribute

1. Fork the repository
2. Create a branch for your changes
3. Make your changes
4. Open a PR
5. Wait for a maintainer to review your PR

## Sample CI environments

The **Test Samples (K3D)** workflow creates a separate cluster for each sample.
Its `resourceProvider` matrix entry must match the sample's application and
environment resource types. Edge runs download the CLI from
`ghcr.io/radius-project/rad/linux-amd64:edge`, matching the official installer;
the older `:latest` artifact does not track current edge builds. The workflow
prints `rad version` so the installed build is visible in the logs.

The demo uses `Radius.Core` and the default container recipe pack, matching the
current CLI's default resource model.

Dapr and volumes still use `Applications.Core`. CI deploys
[a legacy environment template](.github/test/legacy-environment.bicep) and passes
its full resource ID to `rad deploy`, rather than using `rad env create` or
`rad env switch`, which now target `Radius.Core`. These samples do not need
recipe registration: Dapr provisions Redis and its state-store component
manually, and volumes uses an ephemeral volume. Cleanup deletes their isolated
test resource group because current `rad app delete` only targets `Radius.Core`.

The **Validate Bicep Code** workflow builds every `.bicep` file in a clean
checkout. When a sample uses `loadTextContent`, `loadFileAsBase64`,
`loadJsonContent`, or `loadYamlContent` on a file that its scripts generate and
`.gitignore` excludes, the validator creates a temporary placeholder and removes
it after the build. Missing files that are not git-ignored still fail validation.

## Branches and releases

`edge` is the default branch and the target for every PR. Release branches are
never merged back into `edge`; there are no upmerges.

To fix a supported release, merge the fix to `edge` first. Then backport it in a
separate PR into that release's `vX.Y` branch.

The Radius release workflow dispatches these sample workflows:

- **Release candidate:** **Test Samples (K3D)** runs on `edge` with the RC
  version. The exact `edge` commit that it tests is the snapshot for that RC.
- **Final release:** **Release samples** runs on `edge` with the final `X.Y.0`
  version and the accepted snapshot commit. It fails unless that commit is on `edge`.
  It then publishes `vX.Y` as that commit plus one App-signed commit that
  changes only release configuration, such as Bicep extension versions.
  A rerun that finds that release already published as a verified commit
  succeeds without changes.
  `edge` stays the default branch. **Test Samples (K3D)** then runs on `vX.Y`.
- **Patch release:** **Test Samples (K3D)** runs on `vX.Y` with the patch
  version.

The **Test release script** job in **Validate Bicep Code** runs
`.github/scripts/release-samples_test.sh` on every PR. It runs the release script
against a fake `gh`, so the test needs no credentials and writes nothing to GitHub.

## Code of Conduct

Please refer to our [Radius Community Code of Conduct](https://github.com/project-radius/radius/blob/main/CODE_OF_CONDUCT.md)
