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

## Branches and releases

This release branch receives backports only. It has no release or upmerge
workflow. The Radius release workflow dispatches releases on `edge`. Merge fixes
to `edge` first, then backport them here in a separate PR. See the
[`edge` branch guidance](https://github.com/radius-project/samples/blob/edge/CONTRIBUTING.md#branches-and-releases).

## Code of Conduct

Please refer to our [Radius Community Code of Conduct](https://github.com/project-radius/radius/blob/main/CODE_OF_CONDUCT.md)
