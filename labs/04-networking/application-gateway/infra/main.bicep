@description('Azure region for the course lab.')
param location string = resourceGroup().location

param adminUsername string = 'kodekloud'

@secure()
param sshPublicKey string

@minLength(7)
@maxLength(15)
@description('Your public IPv4 without a CIDR suffix; validated by deploy.ps1.')
param allowedSourceIp string

param vmSize string = 'Standard_B1s'

@description('Spread the six web VMs across zones 1, 2 and 3.')
param useZones bool = true

@description('Hide the viewer public IP in the webpages when recording.')
param hideClient bool = false

type webServerInfo = {
  name: string
  group: string
  privateIp: string
  zone: string
}

var tags = {
  purpose: 'az104-application-gateway-demo'
  course: 'AZ-104'
}
var gatewaySubnetPrefix = '10.80.0.0/24'
var webSubnetPrefix = '10.80.1.0/24'
var clientSubnetPrefix = '10.80.2.0/24'
var clientIp = '10.80.2.4'
var clientVmName = 'client-vm'
var webServers = [
  { name: 'red-01', group: 'red', ip: '10.80.1.4', zone: '1', color: '#b03a2e' }
  { name: 'red-02', group: 'red', ip: '10.80.1.5', zone: '2', color: '#e74c3c' }
  { name: 'green-01', group: 'green', ip: '10.80.1.6', zone: '3', color: '#1e8449' }
  { name: 'green-02', group: 'green', ip: '10.80.1.7', zone: '1', color: '#2ecc71' }
  { name: 'blue-01', group: 'blue', ip: '10.80.1.8', zone: '2', color: '#1f618d' }
  { name: 'blue-02', group: 'blue', ip: '10.80.1.9', zone: '3', color: '#3498db' }
]

var readinessScript = replace(replace('''
#!/bin/sh
set -eu
python3 - <<'PY'
import json
import sys
import time
import urllib.error
import urllib.request

servers = json.loads('__SERVERS_JSON__')
pending = {server['name']: server for server in servers}
errors = {}
deadline = time.monotonic() + 300
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
while pending and time.monotonic() < deadline:
    for name, server in list(pending.items()):
        address = server['ip']
        path = '/' + server['group'] + '/'
        try:
            with opener.open('http://' + address + '/healthz', timeout=3) as response:
                if response.status != 200:
                    raise RuntimeError('health probe did not return HTTP 200')
            with opener.open('http://' + address + path, timeout=3) as response:
                page = response.read().decode('utf-8')
                if 'KodeKloud' not in page or 'Application Gateway' not in page:
                    raise RuntimeError('course webpage branding is missing')
            with opener.open('http://' + address + path + 'api/whoami', timeout=3) as response:
                facts = json.load(response)
                if facts['server'] != name or facts['group'] != server['group']:
                    raise RuntimeError('unexpected backend identity or pool')
            print(name + ' ' + address + ': healthy, KodeKloud AZ-104 ' + server['group'] + ' pool ready', flush=True)
            del pending[name]
        except (urllib.error.URLError, OSError, ValueError, RuntimeError, KeyError) as error:
            errors[name] = str(error)
            print('Waiting for ' + name + ': ' + str(error), flush=True)
    if pending:
        time.sleep(5)
if pending:
    for name in pending:
        print('ERROR: ' + name + ': ' + errors[name], file=sys.stderr)
    raise SystemExit(1)
PY
''', '__SERVERS_JSON__', string(webServers)), '\r', '')

resource nsgWeb 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-appgw-web'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-SSH-My-IP'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${allowedSourceIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Allow-SSH-Client-VM'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${clientIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-SSH-Other-Sources'
        properties: {
          priority: 120
          direction: 'Inbound'
          access: 'Deny'
          protocol: 'Tcp'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Allow-Web-Gateway-Subnet'
        properties: {
          priority: 200
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: gatewaySubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRanges: [
            '80'
            '443'
          ]
        }
      }
      {
        // The designated client can check the sites before a gateway exists.
        name: 'Allow-HTTP-Diagnostic-Client'
        properties: {
          priority: 210
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${clientIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '80'
        }
      }
      {
        name: 'Deny-Web-Other-Sources'
        properties: {
          priority: 220
          direction: 'Inbound'
          access: 'Deny'
          protocol: 'Tcp'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRanges: [
            '80'
            '443'
          ]
        }
      }
    ]
  }
}

resource nsgClient 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-az104-appgw-client'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-SSH-My-IP'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '${allowedSourceIp}/32'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-SSH-Other-Sources'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Deny'
          protocol: 'Tcp'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-az104-appgw'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.80.0.0/16'
      ]
    }
    subnets: [
      {
        // Reserved for the Application Gateway you create during the demo.
        name: 'snet-appgw'
        properties: {
          addressPrefix: gatewaySubnetPrefix
        }
      }
      {
        name: 'snet-web'
        properties: {
          addressPrefix: webSubnetPrefix
          defaultOutboundAccess: false
          networkSecurityGroup: {
            id: nsgWeb.id
          }
        }
      }
      {
        name: 'snet-client'
        properties: {
          addressPrefix: clientSubnetPrefix
          defaultOutboundAccess: false
          networkSecurityGroup: {
            id: nsgClient.id
          }
        }
      }
    ]
  }
}

module web './web-vm.bicep' = [for server in webServers: {
  params: {
    name: server.name
    location: location
    subnetId: vnet.properties.subnets[1].id
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
    vmSize: vmSize
    zone: useZones ? server.zone : ''
    privateIp: server.ip
    site: {
      label: server.name
      group: server.group
      color: server.color
      hideClient: hideClient
    }
    tags: tags
  }
}]

module client './web-vm.bicep' = {
  params: {
    name: clientVmName
    location: location
    subnetId: vnet.properties.subnets[2].id
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
    vmSize: vmSize
    privateIp: clientIp
    publicIp: true
    installSite: false
    tags: tags
  }
}

resource clientVm 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: clientVmName
}

resource webCheck 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: clientVm
  name: 'verify-course-websites'
  location: location
  properties: {
    source: {
      script: readinessScript
    }
    asyncExecution: false
    timeoutInSeconds: 600
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    client
    web
  ]
}

output webServers webServerInfo[] = [for (server, i) in webServers: {
  name: web[i].outputs.name
  group: server.group
  privateIp: web[i].outputs.privateIp
  zone: useZones ? server.zone : ''
}]
output virtualNetworkName string = vnet.name
output gatewaySubnetId string = vnet.properties.subnets[0].id
output clientName string = client.outputs.name
output clientPrivateIp string = client.outputs.privateIp
output clientPublicIp string = client.outputs.publicIp
output clientSshTarget string = '${adminUsername}@${client.outputs.publicIp}'
output webReadinessCommandName string = webCheck.name
