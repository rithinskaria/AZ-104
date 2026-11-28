@description('Azure region for both VMs and their networks.')
param location string = resourceGroup().location

@description('Small lab VM size; availability depends on your region and subscription.')
param vmSize string = 'Standard_B1s'

@description('Administrator username on both Ubuntu VMs.')
param adminUsername string = 'kodekloud'

@secure()
@description('SSH public key. The private key stays on your computer.')
param adminPublicKey string

@minLength(7)
@maxLength(15)
@description('Your public IPv4 address, without a CIDR suffix. deploy.ps1 validates it.')
param allowedSshIp string

type vmConnection = {
  virtualMachineName: string
  virtualNetworkName: string
  privateIpAddress: string
  publicIpAddress: string
  sshTarget: string
}

var networks = [
  {
    number: '1'
    addressPrefix: '10.30.0.0/16'
    subnetPrefix: '10.30.1.0/24'
    privateIp: '10.30.1.4'
  }
  {
    number: '2'
    addressPrefix: '10.40.0.0/16'
    subnetPrefix: '10.40.1.0/24'
    privateIp: '10.40.1.4'
  }
]

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-peering'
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
        // Keep SSH restricted to your IP even after the VNets are peered.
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
    ]
  }
}

resource vnets 'Microsoft.Network/virtualNetworks@2024-05-01' = [for network in networks: {
  name: 'vnet-az104-peer-${network.number}'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        network.addressPrefix
      ]
    }
    subnets: [
      {
        name: 'snet-demo'
        properties: {
          addressPrefix: network.subnetPrefix
          defaultOutboundAccess: false
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}]

resource publicIps 'Microsoft.Network/publicIPAddresses@2024-05-01' = [for network in networks: {
  name: 'pip-vm-az104-peer-${network.number}'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}]

resource nics 'Microsoft.Network/networkInterfaces@2024-05-01' = [for (network, i) in networks: {
  name: 'nic-vm-az104-peer-${network.number}'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          primary: true
          privateIPAllocationMethod: 'Static'
          privateIPAddress: network.privateIp
          subnet: {
            id: vnets[i].properties.subnets[0].id
          }
          publicIPAddress: {
            id: publicIps[i].id
          }
        }
      }
    ]
  }
}]

resource vms 'Microsoft.Compute/virtualMachines@2024-07-01' = [for (network, i) in networks: {
  //checkov:skip=CKV_AZURE_151:Linux uses managed-disk platform encryption; this Windows ADE rule does not apply.
  //checkov:skip=CKV_AZURE_50:Keep VM agent and extension capability for Run Command and connectivity troubleshooting.
  //checkov:skip=CKV_AZURE_97:Host encryption needs compatible SKU/subscription features; managed disks retain platform SSE.
  name: 'vm-az104-peer-${network.number}'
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
      computerName: 'vm-az104-peer-${network.number}'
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

output virtualMachines vmConnection[] = [for (network, i) in networks: {
  virtualMachineName: vms[i].name
  virtualNetworkName: vnets[i].name
  privateIpAddress: network.privateIp
  publicIpAddress: publicIps[i].properties.ipAddress
  sshTarget: '${adminUsername}@${publicIps[i].properties.ipAddress}'
}]
