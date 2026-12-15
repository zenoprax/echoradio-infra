# EchoRadio infrastructure

EchoRadio is an open-source project by [Simon Thorpe](https://github.com/securitypedant/echoradio) that records internet radio and replays it shifted into the listener's timezone.
This repository deploys [my fork](https://github.com/zenoprax/echoradio) onto Oracle Cloud using only "Always Free" resources (currently: two x64 hosts and one ARM64 host). The demand for these free resources is consistently high and the existing resources took several months to acquire with an automated script. I have found a workaround to this problem by using some new OCI features that allow me to refresh the VM image without recreating the instance. Oracle Cloud does not currently offer an Ubuntu 26 image so I rely on a external repo to get a newer version of Podman.

## Topology

Three instances share a VCN and a public subnet.
`atlas` runs on ARM64; `castor` and `pollux` run on AMD64.
Terraform manages the instances and Ansible configures the operating system and runs the EchoRadio role.
The role lives in its own repository (`ansible-role-echoradio`) with independent E2E testing (Molecule using QEMU) and Podman images built and pushed to GitHub's Container Repository.

Each host pulls the multi-arch image from GHCR and serves listeners on port 8080.
I am currently assessing the utility of the free Layer 7 Load Balancer which is restricted to 10 Mbps though I suspect I will need to switch to a Layer 4 LB and utilize a HAProxy cluster instead.

```mermaid
flowchart LR
  subgraph OCI["OCI tenancy"]
    subgraph VCN["VCN 10.0.0.0/16"]
      A["atlas (arm64)"]
      C["castor (amd64)"]
      P["pollux (amd64)"]
    end
  end
  TF["Terraform"] --> OCI
  AN["Ansible"] --> A
  AN --> C
  AN --> P
  IMG["EchoRadio image (GHCR)"] --> A
  IMG --> C
  IMG --> P
  L["Listeners on :8080"] --> A
  L --> C
  L --> P
```

## The Role

Be warned: this first version of role is very opinionated and makes some sweeping decisions about UIDs and data storage.
This is in part because of the rootless nature of the deployment where no "system defaults" exist.
I also manually control the version of Podman (5.X) because of features like `.build` Quadlets and per-user Quadlets that wouldn't be available on Ubuntu 24 otherwise.

1. Installs a rootless Podman host and a per-user Quadlet unit.
2. Creates a dedicated `svc-echoradio` account that starts at boot, and binds `appdata` into the container as `/app/data`.
3. Reconciles a declarative station+timezone configuration based on a catalog of stations and timezones with the remote server's current configuration.

## Repository Layout

```text
echoradio-infra/
├── ansible/
│   ├── inventory/       hosts, catalogue, host selections, generated addresses
│   ├── playbooks/       bootstrap, site, echoradio
│   ├── requirements.yml standalone EchoRadio role
│   └── roles/common/    baseline host configuration
├── terraform/           instances and outputs
└── mise.toml            tools, lint, deploy, and test tasks
```

The `echoradio` role is installed into the ignored `ansible/roles/echoradio/` directory by `mise run ansible:requirements`.

## Deploy

There is no "quick start". This role is highly reliant on a pre-defined list of hosts. The Terraform configuration completely omits my `network.tf` but it is similar to the default VCN but with a more restricted firewall. My own hosts require special bootstrapping to bring them in line with a common Ansible configuration.

Commands I would run on with blank VMs assuming all variables were configured:

```sh
mise install
mise run ansible:requirements

mise run tf:plan
mise run tf:apply
mise run ansible:inventory
mise run all
```

The Terraform root needs `terraform/backend.hcl`, `terraform/terraform.tfvars`, and the local `network.tf`, and the playbooks need the age key that decrypts `ansible/inventory/group_vars/all.sops.yml`.
