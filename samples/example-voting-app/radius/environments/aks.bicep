extension radius

@description('Kubernetes namespace for the application.')
param namespace string = 'voting'

@description('Azure subscription for the PostgreSQL server and Redis cache.')
param subscriptionId string

@description('Existing Azure resource group for the PostgreSQL server and Redis cache.')
param resourceGroupName string

@description('Optional Azure region for the Redis cache. Defaults to the resource group region. Set this if Azure Managed Redis has no capacity there.')
param redisLocation string = ''

resource recipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'voting-aks'
  location: 'global'
  properties: {
    recipes: {
      'Radius.Compute/containers': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/containers:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
      'Radius.Compute/routes': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/routes:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
      'Radius.Data/redisCaches': {
        kind: 'bicep'
        source: 'mcr.microsoft.com/bicep/avm/res/cache/redis-enterprise:0.5.1'
        parameters: union(empty(redisLocation) ? {} : { location: redisLocation }, {
          name: 'amr-{{context.azure.resourceNameHash}}'
          skuName: 'Balanced_B0'
          highAvailability: 'Disabled'
          database: {
            name: 'default'
            accessKeysAuthentication: 'Enabled'
            // The vote and worker Redis clients are not cluster-aware.
            clusteringPolicy: 'EnterpriseCluster'
          }
          publicNetworkAccess: 'Enabled'
          enableTelemetry: false
          lock: {
            kind: 'None'
          }
        })
        outputs: {
          host: 'hostName'
          port: 'port'
          secrets: {
            accessKey: 'primaryAccessKey'
            url: 'primaryConnectionString'
          }
        }
      }
      'Radius.Data/postgreSqlDatabases': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/azure-aks-recipes/postgresqldatabases:0d503a33e2c3ed5f97586dc5c112f616e20bf24e'
      }
      // Managed secrets, such as the Redis URL, are Kubernetes Secrets in the Environment namespace.
      'Radius.Security/secrets': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/secrets:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
    }
  }
}

resource environment 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'aks'
  location: 'global'
  properties: {
    providers: {
      kubernetes: {
        namespace: namespace
      }
      azure: {
        subscriptionId: subscriptionId
        resourceGroupName: resourceGroupName
      }
    }
    recipePacks: [
      recipes.id
    ]
  }
}
