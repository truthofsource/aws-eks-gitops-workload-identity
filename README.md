# GitOps on Amazon EKS with Argo CD and Pod Identity

[![GitOps on Amazon EKS with Argo CD and Pod Identity](docs/diagrams/architecture.png)](docs/diagrams/architecture.svg)

[View SVG](docs/diagrams/architecture.svg) · [Download PNG](docs/diagrams/architecture.png) · [Edit in draw.io](docs/diagrams/architecture.drawio)

## The Business Problem

A pod needs to read one S3 object. A person reviewing the application needs to list deployments in one namespace. The team needs to verify both permissions independently.

## What Was Built

Git and Argo CD → Amazon EKS → EKS Pod Identity → Amazon S3. The diagram follows the implementation and verification sequence.

**Terraform source**

| Order | Terraform root | What to supply or check |
| --- | --- | --- |
| 1 | [IAM roles](terraform/iam) | Sandbox account ID, operator role ARN and two existing private subnets in different Ohio Availability Zones |
| 2 | [EKS cluster](terraform/cluster) | The same inputs plus the workstation’s public IPv4 /32. Check that the pinned Kubernetes and add-on versions are available in Ohio. |
| 3 | [Workload and human access](terraform/workload-identity) | Sandbox account ID and operator role ARN. The cluster must already exist. |

Keep a separate state for each root. The workstation needs a route to the API, and the private nodes need service connectivity to join and pull images. Install Argo CD and deploy the application separately before checking Git reconciliation.

## Tools Used and What They Do

| Component | Responsibility |
| --- | --- |
| Git and Argo CD | Reconcile declared application state. |
| Amazon EKS | Run the workload on private nodes. |
| EKS Pod Identity | Associate the service account. |
| Amazon S3 | Test the object's access boundary. |

## Step by Step

### Step 1 — Prepare the test

Prepare two appropriately sized private subnets and a cluster with a controlled administration path. Check available addresses and node readiness.

### Step 2 — Implement the control

Declare a test application in Git and let Argo CD reconcile it. Bind the reader service account to a role restricted to one private S3 object.

### Step 3 — Verify the outcome

Exercise an allowed read and a denied control read from the workload. Test a separate human reader and revert a Git change to check reconciliation.

## Verification Command

Select the intended AWS CLI profile first. Its identity needs permission to describe the cluster and assume the separate human-reader IAM role. The operator has broader cluster access, so performing the check with the operator credentials alone can produce a misleading result. Set `HUMAN_READER_ROLE_ARN` to that role’s ARN in your sandbox. Use a dedicated kubeconfig so cached operator credentials or an existing context cannot give a misleading result. The first list should succeed in `orders` (an empty list also counts). The second should return Kubernetes `Forbidden`. A login, network, or cluster lookup error leaves the check inconclusive.

```bash
export KUBECONFIG="$(mktemp -d)/config"
aws eks update-kubeconfig --region us-east-2 --name orders-platform \
  --role-arn "$HUMAN_READER_ROLE_ARN" --alias orders-reader
kubectl --context orders-reader get deployments -n orders
kubectl --context orders-reader get deployments -n kube-system
```

## Proof It Works

The EKS service-account association was configured for one approved object. The human-reader and Git rollback checks were recorded separately.

The human reader could list the application deployment but was denied a server-side dry-run create and a deployment listing outside the permitted namespace. After a Git revert, Argo CD reported Synced and Healthy, two replicas were ready, and the internal service returned the original response.

## Troubleshooting Lessons

Check the service account on the actual pod as well as its role association. Human Kubernetes access and pod AWS access follow separate permission paths.

## Scope and Closeout

The cluster was retained between exercises and removed in the later teardown.

## Scaling and Tradeoffs

Git reconciliation repairs drift, but it can also reintroduce a bad declaration. Limit which repositories, paths and reviewers can change privileged workloads.

Separate application teams by namespace, service account and role. Test onboarding a second team and check that neither its human reader nor its pods inherit the first team's permissions.

## Before Production

Rehearse reverting a bad revision and rotating repository credentials. Verify the running revision, an application response, an allowed object read and a denied cross-team read.

## Cost and Cleanup

Retire fixture objects and associations when finished. Coordinate cluster, NAT and worker cleanup with any mesh or release projects sharing them.
