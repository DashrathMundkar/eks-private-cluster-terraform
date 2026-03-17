# Private EKS Cluster with Bastion Access (Terraform)

This repository provisions a private Amazon EKS cluster and a bastion host in a separate access VPC, connected through VPC peering. The bastion is used to run `kubectl` against the private EKS API endpoint.

This can be extended to include additional resources in the access VPC (e.g. CI/CD runners, monitoring agents) that need secure access to the EKS cluster without exposing the API publicly. 

Furture improvements could include:
- Extend the access with site-to-site VPN or AWS Client VPN for secure access from on-prem or remote users without needing a bastion host.
- Adding a private hosted zone and Route 53 resolver rules for EKS API DNS resolution from the access VPC
- Automating cluster configuration and application deployment with Terraform or other tools (e.g. Helm, ArgoCD)
- Adding monitoring and logging resources (e.g. CloudWatch, Prometheus) in the access VPC with secure access to the cluster
- Implementing a more robust bastion setup with auto-scaling, health checks, and failover
- Adding support for multiple environments (e.g. staging, production) with separate VPCs and clusters managed in the same Terraform codebase
- Adding documentation and scripts for common tasks (e.g. connecting to bastion, configuring kubectl, deploying sample applications) to make it easier for users to get started with the setup

## What this creates

- EKS VPC with:
  - 2 private subnets (for worker nodes)
  - 2 public subnets (for NAT gateway)
  - Internet Gateway + NAT Gateway
  - Route tables and subnet associations
- Access VPC with:
  - 2 public subnets
  - Internet Gateway
  - Bastion EC2 instance for SSH and cluster administration
- VPC peering between Access VPC and EKS VPC
- EKS control plane with private endpoint enabled (`public` endpoint disabled)
- Managed node group in private subnets
- Security rule allowing EKS API access (TCP 443) from the Access VPC CIDR

Infrastructure files are under `terraform/`.

## Repository structure

```text
.
├── terraform/
│   ├── providers.tf
│   ├── variables.tf
│   ├── vpc.tf
│   ├── jumpboxvm.tf
│   ├── eks.tf
│   ├── outputs.tf
│   └── terraform.tfvars
└── .gitignore
```

## Prerequisites

Install these tools locally:

- Terraform >= 1.5
- AWS CLI v2
- kubectl
- SSH client

Verify:

```bash
terraform version
aws --version
kubectl version --client
ssh -V
```

## AWS credentials

This project uses the AWS provider from `terraform/providers.tf`:

```hcl
provider "aws" {
  region = var.aws_region
}
```

Make sure your credentials are available before running Terraform, for example via profile or environment variables:

```bash
aws configure
aws sts get-caller-identity
```

## Configure Terraform inputs

Edit `terraform/terraform.tfvars` with your values.

Current variables used:

- `vpc_cidr_range`
- `private_subnet_cidr`
- `public_subnet_cidr`
- `aws_region`
- `cluster_name`
- `cluster_version`
- `access_vpc_cidr_range`
- `access_subnet_cidr`
- `public_key_path`

Important:
- `public_key_path` must point to an existing **public** SSH key (`.pub`) on your machine.
- In `terraform/jumpboxvm.tf`, bastion SSH ingress is currently restricted to a fixed CIDR (`62.216.209.112/32`). Update this to your current public IP CIDR before apply.

## Deploy

```bash
cd terraform
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

`terraform validate` has been run on the current configuration and is successful.

## Connect to bastion

After apply, get the bastion public IP:

```bash
cd terraform
terraform output aws_instance_ip
```

SSH from your laptop:

```bash
ssh -i ~/.ssh/<your-private-key> ubuntu@<bastion-public-ip>
```

## Configure kubectl on bastion

From inside the bastion host:

```bash
aws configure
aws eks update-kubeconfig --region <aws_region> --name <cluster_name>
kubectl get nodes
kubectl get ns
```

## Troubleshooting private endpoint timeout

If you get errors like `dial tcp 10.x.x.x:443: i/o timeout` when running `kubectl` from bastion:

1. Check EKS endpoint mode in `terraform/eks.tf`:
   - `endpoint_private_access = true`
   - `endpoint_public_access = false`
2. Verify EKS control plane SG ingress for TCP 443 from `access_vpc_cidr_range`.
3. Verify peering is active and routes exist both ways:
   - Access VPC route table -> EKS VPC CIDR via peering
   - EKS VPC route tables -> Access VPC CIDR via peering
4. Confirm DNS support/hostnames are enabled on both VPCs and peering DNS resolution options are enabled.
5. Confirm bastion private IP is inside `access_vpc_cidr_range`.

Useful checks:

```bash
aws ec2 describe-vpc-peering-connections --filters Name=status-code,Values=active
aws eks describe-cluster --name <cluster_name> --region <aws_region> --query 'cluster.resourcesVpcConfig'
```

## Destroy

```bash
cd terraform
terraform destroy
```

## Safe GitHub publishing checklist

Before pushing this repo publicly:

- Do not commit local state/cache files (`terraform.tfstate`, `.terraform/`, crash logs)
- Do not commit real `terraform.tfvars`
- Remove machine-specific local paths and sensitive values
- Keep `.idea/` and local secret files out of Git

Quick check:

```bash
git status
```

