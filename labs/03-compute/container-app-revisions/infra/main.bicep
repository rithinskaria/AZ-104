param location string = resourceGroup().location
param namePrefix string = 'az104-c03'
param tags object = {}
resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  //checkov:skip=CKV_AZURE_139:Basic ACR public authenticated access is required for Quick Tasks and identity pull; no Premium private-endpoint upgrade.
  //checkov:skip=CKV_AZURE_163:Paid Defender scanning is not silently provisioned by the revisions lesson.
  //checkov:skip=CKV_AZURE_166:Premium image quarantine/verification is outside this Basic registry scenario.
  name: 'cr${uniqueString(resourceGroup().id, namePrefix)}'
  location: location
  tags: tags
  sku: { name: 'Basic' }
  properties: {
    adminUserEnabled: false
    anonymousPullEnabled: false
    publicNetworkAccess: 'Enabled'
    policies: { azureADAuthenticationAsArmPolicy: { status: 'enabled' } }
  }
}
resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-az104-c03-pull'
  location: location
  tags: tags
}
resource pull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(registry.id, identity.id, 'AcrPull')
  scope: registry
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
  }
}
resource environment 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-az104-c03'
  location: location
  tags: tags
  properties: {
    // Omit appLogsConfiguration rather than sending the unsupported literal "none".
    workloadProfiles: [{ name: 'Consumption', workloadProfileType: 'Consumption' }]
  }
}
output registryName string = registry.name
output loginServer string = registry.properties.loginServer
output pullIdentityId string = identity.id
output environmentName string = environment.name
output appName string = 'ca-az104-revisions'
