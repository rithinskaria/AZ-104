targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(1)
@maxLength(40)
param namePrefix string = 'az104-p01'
@allowed(['p01'])
param labId string = 'p01'
param tags object = {}
@description('Object ID of the signed-in interactive user; never a client/application ID.')
@minLength(36)
@maxLength(36)
param operatorObjectId string
@description('Container soft-delete retention. Old versions also incur storage charges until removed.')
@minValue(7)
@maxValue(30)
param retentionDays int = 7

var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var blobContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

resource storage 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Fixed lowercase st+p01 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name.
  //checkov:skip=CKV_AZURE_35:Authenticated learner OAuth recovery uses the public API; Shared Key and anonymous Blob access remain disabled.
  //checkov:skip=CKV_AZURE_59:Public network endpoint is required for the learner recovery API, not anonymous container access.
  //checkov:skip=CKV_AZURE_206:Disposable tiny Standard LRS lab explicitly trades cross-region/zone resilience for bounded teaching cost.
  name: 'st${labId}${uniqueString(resourceGroup().id, namePrefix)}'
  location: location
  tags: resourceTags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    accessTier: 'Hot'
    isHnsEnabled: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    // Intentional authenticated learner API access, not an anonymous/public container.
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
  properties: {
    isVersioningEnabled: true
    containerDeleteRetentionPolicy: { enabled: true, days: retentionDays }
  }
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2025-01-01' = {
  parent: blobs
  name: 'documents'
  properties: { publicAccess: 'None' }
}

resource fixtureUploader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, operatorObjectId, blobContributor)
  properties: {
    principalId: operatorObjectId
    principalType: 'User'
    roleDefinitionId: blobContributor
    description: 'Upload and recover only this lab container using OAuth.'
  }
}

output storageAccountName string = storage.name
output storageAccountId string = storage.id
output containerName string = container.name
output containerResourceId string = container.id
output blobName string = 'document.txt'
output blobEndpoint string = storage.properties.primaryEndpoints.blob
output fixtureSha256 string = loadJsonContent('../samples/checksums.json').v1
