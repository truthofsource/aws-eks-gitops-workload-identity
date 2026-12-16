# GitOps on Amazon EKS with Argo CD and Pod Identity

[![GitOps on Amazon EKS with Argo CD and Pod Identity](docs/diagrams/architecture.png)](docs/diagrams/architecture.svg)

[View SVG](docs/diagrams/architecture.svg) · [Download PNG](docs/diagrams/architecture.png) · [Edit in draw.io](docs/diagrams/architecture.drawio)

## The Business Problem

Application delivery and permissions need independent owners so a deployed pod cannot inherit administrator access.

## What Was Built

Git and Argo CD → Amazon EKS → EKS Pod Identity → Amazon S3. The diagram follows the implementation and verification sequence.

**Terraform source.** The lab has three independent roots. Start with [IAM](terraform/iam), then [the EKS cluster](terraform/cluster), then [workload and human access](terraform/workload-identity). Supply your sandbox account ID and operator IAM role ARN to all three roots. Use the same two private subnets in different Ohio Availability Zones for IAM and the cluster, and supply your workstation IPv4 /32 to the cluster. Check the pinned Kubernetes and add-on versions against regional availability before deployment. Argo CD and application manifests are separate from these roots.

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

Select the human-reader context and set NAMESPACE to its allowed namespace. Compare the allowed read with an out-of-scope read before switching to the workload identity.

```bash
kubectl auth can-i list deployments -n "$NAMESPACE"
kubectl auth can-i list deployments -n kube-system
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
