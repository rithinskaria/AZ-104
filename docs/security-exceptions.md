# IaC security exceptions and scan coverage

Checkov runs locally with result upload disabled and without a Prisma API key.
Both Bicep source and compiled ARM (including extracted module templates) are
scanned. No scan performs Azure deployment.

**Exceptions are scoped to a lab, resource type and check ID.** They are
written next to the relevant Bicep resource with an explanatory comment.
An unexpected finding fails the security runner; there is no global skip-all.

- Passed checks across representations: 500.
- Explicitly waived/annotated findings: 129.
- Unexpected failures: 0.
- Parser errors: Bicep 7; compiled ARM 0.

Scanner graph evaluation has limits for ARM expressions, copy loops and
not-yet-created resource IDs. Compiled ARM complements the Bicep parser;
symbolic resource maps are projected to lists for the ARM scanner only.
this does not certify every runtime graph edge or replace live acceptance.
A waived finding is not an unqualified production-security pass.

| Lab | Check | Resource type | Why this explicit exception exists |
| --- | --- | --- | --- |
| _SHARED | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable. |
| _SHARED | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent is required for lesson setup and explicit AMA or recovery workflows. |
| _SHARED | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab. |
| C01 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable parameter lesson intentionally defaults to low-cost LRS. |
| C01 | CKV_AZURE_36 | `Microsoft.Storage/storageAccounts` | No trusted service consumes this account and public data-plane access is disabled. |
| C01 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Lowercase st plus 13-character uniqueString is validated by Azure what-if. |
| C02 | CKV_AZURE_139 | `Microsoft.ContainerRegistry/registries` | Basic ACR public authenticated access is required for learner Quick Tasks; private endpoints require a paid Premium upgrade. |
| C02 | CKV_AZURE_163 | `Microsoft.ContainerRegistry/registries` | Paid Defender vulnerability scanning is not silently provisioned by this image-build lesson. |
| C02 | CKV_AZURE_166 | `Microsoft.ContainerRegistry/registries` | Premium image quarantine/verification is outside this Basic Quick Tasks scenario. |
| C03 | CKV_AZURE_139 | `Microsoft.ContainerRegistry/registries` | Basic ACR public authenticated access is required for Quick Tasks and identity pull; no Premium private-endpoint upgrade. |
| C03 | CKV_AZURE_163 | `Microsoft.ContainerRegistry/registries` | Paid Defender scanning is not silently provisioned by the revisions lesson. |
| C03 | CKV_AZURE_166 | `Microsoft.ContainerRegistry/registries` | Premium image quarantine/verification is outside this Basic registry scenario. |
| M01 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| M01 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | Azure Backup, ASR and guest setup explicitly require VM agent extensions. |
| M01 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Retain the validated recovery configuration and disk SSE instead of requiring a new SKU/host-encryption feature. |
| M02 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| M02 | CKV_AZURE_16 | `Microsoft.Web/sites` | The public welcome page deliberately has no application sign-in requirement. |
| M02 | CKV_AZURE_17 | `Microsoft.Web/sites` | Client certificates would block the learner's public metrics test. |
| M02 | CKV_AZURE_212 | `Microsoft.Web/sites` | Free F1 shared hosting cannot supply production failover instances. |
| M02 | CKV_AZURE_213 | `Microsoft.Web/sites` | Free F1 is a platform-metrics prerequisite, not a dedicated health-check failover plan. |
| M02 | CKV_AZURE_222 | `Microsoft.Web/sites` | Free F1 has public HTTPS and does not support private endpoints. |
| M02 | CKV_AZURE_225 | `Microsoft.Web/serverfarms` | Free F1 does not support zones; silently upgrading would violate the cost requirement. |
| M02 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The agent remains available for explicitly enabled monitoring exercises. |
| M02 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Keep the lowest-cost supported size and disk SSE; host encryption requires separate SKU/feature validation. |
| N01 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| N01 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent runs the required guest setup without opening management ports. |
| N01 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained. |
| N02 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses managed-disk platform encryption; this Windows ADE rule does not apply. |
| N02 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | VM agent and extension capability are required for Run Command setup and troubleshooting. |
| N02 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE. |
| N03 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| N03 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The agent supports explicit administrative diagnostics for the lesson. |
| N03 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained. |
| N04 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses managed-disk platform encryption; this Windows ADE rule does not apply. |
| N04 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | Keep VM agent and extension capability for Run Command and connectivity troubleshooting. |
| N04 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE. |
| N05 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses managed-disk platform encryption; this Windows ADE rule does not apply. |
| N05 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | VM agent and extension capability are required for router/client Run Command setup. |
| N05 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE. |
| N06 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| N06 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable sample image intentionally uses low-cost LRS, not a production DR policy. |
| N06 | CKV_AZURE_36 | `Microsoft.Storage/storageAccounts` | Trusted-service bypass stays disabled so it cannot hide the demonstrated network denial. |
| N06 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Globally unique lowercase staz104 plus uniqueString satisfies Azure naming constraints. |
| N06 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The agent supports explicit lesson diagnostics without public management access. |
| N06 | CKV_AZURE_59 | `Microsoft.Storage/storageAccounts` | The lesson starts with an IP-restricted public endpoint before learners configure private access. |
| N06 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained. |
| N07 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| N07 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The agent is required for backend readiness and explicit stop/start demonstrations. |
| N07 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained. |
| N08 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; Windows ADE is not applicable. |
| N08 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The agent is required for backend readiness and explicit stop/start demonstrations. |
| N08 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained. |
| P01 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable tiny Standard LRS lab explicitly trades cross-region/zone resilience for bounded teaching cost. |
| P01 | CKV_AZURE_35 | `Microsoft.Storage/storageAccounts` | Authenticated learner OAuth recovery uses the public API; Shared Key and anonymous Blob access remain disabled. |
| P01 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Fixed lowercase st+p01 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name. |
| P01 | CKV_AZURE_59 | `Microsoft.Storage/storageAccounts` | Public network endpoint is required for the learner recovery API, not anonymous container access. |
| P02 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable. |
| P02 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable tiny Standard LRS fixture account intentionally avoids resilience SKU cost. |
| P02 | CKV_AZURE_35 | `Microsoft.Storage/storageAccounts` | Keep authenticated public networking unchanged so the experiment isolates RBAC, not endpoint/firewall denials. |
| P02 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Fixed lowercase st+p02 and a 13-character lowercase alphanumeric uniqueString produce a valid 18-character account name. |
| P02 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent is required for lesson setup and explicit AMA or recovery workflows. |
| P02 | CKV_AZURE_59 | `Microsoft.Storage/storageAccounts` | VM/operator authenticated Blob APIs require this public endpoint; anonymous access and Shared Key remain disabled. |
| P02 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab. |
| P03 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable empty Standard LRS policy sandbox intentionally avoids resilience SKU cost. |
| P03 | CKV_AZURE_36 | `Microsoft.Storage/storageAccounts` | No trusted-service bypass is needed; all learner tasks use ARM, and the Storage data endpoint is disabled. |
| P03 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Fixed lowercase st+p03 and a 13-character lowercase alphanumeric uniqueString produce a valid 18-character account name. |
| P04 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable. |
| P04 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent is required for lesson setup and explicit AMA or recovery workflows. |
| P04 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab. |
| P05 | CKV_AZURE_95 | `Microsoft.Compute/virtualMachineScaleSets` | Manual upgrade policy isolates the short-lived capacity and CPU exercise; no automatic OS reimage during observation. |
| P05 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachineScaleSets` | Managed OS disk SSE remains enabled; host encryption requires supported SKU and feature prerequisites not auto-registered by this disposable B1s lab. |
| P06 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable. |
| P06 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent is required for lesson setup and explicit AMA or recovery workflows. |
| P06 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab. |
| P07 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable tiny Standard LRS handoff account intentionally avoids resilience SKU cost. |
| P07 | CKV_AZURE_35 | `Microsoft.Storage/storageAccounts` | Public authenticated API access is required to observe service-SAS 200 then 403 without changing networking. |
| P07 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Fixed lowercase st+p07 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name. |
| P07 | CKV_AZURE_59 | `Microsoft.Storage/storageAccounts` | Public endpoint supports the scoped short-lived SAS lesson; the container and anonymous Blob access stay private. |
| P08 | CKV_AZURE_13 | `Microsoft.Web/sites/config` | slotConfigNames cannot configure authentication; visitor access is intentionally anonymous while deployment remains Entra-authenticated. |
| P08 | CKV_AZURE_16 | `Microsoft.Web/sites` | Visitor access is intentionally anonymous for this release comparison; deployment uses Entra and basic publishing is disabled. |
| P08 | CKV_AZURE_17 | `Microsoft.Web/sites` | Public non-secret course pages do not require visitor client certificates; TLS and Entra-authenticated publishing remain enforced. |
| P08 | CKV_AZURE_212 | `Microsoft.Web/sites` | One disposable S1 worker keeps this stateless slot exercise bounded; paid HA replicas are outside the lesson. |
| P08 | CKV_AZURE_212 | `Microsoft.Web/sites/slots` | Staging shares the single disposable S1 worker; extra paid HA replicas are not required for this slot exercise. |
| P08 | CKV_AZURE_222 | `Microsoft.Web/sites` | Public HTTPS is required to compare non-secret course releases and the unchanged production hostname. |
| P08 | CKV_AZURE_222 | `Microsoft.Web/sites/config` | slotConfigNames has no publicNetworkAccess property; parent app and slot intentionally expose non-secret HTTPS teaching pages. |
| P08 | CKV_AZURE_222 | `Microsoft.Web/sites/slots` | Public HTTPS staging is required for learner warmup and release comparison before swapping non-secret course pages. |
| P08 | CKV_AZURE_225 | `Microsoft.Web/serverfarms` | Explicitly paid S1 slot lesson; zone redundancy needs a different tier and is not silently purchased. |
| P08 | CKV_AZURE_63 | `Microsoft.Web/sites/config` | slotConfigNames accepts sticky-name lists, not HTTP logging configuration; logging properties are invalid on this child. |
| P08 | CKV_AZURE_65 | `Microsoft.Web/sites/config` | slotConfigNames is not web config; detailed-error settings are invalid here and ASP.NET customErrors stays On. |
| P08 | CKV_AZURE_66 | `Microsoft.Web/sites/config` | slotConfigNames is not logs config and cannot accept failed-request tracing properties; no production tracing add-on is required. |
| P08 | CKV_AZURE_80 | `Microsoft.Web/sites/config` | slotConfigNames is not web config; Framework 4.x is set on app and slot and web.config targets Framework 4.8. |
| P08 | CKV_AZURE_88 | `Microsoft.Web/sites/config` | slotConfigNames stores sticky-name lists, not Azure Files configuration; ZIP-deployed stateless course pages need no file share. |
| P09 | CKV_AZURE_151 | `Microsoft.Compute/virtualMachines` | Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable. |
| P09 | CKV_AZURE_50 | `Microsoft.Compute/virtualMachines` | The VM agent is required for lesson setup and explicit AMA or recovery workflows. |
| P09 | CKV_AZURE_97 | `Microsoft.Compute/virtualMachines` | Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab. |
| P10 | CKV_AZURE_206 | `Microsoft.Storage/storageAccounts` | Disposable Standard LRS share teaches container-lifetime persistence, not regional disaster recovery. |
| P10 | CKV_AZURE_35 | `Microsoft.Storage/storageAccounts` | Managed ACI requires authenticated CIFS access to this public Files endpoint; no anonymous share access is granted. |
| P10 | CKV_AZURE_43 | `Microsoft.Storage/storageAccounts` | Fixed lowercase st+p10 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name. |
| P10 | CKV_AZURE_59 | `Microsoft.Storage/storageAccounts` | Public Storage endpoint is the explicit low-cost ACI Files mount lesson, with the key only in its protected mount property. |

See [cost/security tradeoffs](costs-and-cleanup.md#intentional-teaching-exceptions)
and [validation limits](validation.md).
