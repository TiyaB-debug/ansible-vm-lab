#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
export ANSIBLE_NOCOLOR=1
a=pdt-lab-a
b=pdt-lab-b

die() { echo "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "Missing $1. Run: brew install ansible && brew install --cask multipass"; }
assert_lab_node() {
  local node="$1" token
  [ -f .lab/token ] || die "Run setup first."
  token="$(multipass exec "$node" -- cat /etc/pdt-ansible-lab-id)"
  [ "$token" = "$(cat .lab/token)" ] || die "Refusing to use $node: it was not created by this checkout."
}

setup() {
  umask 077
  mkdir -p .lab
  [ -f .lab/id_ed25519 ] || ssh-keygen -q -t ed25519 -N '' -C pdt-local-lab -f .lab/id_ed25519
  [ -f .lab/token ] || ssh-keygen -lf .lab/id_ed25519.pub | awk '{print $2}' > .lab/token
  cat > .lab/cloud-init.yml <<EOF
#cloud-config
package_update: true
ssh_pwauth: false
ssh_authorized_keys:
  - $(cat .lab/id_ed25519.pub)
write_files:
  - path: /etc/pdt-ansible-lab-id
    permissions: "0644"
    content: "$(cat .lab/token)"
EOF
  printf '[web]\n' > .lab/inventory.tmp
  : > .lab/known_hosts.tmp
  for node in "$a" "$b"; do
    if multipass info "$node" >/dev/null 2>&1; then
      [ -f ".lab/created-$node" ] || die "A VM named $node already exists. This project will not use it."
      multipass start "$node"
    else
      multipass launch 24.04 --name "$node" --cpus 1 --memory 1G --disk 6G --cloud-init .lab/cloud-init.yml
      touch ".lab/created-$node"
    fi
    multipass exec "$node" -- cloud-init status --wait
    assert_lab_node "$node"
    ip="$(multipass exec "$node" -- hostname -I | awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {print $i; exit}}')"
    [ -n "$ip" ] || die "Could not find the IPv4 address for $node."
    key="$(multipass exec "$node" -- cat /etc/ssh/ssh_host_ed25519_key.pub | awk 'NR==1 {print $1, $2}')"
    case "$key" in ssh-ed25519\ *) ;; *) die "Could not read the SSH host key for $node." ;; esac
    printf '%s ansible_host=%s\n' "$node" "$ip" >> .lab/inventory.tmp
    printf '%s %s\n' "$ip" "$key" >> .lab/known_hosts.tmp
  done
  cat >> .lab/inventory.tmp <<'EOF'

[web:vars]
ansible_user=ubuntu
ansible_ssh_private_key_file=.lab/id_ed25519
EOF
  mv .lab/inventory.tmp .lab/inventory.ini
  mv .lab/known_hosts.tmp .lab/known_hosts
  ansible web -m ansible.builtin.ping
}

run_play() {
  ansible-playbook web.yml | tee ".lab/$1.log"
}

expect_changes() {
  awk -v node="$1" -v expected="$2" '
    $1 == node && $2 == ":" {
      changed = unreachable = failed = -1
      for (i=3;i<=NF;i++) {
        split($i, pair, "=")
        if (pair[1]=="changed") changed=pair[2]+0
        if (pair[1]=="failed") failed=pair[2]+0
        if (pair[1]=="unreachable") unreachable=pair[2]+0
      }
      if (changed==expected && failed==0 && unreachable==0) match_ok=1
    }
    END { exit !match_ok }' ".lab/$3.log" ||
    die "Expected $1 changed=$2 with no errors. Inspect .lab/$3.log"
}

verify() {
  assert_lab_node "$a"
  assert_lab_node "$b"
  run_play converge
  run_play idempotence
  expect_changes "$a" 0 idempotence
  expect_changes "$b" 0 idempotence
  echo "PASS: both VMs reported changed=0."

  # Inject a fault only into the first VM, and try to restore it even if a later check fails.
  trap 'multipass exec "$a" -- sudo systemctl start nginx >/dev/null 2>&1 || true' EXIT
  multipass exec "$a" -- sudo systemctl stop nginx
  state="$(multipass exec "$a" -- systemctl show nginx --property=ActiveState --value)"
  [ "$state" = inactive ] || die "The fault was not reproduced on $a: $state."
  multipass exec "$b" -- systemctl is-active --quiet nginx
  run_play recovery
  expect_changes "$a" 1 recovery
  expect_changes "$b" 0 recovery
  multipass exec "$a" -- systemctl is-active --quiet nginx
  multipass exec "$b" -- systemctl is-active --quiet nginx
  trap - EXIT
  echo "PASS: $a recovered; $b was unchanged. Real play recaps are in .lab/*.log."
}

case "${1:-}" in
  setup) need multipass; need ansible; need ssh-keygen; setup ;;
  verify) need multipass; need ansible-playbook; verify ;;
  *) echo "Usage: bash scripts/lab.sh setup|verify" >&2; exit 2 ;;
esac
