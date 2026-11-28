# C03 — Container Apps revisions and rollback

**Guided terminal practice.** Run two versions of a container app and change
which version receives traffic, without rebuilding. Try C02 first if you
haven't built a container image before. This lab uses its own registry and
environment; registry, builds and replicas can incur charges.

## Set up

You need Container Apps CLI commands and permission to assign registry pull
access to the lab's managed identity. Follow
[setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/container-app-revisions`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-c03-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-c03-youralias` |

## Try it

1. Setup creates the registry and environment, **not the app**. Expand
   **Detailed instructions** and use steps 1–2 to load the names, build both
   images and create v1. Use the same group name, and skip setup commands
   you already ran. Open the returned hostname over HTTPS to see blue v1.
2. On the app in the portal, go to **Revision management** and choose
   **Multiple** revision mode. Keep 100% on v1 by name. Create a new
   revision based on v1, change only the image tag to `v2` and use suffix
   `v2`. Keep the existing private registry and identity. Alternatively
   use step 3 below; do not create the same revision twice.
3. When both revisions are healthy, add a `staging` label to v2 and open
   its URL to see green v2. In **Traffic** set **80%** to v1 and **20%** to
   v2, then save. To roll back, change the weights to **100%** and **0%**.

## Check and clean up

After rollback, the main URL should serve v1 while the staging label still
opens v2. A few browser requests won't necessarily match an 80/20 split,
so also check the saved weights. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: prepare the app, CLI revisions and troubleshooting</summary>

**Scenario:** release a blue v1 page and green v2 page, keep both revisions active,
give staging its own URL, split traffic and roll back without rebuilding.
Course section: 250. Approximately 25 minutes plus provisioning/build time.

Setup creates a private Basic ACR, a pull identity and a Consumption environment.
**The learner creates the Container App after building its images.** No App
Service or VM is involved. Registry/build/runtime charges can apply; replica
bounds are one to two for this exercise. Log ingestion is disabled by default.

Requires Azure CLI with the Container Apps commands and permission to assign
the registry-scoped `AcrPull` role. See [getting started](../../../docs/getting-started.md)
and [validation limits](../../../docs/validation.md).

## 1. Set up and retrieve your names

Bash:

```bash
rg='rg-az104-c03-youralias'
./deploy.sh --resource-group "$rg" --what-if
./deploy.sh --resource-group "$rg"
acr=$(jq -r '.outputs.registryName.value' .lab-state.json)
loginServer=$(jq -r '.outputs.loginServer.value' .lab-state.json)
identityId=$(jq -r '.outputs.pullIdentityId.value' .lab-state.json)
environment=$(jq -r '.outputs.environmentName.value' .lab-state.json)
app=$(jq -r '.outputs.appName.value' .lab-state.json)
```

PowerShell:

```powershell
$rg = 'rg-az104-c03-youralias'
./deploy.ps1 -ResourceGroup $rg -WhatIf
./deploy.ps1 -ResourceGroup $rg
$outputs = (Get-Content .lab-state.json -Raw | ConvertFrom-Json).outputs
$acr = $outputs.registryName.value
$loginServer = $outputs.loginServer.value
$identityId = $outputs.pullIdentityId.value
$environment = $outputs.environmentName.value
$app = $outputs.appName.value
```

Replace `youralias`; keep the same terminal open. The following Azure CLI
commands are shared by both shells.

## 2. Build both images, then create v1

```sh
az acr build --registry "$acr" --image az104/aca-revisions:v1 --file Dockerfile --platform linux/amd64 ./app/v1
az acr build --registry "$acr" --image az104/aca-revisions:v2 --file Dockerfile --platform linux/amd64 ./app/v2
az acr repository show-tags --name "$acr" --repository az104/aca-revisions --detail --output table
az containerapp create --name "$app" --resource-group "$rg" --environment "$environment" --image "$loginServer/az104/aca-revisions:v1" --registry-server "$loginServer" --user-assigned "$identityId" --registry-identity "$identityId" --ingress external --target-port 80 --revision-suffix v1 --cpu 0.25 --memory 0.5Gi --min-replicas 1 --max-replicas 2 --output none
az containerapp show --name "$app" --resource-group "$rg" --query properties.configuration.ingress.fqdn --output tsv
```

Wait for each image build and v1 health to succeed. Open **HTTPS** on the returned
hostname; nginx listens on container port 80. The app pulls private images using
the managed identity, not registry admin credentials.

If image pull is denied, check role propagation and ACR ARM-token authentication.
The supplied role is for registry RBAC, not repository ABAC; do not change the
registry's permissions mode during this introductory lab.

## 3. Keep v1 active while adding v2

Bash:

```bash
rev1="${app}--v1"
rev2="${app}--v2"
```

PowerShell:

```powershell
$rev1 = "${app}--v1"
$rev2 = "${app}--v2"
```

Shared commands:

```sh
az containerapp revision set-mode --name "$app" --resource-group "$rg" --mode multiple --output none
az containerapp ingress traffic set --name "$app" --resource-group "$rg" --revision-weight "${rev1}=100" --output none
az containerapp update --name "$app" --resource-group "$rg" --image "$loginServer/az104/aca-revisions:v2" --revision-suffix v2 --output none
az containerapp revision list --name "$app" --resource-group "$rg" --output table
```

Wait for both revisions to be active/healthy. Changing an image creates a new
revision. Changing traffic or revision mode does not. Do not do both a portal
image update and the CLI update, or you will create an extra revision.

## 4. Label, split traffic and roll back

```sh
az containerapp revision label add --name "$app" --resource-group "$rg" --revision "$rev2" --label staging --output none
az containerapp ingress traffic set --name "$app" --resource-group "$rg" --revision-weight "${rev1}=80" "${rev2}=20" --output none
az containerapp show --name "$app" --resource-group "$rg" --query properties.configuration.ingress.traffic --output table
```

In the portal, copy the **staging label URL** from Revision management. It goes
directly to green v2 even while the main hostname uses the 80/20 split. Compare
many new requests; a small sample is not guaranteed to match the exact percentages.

Roll back:

```sh
az containerapp ingress traffic set --name "$app" --resource-group "$rg" --revision-weight "${rev1}=100" "${rev2}=0" --output none
```

The main hostname should show blue v1. The staging label still points to v2.
This changes routing, not image tags or revision count.

## Finish line and cleanup

Show both immutable revisions, the staging URL, the traffic allocation and a
successful rollback. Generic `verify` only checks the initial infrastructure
deployment, not those learner-performed outcomes.

Use `./cleanup.sh --resource-group "$rg" --yes` or
`./cleanup.ps1 -ResourceGroup $rg -Yes`. Both the learner-created app and setup
resources are inside this owned group.

References: [revisions](https://learn.microsoft.com/azure/container-apps/revisions),
[traffic splitting](https://learn.microsoft.com/azure/container-apps/traffic-splitting),
[managed identity pull](https://learn.microsoft.com/azure/container-apps/managed-identity-image-pull).

</details>
