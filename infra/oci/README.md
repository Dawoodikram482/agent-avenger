# infra/oci: the always-on VM (PW-28)

One Ampere A1 VM on Oracle's Always Free tier runs the whole Pit Wall stack from
[deploy/](../../deploy). This Terraform makes:

| What | Why |
|---|---|
| VCN, subnet, internet gateway, route table | Outbound internet for image pulls, git and Tailscale |
| Security list with **no inbound rules** | Nothing on the internet can reach the VM; you come in through Tailscale |
| `VM.Standard.A1.Flex`, 2 OCPU / 12 GB, Ubuntu 24.04 arm64, 100 GB boot volume | The free allowance on a free account |
| cloud-init | Docker, log limits, Tailscale, then clones the hub and runs `deploy/bin/install.sh` |
| Bucket `pitwall-backups`, 30-day lifecycle rule, write-only upload link | Nightly database backups with no OCI credentials on the VM |

Run it in **OCI Resource Manager** (Console > Developer Services > Resource Manager >
Stacks): upload this folder as a zip, fill in the Tailscale key, then Plan and Apply.
Resource Manager signs in as you and keeps the state, so there is no API key to create and
no state file to look after. The step-by-step runbook is in the infrastructure guide
(the PW-28 Word doc).

Nothing here costs money on an Always Free account: Oracle does not charge a free account
at all. If the VM fails with "Out of host capacity", run Apply again later (an hour, or the
next morning): Amsterdam has a single availability domain, so there is no other one to try,
and its A1 capacity comes and goes.

**Rebuild:** cloud-init runs only on the first boot, and the VM ignores newer images on
purpose, so it is never rebuilt by accident. To rebuild it on purpose: let a backup run
(or `sudo bash /opt/agent-avenger/deploy/bin/backup.sh`), then raise `vm_generation` by one,
paste a fresh Tailscale key, and Apply. Pick Terraform 1.5 or newer for the stack.
