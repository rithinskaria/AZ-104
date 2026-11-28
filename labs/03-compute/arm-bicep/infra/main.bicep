param location string = resourceGroup().location
param namePrefix string = 'az104-c01'
param tags object = {}
@allowed(['Standard_LRS', 'Standard_GRS', 'Standard_ZRS'])
param storageSku string = 'Standard_LRS'
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  //checkov:skip=CKV_AZURE_43:Lowercase st plus 13-character uniqueString is validated by Azure what-if.
  //checkov:skip=CKV_AZURE_206:Disposable parameter lesson intentionally defaults to low-cost LRS.
  //checkov:skip=CKV_AZURE_36:No trusted service consumes this account and public data-plane access is disabled.
  name: 'st${uniqueString(resourceGroup().id, namePrefix)}'
  location: location
  tags: tags
  sku: { name: storageSku }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    publicNetworkAccess: 'Disabled'
    networkAcls: { bypass: 'None', defaultAction: 'Deny' }
  }
}
output storageAccountName string = storage.name
output storageAccountId string = storage.id
