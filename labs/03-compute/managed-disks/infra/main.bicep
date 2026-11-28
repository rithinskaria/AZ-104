targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(3)
@maxLength(24)
@description('Alphanumerics and hyphens; the common engine supplies az104-p04.')
param namePrefix string = 'az104-p04'
param labId string = 'p04'
param tags object = {}
@secure()
param adminPublicKey string
@description('One canonical public IPv4, WITHOUT /32. The engine validates this input.')
param allowedSshIp string
param vmSize string = 'Standard_B1s'

var prefix = toLower(namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var dataDiskName = '${prefix}-data'
var subnetName = 'workload'

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${prefix}-nsg'
  location: location
  tags: resourceTags
  properties: {
    securityRules: [
      {
        name: 'SshFromLearnerOnly'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${allowedSshIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.44.0.0/24'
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
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: '${prefix}-vnet'
  location: location
  tags: resourceTags
  properties: {
    addressSpace: { addressPrefixes: ['10.44.0.0/16'] }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.44.0.0/24'
          defaultOutboundAccess: false
          networkSecurityGroup: { id: nsg.id }
        }
      }
    ]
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
    managedIdentity: false
    publicIp: true
    tags: resourceTags
    // The guest is deliberately NOT formatted by deployment or cloud-init.
    dataDisks: [
      {
        lun: 0
        name: dataDiskName
        createOption: 'Empty'
        diskSizeGB: 8
        deleteOption: 'Detach'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
    ]
  }
  dependsOn: [vnet]
}

output vmName string = vm.outputs.vmName
output vmId string = vm.outputs.vmId
output sshTarget string = vm.outputs.sshTarget
output dataDiskName string = dataDiskName
output dataDiskId string = resourceId('Microsoft.Compute/disks', dataDiskName)
output dataDiskLun int = 0
// Planned names only: these resources are created by the learner, not setup.
output snapshotName string = '${prefix}-before-growth'
output recoveredDiskName string = '${prefix}-recovered'
