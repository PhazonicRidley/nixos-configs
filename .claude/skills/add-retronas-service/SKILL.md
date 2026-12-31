---
name: add-retronas-service
description: Adds RetroNAS services to the Ansible playbooks in hosts/robo-server/retronas. Use when the user wants to add, enable or install a RetroNAS service or console (ps3netsrv, tnfs, xbox360, nfs, ...) on the RetroNAS VM.
---

# Add a RetroNAS service

Add new services to `hosts/robo-server/retronas/rydenas.yml`. Use `base.yml` only if the user says so.

Each entry under `services:` maps a RetroNAS installer to a file that proves it's installed:

```yaml
services:
  ps2_openps2loader: /etc/samba/retronas_ps2.conf
```

`roles/retronas_service` runs `install_<name>.yml` when that file is missing. A wrong path means the service is reinstalled on every run, or never installed.

## Steps

1. **Read both playbooks.** If the service is already in either one, say so and stop.

2. **Get RetroNAS's source** in a temporary folder:
   `git clone --depth 1 https://github.com/retronas/retronas`

3. **Find the installer**, `ansible/install_<name>.yml`. The key is `<name>` exactly as in the file name, not the `module_name` inside it (`deluge` calls itself `bittorrent`). If several could match, such as `netatalk2`/`3`/`4`, ask which one.

4. **Read the whole installer**, the roles it uses (`ansible/roles/`) and its files in `ansible/templates/install_<name>/`. Don't guess from the name.

5. **Pick the proof file.** It must be:
   - created by this installer, and not by base or another service
   - on the VM's own disk, never under `/data/retronas`: that folder is shared from RoboServer and outlives the VM
   - made as late in the install as possible. Prefer the program itself, then its systemd unit, then its config file

   For a file from a Debian package, confirm the path in the Debian 13 (trixie) file list on packages.debian.org. Write paths under `/opt/retronas` as `"{{ retronas_root }}/..."`.

6. **Look for side effects** and tell the user about any:
   - existing files in `/data/retronas` that get moved, deleted, replaced or re-owned
   - ports already used by another service, and settings another service also writes, such as `smb.conf`
   - services it installs but leaves stopped or disabled

7. **Add the entry**, with a short comment if the name doesn't make the console or purpose obvious. Change nothing else.

8. **Check the syntax** from the repo root:
   `nix shell --inputs-from . nixpkgs#ansible -c ansible-playbook --syntax-check hosts/robo-server/retronas/rydenas.yml`

9. **Check the VM, read-only, if it's reachable:** `/usr/bin/ssh debian@192.168.69.69 ls -l <proof file>`. You may use the DNS `retronas`, dig +short for it to detect if this is reacable. If the file exists already, find out whether the service is really installed or the proof file is a bad choice.

Don't run the playbook against the VM unless the user asks.

## Report

Give the entry you added, why that file proves it's installed, any side effects, and the command to install it:
`ansible-playbook hosts/robo-server/retronas/rydenas.yml`
