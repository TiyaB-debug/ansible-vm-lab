import os, pathlib, shutil, subprocess, tempfile, unittest
ROOT = pathlib.Path(__file__).resolve().parents[1]
MOCK = r'''#!/usr/bin/env python3
import os, pathlib, sys
state = pathlib.Path(os.environ["LAB_MOCK_DIR"])
cmd = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
if cmd == "ansible":
    sys.exit(0)
if cmd == "ssh-keygen":
    if "-lf" in args:
        print("256 SHA256:mock")
    else:
        key = pathlib.Path(args[args.index("-f") + 1])
        key.write_text("mock private")
        key.with_suffix(".pub").write_text("ssh-ed25519 test mock")
    sys.exit(0)
if cmd == "ansible-playbook":
    initially_installed = (state / "installed").exists()
    if os.environ.get("MOCK_FAIL_RECOVERY") and (state / "pdt-lab-a.off").exists():
        sys.exit(2)
    (state / "installed").touch()
    for node in ("pdt-lab-a", "pdt-lab-b"):
        off = state / (node + ".off")
        n = 3 if not initially_installed else int(off.exists())
        if off.exists(): off.unlink()
        print(f"{node} : ok=4 changed={n} unreachable=0 failed=0 skipped=0")
    sys.exit(0)
sub = args[0]
if sub == "info": sys.exit(0 if (state / args[1]).exists() else 1)
if sub == "launch":
    (state / args[args.index("--name") + 1]).touch()
    sys.exit(0)
if sub == "start": sys.exit(0)
assert sub == "exec"
node = args[1]
rest = args[3:]
off = state / (node + ".off")
if rest[0] == "cloud-init": print("status: done")
elif rest == ["cat", "/etc/pdt-ansible-lab-id"]: print(pathlib.Path(".lab/token").read_text().strip())
elif rest[0] == "hostname": print("192.168.64." + ("2" if node.endswith("-a") else "3"))
elif rest[0] == "cat": print("ssh-ed25519 mock authorized-host")
elif rest[0] == "sudo" and "stop" in rest: off.touch()
elif rest[0] == "sudo" and "start" in rest:
    if off.exists(): off.unlink()
elif rest[:2] == ["systemctl", "show"]: print("inactive" if off.exists() else "active")
elif rest[:2] == ["systemctl", "is-active"]: sys.exit(int(off.exists()))
else: raise AssertionError(rest)
'''

class LabScriptTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = pathlib.Path(temp.name) / "lab"
        shutil.copytree(ROOT, self.work, ignore=shutil.ignore_patterns(".lab", "__pycache__"))
        self.state = pathlib.Path(temp.name) / "state"
        self.state.mkdir()
        bin_dir = pathlib.Path(temp.name) / "bin"
        bin_dir.mkdir()
        for name in ("multipass", "ssh-keygen", "ansible", "ansible-playbook"):
            mock = bin_dir / name
            mock.write_text(MOCK)
            mock.chmod(0o755)
        self.env = dict(os.environ, PATH=str(bin_dir) + ":" + os.environ["PATH"], LAB_MOCK_DIR=str(self.state))

    def run_lab(self, mode, **env):
        return subprocess.run(["bash", "scripts/lab.sh", mode], cwd=self.work,
                              env=dict(self.env, **env), text=True, capture_output=True)

    def test_two_host_recovery_and_repeatable_setup(self):
        for _ in range(2):
            setup = self.run_lab("setup")
            self.assertEqual(setup.returncode, 0, setup.stderr)
        result = self.run_lab("verify")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PASS: both VMs reported changed=0.", result.stdout)
        self.assertIn("PASS: pdt-lab-a recovered; pdt-lab-b was unchanged.", result.stdout)
        self.assertIn("ansible_host=192.168.64.3", (self.work / ".lab/inventory.ini").read_text())

    def test_refuses_existing_unowned_vm(self):
        (self.state / "pdt-lab-a").touch()
        result = self.run_lab("setup")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("will not use it", result.stderr)

    def test_attempts_restore_even_when_playbook_fails(self):
        self.assertEqual(self.run_lab("setup").returncode, 0)
        result = self.run_lab("verify", MOCK_FAIL_RECOVERY="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("recovered;", result.stdout)
        self.assertFalse((self.state / "pdt-lab-a.off").exists())

if __name__ == "__main__":
    unittest.main()

