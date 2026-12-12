# Two-VM Ansible Web Lab

One Ansible controller on your Mac configures two Ubuntu 24.04 VMs over SSH. Both serve the same Nginx page. The test proves that healthy machines are left alone and stopping Nginx on one VM changes only that VM during recovery.

```text
Mac (Ansible controller)
  ├─ SSH → pdt-lab-a → Nginx
  └─ SSH → pdt-lab-b → Nginx
```

## Run it from the extracted project folder

Use [Homebrew](https://brew.sh/) on macOS. Install [Multipass](https://formulae.brew.sh/cask/multipass) and [Ansible](https://formulae.brew.sh/formula/ansible) if they are not already installed.

```bash
brew install --cask multipass
brew install ansible
bash scripts/lab.sh setup
bash scripts/lab.sh verify
```

Setup launches two small VMs, waits for cloud-init, and verifies SSH with `ansible.builtin.ping`. It reads the hosts' SSH keys through Multipass and writes a separate known-hosts file rather than disabling host-key verification. If you reboot the VMs and their IPs change, rerun setup to refresh the inventory.

The verification command applies `web.yml`, immediately reapplies it, stops Nginx **only** on `pdt-lab-a`, and applies the playbook to both VMs again. The expected recap (not sample evidence):

| Run | pdt-lab-a | pdt-lab-b |
| --- | --- | --- |
| First convergence on fresh VMs | Some changes | Some changes |
| Immediate rerun | changed=0 | changed=0 |
| After stopping Nginx on A | changed=1 | changed=0 |

Every play checks HTTP 200 and the expected page content on both VMs. The script fails if an expected recap does not match. For a closer look at what Ansible sets up, read `web.yml`; the inventory is in `.lab/inventory.ini`.

## Save your evidence

Copy the **actual** PLAY RECAP lines from `.lab/idempotence.log` and `.lab/recovery.log` into your README after the run passes. Summarize which fault you injected and why the healthy VM did not need changes. Do not commit `.lab/`: it contains an SSH private key and local VM data. The Git ignore file already excludes it.

When you finish, pause the VMs with `multipass stop pdt-lab-a pdt-lab-b`. Start or refresh them later with the setup command. This is a local configuration-management demo, not a cloud deployment or a GitOps controller.

## If something fails

- **VM install or startup:** run `multipass list` and check whether the two lab names are already in use. The script does not take over an existing VM from another project.
- **SSH after a restart:** rerun setup so it can refresh the IPs and host keys.
- **Playbook failure:** open the matching log under `.lab/`. Fix the error and rerun verify before treating any expected recap as evidence.

## Script tests (no VMs needed)

`python3 tests/test_lab_script.py -v` runs three tests using simulated Multipass and Ansible commands. These check the wrapper's success path, refusal to use an unrelated VM, and service-restoration attempt if the playbook fails during recovery. They do not replace the live run above.
