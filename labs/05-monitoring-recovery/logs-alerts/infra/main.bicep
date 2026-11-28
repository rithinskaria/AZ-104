targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(3)
@maxLength(24)
param namePrefix string = 'az104-p09'
param labId string = 'p09'
param tags object = {}
@secure()
param adminPublicKey string
@description('One canonical public IPv4 WITHOUT CIDR; common engine validates.')
param allowedSshIp string
@description('B1ms provides 2 GiB RAM for AMA. Do not downsize below the agent prerequisites.')
param vmSize string = 'Standard_B1ms'
@description('The learner enables the CPU rule after checking log collection. No workload is started by deployment.')
param enableCpuAlert bool = false

var prefix = toLower(namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var subnetName = 'monitored'
var guestName = '${prefix}-vm'
var egressRules = [for (service, i) in ['AzureMonitor', 'AzureResourceManager', 'AzureActiveDirectory', 'Storage']: {
  name: 'HttpsTo${service}'
  properties: {
    priority: 100 + i * 10
    direction: 'Outbound'
    access: 'Allow'
    protocol: 'Tcp'
    sourceAddressPrefix: '*'
    sourcePortRange: '*'
    destinationAddressPrefix: service
    destinationPortRange: '443'
  }
}]

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: '${prefix}-nsg'
  location: location
  tags: resourceTags
  properties: {
    securityRules: concat([
      {
        name: 'SshFromLearnerOnly'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${allowedSshIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.99.0.0/24'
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
    ], egressRules, [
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
    ])
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: '${prefix}-vnet'
  location: location
  tags: resourceTags
  properties: {
    addressSpace: { addressPrefixes: ['10.99.0.0/16'] }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.99.0.0/24'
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
    name: guestName
    location: location
    subnetId: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, subnetName)
    adminPublicKey: adminPublicKey
    vmSize: vmSize
    publicIp: true // Explicit outbound method for AMA; never default outbound access.
    managedIdentity: true
    tags: resourceTags
  }
  dependsOn: [vnet]
}

resource guest 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: guestName
}

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: '${prefix}-logs-${uniqueString(resourceGroup().id)}'
  location: location
  tags: resourceTags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: 30
    // A best-effort collection cap, NOT a guaranteed spending limit.
    workspaceCapping: { dailyQuotaGb: json('0.1') }
    features: {
      disableLocalAuth: true
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

resource dcr 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: '${prefix}-syslog'
  location: location
  kind: 'Linux'
  tags: resourceTags
  properties: {
    description: 'Only local0 warning and above. AMA Heartbeat is automatic with the workspace destination; no invented Heartbeat data source.'
    dataSources: {
      syslog: [
        {
          name: 'course-local0'
          streams: ['Microsoft-Syslog']
          facilityNames: ['local0']
          logLevels: ['Warning', 'Error', 'Critical', 'Alert', 'Emergency']
        }
      ]
    }
    destinations: {
      logAnalytics: [{ name: 'courseWorkspace', workspaceResourceId: workspace.id }]
    }
    dataFlows: [{
      streams: ['Microsoft-Syslog']
      destinations: ['courseWorkspace']
    }]
  }
}

resource association 'Microsoft.Insights/dataCollectionRuleAssociations@2023-03-11' = {
  name: '${labId}-syslog'
  scope: guest
  properties: {
    description: 'Associate only this lab VM with the narrow Syslog rule.'
    dataCollectionRuleId: dcr.id
  }
  dependsOn: [vm]
}

resource ama 'Microsoft.Compute/virtualMachines/extensions@2024-07-01' = {
  parent: guest
  name: 'AzureMonitorLinuxAgent'
  location: location
  tags: resourceTags
  properties: {
    publisher: 'Microsoft.Azure.Monitor'
    type: 'AzureMonitorLinuxAgent'
    typeHandlerVersion: '1.0'
    autoUpgradeMinorVersion: true
    enableAutomaticUpgrade: true
    // System-assigned identity is selected automatically; no workspace keys.
    settings: {}
  }
  dependsOn: [vm]
}

resource actionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: '${prefix}-actions'
  location: 'global'
  tags: resourceTags
  properties: {
    enabled: true
    groupShortName: 'AZ104P09'
    // Intentionally zero recipients, including zero implicit subscription-role recipients.
    emailReceivers: []
    smsReceivers: []
    voiceReceivers: []
    webhookReceivers: []
    armRoleReceivers: []
    azureAppPushReceivers: []
    automationRunbookReceivers: []
    azureFunctionReceivers: []
    logicAppReceivers: []
    eventHubReceivers: []
    itsmReceivers: []
  }
}

resource cpuAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: '${prefix}-cpu'
  location: 'global'
  tags: resourceTags
  properties: {
    description: 'Learner-controlled platform Percentage CPU > 70 for a five-minute average.'
    enabled: enableCpuAlert
    severity: 3
    scopes: [guest.id]
    evaluationFrequency: 'PT1M'
    windowSize: 'PT5M'
    autoMitigate: true
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [{
        name: 'HighCpu'
        criterionType: 'StaticThresholdCriterion'
        metricName: 'Percentage CPU'
        metricNamespace: 'Microsoft.Compute/virtualMachines'
        operator: 'GreaterThan'
        threshold: 70
        timeAggregation: 'Average'
        skipMetricValidation: false
      }]
    }
    actions: [{ actionGroupId: actionGroup.id }]
  }
  dependsOn: [vm]
}

output vmName string = vm.outputs.vmName
output vmId string = vm.outputs.vmId
output sshTarget string = vm.outputs.sshTarget
output workspaceName string = workspace.name
output workspaceId string = workspace.id
output workspaceCustomerId string = workspace.properties.customerId
output dcrName string = dcr.name
output dcrId string = dcr.id
output actionGroupName string = actionGroup.name
output actionGroupId string = actionGroup.id
output cpuAlertName string = cpuAlert.name
output nsgName string = nsg.name
