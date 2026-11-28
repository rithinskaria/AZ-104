targetScope = 'resourceGroup'

@description('VM system-assigned principal, resolved by the parent deployment.')
param principalId string

var reader = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'acdd72a7-3385-48ef-bd42-f606fba81ae7')
resource vmArmReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: resourceGroup()
  name: guid(resourceGroup().id, principalId, reader)
  properties: {
    principalId: principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: reader
    description: 'ARM control-plane read only. Never grants Blob Data Reader.'
  }
}
