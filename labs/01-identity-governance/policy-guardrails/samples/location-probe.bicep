targetScope = 'resourceGroup'

@description('An Azure location outside the lab assignment allowed list. Use validation only, not deployment.')
param location string

// A new name avoids InvalidResourceLocation on the existing sandbox account.
// This template is ONLY passed to "az deployment group validate" in the guide.
resource probe 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Lowercase stprobe plus 13 lowercase alphanumeric uniqueString characters is a valid 20-character account name.
  //checkov:skip=CKV_AZURE_36:Validation-only ARM probe has no data-plane consumer, so no trusted-service bypass is required.
  //checkov:skip=CKV_AZURE_206:Validation-only template models disposable Standard LRS Storage; the guide never creates this probe.
  name: 'stprobe${uniqueString(resourceGroup().id, location)}'
  location: location
  tags: { project: 'az104-sandbox' }
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    publicNetworkAccess: 'Disabled'
    networkAcls: { defaultAction: 'Deny', bypass: 'None' }
    encryption: {
      keySource: 'Microsoft.Storage'
      services: { blob: { enabled: true }, file: { enabled: true } }
    }
  }
}
