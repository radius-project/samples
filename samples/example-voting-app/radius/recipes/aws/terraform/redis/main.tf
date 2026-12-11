// Radius.Data/redisCaches on Amazon ElastiCache, for apps that run on Amazon EKS.
// Terraform version of ../../bicep/redis.bicep. Creates a single-node,
// non-clustered replication group with in-transit encryption. Clients connect
// with the rediss:// URL in the managed secret.

terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

locals {
  properties = var.context.resource.properties
  port       = 6379
  node_type = {
    S = "cache.t4g.micro"
    M = "cache.t4g.small"
    L = "cache.t4g.medium"
  }[try(local.properties.size, "S")]

  subnet_ids = [for id in split(",", var.subnetIds) : trimspace(id) if trimspace(id) != ""]

  // ElastiCache IDs are unique per account and region, at most 40 characters,
  // and lowercase. Add the cluster and the Environment namespace so that two
  // Radius installations don't collide.
  namespace = try(var.context.runtime.kubernetes.namespace, "")
  name      = "redis-${substr(sha1("${var.eksClusterName}/${local.namespace}/${var.context.resource.id}"), 0, 13)}"

  tags = {
    "radapp.io/application" = try(var.context.application.id, "")
    "radapp.io/environment" = var.context.environment.id
    "radapp.io/resource"    = var.context.resource.id
  }
}

// The cache joins the EKS cluster security group, which allows all traffic
// between its members, so pods reach it without extra rules.
data "aws_eks_cluster" "cluster" {
  name = var.eksClusterName
}

resource "aws_elasticache_subnet_group" "redis" {
  name        = local.name
  description = "Radius Redis ${var.context.resource.name}"
  subnet_ids  = local.subnet_ids
  tags        = local.tags
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id       = local.name
  description                = "Radius Redis ${var.context.resource.name}"
  engine                     = "redis"
  engine_version             = var.engineVersion
  node_type                  = local.node_type
  num_cache_clusters         = 1
  automatic_failover_enabled = false
  multi_az_enabled           = false
  port                       = local.port
  subnet_group_name          = aws_elasticache_subnet_group.redis.name
  security_group_ids         = [data.aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id]
  transit_encryption_enabled = true
  at_rest_encryption_enabled = true
  apply_immediately          = true
  tags                       = local.tags
}

// Same keys as the Kubernetes and Azure recipes. Radius stores `url` in the
// Redis resource's managed secret.
output "result" {
  value = {
    values = {
      host = aws_elasticache_replication_group.redis.primary_endpoint_address
      port = local.port
    }
    secrets = {
      url = "rediss://${aws_elasticache_replication_group.redis.primary_endpoint_address}:${local.port}"
    }
  }
  sensitive = true
}
