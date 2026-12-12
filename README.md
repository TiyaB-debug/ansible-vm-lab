# Two-VM Ansible Web Lab

I wanted to learn what happens when you run the same Ansible playbook more than once. I set up two Ubuntu VMs on my Mac, used one playbook to get Nginx running on both, and gave them the same homepage. Then I stopped Nginx on one VM to see whether Ansible could fix it without touching the other one.

```text
Mac (Ansible controller)
  ├─ SSH → pdt-lab-a → Nginx
  └─ SSH → pdt-lab-b → Nginx
```

## What happened

| What I did | VM A | VM B |
| --- | --- | --- |
| Reran the playbook with both VMs working | `changed=0` | `changed=0` |
| Stopped Nginx on VM A and ran it again | `changed=1` | `changed=0` |

Neither run had failed or unreachable hosts. The second row was the one I wanted to see: Ansible restarted Nginx on VM A, skipped any changes on VM B, and checked that both still served the right page. The first row shows **idempotence**, which here just means there was nothing to fix, so nothing changed.

## Run it on a Mac

From the project folder, install Multipass and Ansible with Homebrew if you don’t have them, then run setup and verification:

```bash
brew install --cask multipass
brew install ansible
bash scripts/lab.sh setup
bash scripts/lab.sh verify
```

`setup` creates the two Ubuntu 24.04 VMs and checks that Ansible can reach them over SSH. It gets the host keys from Multipass, so SSH verification stays on. `verify` runs the playbook, checks for zero changes on a rerun, then stops Nginx on VM A and checks the recovery.

## Project files

- `web.yml`: Installs Nginx, copies the homepage, starts the service, and checks for HTTP 200 and the expected page text.
- `scripts/lab.sh`: Sets up the VMs and runs the checks.
- `tests/test_lab_script.py`: Uses simulated VMs to test the script. Run it with `python3 tests/test_lab_script.py -v`. The results above are from the live VMs, not these tests.

## A setup issue I ran into

Multipass launched the first VM, but the VS Code terminal kept saying `No route to host`. The same VM was reachable from macOS Terminal.app, so I ran the lab there and kept editing the files in VS Code.

If the VM IPs change, rerun `bash scripts/lab.sh setup`. When you’re done, stop them with `multipass stop pdt-lab-a pdt-lab-b`. Keep `.lab/` out of Git because it contains the local SSH private key, generated inventory, and run logs.
