# Radius Samples

This repository contains the source code for quickstarts, reference apps, and tutorials for Radius.

To try out one of these samples, visit https://docs.radapp.io

## Bicep extension compatibility

For Radius 0.63, use the [`v0.63` samples branch](https://github.com/radius-project/samples/tree/v0.63). Use `br:ghcr.io/radius-project/bicep-types-radius:0.63` to track stable 0.63 releases, or `br:ghcr.io/radius-project/bicep-types-radius:0.63.0` to pin the exact 0.63.0 release. The AWS extension uses the same tags under `br:ghcr.io/radius-project/bicep-types-aws`. For older Radius releases, use the matching samples release branch and keep its extension configuration.

For development, use the `edge` samples branch and the `:edge` extension tags. Unlike ACR's development `latest`, GHCR `latest` tracks the newest approved stable release. GHCR extensions require a Radius release that bundles Bicep v0.45.6 or later and `experimentalFeaturesEnabled.ociEnabled: true` in every effective `bicepconfig.json`, including sample-local overrides.

The release script updates canonical GHCR `edge` extension references in the root and tracked sample-local `bicepconfig.json` files to the `X.Y` channel for a stable release and to the full version for a release candidate, preserving either `-rc.N` or `-rcN` spelling. Deliberate version/digest pins, local archives, and custom registry references remain unchanged, as does release branch naming. To pin either extension by digest, use `@sha256:<manifest-digest>` instead of the tag, with that package's 64-character lowercase hexadecimal manifest digest.

Before publishing a release, the script verifies anonymous access to every rewritten Radius and AWS extension manifest in the staged configs. Missing tags, private artifacts, or lookup failures stop the release before any GitHub API write. The configuration rewrite helper remains offline and does not publish artifacts or fall back to another tag.

The [local-aks-aci sample](samples/local-aks-aci/README.md) follows the repository's GHCR extension policy: `edge` during development and the selected stable channel or full RC tag in generated release copies. Its Radius CLI and control planes remain pinned to `0.62.0`, independently of the extension tag. Its prerequisite checks compare the sample with the repository root configuration; keep both when copying the sample. Existing users must rerun `00-prepare` because the configuration is fingerprinted.

See the [Bicep extension migration design](https://github.com/radius-project/radius/blob/02fe18b81feeb2e966ed76aa6b5439b61dc475ec/eng/design-notes/tools/2026-09-bicep-extension-ghcr-migration.md) for the registry migration background.

## Codespace

The current repository offers a codespace setup with Radius and its dependencies installed.  Try it out for free!

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/radius-project/samples)

## Samples

| Sample | Description |
|--------|-------------|
| **demo** | The "swiss army knife" sample for Radius. Displays environment variables, networking information, Radius connections, and more.
| **aws** | A simple app to interact with AWS S3
| **aws-sqs** | A simple app to interact with AWS SQS
| **dapr** | A 2-tier app leveraging Dapr building blocks
| **eshop** | A radified version of eShop on Containers, the .NET reference app
| **eshop-dapr** | A radified version of eShop on Dapr
| **volumes** | An app to interact with mounted volumes

### Resource type samples

Each of these samples connects a real third-party application to a cloud resource provisioned through a Radius resource type wired directly to a standard Azure Verified Module (AVM). Every directory is self-contained (`app.bicep`, `env-azure.bicep`, `bicepconfig.json`, and any application source) with its own README.

| Sample | Resource type | Application |
|--------|---------------|-------------|
| **kafka-ui** | `Radius.Messaging/kafka` (Azure Event Hubs) | Kafbat Kafka UI |
| **berriai-litellm** | `Radius.AI/models` (Azure OpenAI) | LiteLLM proxy |
| **mongo-express-mongo-express** | `Radius.Data/mongoDatabases` (Azure Cosmos DB for MongoDB) | mongo-express |
| **dockersamples-todo-list-app** | `Radius.Data/mySqlDatabases` (Azure MySQL) | Docker todo-list-app |
| **sosedoff-pgweb** | `Radius.Data/postgreSqlDatabases` (Azure PostgreSQL) | pgweb, built from source and run |
| **warpstreamlabs-bento** | `Radius.Messaging/rabbitMQ` (Azure Service Bus) | Bento streaming pipeline, built from source |
| **radius-project-samples-demo** | `Radius.Data/redisCaches` (Azure Managed Redis) | Radius samples demo app |
| **sqlpad-sqlpad** | `Radius.Data/sqlServerDatabases` (Azure SQL) | SQLPad SQL client UI, built from source |
| **azure-search-api** | `Radius.AI/search` (Azure AI Search) | Go search API service, built from source |
| **drakkan-sftpgo** | `Radius.Storage/objectStorage` (Azure Blob Storage) | SFTPGo |
