param location string = resourceGroup().location
param namePrefix string = 'az104-c02'
param tags object = {}
resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  //checkov:skip=CKV_AZURE_139:Basic ACR public authenticated access is required for learner Quick Tasks; private endpoints require a paid Premium upgrade.
  //checkov:skip=CKV_AZURE_163:Paid Defender vulnerability scanning is not silently provisioned by this image-build lesson.
  //checkov:skip=CKV_AZURE_166:Premium image quarantine/verification is outside this Basic Quick Tasks scenario.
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
output registryName string = registry.name
output loginServer string = registry.properties.loginServer
