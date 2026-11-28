# Troubleshooting

## First identify the layer

Record the lab ID, exact step, expected result and actual error. Check:
subscription/tenant, resource group, provisioning state, guest/application state,
network path, data permissions, and timing. A successful ARM deployment is not
proof that a website or learner task works.

## Common problems

| Symptom | Check / next action |
| --- | --- |
| `az`, `jq`, `ssh-keygen` or `pwsh` not found | Follow only your platform's prerequisites; reopen the terminal |
| Foreign resource-group refusal | Choose a new dedicated group; do not remove ownership checks |
| `AuthorizationFailed` on role/policy assignment | Obtain the documented scoped permissions; Contributor alone may be insufficient |
| Storage 403 immediately after role assignment | Verify role/scope and network rule, then allow bounded propagation time; do not enable anonymous access |
| `SkuNotAvailable` / quota | Pick an available compatible size/region explicitly; never accept an unannounced paid fallback |
| Free App Service quota denied | Choose another Free-capable region or stop; F1 must remain F1 |
| SSH timeout | Verify the actual public IP, current IPv4/VPN, /32 NSG rule and key; some labs intentionally begin blocked/private |
| NSG changes seem ineffective | Test a **new connection**; NSGs are stateful and browsers reuse connections |
| `/green` works but `/green/watch` does not | Include both `/green` and `/green/*` in the path rule; check the default pool |
| UDR breaks public SSH | Keep the caller IPv4 `/32 -> Internet` route ahead of the default NVA route |
| Private Endpoint still resolves publicly | Check zone/group/VNet link and DNS cache; use the normal service hostname |
| Guest logs never appear | Check identity, agent extension, DCR association, source/stream and workspace; allow ingestion latency |
| Cleanup fails | Inspect the precise lock, protection/retention or permission error; never delete a broader scope |

## ASR kernel compatibility

ASR validates the **running Linux kernel against the actual installed/selected
Mobility Service version**. A list for a newer agent can give the wrong answer.
Changing VM size or converting Linux to Windows is not the first fix.

M01 keeps a selected official signed Ubuntu kernel and the previous kernel as
fallback. Setup stages one trial boot and makes it persistent only after checking
the running version. Its teaching pin is not a permanent patch-management policy.
Before reuse, check the exact deployed agent list and update the pin if necessary.

If a previously protected/recorded environment fails:

1. Preserve the existing VM/IP/data and backup recovery points.
2. Finish and unmount File Recovery before a reboot.
3. Verify an official supported kernel is available; install it alongside the
   existing kernel, not by deleting the working kernel first.
4. Trial-boot, verify `uname -r` and the site, then persist the successful choice.
5. Retry the existing failed ASR job in its vault; do not destructively reset
   protection merely to clear the error.
6. Wait for initial replication to finish: `Normal` health by itself is not
   `Protected`. "No successful test failover" is a separate readiness warning.

The common deployment entry points deliberately refuse to adopt old untagged
course groups. Do not bypass that guard to repair an existing environment.

## PowerShell execution policy on Windows

Prefer cloning with Git. If Windows blocks a trusted downloaded lab script,
review the source first, then use a **single-process** invocation:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File ./deploy.ps1 -ResourceGroup YOUR_LAB_GROUP
```

Add `-AllowPaid` only for a lab whose cost you accepted. This does not change the
machine-wide execution policy. Do not weaken organization policy or blindly
unblock scripts from an unknown source.

References: [ASR support matrix](https://learn.microsoft.com/azure/site-recovery/azure-to-azure-support-matrix),
[agent-specific kernel lists](https://github.com/Azure/Azure-SiteRecovery/tree/main/MobilityAgent/AzureToAzure/SupportedKernels).

## Useful evidence

Use read-only commands for a precise resource, not a broad subscription reset:

```sh
az account show --output table
az deployment group show --resource-group "<YOUR_GROUP>" --name az104-lab --query properties.provisioningState
az resource list --resource-group "<YOUR_GROUP>" --output table
```

Never include credentials, full SAS URLs, bearer tokens or SSH private keys in an
issue. Runtime `.lab-state.json` and Azure what-if logs stay untracked.
