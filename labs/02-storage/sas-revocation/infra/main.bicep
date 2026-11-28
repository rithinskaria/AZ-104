targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(1)
@maxLength(40)
param namePrefix string = 'az104-p07'
@allowed(['p07'])
param labId string = 'p07'
param tags object = {}
@minLength(36)
@maxLength(36)
@description('Signed-in interactive user for the initial OAuth fixture upload.')
param operatorObjectId string

var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var blobContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

resource storage 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Fixed lowercase st+p07 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name.
  //checkov:skip=CKV_AZURE_35:Public authenticated API access is required to observe service-SAS 200 then 403 without changing networking.
  //checkov:skip=CKV_AZURE_59:Public endpoint supports the scoped short-lived SAS lesson; the container and anonymous Blob access stay private.
  //checkov:skip=CKV_AZURE_206:Disposable tiny Standard LRS handoff account intentionally avoids resilience SKU cost.
  name: 'st${labId}${uniqueString(resourceGroup().id, namePrefix)}'
  location: location
  tags: resourceTags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    accessTier: 'Hot'
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    // Explicit lesson exception: a stored-policy service SAS must be key-signed.
    allowSharedKeyAccess: true
    defaultToOAuthAuthentication: true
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
  name: 'handoff'
  properties: { publicAccess: 'None' }
}

resource fixtureUploader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, operatorObjectId, blobContributor)
  properties: {
    principalId: operatorObjectId
    principalType: 'User'
    roleDefinitionId: blobContributor
    description: 'OAuth fixture upload only. SAS issuance and revocation remain manual.'
  }
}

// Never call listKeys/listServiceSas here, or output a credential.
output storageAccountName string = storage.name
output storageAccountId string = storage.id
output containerName string = container.name
output containerResourceId string = container.id
output blobName string = 'handoff.txt'
output blobEndpoint string = storage.properties.primaryEndpoints.blob
