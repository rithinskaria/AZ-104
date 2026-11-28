targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(1)
@maxLength(40)
param namePrefix string = 'az104-p03'
@allowed(['p03'])
param labId string = 'p03'
param tags object = {}
@description('Keep the deployment region in this list. Learners enable enforcement only after setup.')
@minLength(1)
@maxLength(5)
param allowedLocations string[] = [location]

var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var tagName = 'project'
var tagContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4a9ae827-6dc8-4573-8ac7-8239d42aa03f')

resource storage 'Microsoft.Storage/storageAccounts@2025-01-01' = {
  //checkov:skip=CKV_AZURE_43:Fixed lowercase st+p03 and a 13-character lowercase alphanumeric uniqueString produce a valid 18-character account name.
  //checkov:skip=CKV_AZURE_36:No trusted-service bypass is needed; all learner tasks use ARM, and the Storage data endpoint is disabled.
  //checkov:skip=CKV_AZURE_206:Disposable empty Standard LRS policy sandbox intentionally avoids resilience SKU cost.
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
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    publicNetworkAccess: 'Disabled'
    networkAcls: { defaultAction: 'Deny', bypass: 'None' }
    encryption: {
      keySource: 'Microsoft.Storage'
      services: { blob: { enabled: true }, file: { enabled: true } }
    }
  }
}

// Built-in RequireTag has fixed Deny, not a configurable Audit effect.
// DoNotEnforce deliberately evaluates compliance without rejecting requests.
resource auditTags 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  scope: resourceGroup()
  name: '${labId}-audit-tags'
  properties: {
    displayName: 'AZ-104: evaluate missing project tags without enforcement'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', '871b6d14-10aa-478d-b590-94f262ecfa99')
    enforcementMode: 'DoNotEnforce'
    parameters: { tagName: { value: tagName } }
    metadata: { labId: labId, purpose: 'Non-enforcing compliance evaluation; the built-in effect remains Deny.' }
  }
  dependsOn: [storage]
}

resource inheritTag 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  scope: resourceGroup()
  name: '${labId}-inherit-tag'
  location: location
  identity: { type: 'SystemAssigned' }
  properties: {
    displayName: 'AZ-104: inherit project tag if missing'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', 'ea3f2387-9b95-492a-a190-fcdc54f7b070')
    enforcementMode: 'DoNotEnforce'
    parameters: { tagName: { value: tagName } }
    metadata: { labId: labId }
  }
  dependsOn: [storage]
}

resource remediationPermissions 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: resourceGroup()
  name: guid(resourceGroup().id, inheritTag.name, tagContributor)
  properties: {
    principalId: inheritTag.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: tagContributor
    description: 'Modify only tags in this sandbox; no subscription-wide Contributor grant.'
  }
}

resource locations 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  scope: resourceGroup()
  name: '${labId}-allowed-locations'
  properties: {
    displayName: 'AZ-104: allowed sandbox locations'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', 'e56962a6-4747-49cd-b67b-bf8b01975c4c')
    enforcementMode: 'DoNotEnforce'
    parameters: { listOfAllowedLocations: { value: allowedLocations } }
    metadata: { labId: labId }
    nonComplianceMessages: [{ message: 'Choose an allowed location for this lab resource group.' }]
  }
  dependsOn: [storage]
}

// No policyDefinitions, remediation tasks or locks are created by setup.
output storageAccountName string = storage.name
output storageAccountId string = storage.id
output resourceGroupScope string = resourceGroup().id
output projectTagName string = tagName
output auditAssignmentName string = auditTags.name
output inheritAssignmentName string = inheritTag.name
output inheritAssignmentId string = inheritTag.id
output locationAssignmentName string = locations.name
output allowedLocations array = allowedLocations
output policyIdentityPrincipalId string = inheritTag.identity.principalId
