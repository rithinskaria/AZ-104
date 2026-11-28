# Costs, scope and cleanup

## "Small" is not "free"

VMs, managed disks, public IPs, Load Balancers, Application Gateway, registries,
container runtimes, snapshots, ingestion and alert rules can all be billable.
Stopping a VM is not deleting its disk/public IP. A workspace cap can stop data
collection; it is not a guaranteed spending limit.

- Use the smallest SKU that supports the **actual lesson**, not simply the
  smallest size. AMA/VM Insights and ASR have their own requirements.
- A Free F1 App Service plan is used only for the platform-metrics exercise. It
  has quotas and cannot provide staging slots, Always On or normal scale-out.
- App Service slots require Standard S1 or higher. That lab explicitly needs
  `--allow-paid` / `-AllowPaid`; the Free plan is never silently upgraded.
- Bastion Developer is free only where supported and has limited features.
  The portal's default dedicated Bastion can be paid. No automatic fallback is allowed.
- Keep VMSS bounds at one to two instances unless you deliberately approve more.
- An ACR image is not a running app, but its registry/builds can still cost money.
- Monitor/logging labs deliberately collect a small amount of data.

Check [Azure pricing](https://azure.microsoft.com/pricing/) and your subscription
offer/quotas before deployment. Lab cost labels are relative guidance, not a quote.

## Isolation

Every lab requires a learner-chosen dedicated resource group and matching
ownership tags. Shared entry points refuse to overwrite a foreign group. Use a
separate group for each lab and never put unrelated resources into it.

What-if is non-mutating and never triggers post-deployment uploads, image builds,
kernel reboots, notification tests or learner tasks. No "deploy all labs" command
is provided: work through them one at a time.

## Safe cleanup

From the lab directory:

```bash
./cleanup.sh --resource-group YOUR_LAB_GROUP --what-if
./cleanup.sh --resource-group YOUR_LAB_GROUP --yes
```

```powershell
./cleanup.ps1 -ResourceGroup YOUR_LAB_GROUP -WhatIf
./cleanup.ps1 -ResourceGroup YOUR_LAB_GROUP -Yes
```

The name and both ownership tags are checked. Actual deletion waits for Azure's
completion and verifies the group is gone. A permission, lock, retention or service
error is surfaced; cleanup never reports a failed deletion as successful.

Before cleanup:

1. Remove only the lab lock you created in the governance exercise.
2. Finish/unmount any File Recovery sessions.
3. Handle backup retention and disable replication through their proper service
   workflows. Never purge someone else's backups or disable safeguards just to
   make group deletion succeed.
4. Clean up ASR test-failover resources, target regions and vaults created outside
   the source group. Source-group deletion is not a substitute.
5. Confirm that resources such as restored disks or data shares you still need
   are not in the group being deleted.

Local SSH keys remain. Runtime state is ignored by Git and removed after
successful group cleanup. If Azure refuses deletion, inspect the reported
resource; do not broaden cleanup to the subscription.

## Intentional teaching exceptions

These are not a production security baseline:

| Lesson | Explicit exception |
| --- | --- |
| NSG/ASG and web routing | Public HTTP demonstrates traffic paths; management ports remain restricted |
| Authenticated Storage labs | Public service endpoint is reachable, but anonymous Blob access is disabled |
| Service SAS / stored policy | Shared Key is required for this type of service SAS; credentials stay runtime-only |
| ACI Azure Files | Root-running Linux/CIFS mount with a runtime Storage key is a documented platform requirement |
| F1 App Service | Public HTTPS shared hosting; no paid private endpoint or Always On |
| Backup/ASR | A short-lived pinned kernel is selected against an exact Mobility Service support list |

Any validation exception must explain the affected resource and lesson. It must
not become a blanket exemption for unrelated labs.
