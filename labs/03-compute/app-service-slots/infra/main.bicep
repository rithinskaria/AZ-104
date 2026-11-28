targetScope = 'resourceGroup'

param location string = resourceGroup().location
@minLength(3)
@maxLength(24)
param namePrefix string = 'az104-p08'
param labId string = 'p08'
param tags object = {}

var prefix = toLower(namePrefix)
var resourceTags = union(tags, { 'az104-managed': 'learning-labs', 'az104-lab': labId })
var siteName = '${prefix}-${uniqueString(resourceGroup().id)}'

resource plan 'Microsoft.Web/serverfarms@2024-11-01' = {
  //checkov:skip=CKV_AZURE_225:Explicitly paid S1 slot lesson; zone redundancy needs a different tier and is not silently purchased.
  name: '${prefix}-plan'
  location: location
  tags: resourceTags
  kind: 'app'
  // Slots require Standard or above. Never create/upgrade an existing F1 plan.
  sku: { name: 'S1', tier: 'Standard', capacity: 1 }
  properties: { reserved: false, perSiteScaling: false }
}

resource app 'Microsoft.Web/sites@2024-11-01' = {
  //checkov:skip=CKV_AZURE_222:Public HTTPS is required to compare non-secret course releases and the unchanged production hostname.
  //checkov:skip=CKV_AZURE_212:One disposable S1 worker keeps this stateless slot exercise bounded; paid HA replicas are outside the lesson.
  //checkov:skip=CKV_AZURE_17:Public non-secret course pages do not require visitor client certificates; TLS and Entra-authenticated publishing remain enforced.
  //checkov:skip=CKV_AZURE_16:Visitor access is intentionally anonymous for this release comparison; deployment uses Entra and basic publishing is disabled.
  name: siteName
  location: location
  tags: resourceTags
  kind: 'app'
  // Free credential-free identity; no roles or downstream-service privileges are assigned.
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    publicNetworkAccess: 'Enabled'
    clientAffinityEnabled: false
    siteConfig: {
      alwaysOn: true
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      http20Enabled: true
      netFrameworkVersion: 'v4.0'
      managedPipelineMode: 'Integrated'
      use32BitWorkerProcess: true
      remoteDebuggingEnabled: false
      healthCheckPath: '/'
      defaultDocuments: ['default.aspx']
      appSettings: [{ name: 'LAB_SLOT', value: 'production' }]
    }
  }
}

resource stickySettings 'Microsoft.Web/sites/config@2024-11-01' = {
  //checkov:skip=CKV_AZURE_63:slotConfigNames accepts sticky-name lists, not HTTP logging configuration; logging properties are invalid on this child.
  //checkov:skip=CKV_AZURE_80:slotConfigNames is not web config; Framework 4.x is set on app and slot and web.config targets Framework 4.8.
  //checkov:skip=CKV_AZURE_65:slotConfigNames is not web config; detailed-error settings are invalid here and ASP.NET customErrors stays On.
  //checkov:skip=CKV_AZURE_222:slotConfigNames has no publicNetworkAccess property; parent app and slot intentionally expose non-secret HTTPS teaching pages.
  //checkov:skip=CKV_AZURE_88:slotConfigNames stores sticky-name lists, not Azure Files configuration; ZIP-deployed stateless course pages need no file share.
  //checkov:skip=CKV_AZURE_66:slotConfigNames is not logs config and cannot accept failed-request tracing properties; no production tracing add-on is required.
  //checkov:skip=CKV_AZURE_13:slotConfigNames cannot configure authentication; visitor access is intentionally anonymous while deployment remains Entra-authenticated.
  parent: app
  name: 'slotConfigNames'
  properties: {
    appSettingNames: ['LAB_SLOT']
    connectionStringNames: []
    azureStorageConfigNames: []
  }
}

resource staging 'Microsoft.Web/sites/slots@2024-11-01' = {
  //checkov:skip=CKV_AZURE_222:Public HTTPS staging is required for learner warmup and release comparison before swapping non-secret course pages.
  //checkov:skip=CKV_AZURE_212:Staging shares the single disposable S1 worker; extra paid HA replicas are not required for this slot exercise.
  parent: app
  name: 'staging'
  location: location
  tags: resourceTags
  kind: 'app'
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    publicNetworkAccess: 'Enabled'
    clientAffinityEnabled: false
    siteConfig: {
      alwaysOn: true
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      http20Enabled: true
      netFrameworkVersion: 'v4.0'
      managedPipelineMode: 'Integrated'
      use32BitWorkerProcess: true
      remoteDebuggingEnabled: false
      healthCheckPath: '/'
      defaultDocuments: ['default.aspx']
      appSettings: [{ name: 'LAB_SLOT', value: 'staging' }]
    }
  }
  dependsOn: [stickySettings]
}

resource productionBasicAuth 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-11-01' = [for method in ['ftp', 'scm']: {
  parent: app
  name: method
  properties: { allow: false }
}]

resource stagingBasicAuth 'Microsoft.Web/sites/slots/basicPublishingCredentialsPolicies@2024-11-01' = [for method in ['ftp', 'scm']: {
  parent: staging
  name: method
  properties: { allow: false }
}]

output appName string = app.name
output appId string = app.id
output planName string = plan.name
output slotName string = staging.name
output productionUrl string = 'https://${app.properties.defaultHostName}/'
output stagingUrl string = 'https://${staging.properties.defaultHostName}/'
