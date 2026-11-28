# Your first Azure lab

You do not need to memorize Azure commands. Use the terminal to prepare and
remove the lab. Use the **Azure portal** to explore the resources and do most
of the exercises. Use only the commands for your operating system.

## 1. Download v3 and open Azure

1. [Download the v3 ZIP](https://github.com/rithinskaria/AZ-104/archive/refs/heads/v3.zip)
   and extract it. Keep the whole `AZ-104-v3` folder; a lab folder on its own
   cannot run. You do not need Git. If you already use Git, run
   `git clone --branch v3 https://github.com/rithinskaria/AZ-104.git`.
2. Sign in at [portal.azure.com](https://portal.azure.com/). Search for
   **Subscriptions** and note the subscription you are allowed to use for
   training. A subscription is where Azure tracks your usage and charges.
   Do not use a production subscription or an instructor's resource group.
3. Open the [first lab, C01](../labs/03-compute/arm-bicep/README.md), in the
   browser. Keep the portal open in a separate tab. Choose one lab at a time.

## 2. Set up your terminal once

Install [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli)
(version 2.76 or later), then open the terminal for your operating system:

<details>
<summary>Windows</summary>

- Install [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell)
  (7.3 or later). Open **PowerShell 7**, not **Windows PowerShell** or Command
  Prompt. You do not need Bash or `jq`.
- For VM labs, enable the [OpenSSH Client](https://learn.microsoft.com/windows-server/administration/openssh/openssh_install_firstuse)
  if `ssh` or `ssh-keygen` is missing.
- Keep the extracted folder in a simple path that does not contain `&`, `^`
  or `%`. If Windows blocks the downloaded scripts, only unblock the ZIP
  from the course repository (**Properties > Unblock**, if present), then
  extract it again. Do not turn off your organization's execution policy.

</details>

<details>
<summary>macOS or Linux</summary>

- Install `jq` and use Bash 3.2 or later. On macOS, if you already have
  Homebrew, `brew install azure-cli jq` installs both tools. On Linux, get
  `jq` and `curl` from your distribution's package manager.
- For VM labs, ensure `ssh` and `ssh-keygen` are present (OpenSSH client).
- You do not need PowerShell. The App Service slots lab also needs `zip`
  on this platform.

</details>

Sign in and confirm the subscription. Run these lines in **either** terminal:

```sh
az login
az account show --output table
```

If the login asks you to choose a subscription, select the learner subscription
from step 1. If the subscription shown is wrong, stop and correct it before
running any lab command.

<details>
<summary>Change subscriptions or install Bicep if needed</summary>

List your subscriptions with `az account list --output table`, then run
`az account set --subscription "YOUR_SUBSCRIPTION_NAME_OR_ID"` with the actual
name or ID. Confirm again with `az account show --output table`. On headless
Linux, use `az login --use-device-code` if a browser cannot open.

Bicep is the tool Azure CLI uses to read the lab infrastructure. Check with
`az bicep version`. If it is missing, run `az bicep install`. You do not need
Node.js or Python on your computer for normal lab setup.

</details>

## 3. Run a lab

If you landed here from a lab guide, first [download v3](#1-download-v3-and-open-azure)
and [set up your terminal](#2-set-up-your-terminal-once).

1. In your terminal, enter `cd "FULL_PATH_TO_AZ-104-v3"` with the actual path
   to your extracted folder. Then enter the `cd labs/...` line shown by your
   lab. For C01, that is `cd labs/03-compute/arm-bicep`.
2. In the guide's **Set up** command, replace `youralias` with a short name
   for yourself, for example `rg-az104-c01-sam`. Keep that group name handy.
   A resource group is the container for this lab's resources. Use a new one
   for each exercise and do not put unrelated resources into it.
3. **Preview first.** Confirm the learner subscription with
   `az account show --output table`. Add `-WhatIf` (Windows) or `--what-if`
   (macOS/Linux) to your setup command and run it. The preview creates nothing. If it
   reports a permission, quota or region error, stop and see
   [troubleshooting](troubleshooting.md). A preview does not test the live lab.
4. If you have permission and accept the [lab costs](costs-and-cleanup.md),
   run that same command **without** the preview flag. Where a guide includes
   `-AllowPaid` / `--allow-paid`, it is explicit acknowledgment of the higher-cost
   lab, not a spending limit. Even labs without that flag can cost money.
5. In the portal, search for **Resource groups** and open the group you named.
   Match it to the names and URLs printed by the script. Follow **Try it** in
   the guide, then compare what you see to the **Check and clean up** result.
   Do not rerun setup just because a lab asks you to demonstrate a denial.

Most labs require Contributor in the learner group plus permission to create
and preview a new group in the subscription. The guides flag labs that also
need role-assignment or policy permissions. Use your own approved Azure sign-in;
do not grant yourself broader permissions to bypass an error.

## 4. Clean up when you finish

Follow the lab's cleanup notes first, especially for locks, Backup and Site
Recovery. Then run **one** of these lines from the same lab folder. Replace
`YOUR_LAB_GROUP` with the exact name you used when setting up the lab.

| Your terminal | Cleanup command |
| --- | --- |
| Windows (PowerShell 7) | `./cleanup.ps1 -ResourceGroup YOUR_LAB_GROUP -Yes` |
| macOS/Linux | `./cleanup.sh --resource-group YOUR_LAB_GROUP --yes` |

Cleanup deletes the lab group and its resources, not just the VM. Wait for
the confirmation, then refresh **Resource groups** in the portal and make sure
your lab group is gone. If cleanup is blocked, do not delete a different group
or disable a shared protection setting. See [safe cleanup](costs-and-cleanup.md#safe-cleanup).

<details>
<summary>Reference: connection help, verification and extra settings</summary>

## Verification and lab safety

The deployment and cleanup scripts require matching ownership tags on any
existing group (`az104-managed=learning-labs` and `az104-lab` for this lab).
These tags prevent accidental reuse; they are not an authorization boundary.
Preview cleanup with `-WhatIf` / `--what-if` to check without deleting.

To see assigned names again after closing your terminal, run the lab's
`verify.ps1 -ResourceGroup ...` or `verify.sh --resource-group ...` as shown
in its detailed instructions. It checks setup and selected outcomes, not
every manual learner step. `.lab-state.json` remembers deployment scope and
outputs; it is ignored by Git. Never add keys, SAS tokens, passwords or
bearer tokens to it or to ARM outputs.

For preview or deployment, the usual default region is `eastus`; P06 defaults
to `eastus2` for Bastion Developer. Use `--location REGION` / `-Location REGION`
only if the guide supports the region. There is no automatic paid-SKU fallback.
Use `--subscription ID` / `-Subscription ID` to pin the scope without changing
the saved CLI default.

If a preview reports `MissingSubscriptionRegistration`, ask your subscription
administrator to register only the required Azure provider. That is a
subscription change, not part of preview. Use an interactive sign-in, not a
service principal, in labs that grant the operator initial data access.

## SSH (connect to a Linux VM)

Some guides ask you to run a command on a Linux VM. First copy the `ssh`
connection command printed by setup into your own terminal. Check that the host
address matches the VM in your lab group before accepting the host key. Paste
guest commands only after the VM's prompt appears. Type `exit` to return to
your own terminal.

VM labs create or reuse a key at `~/.ssh/az104-<LAB_ID>`. Keep the private key
secret. For Bastion private-key login, select it only in the trusted Azure portal.
Most public VM labs allow SSH only from your current public IPv4 address. If
your connection changes, use `--allowed-ssh-ip IP` / `-AllowedSshIp IP` as
documented. Do not open SSH to the Internet to work around a timeout.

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

</details>

## Before reporting a problem

Capture the lab ID, shell/OS, Azure CLI/Bicep versions, selected region/SKU, exact
step and sanitized error code. Do not paste credentials, private keys, SAS URLs or
bearer tokens. See [troubleshooting](troubleshooting.md).
