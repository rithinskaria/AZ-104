param name string
param location string
param subnetId string
param adminUsername string

@secure()
param sshPublicKey string

param vmSize string = 'Standard_B1s'
param zone string = ''
param privateIp string
param publicIp bool = false
param installSite bool = true

type siteSettings = {
  label: string?
  group: string?
  color: string?
  hideClient: bool?
}

param site siteSettings = {}
param tags object = {}

var envLines = [
  'APPGWDEMO_NAME="${name}"'
  'APPGWDEMO_LABEL="${site.?label ?? name}"'
  'APPGWDEMO_GROUP="${site.?group ?? ''}"'
  'APPGWDEMO_COLOR="${site.?color ?? '#34495e'}"'
  'APPGWDEMO_HIDE_CLIENT="${(site.?hideClient ?? false) ? '1' : '0'}"'
]
var cloudInit = replace(replace(loadTextContent('./cloud-init.yaml'), '__APP_B64__', base64(loadTextContent('./app.py'))), '__ENV_B64__', base64('${join(envLines, '\n')}\n'))

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (publicIp) {
  name: 'pip-${name}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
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
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: subnetId
          }
          privateIPAllocationMethod: 'Static'
          privateIPAddress: privateIp
          publicIPAddress: publicIp ? { id: pip.id } : null
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  //checkov:skip=CKV_AZURE_151:Linux uses provider-managed disk encryption; Windows ADE is not applicable.
  //checkov:skip=CKV_AZURE_50:The agent is required for backend readiness and explicit stop/start demonstrations.
  //checkov:skip=CKV_AZURE_97:Host encryption is a separate SKU-dependent exercise; managed-disk SSE is retained.
  name: name
  location: location
  tags: tags
  zones: empty(zone) ? null : [zone]
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: name
      adminUsername: adminUsername
      customData: installSite ? base64(cloudInit) : null
      linuxConfiguration: {
        disablePasswordAuthentication: true
        provisionVMAgent: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
        deleteOption: 'Delete'
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: {
            deleteOption: 'Delete'
          }
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
    securityProfile: {
      securityType: 'TrustedLaunch'
      uefiSettings: {
        secureBootEnabled: true
        vTpmEnabled: true
      }
    }
  }
}

output name string = vm.name
output privateIp string = nic.properties.ipConfigurations[0].properties.privateIPAddress
output publicIp string = publicIp ? pip!.properties.ipAddress : ''
