# Example Voting App – One application, three targets with Radius

This sample shows how to deploy one application definition to **local Kubernetes**, **Azure Kubernetes Service (AKS)**, and **Amazon Elastic Kubernetes Service (EKS)** with [Radius](https://radapp.io), an open-source application platform that lets developers and platform engineers define, deploy, and manage cloud-native applications across any infrastructure.

## Example Voting App application

This sample is the [Docker example voting app](https://github.com/dockersamples/example-voting-app). Users vote for cats or dogs in the `vote` frontend, a `worker` moves votes from Redis to PostgreSQL, and the `result` frontend shows the totals.

<p align="center">
  <img src="images/voting-app.png" width="45%">
  <img src="images/voting-results.png" width="45%">
</p>

At the completion of this walkthrough, the Radius application graph will look like:

<p align="center">
  <img src="images/radius-dashboard.png">
</p>

The Radius application graph above is the source of truth for Radius resource relationships and target mappings.

<details>
<summary>Application architecture (click to expand)</summary>

```mermaid
flowchart LR
  subgraph vote_unit["vote deployment unit"]
    vote["vote frontend: Python"]
    worker["worker: .NET"]
  end
  vote --> redis["redis"]
  redis --> worker
  worker --> db["db: PostgreSQL"]
  db --> result["result: Node.js"]
```

| Component | What it does |
| --- | --- |
| `vote` | Python frontend that writes votes to Redis. Runs the `worker` container alongside it. |
| `worker` | .NET worker that moves votes from Redis to PostgreSQL |
| `result` | Node.js frontend that shows the totals from PostgreSQL |
| `redis` | In-memory queue/cache between `vote` and `worker` |
| `db` | PostgreSQL database for persisted vote totals |

</details>

## 📁 Repository structure

```
example-voting-app/
├── README.md
├── images/                         # Screenshots
├── radius/
│   ├── app.bicep                   # Application definition (what the developer writes)
│   ├── bicepconfig.json
│   ├── environments/               # local.bicep, aks.bicep, aws.bicep
│   └── recipes/
│       └── aws/
│           └── terraform/          # postgresql/ and redis/: Terraform recipes for RDS and ElastiCache
└── src/                            # vote, worker, and result source, adapted from the Docker example voting app (see NOTICE)
```

## ✅ Prerequisites

- [Radius CLI](https://docs.radapp.io/installation/install-radius/), latest release
- [kubectl](https://kubernetes.io/docs/tasks/tools/#kubectl), `git`, and `openssl`

**For local deployment:**

- A local Kubernetes cluster, such as [k3d](https://k3d.io), [kind](https://kind.sigs.k8s.io), Docker Desktop, or Podman Desktop

**For AKS or EKS deployment:**

- An AKS or EKS cluster. Your user must have the **cluster-admin** role.
- An OCI registry that you can push recipes to, such as GitHub Container Registry
- For AKS: the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) and an existing Azure resource group
- For EKS: the [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)

---

## 🚀 Walkthrough

### Step 1: Clone the repository

Get the application definition, Environment files, and recipes for this sample.

```bash
git clone https://github.com/radius-project/samples.git
cd samples/samples/example-voting-app
```

### Step 2: Install Radius on the Kubernetes cluster

Radius runs as a set of services in your cluster and deploys the application and its infrastructure. Install Radius on your cluster. Replace `<context>` here and in later steps with your cluster's kubectl context, which `kubectl config get-contexts` lists:

```bash
rad install kubernetes --kubecontext <context>
```

> [!NOTE]
> For AKS or EKS, Radius needs cloud credentials to create resources. Choose a credential type and follow its guide, which includes any extra `rad install` flags it needs:
>
> - Azure: [workload identity](https://docs.radapp.io/installation/cloud-providers/azure-workload-identity/) or [service principal](https://docs.radapp.io/installation/cloud-providers/azure-service-principal/)
> - AWS: [IAM roles for service accounts (IRSA)](https://docs.radapp.io/installation/cloud-providers/aws-irsa/) or [access keys](https://docs.radapp.io/installation/cloud-providers/aws-access-key/)

Verify the installation:

```bash
kubectl --context <context> get pods -n radius-system
```

You should see all Radius pods running:

```
NAME                READY   STATUS    RESTARTS   AGE
applications-rp      1/1     Running   0          1m
bicep-de             1/1     Running   0          1m
contour-contour      1/1     Running   0          1m
contour-envoy        1/1     Running   0          1m
controller           1/1     Running   0          1m
dashboard            1/1     Running   0          1m
dynamic-rp           1/1     Running   0          1m
ucp                  1/1     Running   0          1m
```

### Step 3: Create the Radius Environment

A Radius Environment is where you configure *which* recipes to use and *where* infrastructure is provisioned. Each Environment file in `radius/environments/` creates an Environment and its Recipe Pack.

| Path | What it does | Jump to |
| --- | --- | --- |
| **Local** | Everything runs in your local Kubernetes cluster | [Local ↓](#local) |
| **AKS** | Containers on AKS, Redis and PostgreSQL in Azure | [AKS ↓](#aks) |
| **AWS** | Containers on EKS, Redis and PostgreSQL in AWS, with Bicep or Terraform recipes | [AWS ↓](#aws) |

#### Local

Create a workspace, a resource group, and the namespace for the application:

```bash
rad workspace create kubernetes voting-local --context <context>
rad group create voting
rad group switch voting
kubectl --context <context> create namespace voting
```

Deploy the Environment. It uses published recipes, so there is nothing to publish:

```bash
rad deploy radius/environments/local.bicep
```

> [!TIP]
> Skip to [Verify the Environment](#verify-the-environment) after completing the Local path.

#### AKS

Register Azure credentials with Radius, using the guide you chose in [Step 2](#step-2-install-radius-on-the-kubernetes-cluster). The identity needs the Contributor role on your Azure resource group.

Create a workspace, a resource group, and the namespace for the application:

```bash
rad workspace create kubernetes voting-aks --context <context>
rad group create voting
rad group switch voting
kubectl --context <context> create namespace voting
```

> [!NOTE]
> AKS data services are region-dependent:
> - PostgreSQL flexible server is created in the resource group's region. Use a resource group in a region where [Azure Database for PostgreSQL flexible server](https://learn.microsoft.com/azure/postgresql/flexible-server/overview#azure-regions) is available to your subscription. Otherwise deployment fails with `The value of the 'Version' should be in: []`.
> - Azure Managed Redis isn't available in every region, and capacity for the smallest tier can vary. If Redis provisioning fails, add `--parameters redisLocation=<region>` with another [supported region](https://learn.microsoft.com/azure/redis/overview#availability-by-region), delete the failed cache, and redeploy.

Deploy the Environment. It uses published recipes from [radius-project/resource-types-contrib](https://github.com/radius-project/resource-types-contrib), so there is nothing to publish:

```bash
rad deploy radius/environments/aks.bicep \
  --parameters subscriptionId=$(az account show --query id -o tsv) \
  --parameters resourceGroupName=<resource-group>
```

> [!TIP]
> Skip to [Verify the Environment](#verify-the-environment) after completing the AKS path.

#### AWS

Register AWS credentials with Radius, using the guide you chose in [Step 2](#step-2-install-radius-on-the-kubernetes-cluster).

Create a workspace, a resource group, and the namespace for the application:

```bash
rad workspace create kubernetes voting-aws --context <context>
rad group create voting
rad group switch voting
kubectl --context <context> create namespace voting
```

For AWS, choose one option: Bicep recipes from [radius-project/resource-types-contrib](https://github.com/radius-project/resource-types-contrib) or Terraform recipes from this sample.

> [!NOTE]
> AWS networking prerequisites:
> - For `subnetIds`, use private subnets of the cluster VPC in at least two Availability Zones, with no more than one subnet per Availability Zone.
> - RDS and ElastiCache are created in the EKS cluster's VPC and join the EKS **cluster security group**, so pods reach them on TCP 5432 and 6379 without extra rules. If your node groups use a different security group, allow those ports from it.

##### Option 1: Bicep recipes

This option uses the published AWS recipes from [radius-project/resource-types-contrib](https://github.com/radius-project/resource-types-contrib), so there is nothing to publish. Radius creates the resources through AWS Cloud Control. Both recipes require TLS, which the application supports.

Deploy the Environment:

```bash
rad deploy radius/environments/aws.bicep \
  --parameters recipeKind=bicep \
  --parameters awsAccountId=$(aws sts get-caller-identity --query Account --output text) \
  --parameters awsRegion=<region> \
  --parameters eksClusterName=<cluster-name> \
  --parameters subnetIds=<subnet-1>,<subnet-2>
```

##### Option 2: Terraform recipes

Radius pulls Terraform recipes from a Git repository instead of an OCI registry, so there is nothing to publish. By default, `aws.bicep` points to the `radius/recipes/aws/terraform` folder of this sample on the `main` branch of `radius-project/samples`. When you deploy, Radius downloads the modules from GitHub and runs Terraform. Changes in your local clone aren't used.

> [!WARNING]
> **Known issue:** With the default memory limit, the Radius `dynamic-rp` pod runs out of memory when it runs both AWS Terraform recipes ([radius-project/radius#13943](https://github.com/radius-project/radius/issues/13943)). Until it's fixed, reinstall Radius with a higher limit. Keep any flags from your credential guide, such as `--set global.aws.irsa.enabled=true` for IRSA.

```bash
rad install kubernetes --kubecontext <context> --reinstall \
  --set dynamicrp.resources.limits.memory=2Gi
```

If a deployment stalls on the default limit, Terraform can leave state locks behind. Delete them before you retry:

```bash
kubectl --context <context> -n radius-system get leases -o name | grep lock-tfstate | xargs kubectl --context <context> -n radius-system delete
```

Deploy the Environment:

```bash
rad deploy radius/environments/aws.bicep \
  --parameters recipeKind=terraform \
  --parameters awsAccountId=$(aws sts get-caller-identity --query Account --output text) \
  --parameters awsRegion=<region> \
  --parameters eksClusterName=<cluster-name> \
  --parameters subnetIds=<subnet-1>,<subnet-2>
```

> [!TIP]
> To use modified Terraform recipes, push them to your fork and point Radius at it: add `--parameters terraformRecipeSource=git::https://github.com/<org>/samples.git//samples/example-voting-app/radius/recipes/aws/terraform` and `--parameters terraformRecipeRef=<branch>`.

#### Verify the Environment

Replace `<environment>` with `local`, `aks`, or `aws`. Confirm the Environment was created:

```bash
rad environment show <environment>
```

Verify the recipes in its Recipe Pack:

```bash
rad recipe-pack show voting-<environment>
```

```
RECIPE PACK   GROUP
voting-local  voting

RECIPES:
Radius.Compute/containers
   Kind: bicep
   Source: ghcr.io/radius-project/kube-recipes/containers:0c3eaf14e7acc074420e78fda4d66c51541a8145
...
```

<details>
<summary>Learn about the recipes in this sample (click to expand)</summary>

Learn more in the Radius docs:

- [Recipe Packs](https://docs.radapp.io/concepts/recipe-packs/)
- [Manage Recipe Packs](https://docs.radapp.io/management/recipe-packs/)
- [Use existing recipes](https://docs.radapp.io/management/existing-recipes/)
- [Author custom recipes](https://docs.radapp.io/extensibility/custom-recipes/)

Published recipe source used by this sample:

- [radius-project/resource-types-contrib](https://github.com/radius-project/resource-types-contrib)
</details>

### Step 4: Deploy the application

Deploy the same `app.bicep` to your Environment. Radius runs the Environment's recipes to create the containers, Redis, and PostgreSQL, and connects them to the application.

The Radius Gateway routes requests to the `vote` and `result` frontends by hostname. Locally, the hostnames default to `vote.localhost` and `result.localhost`.

**Local**

```bash
export POSTGRES_PASSWORD="$(openssl rand -hex 16)"
rad deploy radius/app.bicep --environment local \
  --parameters postgresPassword="$POSTGRES_PASSWORD"
```

**AKS or EKS**

Get the Gateway's public IP address. These hostnames use [nip.io](https://nip.io), which resolves `vote.<ip>.nip.io` to `<ip>`, so you don't need to create DNS records.

On AKS:

```bash
export GATEWAY_IP=$(kubectl --context <context> get gateway radius -n radius-system \
  -o jsonpath='{.status.addresses[0].value}')
```

On EKS, the Gateway's address is a load balancer hostname, so resolve it to an IP address:

```bash
export GATEWAY_IP=$(dig +short $(kubectl --context <context> get gateway radius -n radius-system \
  -o jsonpath='{.status.addresses[0].value}') | head -1)
```

Deploy the application. Replace `<environment>` with `aks` or `aws`:

```bash
export POSTGRES_PASSWORD="$(openssl rand -hex 16)"
rad deploy radius/app.bicep --environment <environment> \
  --parameters postgresPassword="$POSTGRES_PASSWORD" \
  --parameters voteHostname=vote.$GATEWAY_IP.nip.io \
  --parameters resultHostname=result.$GATEWAY_IP.nip.io
```

> [!TIP]
> nip.io is for quick tests. AWS can change a load balancer's IP addresses, so on EKS the URLs can stop working. For a stable setup, create DNS records that point to the Gateway's address and pass those names as `voteHostname` and `resultHostname`.

The `vote`, `worker`, and `result` images are prebuilt from the source in `src/`.

> [!NOTE]
> Deployment takes 1–2 minutes locally, or about 10 minutes when provisioning Azure or AWS resources.

When the deployment is complete, you should see output similar to:

```
Deployment Complete

Resources:
    result          Radius.Compute/containers
    vote            Radius.Compute/containers
    result-route    Radius.Compute/routes
    vote-route      Radius.Compute/routes
    example-voting-app Radius.Core/applications
    db              Radius.Data/postgreSqlDatabases
    redis           Radius.Data/redisCaches
```

### Step 5: Access the application

Open the `vote` frontend to cast a vote and the `result` frontend to see it counted.

**Local**

Port-forward the Gateway:

```bash
kubectl --context <context> port-forward -n radius-system svc/contour-envoy 8080:80
```

Open <http://vote.localhost:8080> and <http://result.localhost:8080>.

**AKS or EKS**

The Gateway serves the application on its public address:

```bash
echo "http://vote.$GATEWAY_IP.nip.io"
echo "http://result.$GATEWAY_IP.nip.io"
```

### Step 6: Access the Radius dashboard

The application graph shows the resources Radius deployed and how they connect.

Port-forward the Radius dashboard:

```bash
kubectl --context <context> port-forward --namespace=radius-system svc/dashboard 7007:80
```

Open <http://localhost:7007/>, select **Applications** > **example-voting-app** > **App Graph** to see the application graph.

You can also view the graph from the CLI:

```bash
rad app graph example-voting-app
```

---

## 🧹 Clean up

The AKS and EKS paths create billable resources, including Azure Managed Redis, PostgreSQL flexible servers, RDS instances, ElastiCache clusters, and load balancers.

1. Delete the application. Radius deletes the infrastructure that its recipes created:

    ```bash
    rad app delete example-voting-app --yes
    ```

    With the AWS Bicep recipes, deleting the RDS instance leaves a final snapshot named `rds-snapshot-<suffix>`, which is billed. Delete it in the RDS console or with `aws rds delete-db-snapshot`.

1. Delete your Radius workspace. Replace `<environment>` with `local`, `aks`, or `aws`:

    ```bash
    rad workspace delete voting-<environment> --yes
    ```
