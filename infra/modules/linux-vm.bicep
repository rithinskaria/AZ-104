@description('Linux VM/host name, unique within the resource group.')
param name string
param location string
param subnetId string
@secure()
param adminPublicKey string
param adminUsername string = 'kodekloud'
param vmSize string = 'Standard_B1s'
param privateIp string = ''
param publicIp bool = true
param managedIdentity bool = true
param enableIpForwarding bool = false
param zone string = ''
@description('Raw cloud-init, not pre-encoded. Keep below the Azure customData limit.')
param customData string = ''
param tags object = {}

type attachedDisk = {
  lun: int
  createOption: 'Empty' | 'Attach'
  name: string?
  diskSizeGB: int?
  deleteOption: 'Delete' | 'Detach'?
  managedDisk: {
    id: string?
    storageAccountType: string?
  }?
}
param dataDisks attachedDisk[] = []

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (publicIp) {
  name: 'pip-${name}'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}
resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${name}'
  location: location
  tags: tags
  properties: {
    enableIPForwarding: enableIpForwarding
    ipConfigurations: [{
      name: 'ipconfig1'
      properties: {
        primary: true
        privateIPAllocationMethod: empty(privateIp) ? 'Dynamic' : 'Static'
        privateIPAddress: empty(privateIp) ? null : privateIp
        subnet: { id: subnetId }
        publicIPAddress: publicIp ? { id: pip.id } : null
      }
    }]
  }
}
resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  //checkov:skip=CKV_AZURE_151:Linux uses provider-managed disk encryption; the Windows ADE rule is not applicable.
  //checkov:skip=CKV_AZURE_50:The VM agent is required for lesson setup and explicit AMA or recovery workflows.
  //checkov:skip=CKV_AZURE_97:Host encryption is SKU/feature dependent; managed-disk SSE remains enabled for this disposable Linux lab.
  name: name
  location: location
  zones: empty(zone) ? null : [zone]
  tags: tags
  identity: { type: managedIdentity ? 'SystemAssigned' : 'None' }
  properties: {
    hardwareProfile: { vmSize: vmSize }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        deleteOption: 'Delete'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
      dataDisks: dataDisks
    }
    osProfile: {
      computerName: name
      adminUsername: adminUsername
      customData: empty(customData) ? null : base64(customData)
      linuxConfiguration: {
        provisionVMAgent: true
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [{
            path: '/home/${adminUsername}/.ssh/authorized_keys'
            keyData: adminPublicKey
          }]
        }
      }
    }
    networkProfile: {
      networkInterfaces: [{
        id: nic.id
        properties: { deleteOption: 'Delete' }
      }]
    }
    diagnosticsProfile: { bootDiagnostics: { enabled: true } }
    securityProfile: {
      securityType: 'TrustedLaunch'
      uefiSettings: { secureBootEnabled: true, vTpmEnabled: true }
    }
  }
}
output vmName string = vm.name
output vmId string = vm.id
output principalId string = vm.identity.?principalId ?? ''
output nicId string = nic.id
output publicIpAddress string = publicIp ? pip!.properties.ipAddress : ''
output privateIpAddress string = nic.properties.ipConfigurations[0].properties.privateIPAddress
output sshTarget string = publicIp ? '${adminUsername}@${pip!.properties.ipAddress}' : ''
