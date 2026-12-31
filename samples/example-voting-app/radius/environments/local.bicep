extension radius

@description('Kubernetes namespace for the application.')
param namespace string = 'voting'

resource recipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'voting-local'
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
      'Radius.Data/postgreSqlDatabases': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/postgresqldatabases:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
      'Radius.Data/redisCaches': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/rediscaches:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
      'Radius.Security/secrets': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/secrets:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
    }
  }
}

resource environment 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'local'
  location: 'global'
  properties: {
    providers: {
      kubernetes: {
        namespace: namespace
      }
    }
    recipePacks: [
      recipes.id
    ]
  }
}
