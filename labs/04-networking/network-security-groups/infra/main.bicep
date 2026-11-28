@description('Azure region for all demo resources.')
param location string = resourceGroup().location

@secure()
@description('SSH public key; password authentication is disabled.')
param adminPublicKey string

@description('Small lab VM size; availability depends on your region and subscription.')
param vmSize string = 'Standard_B1s'

var vmName = 'vm-az104-nsg'
var webSetupName = 'configure-web'

// Runs inside the VM as root. POSIX sh, and CRs are stripped so a Windows (CRLF) checkout still works.
// A package mirror can list the newest nginx build before its files exist (HTTP 404), so the install falls back to older builds.
var webSetupScript = replace('''
#!/bin/sh
set -eu

export DEBIAN_FRONTEND=noninteractive

# Refresh the package index; a failed refresh is retried.
attempt=1
until apt-get -o Acquire::Retries=5 -o DPkg::Lock::Timeout=300 update; do
  if [ "$attempt" -ge 4 ]; then
    echo "ERROR: the package index could not be refreshed." >&2
    exit 1
  fi
  attempt=$((attempt + 1))
  sleep 15
done

# Install nginx. --no-upgrade keeps an nginx that is already installed, so a repeat run never swaps a working server.
# A mirror can list a build before it has the files (HTTP 404), so if the install fails,
# try the older builds the mirror lists, newest first.
installed=no
for version in '' '' $(apt-cache madison nginx | awk '{print $3}' | awk '!seen[$0]++' | tail -n +2); do
  set -- nginx curl
  if [ -n "$version" ]; then set -- "nginx=$version" "nginx-common=$version" curl; fi
  if apt-get -o Acquire::Retries=5 -o DPkg::Lock::Timeout=300 install -y --no-upgrade "$@"; then
    installed=yes
    break
  fi
  echo "Package installation failed; trying again in 10 seconds." >&2
  sleep 10
done
if [ "$installed" != yes ]; then
  echo "ERROR: nginx could not be installed from the Ubuntu mirrors." >&2
  exit 1
fi
if [ -n "$version" ]; then
  echo "NOTE: the newest nginx build could not be installed, so nginx $version was installed instead."
fi

server_name=$(hostname)
cat > /var/www/html/index.html <<HTML
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${server_name} | AZ-104</title>
  <style>
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #101d35; color: #eef5ff; font: 20px system-ui, sans-serif; }
    main { padding: 3rem; max-width: 650px; border-left: 6px solid #50d5ff; background: #192c4b; border-radius: 12px; }
    h1 { color: #50d5ff; overflow-wrap: anywhere; }
    small { color: #b7c9e5; }
  </style>
</head>
<body>
  <main>
    <small>KodeKloud | AZ-104 networking lab</small>
    <h1>${server_name}</h1>
    <p>Hello from Ubuntu and nginx!</p>
    <p>This website uses HTTP on TCP port <strong>80</strong>.</p>
    <small>Control access with network security groups.</small>
  </main>
</body>
</html>
HTML

nginx -t
systemctl enable --now nginx
curl --fail --silent --show-error http://127.0.0.1/ | grep -F "<h1>${server_name}</h1>"
printf 'AZ104_WEB_READY:%s\n' "$server_name"
''', '\r', '')

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-nsg'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.10.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-web'
        properties: {
          addressPrefix: '10.10.1.0/24'
          defaultOutboundAccess: false
        }
      }
    ]
  }
}

resource publicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-${vmName}'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

// Intentionally no NSG on either the NIC or subnet; attach one during the lesson.
resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          primary: true
          privateIPAllocationMethod: 'Dynamic'
          subnet: {
            id: vnet.properties.subnets[0].id
          }
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  //checkov:skip=CKV_AZURE_151:Linux uses provider-managed disk encryption; Windows ADE is not applicable.
  //checkov:skip=CKV_AZURE_50:The VM agent runs the required guest setup without opening management ports.
  //checkov:skip=CKV_AZURE_97:Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained.
  name: vmName
  location: location
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        deleteOption: 'Delete'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }
    osProfile: {
      computerName: vmName
      // The fixed teaching username is an explicit requirement of this lab.
      #disable-next-line adminusername-should-not-be-literal
      adminUsername: 'kodekloud'
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [{
            path: '/home/kodekloud/.ssh/authorized_keys'
            keyData: adminPublicKey
          }]
        }
        provisionVMAgent: true
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: {
            deleteOption: 'Delete'
          }
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
    securityProfile: {
      securityType: 'TrustedLaunch'
      uefiSettings: {
        secureBootEnabled: true
        vTpmEnabled: true
      }
    }
  }
}

// Post-deployment configuration: installs nginx and publishes the website.
// Run Command uses the VM agent, so it needs no SSH and no inbound NSG rule.
resource webSetup 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: vm
  name: webSetupName
  location: location
  properties: {
    source: {
      script: webSetupScript
    }
    asyncExecution: false
    timeoutInSeconds: 900
    treatFailureAsDeploymentFailure: true
  }
}

output virtualMachineName string = vm.name
output networkInterfaceName string = nic.name
output webSetupCommandName string = webSetup.name
output publicIpAddress string = publicIp.properties.ipAddress
output websiteUrl string = 'http://${publicIp.properties.ipAddress}'
