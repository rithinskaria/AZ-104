#!/usr/bin/env python3
"""Import the supported local course assets once; never change the source."""
import argparse
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCES = {
    'n01': ('100-Configure Network Security Groups/NSG', '## Demo', 'rg-az104-nsg-demo', 'One Ubuntu nginx VM, initially without an NSG.', ['100'], 'low', False),
    'n02': ('100-Configure Network Security Groups/ASG', '## Demo', 'rg-az104-asg-demo', 'Three Ubuntu nginx VMs with a default-rule subnet NSG; learners create ASGs.', ['100'], 'moderate', True),
    'n03': ('110-Host your domain on Azure DNS/Private DNS', '## Private DNS demo', 'rg-az104-private-dns-demo', 'One Ubuntu VM and VNet; learners create and link the Private DNS zone.', ['110'], 'low', False),
    'n04': ('120-Configure VNet Peering/Peering', '## Demonstrate peering', 'rg-az104-peering-demo', 'Two Ubuntu VMs in separate nonoverlapping VNets; no peering initially.', ['120'], 'low', False),
    'n05': ('130-Manage and control traffic flow with routes/UDR', '## Why both Azure', 'rg-az104-udr-demo', 'Two Ubuntu VMs; VM1 has forwarding/NAT/tcpdump, while learners create the UDR.', ['130'], 'low', False),
    'n06': ('130-Manage and control traffic flow with routes/SE-PE', '## 1. Baseline', 'rg-az104-endpoints-demo', 'One managed-identity VM, private Blob container and one CC0 image; endpoints remain learner tasks.', ['130', '190'], 'low', False),
    'n07': ('140-Introduction to Azure Load Balancer/ALB', '## Demo 1', 'rg-az104-lb-demo', 'Three private coloured web VMs and one public client; learners create the Load Balancer.', ['140'], 'moderate', True),
    'n08': ('150-Introduction to Azure Application Gateway/AppGW', '## Demo 1', 'rg-az104-appgw-demo', 'Six private web VMs in three pools, one public client and an empty gateway subnet.', ['150'], 'moderate', True),
    'm01': ('270-Protect your virtual machines by using Azure Backup', '## The recoverable workload', 'rg-az104-recovery-demo', 'One Ubuntu nginx learner portal with an ASR-compatible trial-booted kernel; learners configure protection.', ['260', '270'], 'low', False),
    'm02': ('280-Azure Monitor', '## Monitor demo', 'rg-az104-monitor-demo', 'Lowest-cost B1ls Ubuntu Minimal VM plus a Windows Free F1 App Service.', ['280'], 'low', False),
}


def header(lab, description, cost, paid):
    acknowledgment = ' --allow-paid' if paid else ''
    ps_ack = ' -AllowPaid' if paid else ''
    return f'''# {lab['title']}

KodeKloud AZ-104 follow-along lab `{lab['id']}`.

**Scenario:** {description}

**Cost:** {cost}; VMs, disks, public IPs, Storage and gateways are billed while
present. Only an explicitly Free SKU is free. Read [cost and cleanup guidance](../../../docs/costs-and-cleanup.md).
**Validation:** see the [validation matrix](../../../docs/validation.md); local
builds/what-if are not a claim of live scenario testing.

## Before you start

Read [getting started](../../../docs/getting-started.md). Choose a dedicated,
unique resource group. Keep the same terminal open: learner commands use `$rg`.
The common scripts refuse to reuse/delete a group without matching ownership tags.
Resource names and private IPs inside this group are intentional lab topology,
not addresses from someone else's deployment.

### Linux/macOS — Bash

```bash
rg='rg-az104-{lab['id']}-youralias'
./deploy.sh --resource-group "$rg"{acknowledgment}
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-{lab['id']}-youralias'
./deploy.ps1 -ResourceGroup $rg{ps_ack}
./verify.ps1 -ResourceGroup $rg
```

Replace `youralias` with your own identifier. For another region, add
`--location REGION` / `-Location REGION`. To preview without creating even the
resource group, add `--what-if` / `-WhatIf`. Additional declared Bicep parameters
can be supplied with `--parameters FILE` / `-ParametersFile FILE`; see
[parameter files](../../../docs/getting-started.md#extra-parameters).

## Your connection details

Setup prints actual resource names, private/public IPs, URLs and SSH commands.
Use those values, never a recorded public IP. Run `verify.sh` / `verify.ps1`
with your resource group to retrieve the deployment outputs again.

Where `<VM_PUBLIC_IP>`, `<CLIENT_PUBLIC_IP>`, `<VM1_PUBLIC_IP>`,
`<VM2_PUBLIC_IP>` or `<STORAGE_ACCOUNT_NAME>` appears, replace it with **your**
printed value before running the command. SSH keys are stored in
`~/.ssh/az104-{lab['id']}`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True)
    options = parser.parse_args()
    catalog = {lab['id']: lab for lab in json.loads((ROOT / 'catalog.json').read_text())['labs']}
    for identifier, (relative, heading, old_group, description, curriculum, cost, paid) in SOURCES.items():
        lab = catalog[identifier]
        source = options.source / relative
        destination = ROOT / lab['path']
        infra = destination / 'infra'
        if (infra / 'main.bicep').exists():
            raise SystemExit(f'Refusing to overwrite an imported lab: {destination}')
        infra.mkdir(parents=True)
        for path in source.iterdir():
            if path.is_file() and path.name not in ('README.md', 'deploy.ps1', 'main.bicepparam', 'test_deploy.ps1'):
                shutil.copyfile(path, infra / path.name)
        if identifier in ('n01', 'n02'):
            template = (infra / 'main.bicep').read_text()
            template, count = re.subn(r"@secure\(\)\n(?:@[^\n]+\n)*param adminPassword string",
                "@secure()\n@description('SSH public key; password authentication is disabled.')\nparam adminPublicKey string", template)
            if count != 1:
                raise SystemExit('Password parameter transformation did not match exactly once.')
            template, count = re.subn(r'^[ \t]*adminPassword: adminPassword\n', '', template, flags=re.M)
            if count != 1:
                raise SystemExit('Password property transformation did not match exactly once.')
            template = template.replace('disablePasswordAuthentication: false',
                "disablePasswordAuthentication: true\n        ssh: {\n          publicKeys: [{\n            path: '/home/kodekloud/.ssh/authorized_keys'\n            keyData: adminPublicKey\n          }]\n        }")
            (infra / 'main.bicep').write_text(template)
        metadata = {
            'id': identifier, 'title': lab['title'], 'domain': lab['path'].split('/')[1],
            'proposalId': None, 'curriculum': curriculum, 'cost': cost,
            'requiresSsh': True, 'requiresRoleAssignment': identifier == 'n06',
            'paid': paid, 'description': description, 'mode': 'bicep'
        }
        (destination / 'lab.json').write_text(json.dumps(metadata, indent=2) + '\n')
        original = (source / 'README.md').read_text()
        start = original.index(heading)
        body = original[start:].replace(old_group, '"$rg"')
        for key in ('az104-udr', 'az104-endpoints', 'az104-lb', 'az104-appgw', 'az104-recovery'):
            body = body.replace('~/.ssh/' + key, '~/.ssh/az104-' + identifier)
        body = re.sub(r'```(?:powershell|sh)?\naz group delete[^`]+```',
            'Use the guarded cleanup commands at the end of this guide.', body)
        if identifier in ('n07', 'n08'):
            body = body.replace('python3 -B -m unittest -v test_app.py',
                                "python3 -B -m unittest discover -s infra -p 'test_app.py' -v")
        if identifier == 'n08':
            body = re.sub(r'## Optional HTTPS listener.*?(?=## Validation, troubleshooting)', '',
                          body, flags=re.S)
            body = re.sub(r'- Expired or forgotten-password demo certificate:.*?(?=- Changing)', '',
                          body, flags=re.S)
        if identifier == 'm01':
            body = re.sub(r'### Repair an already-recorded lab.*?(?=### Demonstrate recovery)',
                '''### Kernel compatibility

The setup hook stages the selected signed Ubuntu kernel, performs one trial
reboot if needed, and only persists the selection after verifying the running
version. No VM recreation, backup removal or ASR job reset occurs automatically.
Keep the exact kernel and deployed Mobility Service version compatible; see
[ASR troubleshooting](../../../docs/troubleshooting.md#asr-kernel-compatibility).
Use the portal to retry an existing failed enable job after resolving its cause.
Do not run infrastructure deployment again just to recover a missing file.

''', body, flags=re.S)
            body = body.replace('pwsh -NoProfile -File ./test_deploy.ps1',
                                'python3 -B -m unittest discover -s ../../../tests -v')
        if identifier == 'n05':
            marker = 'Equivalent commands on your computer, in **PowerShell**:'
            bash_routes = '''Equivalent commands on your computer, in **Bash**:

```bash
my_ip=$(curl --fail --silent --show-error https://api4.ipify.org)
location=$(az group show --name "$rg" --query location --output tsv)
az network route-table create --resource-group "$rg" --name rt-az104-udr --location "$location" --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name keep-ssh-direct --address-prefix "$my_ip/32" --next-hop-type Internet --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name internet-via-vm1 --address-prefix 0.0.0.0/0 --next-hop-type VirtualAppliance --next-hop-ip-address 10.50.1.4 --output none
az network vnet subnet update --resource-group "$rg" --vnet-name vnet-az104-udr --name snet-a-client --route-table rt-az104-udr --output none
```

'''
            body = body.replace(marker, bash_routes + marker)
        footer = f'''

## Guarded cleanup

Review the group name and any protection/retention steps above first. These
commands only delete a group carrying this lab's matching ownership tags.

```bash
./cleanup.sh --resource-group "$rg" --yes
```

```powershell
./cleanup.ps1 -ResourceGroup $rg -Yes
```

For a deletion preview, add `--what-if` / `-WhatIf`; it never deletes resources.
Local keys remain. Never remove retention safeguards or another student's group
just to make cleanup succeed.
'''
        (destination / 'README.md').write_text(header(lab, description, cost, paid) + body + footer)
    print('Imported ten VM/network/recovery lab areas; original source files are unchanged.')


if __name__ == '__main__':
    main()
