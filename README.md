# AWS to Azure Rehost with Azure Migrate

Rehost ("lift and shift") of a Windows Server EC2 instance from AWS to Azure using Azure Migrate. The AWS source and the Azure staging environment are built with Terraform so the lab can be created and destroyed repeatably.

> **Scope:** personal AWS and Azure subscriptions, a test server with no real data, everything deleted afterward. This is a migration exercise, not a production migration.

<!-- TODO: Loom walkthrough badge -->

![Architecture](architecture.png)

## What this demonstrates

- Building a migration source (AWS) and Azure staging area as code with Terraform
- Discovering and assessing a server with an Azure Migrate appliance
- Agent-based replication of an AWS Windows server into Azure
- Diagnosing failures from deployment operation details and appliance logs, not the portal's generic message
- Test migration, cutover, verification and full teardown, including items the portal creates outside Terraform

## Phases

| Phase | What happened |
|---|---|
| Build | Terraform created the AWS source server and the Azure resource groups, networking and staging resources |
| Discover | A discovery appliance signed in to the source over WinRM and reported its inventory to the Azure Migrate project |
| Assess | Rated Ready; recommended Standard_D2ls_v5 at about $148.97/month including the Windows license (performance coverage was 0%, so sizing was conservative) |
| Replicate | A replication appliance pushed the Mobility agent to the source and began continuous replication; status reached **Protected** |
| Test migration | Booted an isolated copy in `vnet-migrate-jaden`, signed in over RDP, confirmed the hostname matched the source, then cleaned the test VM up |
| Cutover | Ran Migrate on the replicated server; status changed to **Failover completed** and `vm-migrated-jaden` appeared in `rg-migrate-target-jaden` |
| Verify | Attached a public IP and a network security group, signed in over RDP, confirmed hostname `EC2AMAZ-USFV5SN` and Windows Server 2022 Datacenter (build 20348) |
| Teardown | Stopped replication, terminated the AWS replication appliance, ran `terraform destroy` on both sides, removed what Azure Migrate left behind |

## Evidence

**Replication health "Critical" investigation**

| | |
|---|---|
| ![](screenshots/01-replication-error-details.png) Error details: 161011 and 323500 | ![](screenshots/04-protected-but-critical.png) Status Protected, health Critical |
| ![](screenshots/05-tooltip-appliance-cannot-reach-asr.png) Portal tooltip | ![](screenshots/08-appliance-reaches-storage-443.png) `Test-NetConnection` to the storage account: True |

More: [02 subscription active](screenshots/02-subscription-active.png) · [03 both EC2 instances running](screenshots/03-aws-source-and-appliance-running.png) · [06 Mobility services on source](screenshots/06-source-mobility-services-running.png) · [07 appliance services](screenshots/07-appliance-services-running.png) · [09 before test migration](screenshots/09-before-test-migration.png)

**Test migration**

[10 select network](screenshots/10-test-migration-select-vnet.png) · [11 running](screenshots/11-test-migration-running.png) · [12 succeeded](screenshots/12-test-migration-succeeded.png) · [13 test VM resources](screenshots/13-test-vm-resources.png) · [14 public IP attached](screenshots/14-test-vm-public-ip.png) · [15 NSG rules](screenshots/15-target-nsg-rules.png) · [16 RDP hostname](screenshots/16-test-vm-rdp-hostname.png) · [17 cleanup](screenshots/17-cleanup-test-migration.png) · [18 after cleanup](screenshots/18-after-cleanup-protected.png)

**Cutover and verification**

![Failover completed](screenshots/21-failover-completed.png)
![Final VM verified over RDP](screenshots/24-final-vm-rdp-hostname-os.png)

[19 migrate options](screenshots/19-cutover-migrate-options.png) · [20 started](screenshots/20-cutover-started.png) · [22 final VM in target group](screenshots/22-target-rg-final-vm.png) · [23 public IP](screenshots/23-final-vm-public-ip.png)

**Teardown**

[25 AWS destroy complete (14 destroyed)](screenshots/25-aws-destroy-complete.png) · [26 final Azure `terraform destroy`: 0 left, because the resources were already gone](screenshots/26-azure-destroy-complete.png)

On the Azure side the first `terraform destroy` removed 17 of 18 resources, then failed on the source resource group because Azure Migrate's own resources (key vault, vault, sites, storage) were still inside. After removing the Migrate delete lock and running `az group delete`, `az group list` showed no `rg-migrate-*` groups, and a final `terraform destroy` reported nothing left.


## Where the real error was hidden

Three times the screen gave a generic message and the real cause was somewhere else.

| Problem | What the screen said | Where the real cause was |
|---|---|---|
| Appliance sign-in | "You don't have access to this", even with an Owner account | Entra ID > Monitoring & health > Sign-in logs, Failure row (Microsoft Azure PowerShell, device code flow): error 530035, "Access has been blocked by security defaults" |
| Appliance registration | "Internal server error" | The appliance log: a stray "." after the project key |
| Replication (322008) | "Failed to complete the operation" | Resource group > Deployments > Operation details: the source's Windows Firewall was blocking File and Printer Sharing and WMI |

## Troubleshooting log (issue, cause, fix)

| # | Issue | Cause | Fix |
|---|---|---|---|
| 1 | Replication health **Critical** (161011, 323500) | 161011: no test migration yet. 323500: delta replication stalled after the initial copy (status was already Protected) | Checked the subscription, both EC2 instances, firewall rules, services and connectivity (`Test-NetConnection` True). The test migration confirmed the replica was good; cutover then cleared the health state |
| 2 | Tooltip: Configuration/Process Server unable to reach Azure Site Recovery | Appliance services needed a restart | Restarted the RCM Proxy Agent and On-Premise to Azure Replication agent; this alone did not clear the warning |
| 3 | Could not RDP to the Azure appliance from a new location | NSG allowed RDP only from my previous IP | Updated `my_ip`; `terraform plan` first, then `apply -target` on the one NSG (the plan caught my IP pasted into the wrong variable) |
| 4 | Could not RDP to the AWS appliance from a new location | Hand-built security group had the old IP | Added an RDP rule for my current IP |
| 5 | Test VM and migrated VM unreachable | No public IP and no NSG on the NIC | Attached a Standard public IP and `nsg-migrate-target-jaden` |
| 6 | Standard CLI command fails | Command assumes `ipconfig1`; Azure Migrate names it `nic-vm-migrated-jaden-00-ipConfig` | Used the real config name |
| 7 | AWS `terraform destroy` would fail | Hand-built appliance and its security group sat inside Terraform's subnet/VPC | Terminated the appliance and deleted its security group first |
| 8 | Azure destroy order | Migrated VM's NIC sat in Terraform's subnet | Deleted `rg-migrate-target-jaden` before `terraform destroy` |
| 9 | "Resource group still contains resources" | Azure Migrate created its own resources (key vault, vault, sites, storage) | `az group delete` |
| 10 | `ScopeLocked` on delete | Azure Migrate put a delete lock on its storage account | `az lock delete`, then `az group delete` |

## Honest notes: where reality differed from the lab guide

**Terraform and setup**
- The AWS side deployed 14 resources; the guide said 10.
- Appliance names are limited to 3 to 14 characters and Windows computer names to 15, so the guide's names failed.
- The Recovery Services vault soft-delete setting could not be disabled that way. I removed the line and left soft delete on, which is more secure. A partial failure needed `terraform import`.
- The guide's 80 GB disk is smaller than the 127 GB Windows image, so I removed the disk size.
- Several VM sizes were capacity-blocked or had zero quota in East US, so I used `Standard_D4s_v4`.
- On the source security group, HTTPS 443 is open to the world (as in the guide) and the root disk is unencrypted. I would restrict and encrypt both outside a lab. The WinRM rule and the appliance's security group were added by hand, so they are not in the Terraform.
- RDP to the appliances is limited to my IP instead of open to the world. The target NSG's RDP rule was open to Any for the short test window (visible in screenshot 15); I would never leave that in a real environment.

**Azure portal**
- Azure Migrate now appears as "Azure Catalyst" and the menus differ from the guide. The project is created manually because the Terraform provider has no resource for it.
- The project stores data in West US 2 while the target VM stays in East US.

**Appliance registration**
- A stray character after the project key made the connectivity check fail with a misleading "internal server error". Only the appliance log showed the real cause.
-Entra Security defaults blocked the sign-in (error 530035). The appliance only showed a generic "You don't have access to this" error, so I checked the Entra sign-in logs to find the real cause and temporarily turned off Security defaults for the lab.
- I created a lab-only user with Owner on the subscription. That is far broader than needed.

**Discovery and assessment**
- The guide does not open WinRM (5985/5986) on the AWS security group. I added it, limited to the appliance's IP.
- Performance coverage was 0% right after discovery, so sizing was conservative. A real project waits days for usage data.

**Replication appliance**
- The guide's VM size is under-spec, and Azure D8s_v4 failed the 8-core check because the installer counts physical cores. A 600 GB data disk was also too small, so I used 700 GB.
- Azure quota increases were auto-denied, so I built the appliance in AWS (c5.4xlarge, Windows Server 2022) in the same subnet as the source. The Azure-side appliance VM that Terraform provisioned was never used.
- The discovery appliance VM block is commented out in `azure-side/main.tf`: the VM was deleted after discovery to free quota, and the project kept its results.
- Windows Server 2025 is not supported for the appliance; it must be 2022.
- The guide does not mention firewall rules between the appliance and the source. Both directions needed to be open on private IPs.
- **First replication attempt failed with error 322008** (Mobility service install failed). The portal only said "Failed to complete the operation"; the real code was in Resource group > Deployments > Operation details. Cause: the source's Windows Firewall blocked File and Printer Sharing and WMI. Fix: enabled those rules and set `LocalAccountTokenFilterPolicy=1` on the source, then retried successfully. Tighten these again in any real use.

**Test migration, cutover and verification**
- The test VM came up with no public IP and no firewall attached, so I added both before RDP worked.
- The guide's command to attach a public IP uses `ipconfig1`; the real name was `nic-vm-migrated-jaden-00-ipConfig`.
- The guide's migrated-VM commands use another person's resource names; I used my own.

**Teardown**
- The guide's destroy order did not work as written; the appliance and migrated VM had to be removed before the networks they sat in.
- The AWS replication appliance and its security group were created by hand, so I terminated and deleted them manually.
- Azure Migrate left its own resources and a delete lock that Terraform could not remove. I removed the lock and deleted the resource group with the Azure CLI.

## Commands

```bash
# Attach the NSG to the migrated VM's NIC
az network nic update --resource-group rg-migrate-target-jaden \
  --name nic-vm-migrated-jaden-00 --network-security-group nsg-migrate-target-jaden

# Create a public IP and attach it (config name is "<nic-name>-ipConfig")
az network public-ip create --resource-group rg-migrate-target-jaden --name pip-migrated-vm --sku Standard
az network nic ip-config update --resource-group rg-migrate-target-jaden \
  --nic-name nic-vm-migrated-jaden-00 --name nic-vm-migrated-jaden-00-ipConfig \
  --public-ip-address pip-migrated-vm
```

```powershell
# On the replication appliance: confirm it can reach the cache storage account
Test-NetConnection stmigratejaden.blob.core.windows.net -Port 443
```

```cmd
:: On the migrated VM: confirm it is the same server
hostname
systeminfo | findstr /B /C:"OS Name" /C:"OS Version"
```

## Teardown order that worked

```bash
# 1. Stop replication in the portal
# 2. Terminate the manual AWS appliance and delete its security group
cd aws-side   && terraform destroy
az group delete --name rg-migrate-target-jaden --yes
cd azure-side && terraform destroy
az lock delete --ids $(az lock list --resource-group rg-migrate-source-jaden --query "[].id" -o tsv)
az group delete --name rg-migrate-source-jaden --yes
az group list -o table     # confirm no rg-migrate-* remains
```

## Security practices

- No access keys, passwords or project keys are committed. `terraform.tfvars` and state files are excluded by `.gitignore`; `each side's `terraform.tfvars.example` shows the shape.
- Screenshots are cropped and redacted: emails, subscription ID, AWS account number and public IPs removed.
- Appliance RDP is limited to a single source IP.
- Everything was destroyed at the end of the lab.
- After teardown I re-enabled Entra Security defaults, deleted the temporary Owner user and app registrations, deleted the AWS access keys and removed `IAMFullAccess`, and changed the lab passwords. Nothing from this lab is still running.

## Cost

Roughly **$59** for the whole lab, from the November billing pages (estimates; AWS's bill was still pending):

| Cloud | Cost | Notes |
|---|---|---|
| AWS | about $50 | Almost all EC2: the c5.4xlarge replication appliance, the t3.medium source server and the 700 GiB cache disk |
| Azure | about $8.56 | The two migration resource groups: source $8.20, target $0.36 |

The AWS figure is the whole account for November, which was nearly idle before this lab. Costs stopped after teardown.

## Repository layout

```
aws-side/                Terraform for the AWS source server and networking (+ terraform.tfvars.example)
azure-side/              Terraform for the Azure resource groups, networking and staging (+ terraform.tfvars.example)
screenshots/             Numbered, redacted evidence
architecture.png / .svg  Diagram of what was built
.gitignore
```
