@description('Location for all resources')
param location string = resourceGroup().location

@description('App name prefix')
param appName string = 'wh40k'

@description('Environment (dev/prod)')
param env string = 'prod'

var backendAppName = '${appName}-api-${env}'
var frontendAppName = '${appName}-web-${env}'
var kvName = '${appName}-kv-${env}'
var cosmosName = '${appName}-cosmos-${env}'

// ─── Key Vault ───────────────────────────────────────────────────────────────
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: kvName
  location: location
  properties: {
    sku: { family: 'A', name: 'standard' }
    tenantId: subscription().tenantId
    accessPolicies: []
    enableRbacAuthorization: true
  }
}

// ─── Cosmos DB (MongoDB API) ──────────────────────────────────────────────────
resource cosmos 'Microsoft.DocumentDB/databaseAccounts@2024-02-15-preview' = {
  name: cosmosName
  location: location
  kind: 'MongoDB'
  properties: {
    databaseAccountOfferType: 'Standard'
    apiProperties: { serverVersion: '7.0' }
    locations: [{ locationName: location, failoverPriority: 0 }]
    capabilities: [{ name: 'EnableMongo' }]
    consistencyPolicy: { defaultConsistencyLevel: 'Session' }
  }
}

resource cosmosDb 'Microsoft.DocumentDB/databaseAccounts/mongodbDatabases@2024-02-15-preview' = {
  parent: cosmos
  name: 'wh40k'
  properties: {
    resource: { id: 'wh40k' }
  }
}

// ─── App Service Plan ─────────────────────────────────────────────────────────
resource plan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: '${appName}-plan-${env}'
  location: location
  sku: { name: 'B1', tier: 'Basic' }
  properties: { reserved: true }
  kind: 'linux'
}

// ─── Backend App Service ──────────────────────────────────────────────────────
resource backendApp 'Microsoft.Web/sites@2023-01-01' = {
  name: backendAppName
  location: location
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: 'NODE|20-lts'
      alwaysOn: true
      appSettings: [
        { name: 'NODE_ENV', value: 'production' }
        { name: 'PORT', value: '8080' }
        { name: 'MONGODB_URI', value: '@Microsoft.KeyVault(SecretUri=${kv.properties.vaultUri}secrets/mongodb-uri/)' }
        { name: 'JWT_SECRET', value: '@Microsoft.KeyVault(SecretUri=${kv.properties.vaultUri}secrets/jwt-secret/)' }
        { name: 'JWT_REFRESH_SECRET', value: '@Microsoft.KeyVault(SecretUri=${kv.properties.vaultUri}secrets/jwt-refresh-secret/)' }
        { name: 'ALLOWED_ORIGINS', value: 'https://${frontendAppName}.azurestaticapps.net' }
      ]
    }
  }
}

// ─── Static Web App (Frontend) ────────────────────────────────────────────────
resource staticWebApp 'Microsoft.Web/staticSites@2023-01-01' = {
  name: frontendAppName
  location: location
  sku: { name: 'Free', tier: 'Free' }
  properties: {}
}

// ─── Outputs ─────────────────────────────────────────────────────────────────
output backendUrl string = 'https://${backendApp.properties.defaultHostName}'
output frontendUrl string = 'https://${staticWebApp.properties.defaultHostname}'
output cosmosConnectionStringSecretName string = 'mongodb-uri'
