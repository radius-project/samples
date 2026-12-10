extension radius

@description('Kubernetes namespace for the application.')
param namespace string = 'voting'

@description('Recipes for RDS and ElastiCache: bicep uses the AWS recipes from radius-project/resource-types-contrib, terraform uses the Terraform recipes in this sample.')
@allowed([
  'bicep'
  'terraform'
])
param recipeKind string = 'bicep'

@description('Terraform module source for the folder that contains the redis and postgresql Terraform recipes. Used when recipeKind is terraform.')
param terraformRecipeSource string = 'git::https://github.com/radius-project/samples.git//samples/example-voting-app/radius/recipes/aws/terraform'

@description('Git branch, tag, or commit of terraformRecipeSource to use.')
param terraformRecipeRef string = 'main'

@description('AWS account ID that hosts the EKS cluster.')
param awsAccountId string

@description('AWS Region of the EKS cluster, for example us-west-2.')
param awsRegion string

@description('Name of the EKS cluster. RDS and ElastiCache join its cluster security group.')
param eksClusterName string

@description('Comma-separated IDs of private subnets in the EKS cluster VPC, in at least two Availability Zones.')
param subnetIds string

var awsRecipeParameters = {
  eksClusterName: eksClusterName
  subnetIds: subnetIds
}

var awsRecipeSources = {
  bicep: {
    postgresql: 'ghcr.io/radius-project/aws-eks-recipes/postgresqldatabases:7d522c7041adf043513d7b943936713da2417d23'
    redis: 'ghcr.io/radius-project/aws-eks-recipes/rediscaches:7d522c7041adf043513d7b943936713da2417d23'
  }
  terraform: {
    postgresql: '${terraformRecipeSource}/postgresql?ref=${terraformRecipeRef}'
    redis: '${terraformRecipeSource}/redis?ref=${terraformRecipeRef}'
  }
}[recipeKind]

resource recipes 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'voting-aws'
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
        kind: recipeKind
        source: awsRecipeSources.postgresql
        parameters: awsRecipeParameters
      }
      'Radius.Data/redisCaches': {
        kind: recipeKind
        source: awsRecipeSources.redis
        parameters: awsRecipeParameters
      }
      'Radius.Security/secrets': {
        kind: 'bicep'
        source: 'ghcr.io/radius-project/kube-recipes/secrets:0c3eaf14e7acc074420e78fda4d66c51541a8145'
      }
    }
  }
}

resource environment 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'aws'
  location: 'global'
  properties: {
    providers: {
      kubernetes: {
        namespace: namespace
      }
      aws: {
        accountId: awsAccountId
        region: awsRegion
      }
    }
    recipePacks: [
      recipes.id
    ]
  }
}
