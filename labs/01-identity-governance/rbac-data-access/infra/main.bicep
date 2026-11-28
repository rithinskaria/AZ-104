targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(1)
@maxLength(40)
param namePrefix string = 'az104-p02'
@allowed(['p02'])
param labId string = 'p02'
param tags object = {}
@secure()
param adminPublicKey string
@description('One IPv4 address, without /32. The native entry points validate it before deployment.')
@minLength(7)
@maxLength(15)
param allowedSshIp string
@description('Small paid VM; no automatic size or regional fallback.')
param vmSize string = 'Standard_B1s'
@description('Signed-in interactive user, not the VM identity.')
@minLength(36)
@maxLength(36)
param operatorObjectId string

var suffix = uniqueString(resourceGroup().id, namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var blobContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-07-01' = {
  name: 'nsg-${labId}-${suffix}'
  location: location
  tags: resourceTags
  properties: {
    securityRules: [{
      name: 'ssh-learner-ip-only'
      properties: {
        priority: 100
        access: 'Allow'
        direction: 'Inbound'
        protocol: 'Tcp'
        sourceAddressPrefix: '${allowedSshIp}/32'
        sourcePortRange: '*'
        destinationAddressPrefix: '*'
        destinationPortRange: '22'
      }
    }]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-07-01' = {
  name: 'vnet-${labId}-${suffix}'
  location: location
  tags: resourceTags
  properties: { addressSpace: { addressPrefixes: ['10.42.0.0/24'] } }
}

resource subnet 'Microsoft.Network/virtualNetworks/subnets@2024-07-01' = {
  parent: vnet
  name: 'learner'
  properties: {
    addressPrefix: '10.42.0.0/27'
    networkSecurityGroup: { id: nsg.id }
    defaultOutboundAccess: false
  }
}

module vm '../../../../infra/modules/linux-vm.bicep' = {
  name: '${labId}-vm'
  params: {
    name: 'vm-${labId}-${take(suffix, 8)}'
    location: location
    subnetId: subnet.id
    adminPublicKey: adminPublicKey
    vmSize: vmSize
    publicIp: true
    managedIdentity: true
    customData: loadTextContent('../samples/cloud-init.yaml')
    tags: resourceTags
  }
}

resource storage 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Fixed lowercase st+p02 and a 13-character lowercase alphanumeric uniqueString produce a valid 18-character account name.
  //checkov:skip=CKV_AZURE_35:Keep authenticated public networking unchanged so the experiment isolates RBAC, not endpoint/firewall denials.
  //checkov:skip=CKV_AZURE_59:VM/operator authenticated Blob APIs require this public endpoint; anonymous access and Shared Key remain disabled.
  //checkov:skip=CKV_AZURE_206:Disposable tiny Standard LRS fixture account intentionally avoids resilience SKU cost.
  name: 'st${labId}${suffix}'
  location: location
  tags: resourceTags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    accessTier: 'Hot'
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    // Keep authenticated public API networking unchanged; RBAC is the experiment.
    publicNetworkAccess: 'Enabled'
    networkAcls: { defaultAction: 'Allow', bypass: 'None' }
    encryption: {
      keySource: 'Microsoft.Storage'
      services: { blob: { enabled: true }, file: { enabled: true } }
    }
  }
}

resource blobs 'Microsoft.Storage/storageAccounts/blobServices@2025-01-01' = {
  parent: storage
  name: 'default'
  properties: {}
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2025-01-01' = {
  parent: blobs
  name: 'evidence'
  properties: { publicAccess: 'None' }
}

// A nested RG deployment can use the newly created principal in a deterministic role GUID.
module vmArmReader './vm-reader.bicep' = {
  name: '${labId}-arm-reader'
  params: {
    principalId: vm.outputs.principalId
  }
}

resource fixtureUploader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, operatorObjectId, blobContributor)
  properties: {
    principalId: operatorObjectId
    principalType: 'User'
    roleDefinitionId: blobContributor
    description: 'Operator fixture upload only; this is not assigned to the VM.'
  }
}

output storageAccountName string = storage.name
output storageAccountId string = storage.id
output containerName string = container.name
output containerResourceId string = container.id
output blobName string = 'message.txt'
output blobEndpoint string = storage.properties.primaryEndpoints.blob
output fixtureSha256 string = loadJsonContent('../samples/checksums.json').message
output resourceGroupScope string = resourceGroup().id
output vmName string = vm.outputs.vmName
output vmPrincipalId string = vm.outputs.principalId
output publicIpAddress string = vm.outputs.publicIpAddress
output sshTarget string = vm.outputs.sshTarget
