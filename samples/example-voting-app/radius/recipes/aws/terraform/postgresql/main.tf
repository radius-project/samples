// Radius.Data/postgreSqlDatabases on Amazon RDS for PostgreSQL, for apps that
// run on Amazon EKS. Terraform version of ../../bicep/postgresql.bicep, adapted
// from the community RDS for MySQL recipe in radius-project/resource-types-contrib
// (Data/mySqlDatabases/recipes/aws/terraform).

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
  database   = try(local.properties.database, "postgres_db")
  username   = local.properties.username
  // password is x-radius-sensitive: Radius decrypts it only for the recipe.
  password    = local.properties.password
  require_tls = try(local.properties.tls, "required") == "required"
  port        = 5432
  instance_class = {
    S = "db.t4g.micro"
    M = "db.t4g.small"
    L = "db.t4g.medium"
  }[try(local.properties.size, "S")]

  subnet_ids = [for id in split(",", var.subnetIds) : trimspace(id) if trimspace(id) != ""]

  // RDS names are unique per account and region. Add the cluster and the
  // Environment namespace so that two Radius installations don't collide.
  namespace = try(var.context.runtime.kubernetes.namespace, "")
  name      = "postgres-${substr(sha1("${var.eksClusterName}/${local.namespace}/${var.context.resource.id}"), 0, 13)}"

  tags = {
    "radapp.io/application" = try(var.context.application.id, "")
    "radapp.io/environment" = var.context.environment.id
    "radapp.io/resource"    = var.context.resource.id
  }
}

// The instance joins the EKS cluster security group, which allows all traffic
// between its members, so pods reach it without extra rules.
data "aws_eks_cluster" "cluster" {
  name = var.eksClusterName
}

resource "aws_db_subnet_group" "postgres" {
  name        = local.name
  description = "Radius PostgreSQL ${var.context.resource.name}"
  subnet_ids  = local.subnet_ids
  tags        = local.tags
}

resource "aws_db_parameter_group" "postgres" {
  // AWS can't change a parameter group's family, so include it in the name.
  name        = "${local.name}-pg${var.engineVersion}"
  description = "Radius PostgreSQL ${var.context.resource.name}"
  family      = "postgres${var.engineVersion}"
  tags        = local.tags

  parameter {
    name  = "rds.force_ssl"
    value = local.require_tls ? "1" : "0"
  }
}

resource "aws_db_instance" "postgres" {
  identifier              = local.name
  engine                  = "postgres"
  engine_version          = var.engineVersion
  instance_class          = local.instance_class
  allocated_storage       = var.allocatedStorage
  storage_type            = "gp3"
  storage_encrypted       = true
  db_name                 = local.database
  username                = local.username
  password                = local.password
  port                    = local.port
  db_subnet_group_name    = aws_db_subnet_group.postgres.name
  parameter_group_name    = aws_db_parameter_group.postgres.name
  vpc_security_group_ids  = [data.aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id]
  publicly_accessible     = false
  multi_az                = false
  backup_retention_period = 1
  deletion_protection     = false
  skip_final_snapshot     = true
  copy_tags_to_snapshot   = true
  apply_immediately       = true
  tags                    = local.tags
}

// Same values as the Kubernetes and Azure recipes, so one application
// definition works on every platform.
output "result" {
  value = {
    values = {
      host     = aws_db_instance.postgres.address
      port     = local.port
      database = local.database
    }
  }
}
