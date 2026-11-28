# Getting started

## 0. Get the whole repository

After this revision is published, use Git or GitHub's **Download ZIP**:

```sh
git clone https://github.com/rithinskaria/AZ-104.git
cd AZ-104
```

For the unpublished local review, use the supplied checkout instead; public
`main` has not been replaced. Keep the whole tree, including shared scripts.
The [catalog](../README.md#lab-catalog) links to each lab. For example, from
repository root, `cd labs/03-compute/arm-bicep` opens C01 in either shell.

## 1. Install only the tools your platform needs

| Platform | Required for deployment |
| --- | --- |
| Windows | PowerShell 7.3+, Azure CLI 2.76+, OpenSSH client |
| Linux/macOS | Bash 3.2+, Azure CLI 2.76+, `jq`, `curl`, OpenSSH |

Use the [Azure CLI installation guide](https://learn.microsoft.com/cli/azure/install-azure-cli)
and [PowerShell installation guide](https://learn.microsoft.com/powershell/scripting/install/installing-powershell).
For macOS, `brew install azure-cli jq` is one option. For Ubuntu/Debian, install
`jq` and OpenSSH with the distribution package manager after installing Azure CLI.
Bicep is managed by Azure CLI: `az bicep version`; if it is missing, use
`az bicep install`.

Bash scripts do **not** require PowerShell. PowerShell scripts do not require Bash
or jq. Node 22/npm and Python 3 are development/local-preview tools, not general
Azure deployment prerequisites. Individual labs call out any additional tool
such as `zip` or a browser.

Keep the repository in a simple path. On Windows avoid `&`, `^` and `%` because
Azure CLI's command wrapper can interpret them. Do not copy only a lab directory:
its shared scripts and modules live at repository root.

## 2. Sign in and check the subscription

The same Azure CLI commands work in either shell:

```sh
az login
az account list --output table
az account set --subscription "<YOUR_SUBSCRIPTION_NAME_OR_ID>"
az account show --query "{name:name,id:id,tenant:tenantId}" --output table
```

On headless Linux, use `az login --use-device-code` if a browser cannot open.

Check this before every billable deployment. Entry points also accept
`--subscription ID` / `-Subscription ID` without changing the saved CLI default.
They never discover and reuse a recorded course resource group.

Most labs need Contributor within their dedicated resource group. Identity/data
labs also need role-assignment permissions, for example Role Based Access Control
Administrator. Policy labs need the relevant policy permissions. Read the
selected guide before requesting elevated access.

Creating a new group and previewing that new subscription-level scope also need
the corresponding subscription-level permissions. Fixture-seeding labs use the
current **interactive Azure user**, not a service principal, for their initial
data-plane role.

Azure providers must be registered for the services you use. If a preview reports
`MissingSubscriptionRegistration`, an authorized subscription administrator can
register that specific provider with `az provider register --namespace PROVIDER --wait`.
Registration is a subscription change; validation does not do it automatically.

## 3. Choose an isolated group

Use one dedicated group per lab, such as `rg-az104-n01-youralias`. Replace
`youralias`. Do not use a production group, an instructor's recorded group, or a
group shared with another learner.

Deployments tag their groups:

```text
az104-managed = learning-labs
az104-lab = the selected catalog ID
```

Existing groups without both matching tags are refused. Cleanup checks them
again. Tags are an accidental-deletion guard, not an authorization boundary.
Anyone with enough Azure permission can change tags, so the final group name
still matters.

## 4. Preview, deploy, learn, verify, clean up

Start with [C01](../labs/03-compute/arm-bicep/README.md), or choose a lab from the
[catalog](../README.md). Read its expected starting state.

Add `--what-if` / `-WhatIf` to **preview**. The subscription-scoped preview can
describe a group that does not exist yet; it does not create that group, upload
fixtures, configure policies or build container images. A successful preview is
not proof that an image will boot, an agent will support the running kernel, a
role will propagate, or a learner outcome will succeed.

Remove the preview flag only when you accept the cost and scope. Higher-cost labs
also require `--allow-paid` / `-AllowPaid`. There is no automatic paid-tier fallback.

The usual default region is `eastus`. Region-limited offerings can set their own
documented default: P06 uses `eastus2` for free Bastion Developer. Explicit
`--location REGION` / `-Location REGION` overrides that default, not the offering's
supported-region restrictions.

After deployment, the terminal shows the actual assigned names, URLs and SSH
commands. Follow the numbered learner tasks. `verify` checks prerequisites and any
lab-specific read-only checks, but the guide identifies which manual outcomes
still need to be observed.

`.lab-state.json` remembers only the current deployment's public outputs and
scope. It is ignored by Git. Never add keys, SAS tokens, passwords or bearer tokens
to it or to ARM outputs. Re-run `verify` with the same group to retrieve outputs
if you close the terminal.

Use guarded cleanup only after completing the guide's retention/lock steps.
Deletion requires `--yes` / `-Yes`; adding `--what-if` / `-WhatIf` never deletes,
even when confirmation is also supplied.

## 5. SSH

VM labs create/reuse an RSA key pair at `~/.ssh/az104-<LAB_ID>`; private keys never
leave your computer. An incomplete pair is rejected rather than overwritten.
The key has no passphrase for this disposable exercise: protect it.

Most public VM labs restrict SSH to your detected IPv4 `/32`. Override detection
with `--allowed-ssh-ip IP` / `-AllowedSshIp IP` if a VPN/proxy uses a different
egress address. Wildcards, CIDR ranges, IPv6 and ambiguous IPv4 forms are rejected.

Bastion's private VM has no public SSH endpoint. NSG/ASG labs intentionally begin
with blocked inbound access, so use their exact starting-state instructions.

## Extra parameters

For a parameter declared in the selected `infra/main.bicep`, create an untracked
local ARM parameter file, for example `custom.parameters.json`:

```json
{
  "parameters": {
    "vmSize": { "value": "Standard_B2s" }
  }
}
```

Then use `--parameters custom.parameters.json` / `-ParametersFile custom.parameters.json`.
Unknown names and missing required parameters fail before resource-group creation.
File values override automatically supplied template defaults, including the
region. SSH sources are revalidated after merging. Do not override the generated
SSH public key or current fixture operator ID: those values are managed by the
entry point. Existing key pairs at the documented per-lab path are reused.
Do not commit a parameter file containing credentials. Prefer identity-based
authentication. A VM-size change costs more and may require downtime; it does not
solve an unsupported Linux kernel.

## Before reporting a problem

Capture the lab ID, shell/OS, Azure CLI/Bicep versions, selected region/SKU, exact
step and sanitized error code. Do not paste credentials, private keys, SAS URLs or
bearer tokens. See [troubleshooting](troubleshooting.md).
