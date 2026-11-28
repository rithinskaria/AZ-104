# AZ-104 hands-on labs

Practice what you learn in the KodeKloud AZ-104 course. A setup script creates
the starting resources; you make the changes and check the result, mostly in
the Azure portal. Open a lab's detailed instructions for command alternatives
or troubleshooting.

## New to Azure? Start here

1. [Get ready for your first lab](docs/getting-started.md). Download **v3**,
   set up your terminal once, and select your learner subscription.
2. Try [C01 - Deploy with Bicep](labs/03-compute/arm-bicep/README.md). Preview
   first at no deployment cost. If you deploy, you only create a storage
   account and its resource group, not a VM.
3. Use the [lesson-to-lab map](docs/learning-path.md#lesson-to-lab-map) to
   find the next exercise. Finish and clean up one lab before starting another.

For a first networking lab, try [N01 - NSG rules](labs/04-networking/network-security-groups/README.md).
For a first monitoring lab, try [M02 - Platform metrics](labs/05-monitoring-recovery/platform-metrics/README.md).
Both use billable resources. Labs marked **Guided terminal practice** use
commands for part of the exercise and are easier after the matching lesson.

Need help? See [costs and cleanup](docs/costs-and-cleanup.md) or
[troubleshooting](docs/troubleshooting.md).

## Lab catalog

### 1. Identity and governance

| Lab | What you will demonstrate |
| --- | --- |
| [P02 — Reader is not Blob Data Reader](labs/01-identity-governance/rbac-data-access/README.md) | Diagnose control-plane versus data-plane permissions |
| [P03 — Policy guardrails](labs/01-identity-governance/policy-guardrails/README.md) | Audit, remediate tags, deny a deployment and test a delete lock |

### 2. Storage

| Lab | What you will demonstrate |
| --- | --- |
| [P01 — Blob recovery](labs/02-storage/blob-recovery/README.md) | Recover a previous version and a deleted container |
| [P07 — SAS revocation](labs/02-storage/sas-revocation/README.md) | Revoke temporary service-SAS access with a stored policy |

### 3. Compute and containers

| Lab | What you will demonstrate |
| --- | --- |
| [C01 — ARM and Bicep](labs/03-compute/arm-bicep/README.md) | Read, parameterize, preview and deploy infrastructure |
| [P04 — Managed disks](labs/03-compute/managed-disks/README.md) | Grow a filesystem and recover a snapshot safely |
| [P05 — VMSS autoscale](labs/03-compute/vmss-autoscale/README.md) | Grow a website from one instance to two |
| [P08 — App Service slots](labs/03-compute/app-service-slots/README.md) | Stage, swap and roll back a release |
| [C02 — ACR Tasks](labs/03-compute/acr-tasks/README.md) | Build and push private images without Docker Desktop |
| [C03 — Container Apps revisions](labs/03-compute/container-app-revisions/README.md) | Label revisions, split traffic and roll back |
| [P10 — ACI persistence](labs/03-compute/aci-persistence/README.md) | Recreate a container while keeping Azure Files data |

### 4. Networking

| Lab | What you will demonstrate |
| --- | --- |
| [N01 — NSGs](labs/04-networking/network-security-groups/README.md) | Allow/deny traffic and explain rule priority |
| [N02 — ASGs](labs/04-networking/application-security-groups/README.md) | Change group membership instead of rewriting rules |
| [N03 — Private DNS](labs/04-networking/private-dns/README.md) | Link a private zone and resolve records from a VNet |
| [N04 — Peering](labs/04-networking/vnet-peering/README.md) | Observe isolation before connecting two VNets |
| [N05 — UDRs](labs/04-networking/user-defined-routes/README.md) | Capture traffic routed through a Linux NVA |
| [N06 — Service/Private Endpoints](labs/04-networking/service-private-endpoints/README.md) | Compare network paths while keeping data authorization |
| [N07 — Load Balancer](labs/04-networking/load-balancer/README.md) | Configure frontend, pool, probes and outbound access |
| [N08 — Application Gateway](labs/04-networking/application-gateway/README.md) | Route red/green/blue paths at layer 7 |
| [P06 — Bastion](labs/04-networking/bastion-private-vm/README.md) | Connect without a workload public IP |

### 5. Monitoring and recovery

| Lab | What you will demonstrate |
| --- | --- |
| [M01 — Backup and Site Recovery](labs/05-monitoring-recovery/backup-site-recovery/README.md) | Protect, restore and replicate a learner portal |
| [M02 — Platform metrics](labs/05-monitoring-recovery/platform-metrics/README.md) | Observe a low-cost VM and Free F1 App Service |
| [P09 — Logs and alerts](labs/05-monitoring-recovery/logs-alerts/README.md) | Trace a guest event to KQL and an actionable alert |

## Validation and contributions

See the [validation matrix](docs/validation.md) and
[CI runs on v3](https://github.com/rithinskaria/AZ-104/actions/workflows/validate.yml?query=branch%3Av3).
Builds and Azure previews do not prove live learner outcomes. See the
[authoring guide](docs/authoring-labs.md) before contributing.

## What happened to v1 and v2?

The original repository is preserved byte-for-byte in
[archive/legacy](archive/README.md), at source commit
`39a38f265963b562ea2cd5e44ed5a7c48e0f6bc5`. Historical scripts are reference only;
they are not part of the supported learning path.

The [official AZ-104 study guide](https://learn.microsoft.com/credentials/certifications/resources/study-guides/az-104)
is the authority for exam scope. Application Gateway is retained as a course
extension; this repository does not claim Microsoft endorsement or guarantee an
exam result.
