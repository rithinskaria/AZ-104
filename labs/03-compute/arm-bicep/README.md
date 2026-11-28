# C01 — Deploy resources with ARM and Bicep

**Start here.** See how a short Bicep file describes a storage account, then
find the result in Azure. Previewing creates nothing. Deploying creates one
storage account and a resource group, with no VM.

## Set up

Follow [first-time setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/arm-bicep`. Replace
`youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-c01-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-c01-youralias` |

## Try it

1. Open [main.bicep](infra/main.bicep). Find `param` (an input), `resource`
   (what to create), and `output` (a value Azure returns). Find the default
   storage type, `Standard_LRS`.
2. Try the preview flag before deploying. It shows the resources Azure plans
   to create. Look for the storage account; do not treat the preview as a
   finished deployment. You can stop here if you only want the free preview.
3. If you deploy, open **Resource groups > your lab group > Deployments** in
   the Azure portal. Open the successful lab deployment and find the
   storage account name in **Outputs**. In the same group, open the account
   and compare its location and redundancy with the deployment's inputs.

## Check and clean up

You should be able to point to a setting in Bicep, its deployed value in Azure,
and the account name returned as an output. If you deployed, use the
[cleanup command](../../../docs/getting-started.md#4-clean-up-when-you-finish)
for your lab group.

<details>
<summary>Detailed instructions: compile ARM JSON, change parameters and verify</summary>

**Scenario:** create one authenticated Storage account while learning how
parameters, expressions, resource dependencies and outputs fit together.
Course sections: 070/080. Allow 15–20 minutes, excluding provisioning.

**Cost:** small LRS Storage/transactions, no VM. Anonymous and Shared Key access
are disabled. Public data-plane access is also disabled: this configuration
lesson does not need to upload/read data or pay for a private endpoint.

Read [getting started](../../../docs/getting-started.md) and check the
[validation limits](../../../docs/validation.md). Contributor in the dedicated
group is normally sufficient.

## 1. Preview and deploy

Bash:

```bash
rg='rg-az104-c01-youralias'
./deploy.sh --resource-group "$rg" --what-if
./deploy.sh --resource-group "$rg"
```

PowerShell:

```powershell
$rg = 'rg-az104-c01-youralias'
./deploy.ps1 -ResourceGroup $rg -WhatIf
./deploy.ps1 -ResourceGroup $rg
```

Replace `youralias`; use one dedicated group. The result prints the globally
unique Storage name, rather than assuming someone else's account name.

## 2. Read the deployment

Open [infra/main.bicep](infra/main.bicep). Identify:

- `location`, `namePrefix`, `tags` and the allowed `storageSku` values;
- `uniqueString(resourceGroup().id, namePrefix)`, which avoids global name collisions;
- the resource type/API and TLS/anonymous-access properties;
- the outputs that a consumer can retrieve after deployment.

Compile it locally to inspect ARM JSON; this does not contact Azure:

```sh
az bicep build --file infra/main.bicep --stdout
```

Compare parameters, resource properties and outputs in both forms. Generated
JSON is deployment code, not a second independently maintained template.

## 3. Change a parameter deliberately

Create `custom.parameters.json` with this public value:

```json
{"parameters":{"storageSku":{"value":"Standard_ZRS"}}}
```

Preview it with `./deploy.sh --resource-group "$rg" --parameters custom.parameters.json --what-if`
or `./deploy.ps1 -ResourceGroup $rg -ParametersFile custom.parameters.json -WhatIf`.
Check regional support and pricing before applying a redundancy change. You do
not need to apply it to complete this lab.

As a local negative test, change the value to `NotARealSku` and preview again:
the allowed-value validation should reject it. Restore the parameter file.

## 4. Verify and clean up

```sh
az deployment group show --resource-group "$rg" --name az104-lab --query properties.outputs --output json
az storage account list --resource-group "$rg" --query "[].{name:name,sku:sku.name,tls:minimumTlsVersion,anonymous:allowBlobPublicAccess}" --output table
```

Run `./verify.sh --resource-group "$rg"` or `./verify.ps1 -ResourceGroup $rg`.
Expect one account, the selected SKU, TLS 1.2 and anonymous access false.

Use `./cleanup.sh --resource-group "$rg" --yes` or
`./cleanup.ps1 -ResourceGroup $rg -Yes`. Ownership checks apply; another student's
group must never be used to resolve a name/permission error.

</details>
