@description('Azure region for all demo resources.')
param location string = resourceGroup().location

@secure()
@description('SSH public key; password authentication is disabled.')
param adminPublicKey string

@description('Small lab VM size; availability depends on your region and subscription.')
param vmSize string = 'Standard_B1s'

var vmNames = [
  'vm-az104-asg-01'
  'vm-az104-asg-02'
  'vm-az104-asg-03'
]
var webSetupName = 'configure-web'

// Runs inside each VM as root. POSIX sh, and CRs are stripped so a Windows (CRLF) checkout still works.
// The page shows the VM's own hostname, so every server is easy to tell apart.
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
    <small>One NSG rule. Access controlled by ASG membership.</small>
  </main>
</body>
</html>
HTML

nginx -t
systemctl enable --now nginx
curl --fail --silent --show-error http://127.0.0.1/ | grep -F "<h1>${server_name}</h1>"
printf 'AZ104_WEB_READY:%s\n' "$server_name"
''', '\r', '')

// Only built-in default rules initially. ASGs and HTTP rules are created in the lesson.
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-asg'
  location: location
  properties: {
    securityRules: []
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-asg'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.20.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-web'
        properties: {
          addressPrefix: '10.20.1.0/24'
          defaultOutboundAccess: false
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}

resource publicIps 'Microsoft.Network/publicIPAddresses@2024-05-01' = [for name in vmNames: {
  name: 'pip-${name}'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}]

resource nics 'Microsoft.Network/networkInterfaces@2024-05-01' = [for (name, i) in vmNames: {
  name: 'nic-${name}'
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
            id: publicIps[i].id
          }
        }
      }
    ]
  }
}]

resource vms 'Microsoft.Compute/virtualMachines@2024-07-01' = [for (name, i) in vmNames: {
  //checkov:skip=CKV_AZURE_151:Linux uses managed-disk platform encryption; this Windows ADE rule does not apply.
  //checkov:skip=CKV_AZURE_50:VM agent and extension capability are required for Run Command setup and troubleshooting.
  //checkov:skip=CKV_AZURE_97:Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE.
  name: name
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
      computerName: name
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
          id: nics[i].id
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
}]

// Post-deployment configuration: installs nginx and publishes each website.
// Run Command uses the VM agent, so it needs no SSH and no inbound NSG rule.
resource webSetup 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = [for (name, i) in vmNames: {
  parent: vms[i]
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
}]

output servers { name: string, nicName: string, publicIpAddress: string, websiteUrl: string }[] = [for (name, i) in vmNames: {
  name: vms[i].name
  nicName: nics[i].name
  publicIpAddress: publicIps[i].properties.ipAddress
  websiteUrl: 'http://${publicIps[i].properties.ipAddress}'
}]
output networkSecurityGroupName string = nsg.name
output webSetupCommandName string = webSetupName
