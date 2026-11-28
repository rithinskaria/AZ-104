targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(1)
@maxLength(40)
param namePrefix string = 'az104-p10'
@allowed(['p10'])
param labId string = 'p10'
param tags object = {}
@description('Public Linux image; no private registry credentials or paid fallback.')
param containerImage string = 'docker.io/library/python:3.13-alpine'
@description('Standard LRS pay-as-you-go share quota, not a spending limit.')
@minValue(1)
@maxValue(5)
param shareQuotaGiB int = 1

var suffix = uniqueString(resourceGroup().id, namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })

resource storage 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Fixed lowercase st+p10 and 13 lowercase alphanumeric uniqueString characters produce a valid 18-character account name.
  //checkov:skip=CKV_AZURE_35:Managed ACI requires authenticated CIFS access to this public Files endpoint; no anonymous share access is granted.
  //checkov:skip=CKV_AZURE_59:Public Storage endpoint is the explicit low-cost ACI Files mount lesson, with the key only in its protected mount property.
  //checkov:skip=CKV_AZURE_206:Disposable Standard LRS share teaches container-lifetime persistence, not regional disaster recovery.
  name: 'st${labId}${suffix}'
  location: location
  tags: resourceTags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    // Explicit ACI Azure Files/CIFS lesson exception; not an OAuth-capable mount.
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

resource files 'Microsoft.Storage/storageAccounts/fileServices@2025-01-01' = {
  parent: storage
  name: 'default'
  properties: { shareDeleteRetentionPolicy: { enabled: true, days: 7 } }
}

resource share 'Microsoft.Storage/storageAccounts/fileServices/shares@2025-01-01' = {
  parent: files
  name: 'lab-data'
  properties: {
    enabledProtocols: 'SMB'
    accessTier: 'TransactionOptimized'
    shareQuota: shareQuotaGiB
  }
}

resource group 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: 'aci-${labId}-${suffix}'
  location: location
  tags: resourceTags
  properties: {
    osType: 'Linux'
    sku: 'Standard'
    restartPolicy: 'Always'
    // No listener, public ingress, DNS label or IP output is required for this exercise.
    containers: [{
      name: 'files-lab'
      properties: {
        image: containerImage
        command: ['python3', '-u', '-c', loadTextContent('../samples/start.py')]
        resources: {
          requests: { cpu: 1, memoryInGB: 1 }
          limits: { cpu: 1, memoryInGB: 1 }
        }
        securityContext: {
          runAsUser: 0
          runAsGroup: 0
          privileged: false
          allowPrivilegeEscalation: false
        }
        volumeMounts: [{ name: 'persistent-files', mountPath: '/mnt/az104-data', readOnly: false }]
      }
    }]
    volumes: [{
      name: 'persistent-files'
      azureFile: {
        shareName: share.name
        storageAccountName: storage.name
        // ARM resolves this directly into the protected mount property, never into outputs/state.
        storageAccountKey: storage.listKeys().keys[0].value
        readOnly: false
      }
    }]
  }
}

output storageAccountName string = storage.name
output storageAccountId string = storage.id
output fileShareName string = share.name
output fileShareResourceId string = share.id
output containerGroupName string = group.name
output containerGroupId string = group.id
output containerName string = 'files-lab'
output mountPath string = '/mnt/az104-data'
