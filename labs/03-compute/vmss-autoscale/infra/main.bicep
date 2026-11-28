targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(3)
@maxLength(24)
param namePrefix string = 'az104-p05'
param labId string = 'p05'
param tags object = {}
@secure()
param adminPublicKey string
param vmSize string = 'Standard_B1s'
@minValue(1)
@maxValue(2)
param instanceCount int = 1
@description('Setup leaves CPU autoscale DISABLED. Enable it only after the manual scaling exercise.')
param enableAutoscale bool = false

var prefix = toLower(namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var subnetName = 'web'
var frontendId = resourceId('Microsoft.Network/loadBalancers/frontendIPConfigurations', '${prefix}-lb', 'public')
var backendId = resourceId('Microsoft.Network/loadBalancers/backendAddressPools', '${prefix}-lb', 'web')
var probeId = resourceId('Microsoft.Network/loadBalancers/probes', '${prefix}-lb', 'http')
var cloudInit = replace(loadTextContent('../samples/cloud-init.yaml'), '__SERVER_BASE64__', loadFileAsBase64('../samples/server.py'))

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${prefix}-nsg'
  location: location
  tags: resourceTags
  properties: {
    securityRules: [
      {
        name: 'PublicDemoHttp'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.55.0.0/24'
          destinationPortRange: '80'
        }
      }
      {
        name: 'LoadBalancerProbe'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: 'AzureLoadBalancer'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.55.0.0/24'
          destinationPortRange: '80'
        }
      }
      {
        name: 'DenyOtherInboundIncludingSsh'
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
        name: 'HttpsOutbound'
        properties: {
          priority: 100
          direction: 'Outbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: 'Internet'
          destinationPortRange: '443'
        }
      }
      {
        name: 'DenyOtherOutbound'
        properties: {
          priority: 4096
          direction: 'Outbound'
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
    addressSpace: { addressPrefixes: ['10.55.0.0/16'] }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.55.0.0/24'
          defaultOutboundAccess: false
          networkSecurityGroup: { id: nsg.id }
        }
      }
    ]
  }
}

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: '${prefix}-pip'
  location: location
  tags: resourceTags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource lb 'Microsoft.Network/loadBalancers@2024-05-01' = {
  name: '${prefix}-lb'
  location: location
  tags: resourceTags
  sku: { name: 'Standard', tier: 'Regional' }
  properties: {
    frontendIPConfigurations: [
      { name: 'public', properties: { publicIPAddress: { id: pip.id } } }
    ]
    backendAddressPools: [{ name: 'web' }]
    probes: [
      {
        name: 'http'
        properties: {
          protocol: 'Http'
          port: 80
          requestPath: '/healthz'
          intervalInSeconds: 5
          numberOfProbes: 2
        }
      }
    ]
    loadBalancingRules: [
      {
        name: 'http'
        properties: {
          protocol: 'Tcp'
          frontendPort: 80
          backendPort: 80
          frontendIPConfiguration: { id: frontendId }
          backendAddressPool: { id: backendId }
          probe: { id: probeId }
          loadDistribution: 'Default'
          disableOutboundSnat: true
          enableTcpReset: true
          idleTimeoutInMinutes: 4
        }
      }
    ]
    // Explicit egress; do not depend on default outbound access or implicit SNAT.
    outboundRules: [
      {
        name: 'explicit-egress'
        properties: {
          protocol: 'All'
          allocatedOutboundPorts: 1024
          idleTimeoutInMinutes: 4
          enableTcpReset: true
          backendAddressPool: { id: backendId }
          frontendIPConfigurations: [{ id: frontendId }]
        }
      }
    ]
  }
}

resource vmss 'Microsoft.Compute/virtualMachineScaleSets@2024-07-01' = {
  //checkov:skip=CKV_AZURE_95:Manual upgrade policy isolates the short-lived capacity and CPU exercise; no automatic OS reimage during observation.
  //checkov:skip=CKV_AZURE_97:Managed OS disk SSE remains enabled; host encryption requires supported SKU and feature prerequisites not auto-registered by this disposable B1s lab.
  name: '${prefix}-vmss'
  location: location
  tags: resourceTags
  sku: { name: vmSize, tier: 'Standard', capacity: instanceCount }
  properties: {
    orchestrationMode: 'Uniform'
    overprovision: false
    singlePlacementGroup: true
    upgradePolicy: { mode: 'Manual' }
    virtualMachineProfile: {
      osProfile: {
        computerNamePrefix: 'p05${take(uniqueString(resourceGroup().id), 8)}'
        adminUsername: 'kodekloud'
        customData: base64(cloudInit)
        linuxConfiguration: {
          disablePasswordAuthentication: true
          provisionVMAgent: true
          ssh: {
            publicKeys: [{
              path: '/home/kodekloud/.ssh/authorized_keys'
              keyData: adminPublicKey
            }]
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
          caching: 'ReadWrite'
          managedDisk: { storageAccountType: 'Standard_LRS' }
        }
      }
      securityProfile: {
        securityType: 'TrustedLaunch'
        uefiSettings: { secureBootEnabled: true, vTpmEnabled: true }
      }
      diagnosticsProfile: { bootDiagnostics: { enabled: true } }
      networkProfile: {
        networkInterfaceConfigurations: [
          {
            name: 'nic'
            properties: {
              primary: true
              enableIPForwarding: false
              ipConfigurations: [
                {
                  name: 'ipconfig'
                  properties: {
                    primary: true
                    privateIPAddressVersion: 'IPv4'
                    subnet: { id: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, subnetName) }
                    loadBalancerBackendAddressPools: [{ id: backendId }]
                  }
                }
              ]
            }
          }
        ]
      }
    }
  }
  dependsOn: [lb, vnet]
}

resource autoscale 'Microsoft.Insights/autoscalesettings@2022-10-01' = {
  name: '${prefix}-autoscale'
  location: location
  tags: resourceTags
  properties: {
    enabled: enableAutoscale
    targetResourceUri: vmss.id
    targetResourceLocation: location
    notifications: []
    profiles: [
      {
        name: 'one-to-two'
        capacity: { minimum: '1', maximum: '2', default: '1' }
        rules: [
          {
            metricTrigger: {
              metricName: 'Percentage CPU'
              metricNamespace: 'Microsoft.Compute/virtualMachineScaleSets'
              metricResourceUri: vmss.id
              operator: 'GreaterThan'
              statistic: 'Average'
              timeAggregation: 'Average'
              threshold: 60
              timeGrain: 'PT1M'
              timeWindow: 'PT5M'
              dividePerInstance: false
            }
            scaleAction: { direction: 'Increase', type: 'ChangeCount', value: '1', cooldown: 'PT5M' }
          }
          {
            metricTrigger: {
              metricName: 'Percentage CPU'
              metricNamespace: 'Microsoft.Compute/virtualMachineScaleSets'
              metricResourceUri: vmss.id
              operator: 'LessThan'
              statistic: 'Average'
              timeAggregation: 'Average'
              threshold: 20
              timeGrain: 'PT1M'
              timeWindow: 'PT5M'
              dividePerInstance: false
            }
            scaleAction: { direction: 'Decrease', type: 'ChangeCount', value: '1', cooldown: 'PT5M' }
          }
        ]
      }
    ]
  }
}

output vmssName string = vmss.name
output vmssId string = vmss.id
output loadBalancerName string = lb.name
output autoscaleName string = autoscale.name
output nsgName string = nsg.name
output webUrl string = 'http://${pip.properties.ipAddress}/'
