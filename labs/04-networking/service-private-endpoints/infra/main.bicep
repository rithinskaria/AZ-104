param location string = resourceGroup().location
param vmSize string = 'Standard_B1s'
param adminUsername string = 'kodekloud'

@secure()
param adminPublicKey string

@minLength(7)
@maxLength(15)
@description('Public IPv4 allowed for SSH and Storage access from your computer.')
param allowedSshIp string

@description('Signed-in Azure CLI user object ID, for passwordless image upload.')
param uploaderObjectId string

var vmName = 'vm-az104-endpoints'
var storageName = 'staz104${uniqueString(resourceGroup().id)}'
var blobReaderRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1')
var blobContributorRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-endpoints'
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
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-endpoints'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.60.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-demo'
        properties: {
          addressPrefix: '10.60.1.0/24'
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
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          primary: true
          privateIPAllocationMethod: 'Static'
          privateIPAddress: '10.60.1.4'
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
  //checkov:skip=CKV_AZURE_50:The agent supports explicit lesson diagnostics without public management access.
  //checkov:skip=CKV_AZURE_97:Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained.
  name: vmName
  location: location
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

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  //checkov:skip=CKV_AZURE_59:The lesson starts with an IP-restricted public endpoint before learners configure private access.
  //checkov:skip=CKV_AZURE_36:Trusted-service bypass stays disabled so it cannot hide the demonstrated network denial.
  //checkov:skip=CKV_AZURE_43:Globally unique lowercase staz104 plus uniqueString satisfies Azure naming constraints.
  //checkov:skip=CKV_AZURE_206:Disposable sample image intentionally uses low-cost LRS, not a production DR policy.
  name: storageName
  location: location
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      bypass: 'None'
      defaultAction: 'Deny'
      ipRules: [
        {
          value: allowedSshIp
          action: 'Allow'
        }
      ]
      virtualNetworkRules: []
    }
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource images 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'images'
  properties: {
    publicAccess: 'None'
  }
}

resource uploaderAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(images.id, uploaderObjectId, blobContributorRoleId)
  scope: images
  properties: {
    roleDefinitionId: blobContributorRoleId
    principalId: uploaderObjectId
    principalType: 'User'
  }
}

resource vmReadAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(images.id, vm.id, blobReaderRoleId)
  scope: images
  properties: {
    roleDefinitionId: blobReaderRoleId
    principalId: vm.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output virtualMachineName string = vm.name
output virtualNetworkName string = vnet.name
output subnetId string = vnet.properties.subnets[0].id
output privateIpAddress string = nic.properties.ipConfigurations[0].properties.privateIPAddress
output publicIpAddress string = publicIp.properties.ipAddress
output sshTarget string = '${adminUsername}@${publicIp.properties.ipAddress}'
output storageAccountName string = storage.name
output blobUrl string = '${storage.properties.primaryEndpoints.blob}images/golden-retriever.jpg'
