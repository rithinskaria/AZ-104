@description('Azure region for the lab.')
param location string = resourceGroup().location

@description('Small lab VM size; availability depends on your subscription.')
param vmSize string = 'Standard_B1s'

param adminUsername string = 'kodekloud'

@secure()
param adminPublicKey string

@minLength(7)
@maxLength(15)
@description('Your public IPv4 address without a CIDR suffix; validated by deploy.ps1.')
param allowedSshIp string

type vmConnection = {
  virtualMachineName: string
  subnetName: string
  privateIpAddress: string
  publicIpAddress: string
  sshTarget: string
  setupCommandName: string
}

var nodes = [
  {
    name: 'vm-az104-udr-1'
    subnetName: 'snet-b-nva'
    prefix: '10.50.1.0/24'
    privateIp: '10.50.1.4'
    setupName: 'prepare-router'
  }
  {
    name: 'vm-az104-udr-2'
    subnetName: 'snet-a-client'
    prefix: '10.50.2.0/24'
    privateIp: '10.50.2.4'
    setupName: 'prepare-client'
  }
]

var routerScript = replace('''
#!/bin/sh
set -eu
export DEBIAN_FRONTEND=noninteractive
ready=no
for attempt in 1 2 3; do
  if apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update &&
     apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=300 install -y --no-upgrade tcpdump curl iptables; then
    ready=yes
    break
  fi
  sleep 10
done
if [ "$ready" != yes ]; then
  echo 'ERROR: could not install the router/capture tools.' >&2
  exit 1
fi

iface=$(ip -4 route show default | awk 'NR == 1 {print $5}')
if [ -z "$iface" ]; then
  echo 'ERROR: no default network interface was found.' >&2
  exit 1
fi
cat > /etc/sysctl.d/99-az104-udr.conf <<CONF
net.ipv4.ip_forward=1
net.ipv4.conf.all.rp_filter=0
net.ipv4.conf.default.rp_filter=0
net.ipv4.conf.$iface.rp_filter=0
net.ipv4.conf.all.send_redirects=0
net.ipv4.conf.default.send_redirects=0
net.ipv4.conf.$iface.send_redirects=0
CONF
sysctl -p /etc/sysctl.d/99-az104-udr.conf

cat > /usr/local/sbin/az104-nva-forwarding <<'SCRIPT'
#!/bin/sh
set -eu
iface=$(ip -4 route show default | awk 'NR == 1 {print $5}')
test -n "$iface"
iptables -t nat -C POSTROUTING -s 10.50.2.0/24 -o "$iface" -j MASQUERADE 2>/dev/null ||
  iptables -t nat -A POSTROUTING -s 10.50.2.0/24 -o "$iface" -j MASQUERADE
iptables -C FORWARD -d 10.50.2.0/24 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null ||
  iptables -I FORWARD 1 -d 10.50.2.0/24 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -C FORWARD -s 10.50.2.0/24 -j ACCEPT 2>/dev/null ||
  iptables -I FORWARD 1 -s 10.50.2.0/24 -j ACCEPT
SCRIPT
chmod 750 /usr/local/sbin/az104-nva-forwarding

cat > /etc/systemd/system/az104-nva-forwarding.service <<'UNIT'
[Unit]
Description=AZ-104 lab IPv4 forwarding and source NAT rules
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/az104-nva-forwarding
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable az104-nva-forwarding.service
systemctl restart az104-nva-forwarding.service
test "$(sysctl -n net.ipv4.ip_forward)" = 1
iptables -t nat -C POSTROUTING -s 10.50.2.0/24 -o "$iface" -j MASQUERADE
command -v tcpdump
printf 'AZ104_ROUTER_READY\n'
''', '\r', '')

var clientScript = replace('''
#!/bin/sh
set -eu
if ! command -v curl; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
  apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=300 install -y curl
fi
printf 'AZ104_CLIENT_READY\n'
''', '\r', '')

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-udr'
  location: location
  properties: {
    securityRules: [
      {
        name: 'Allow-SSH-My-IP'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${allowedSshIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-SSH-Other-Sources'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Deny'
          protocol: 'Tcp'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        // Forwarded packets still have the website's destination IP, not VM1's IP.
        name: 'Allow-Client-Forwarding'
        properties: {
          priority: 200
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: '10.50.2.4/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-udr'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.50.0.0/16'
      ]
    }
  }
}

@batchSize(1)
resource subnets 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = [for node in nodes: {
  parent: vnet
  name: node.subnetName
  properties: {
    addressPrefix: node.prefix
    defaultOutboundAccess: false
    networkSecurityGroup: {
      id: nsg.id
    }
  }
}]

resource publicIps 'Microsoft.Network/publicIPAddresses@2024-05-01' = [for node in nodes: {
  name: 'pip-${node.name}'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}]

resource nics 'Microsoft.Network/networkInterfaces@2024-05-01' = [for (node, i) in nodes: {
  name: 'nic-${node.name}'
  location: location
  properties: {
    enableIPForwarding: i == 0
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          primary: true
          privateIPAllocationMethod: 'Static'
          privateIPAddress: node.privateIp
          subnet: {
            id: subnets[i].id
          }
          publicIPAddress: {
            id: publicIps[i].id
          }
        }
      }
    ]
  }
}]

resource vms 'Microsoft.Compute/virtualMachines@2024-07-01' = [for (node, i) in nodes: {
  //checkov:skip=CKV_AZURE_151:Linux uses managed-disk platform encryption; this Windows ADE rule does not apply.
  //checkov:skip=CKV_AZURE_50:VM agent and extension capability are required for router/client Run Command setup.
  //checkov:skip=CKV_AZURE_97:Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE.
  name: node.name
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
      computerName: node.name
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        provisionVMAgent: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: adminPublicKey
            }
          ]
        }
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

resource routerSetup 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: vms[0]
  name: nodes[0].setupName
  location: location
  properties: {
    source: {
      script: routerScript
    }
    asyncExecution: false
    timeoutInSeconds: 900
    treatFailureAsDeploymentFailure: true
  }
}

resource clientSetup 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: vms[1]
  name: nodes[1].setupName
  location: location
  properties: {
    source: {
      script: clientScript
    }
    asyncExecution: false
    timeoutInSeconds: 600
    treatFailureAsDeploymentFailure: true
  }
}

output virtualMachines vmConnection[] = [for (node, i) in nodes: {
  virtualMachineName: vms[i].name
  subnetName: node.subnetName
  privateIpAddress: node.privateIp
  publicIpAddress: publicIps[i].properties.ipAddress
  sshTarget: '${adminUsername}@${publicIps[i].properties.ipAddress}'
  setupCommandName: node.setupName
}]
output virtualNetworkName string = vnet.name
