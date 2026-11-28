@description('Azure region for the VM and its network.')
param location string = resourceGroup().location

@description('Region for the Free App Service plan; can differ if Free quota is unavailable.')
param appServiceLocation string = location

@description('Lowest-priced regular B-series Linux VM checked in East US.')
param vmSize string = 'Standard_B1ls'

param adminUsername string = 'kodekloud'

@secure()
param adminPublicKey string

@minLength(7)
@maxLength(15)
@description('Public IPv4 allowed for SSH; deploy.ps1 validates it.')
param allowedSshIp string

var vmName = 'vm-az104-monitor'
var tags = {
  purpose: 'az104-azure-monitor-demo'
  course: 'AZ-104'
}

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-monitor'
  location: location
  tags: tags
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
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-monitor'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.110.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-demo'
        properties: {
          addressPrefix: '10.110.1.0/24'
          defaultOutboundAccess: false
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}

resource publicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-${vmName}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          primary: true
          privateIPAllocationMethod: 'Static'
          privateIPAddress: '10.110.1.4'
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
  //checkov:skip=CKV_AZURE_50:The agent remains available for explicitly enabled monitoring exercises.
  //checkov:skip=CKV_AZURE_97:Keep the lowest-cost supported size and disk SSE; host encryption requires separate SKU/feature validation.
  name: vmName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'minimal'
        version: 'latest'
      }
      osDisk: {
        name: 'osdisk-${vmName}'
        createOption: 'FromImage'
        diskSizeGB: 32
        deleteOption: 'Delete'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }
    osProfile: {
      computerName: vmName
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

resource appServicePlan 'Microsoft.Web/serverfarms@2024-04-01' = {
  //checkov:skip=CKV_AZURE_225:Free F1 does not support zones; silently upgrading would violate the cost requirement.
  name: 'asp-az104-monitor-free'
  location: appServiceLocation
  tags: tags
  kind: 'app'
  sku: {
    name: 'F1'
    tier: 'Free'
  }
  properties: {
    reserved: false
  }
}

resource webApp 'Microsoft.Web/sites@2024-04-01' = {
  //checkov:skip=CKV_AZURE_16:The public welcome page deliberately has no application sign-in requirement.
  //checkov:skip=CKV_AZURE_17:Client certificates would block the learner's public metrics test.
  //checkov:skip=CKV_AZURE_212:Free F1 shared hosting cannot supply production failover instances.
  //checkov:skip=CKV_AZURE_213:Free F1 is a platform-metrics prerequisite, not a dedicated health-check failover plan.
  //checkov:skip=CKV_AZURE_222:Free F1 has public HTTPS and does not support private endpoints.
  name: 'app-az104-monitor-${uniqueString(resourceGroup().id)}'
  location: appServiceLocation
  tags: tags
  kind: 'app'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    siteConfig: {
      alwaysOn: false
      use32BitWorkerProcess: true
      netFrameworkVersion: 'v4.0'
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      http20Enabled: true
    }
  }
}

resource scmPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2022-03-01' = {
  parent: webApp
  name: 'scm'
  properties: { allow: false }
}
resource ftpPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2022-03-01' = {
  parent: webApp
  name: 'ftp'
  properties: { allow: false }
}

output virtualMachineName string = vm.name
output virtualMachineId string = vm.id
output privateIpAddress string = nic.properties.ipConfigurations[0].properties.privateIPAddress
output publicIpAddress string = publicIp.properties.ipAddress
output sshTarget string = '${adminUsername}@${publicIp.properties.ipAddress}'
output appServicePlanName string = appServicePlan.name
output webAppName string = webApp.name
output webAppId string = webApp.id
output webAppUrl string = 'https://${webApp.properties.defaultHostName}'
