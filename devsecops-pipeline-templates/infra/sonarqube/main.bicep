@description('Resource location')
param location string = resourceGroup().location

@description('Workload name prefix')
param workloadName string = 'sonarqube'

@description('Environment short code (dev/prd)')
param env string = 'prd'

@description('Postgres admin username')
param dbAdminUser string = 'sonaradmin'

@description('Postgres admin password (provide via Key Vault or secure parameter)')
@secure()
param dbAdminPassword string

@description('SonarQube Docker image (Developer Edition recommended for branch + PR analysis)')
param sonarImage string = 'sonarqube:developer'

@description('Virtual network id for private endpoints')
param vnetId string

@description('Subnet name for Container Apps environment')
param containerAppsSubnetName string = 'snet-aca'

@description('Subnet name for Postgres delegated subnet')
param postgresSubnetName string = 'snet-pg'

@description('Private DNS zone for Postgres')
param postgresPrivateDnsZoneId string

@description('Log Analytics workspace resource id')
param logAnalyticsWorkspaceId string

var prefix = '${workloadName}-${env}'
var dbName = 'sonarqube'

resource pgServer 'Microsoft.DBforPostgreSQL/flexibleServers@2024-08-01' = {
  name: '${prefix}-pg'
  location: location
  sku: {
    name: 'Standard_D2ds_v5'
    tier: 'GeneralPurpose'
  }
  properties: {
    version: '16'
    administratorLogin: dbAdminUser
    administratorLoginPassword: dbAdminPassword
    storage: {
      storageSizeGB: 128
      autoGrow: 'Enabled'
    }
    backup: {
      backupRetentionDays: 14
      geoRedundantBackup: 'Disabled'
    }
    highAvailability: {
      mode: 'Disabled'
    }
    network: {
      delegatedSubnetResourceId: '${vnetId}/subnets/${postgresSubnetName}'
      privateDnsZoneArmResourceId: postgresPrivateDnsZoneId
    }
  }
}

resource pgDatabase 'Microsoft.DBforPostgreSQL/flexibleServers/databases@2024-08-01' = {
  parent: pgServer
  name: dbName
  properties: {
    charset: 'UTF8'
    collation: 'en_US.utf8'
  }
}

resource laWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: last(split(logAnalyticsWorkspaceId, '/'))
  scope: resourceGroup(split(logAnalyticsWorkspaceId, '/')[2], split(logAnalyticsWorkspaceId, '/')[4])
}

resource acaEnv 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: '${prefix}-acae'
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: laWorkspace.properties.customerId
        sharedKey: laWorkspace.listKeys().primarySharedKey
      }
    }
    vnetConfiguration: {
      internal: true
      infrastructureSubnetId: '${vnetId}/subnets/${containerAppsSubnetName}'
    }
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
      {
        name: 'app'
        workloadProfileType: 'D8'
        minimumCount: 1
        maximumCount: 3
      }
    ]
  }
}

resource sonarApp 'Microsoft.App/containerApps@2024-03-01' = {
  name: '${prefix}-app'
  location: location
  properties: {
    environmentId: acaEnv.id
    workloadProfileName: 'app'
    configuration: {
      ingress: {
        external: false
        targetPort: 9000
        transport: 'auto'
      }
      secrets: [
        { name: 'db-password', value: dbAdminPassword }
        { name: 'sonar-jdbc-url', value: 'jdbc:postgresql://${pgServer.properties.fullyQualifiedDomainName}:5432/${dbName}?sslmode=require' }
      ]
    }
    template: {
      containers: [
        {
          name: 'sonarqube'
          image: sonarImage
          resources: {
            cpu: 2
            memory: '4Gi'
          }
          env: [
            { name: 'SONAR_JDBC_URL', secretRef: 'sonar-jdbc-url' }
            { name: 'SONAR_JDBC_USERNAME', value: dbAdminUser }
            { name: 'SONAR_JDBC_PASSWORD', secretRef: 'db-password' }
            { name: 'SONAR_WEB_JAVAADDITIONALOPTS', value: '-server -Xms1g -Xmx2g' }
            { name: 'SONAR_CE_JAVAADDITIONALOPTS', value: '-server -Xms1g -Xmx2g' }
            { name: 'SONAR_SEARCH_JAVAADDITIONALOPTS', value: '-Xms512m -Xmx1g' }
          ]
          probes: [
            {
              type: 'Readiness'
              httpGet: { path: '/api/system/status', port: 9000 }
              initialDelaySeconds: 60
              periodSeconds: 15
            }
            {
              type: 'Liveness'
              httpGet: { path: '/api/system/health', port: 9000 }
              initialDelaySeconds: 120
              periodSeconds: 30
            }
          ]
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

output sonarFqdn string = sonarApp.properties.configuration.ingress.fqdn
output sonarInternalUrl string = 'https://${sonarApp.properties.configuration.ingress.fqdn}'
output postgresFqdn string = pgServer.properties.fullyQualifiedDomainName
