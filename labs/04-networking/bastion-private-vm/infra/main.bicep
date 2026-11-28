targetScope = 'resourceGroup'

// Deliberately a vetted SUBSET of the published Developer regions, not all Bastion regions.
// The common wrappers default to eastus: the README requires an explicit --location eastus2.
@allowed(['eastus2', 'westus', 'northeurope', 'westeurope', 'australiaeast'])
param location string = 'eastus2'
@minLength(3)
@maxLength(24)
param namePrefix string = 'az104-p06'
param labId string = 'p06'
param tags object = {}
@secure()
param adminPublicKey string
@description('Caller IPv4 WITHOUT CIDR, used for the Developer browser-source ACL, NOT public SSH.')
param allowedSourceIp string
param vmSize string = 'Standard_B1s'

var prefix = toLower(namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var subnetName = 'workload'

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${prefix}-nsg'
  location: location
  tags: resourceTags
  properties: {
    securityRules: [
      {
        // Developer has no dedicated AzureBastionSubnet. VirtualNetwork is broader
        // than Bastion-only: keep this VNet isolated, unpeered, and single-purpose.
        name: 'DeveloperPathSsh'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.66.0.0/24'
          destinationPortRange: '22'
        }
      }
      {
        name: 'DenyOtherInbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
      {
        name: 'NoInternetEgress'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: 'Internet'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: '${prefix}-vnet'
  location: location
  tags: resourceTags
  properties: {
    addressSpace: { addressPrefixes: ['10.66.0.0/16'] }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.66.0.0/24'
          defaultOutboundAccess: false
          networkSecurityGroup: { id: nsg.id }
        }
      }
    ]
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = {
  name: '${prefix}-bastion'
  location: location
  tags: resourceTags
  sku: { name: 'Developer' }
  properties: {
    // Correct Developer schema: virtualNetwork, NOT paid-SKU ipConfigurations.
    virtualNetwork: { id: vnet.id }
    networkAcls: { ipRules: [{ addressPrefix: '${allowedSourceIp}/32' }] }
  }
}

module vm '../../../../infra/modules/linux-vm.bicep' = {
  name: '${labId}-vm'
  params: {
    name: '${prefix}-vm'
    location: location
    subnetId: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, subnetName)
    adminPublicKey: adminPublicKey
    vmSize: vmSize
    publicIp: false
    managedIdentity: false
    tags: resourceTags
  }
  dependsOn: [vnet]
}

output vmName string = vm.outputs.vmName
output vmId string = vm.outputs.vmId
output nicId string = vm.outputs.nicId
output privateIpAddress string = vm.outputs.privateIpAddress
output bastionName string = bastion.name
output vnetName string = vnet.name
output nsgName string = nsg.name
// Intentionally no sshTarget: Developer supports portal sessions, not native tunneling.
