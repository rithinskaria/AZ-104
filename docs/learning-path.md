# Learning path and curriculum map

The repository is arranged by administrator skill area, not by the age of a
script. Start with infrastructure basics, then select the scenarios matching
your course section.

## A practical progression

New to Azure? Follow [Your first Azure lab](getting-started.md), then start
with C01. The other labs can wait until their matching lesson; beginners do not
need to deploy the entire catalog in order.

1. **Foundation:** C01; understand parameters, preview, output and cleanup.
2. **Access:** N01/N02, then P02/P03; explain why an operation is denied before fixing it.
3. **Storage:** P01/P07, then P04/P10; distinguish versions, snapshots, persistence and backup.
4. **Networks:** N03/N04/N05/N06; compare DNS, routes, peering and endpoint authorization.
5. **Application traffic:** N07, then optional course extension N08.
6. **Compute operations:** P05/P06/P08 and C02/C03.
7. **Operations and recovery:** M02, P09, then M01.

This is a suggested order, not a requirement to deploy everything. Most labs are
independent. Deploy each into its own group and clean up before the next billable
environment.

## Curriculum cross-reference

The supplied course CSV uses the following section numbers. It lists videos,
not an authoritative inventory of implemented labs.
This table is a section-level overview; the exact lesson-to-lab map follows below.

| Course sections | Follow-along material |
| --- | --- |
| 040, 050, 060 — governance, policy, RBAC | P03, P02 |
| 070, 080 — Portal/CLI/PowerShell and ARM/Bicep | C01; both native entry points throughout |
| 100 — NSG/ASG | N01, N02 |
| 110 — DNS | N03 |
| 120 — peering | N04 |
| 130 — routing and endpoints | N05, N06 |
| 140 — Load Balancer | N07, P05 |
| 150 — Application Gateway | N08 (course extension) |
| 170, 180, 190 — Storage/Blob/security | P01, P07, P02, N06 |
| 200 — Azure Files | P10 |
| 210, 220 — VMs, disks, availability/scaling | P04, P05, P06 |
| 230, 240 — App Service plans and apps | P08; M02 uses Free F1 prerequisites |
| 250 — ACR, ACI and Container Apps | C02, P10, C03 |
| 260, 270 — Backup and Site Recovery | M01 |
| 280 — platform metrics/activity logs | M02 |
| 290, 300 — alerts and Log Analytics | P09 |

Identity onboarding, licensing/SSPR and Network Watcher are covered by the course
but are not advertised as newly implemented repository labs. The absence of a
folder is not proof that a lecture or exercise was missing.

P01–P10 are the approved additional scenarios. C/N/M IDs identify migrated
foundations. The [machine-readable catalog](../catalog.json) is checked against
every lab directory and the [main catalog](../README.md).

## Lesson-to-lab map

All **23 repository labs** are mapped below in course order. Lesson IDs use
`Section#-Lecture#` from the supplied CSV, and primary lesson titles match that
CSV. These IDs are different from the repository's P/C/N/M lab IDs.

Use the primary lesson as the recommended point to do the exercise. Supporting
lessons provide related context; they do not require deploying another lab.
Where two primary lessons are listed, complete the relevant stage after each
lesson, or do the full lab after both. Each linked guide explains its own
prerequisites, starting state, costs and manual tasks.

| Primary CSV lesson(s) | Lab guide | Supporting CSV lessons | Actual exercise coverage |
| --- | --- | --- | --- |
| `050-015` - Implement Azure Policies | [P03 - Policy guardrails](../labs/01-identity-governance/policy-guardrails/README.md) | `040-020`, `040-035`, `050-020`, `060-020` | Assign built-in policies, assess tags, remediate, enforce locations and test a delete lock. Does not create custom policy definitions. |
| `060-020` - Create a Role Definition and Role Assignment | [P02 - Reader is not Blob Data Reader](../labs/01-identity-governance/rbac-data-access/README.md) | `060-015`, `190-015` | Compare management-plane Reader with Blob data permissions using one managed identity and a scoped role assignment. |
| `080-020` - Azure Bicep | [C01 - ARM and Bicep](../labs/03-compute/arm-bicep/README.md) | `070-015`, `080-015` | Parameterize, preview and deploy infrastructure; compile Bicep and inspect the ARM JSON. |
| `100-020` - Creating NSG Rules | [N01 - Network Security Groups](../labs/04-networking/network-security-groups/README.md) | `100-015`, `100-025` | Create and associate an NSG, test allow/deny priority and inspect effective security rules. |
| `100-050` - Implement Application Security Groups | [N02 - Application Security Groups](../labs/04-networking/application-security-groups/README.md) | `100-015`, `100-020` | Create application groups and change NIC membership instead of rewriting IP-based rules. |
| `110-025` - Azure Private DNS | [N03 - Private DNS](../labs/04-networking/private-dns/README.md) | `110-015` | Create and link a private zone and resolve records from a VM. Not a public-domain delegation exercise. |
| `120-015` - Creating VNET Peering | [N04 - VNet peering](../labs/04-networking/vnet-peering/README.md) | `090-015`, `090-020` | Observe isolation, create peering and test private connectivity. No shared-gateway transit exercise. |
| `130-015` - Routes | [N05 - User-defined routes](../labs/04-networking/user-defined-routes/README.md) | `090-020` | Route traffic through a Linux NVA and capture the forwarded traffic. |
| `130-030` - Compare Service Endpoint and Private Endpoint | [N06 - Service and Private Endpoints](../labs/04-networking/service-private-endpoints/README.md) | `130-020`, `130-025`, `170-020`, `190-015` | Compare service and private endpoint paths, DNS and network restrictions while keeping data authorization separate. |
| `140-025` - Load Balancer Rules & Session Persistence | [N07 - Load Balancer](../labs/04-networking/load-balancer/README.md) | `140-015`, `140-020` | Public/internal Standard Load Balancer, backend pools, probes, session persistence and outbound rules. |
| `150-050` - Determine Application Gateway Routing | [N08 - Application Gateway](../labs/04-networking/application-gateway/README.md) | `150-045` | Create HTTP path routing across backend pools and test probes. A course extension, not a WAF/TLS exercise. |
| `180-015` - Implement Blob Storage | [P01 - Blob recovery](../labs/02-storage/blob-recovery/README.md) | `180-020`, `190-015` | Restore an overwritten blob version and a deleted container. Applied recovery practice, not lifecycle management or object replication. |
| `190-020` - Shared Access Signatures | [P07 - SAS revocation](../labs/02-storage/sas-revocation/README.md) | `190-030` | Grant short-lived read access with a service SAS and revoke the same URL through a stored access policy. |
| `210-020` - Plan Virtual Machines | [P04 - Managed disks](../labs/03-compute/managed-disks/README.md) | `210-025`, `270-015` | Expand a managed data disk and recover a standalone snapshot onto a different disk. Not the Azure Backup snapshot workflow. |
| `210-025` - Connect to Virtual Machines | [P06 - Bastion and a private VM](../labs/04-networking/bastion-private-vm/README.md) | `090-020`, `100-020` | Connect through Bastion Developer without adding a public IP to the workload VM. |
| `220-025` - Scaling in Virtual Machines | [P05 - VMSS autoscale](../labs/03-compute/vmss-autoscale/README.md) | `140-015`, `140-025` | Compare manual scaling with bounded CPU autoscale from one VMSS instance to two behind a load balancer. |
| `240-020` - Create Deployment Slots | [P08 - App Service slots](../labs/03-compute/app-service-slots/README.md) | `230-015`, `240-015` | Stage, warm up, swap, roll back and verify sticky slot settings. Not an App Service autoscaling exercise. |
| `250-020` - Understand Container Images | [C02 - ACR Tasks](../labs/03-compute/acr-tasks/README.md) | `250-015` | Build and push two image versions using ACR Tasks. A registry image is not a deployed website. |
| `250-030` - Implement Container Groups | [P10 - ACI persistence](../labs/03-compute/aci-persistence/README.md) | `200-015`, `200-020`, `250-025` | Mount Azure Files, recreate the ACI group and prove file persistence. Not an Azure Files snapshot or soft-delete exercise. |
| `250-035` - Manage Containers with Azure Container Apps | [C03 - Container Apps revisions](../labs/03-compute/container-app-revisions/README.md) | `250-020` | Build images, create the app, manage revisions, split traffic and roll back. |
| `270-030` - Backup & Restore<br>`270-040` - Implement Azure Site Recovery | [M01 - Backup and Site Recovery](../labs/05-monitoring-recovery/backup-site-recovery/README.md) | `260-015`, `270-015`, `270-020`, `270-025` | Do backup and file/new-VM restoration after `270-030`; reuse the workload for ASR replication after `270-040`. |
| `280-015` - Azure Monitor | [M02 - Platform metrics](../labs/05-monitoring-recovery/platform-metrics/README.md) | `230-015`, `240-015`, `280-020` | Observe VM CPU, App Service requests and Activity Log operations. Default setup does not install AMA or create a workspace. |
| `290-020` - Create Alert Rules<br>`300-020` - Query Log Analytics Data | [P09 - Logs and alerts](../labs/05-monitoring-recovery/logs-alerts/README.md) | `280-015`, `290-015`, `300-015` | Trace AMA Syslog into KQL; configure a separate CPU metric alert, action group and maintenance suppression. Not a log-query-triggered alert. |

**Coverage is deliberately explicit:** a matching lesson is not a claim that
the lab implements every feature in that lesson or section. Sections 020/030
(Entra identity onboarding, SSPR and licensing) and 160 (Network Watcher) have
no dedicated repository lab. Section 090 networking basics are prerequisites
practised inside the VM and networking labs rather than a standalone exercise.
Other unmapped lecture features remain course material, not newly implemented
labs. This mapping does not change the [validation limits](validation.md).

## How to learn from an expected failure

For each numbered task, record:

1. Which identity, route, rule, resource or data state is being tested?
2. What result is expected **before** the change?
3. What one change should alter the result?
4. What evidence proves the change, rather than a cached page or a successful
   resource deployment?
5. How do you reset or clean up safely?

Do not turn every 403, timeout or wrong-pool page into an infrastructure redeploy.
Several labs deliberately start with denied access or missing manual configuration.
