# C02 — Build a React image with ACR Tasks

**Guided terminal practice.** Build a container image in Azure and find it
in a private registry. You don't need Docker Desktop or Node on your computer.
The registry and builds can incur charges.

## Set up

You need registry build/data permissions. Follow
[setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/acr-tasks`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-c02-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-c02-youralias` |

## Try it

1. In the same terminal, run one build. Replace `YOUR_REGISTRY` with the
   `registryName` printed by setup. The command uploads [the app](app/) and
   builds it in Azure.

   ```sh
   az acr build --registry YOUR_REGISTRY --image az104/build-studio:v1 --file Dockerfile --platform linux/amd64 ./app
   ```

2. In the portal, open that container registry. Select **Repositories >
   az104/build-studio** and find the **v1** tag. A tag is a label for an image;
   the digest identifies its contents. An image in the registry is not a
   running website.
3. To compare versions, use the same registry name to build `v2`, then
   compare the two digests in the portal:

   ```sh
   az acr build --registry YOUR_REGISTRY --image az104/build-studio:v2 --file Dockerfile --platform linux/amd64 --build-arg LAB_EDITION=build-two ./app
   ```

## Check and clean up

Look for a successful build and the tag you requested. If you also built
v2, it should have a different digest. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: build both versions, optional local preview and troubleshooting</summary>

**Scenario:** build and store two versions of an interactive KodeKloud AZ-104
Build Studio image. An image in a registry is **not a deployed website**.
Course section: 250. Approximately 20 minutes plus cloud build time.

**Resources/cost:** one billable Basic ACR; no VM or Container App. Docker Desktop
and local Node are not required for ACR Quick Tasks. Contributor plus appropriate
registry build/data permissions are required. The initial template uses
registry-scoped RBAC, not repository ABAC.

Read [getting started](../../../docs/getting-started.md) and
[validation status](../../../docs/validation.md).

## 1. Create your registry

Bash:

```bash
rg='rg-az104-c02-youralias'
./deploy.sh --resource-group "$rg" --what-if
./deploy.sh --resource-group "$rg"
acr=$(jq -r '.outputs.registryName.value' .lab-state.json)
```

PowerShell:

```powershell
$rg = 'rg-az104-c02-youralias'
./deploy.ps1 -ResourceGroup $rg -WhatIf
./deploy.ps1 -ResourceGroup $rg
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$acr = $state.outputs.registryName.value
```

Replace `youralias` and keep the terminal open. `$acr` is **your** generated
registry name, never a hardcoded instructor account.

## 2. Inspect the image context

[app/Dockerfile](app/Dockerfile) uses Node 22 to build React and an unprivileged
nginx runtime on **port 8080**. [app/.dockerignore](app/.dockerignore) uploads only
required build files. The app has no Azure credentials and does not start builds.
Its command panel is a local learning aid.

## 3. Build v1 and v2

These Azure CLI commands work in both shells after the variable setup above:

```sh
az acr build --registry "$acr" --image az104/build-studio:v1 --file Dockerfile --platform linux/amd64 --build-arg LAB_EDITION=build-one --build-arg LAB_THEME=violet ./app
az acr build --registry "$acr" --image az104/build-studio:v2 --file Dockerfile --platform linux/amd64 --build-arg LAB_EDITION=build-two --build-arg LAB_THEME=cyan ./app
az acr repository show-tags --name "$acr" --repository az104/build-studio --detail --query "[].{tag:name,digest:digest}" --output table
az acr task list-runs --registry "$acr" --top 5 --output table
```

Wait for each build to succeed before continuing. Expect both tags with different
digests. The build context is `./app`; the Dockerfile path is relative to that
context. No `az acr login`, local Docker daemon or manual `docker push` is needed.
Only public build arguments are safe: Vite values become public browser files.

An Apple Silicon Mac uploads the same context; Azure builds the requested AMD64
image. A separate `--platform linux/arm64` tag is possible, but it does not create
a multiarchitecture manifest automatically.

## 4. Optional local preview

If you deliberately install Docker Desktop:

```sh
docker build --build-arg LAB_EDITION=local --build-arg LAB_THEME=cyan -t az104-build-studio ./app
docker run --rm --name az104-build-studio -p 8080:8080 az104-build-studio
```

Open `http://localhost:8080/`. Stop with Ctrl+C. This is a local preview, not an
Azure deployment. The container runs as UID 101; nginx returns `/healthz`.

## Verify, troubleshoot and clean up

- `verify.sh` / `verify.ps1` checks the infrastructure; successful build runs and
  distinct repository digests are the actual learner finish line.
- A named persistent task with Git/base-image triggers is not a Quick Task.
- RBAC + ABAC registries need different build permissions. Do not silently enable
  the registry admin user to get around an authorization error.
- Free-credit subscriptions may restrict ACR Tasks; check the offer/billing state.
- For an optional local app check, Node 22/npm can run `npm ci`, `npm test` and
  `npm run build` **inside `app/`**; no Docker is needed for those checks.

Use `./cleanup.sh --resource-group "$rg" --yes` or
`./cleanup.ps1 -ResourceGroup $rg -Yes`.

References: [ACR Quick Tasks](https://learn.microsoft.com/azure/container-registry/container-registry-quickstart-task-cli),
[ACR Tasks](https://learn.microsoft.com/azure/container-registry/container-registry-tasks-overview).

</details>
