# C02 — Build a React image with ACR Tasks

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
