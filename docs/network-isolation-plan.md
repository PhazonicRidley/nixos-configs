# Network isolation plan (RoboServer DMZ, VMs, namespaces)

Planning notes for separating public and internal services. Nothing here is
implemented yet unless stated. Measurements were taken on RoboServer on 2026-12-19.

## Goals

- A compromised public-facing service stays stuck in the DMZ and can't reach the
  LAN, the gaming VLAN or the host.
- No NAT unless it's unavoidable.
- Keep RAM for the heavy workloads. Use VMs only where they are worth their cost.
- Taking one server offline shouldn't break the network (DNS HA).

## Network layout (target)

| Segment | What lives there | Router rules |
|---|---|---|
| **Server VLAN = DMZ** | RoboServer host (`192.168.20.2`), DMZ VM (`192.168.20.3`) | May not initiate traffic to LAN or gaming VLAN (**already in place**). LAN → DMZ allowed (stateful replies). |
| **LAN** | MilesPrower (`192.168.67.4`), clients | Trusted. |
| **Gaming VLAN** (`192.168.69.0/24`) | RetroNAS VM, consoles | Not reachable from the DMZ. |

Isolation is enforced by the router, not by RoboServer. RoboServer must not route
between VLANs.

## Where each workload goes

| Workload | Placement | Why |
|---|---|---|
| nginx, Compiler Explorer, conan, (libhal) | **DMZ VM** | Public, internet-facing code. CE runs compilers on arbitrary submitted source, which makes it the highest-risk service. |
| Minecraft (`mc-whalefall`) | **Hardened container on the host** | Expensive no matter where it runs. Whitelisted. Already namespaced and non-root. |
| `mc-router` | **Host network, next to Minecraft** | Thin TCP proxy; it doesn't inspect the game traffic. Putting it in the VM would isolate the low-risk part and open a DMZ VM → host path. |
| RetroNAS | **VM on the gaming VLAN** (bridged, host has no IP there) | Needs a VM because of how it works. The current container is jank. |
| Light internal services (shlink, CA download, `int.` vhosts) | **MilesPrower** | Gets internal things off the exposed host. |
| dnsmasq | **RoboServer and MilesPrower (HA)** | See [DNS HA](#dns-ha). |
| Tailscale | MilesPrower (already) | |
| Forgejo (possible) | **DMZ VM, or its own small VM** | Internet-facing. See [Forgejo](#forgejo-possible). |
| PancakeSlicer (planned) | **MilesPrower first**; hardened container on the RoboServer host if Miles can't cope | Internal only. See [PancakeSlicer](#pancakeslicer-planned). |

## DMZ VM networking: routed TAP + proxy ARP (no bridge, no NAT)

```
            server VLAN (DMZ)
router .1 ────────────┬──────────── other DMZ devices
                      │
              enp39s0 │ host 192.168.20.2
                      │  ├─ proxy ARP for .3 only (ip neigh add proxy 192.168.20.3 dev enp39s0)
                      │  └─ route 192.168.20.3/32 dev tap-dmz, IP forwarding on
                      │
               tap-dmz│ point-to-point, not bridged
                      │
              DMZ VM 192.168.20.3   ◀── router forwards 443 here
```

- **Proxy ARP:** the host answers "who has `.3`?" on the VLAN with its own MAC,
  then routes the packets to `tap-dmz`. To the router, `.3` looks like a normal
  device on the VLAN, so the router needs no changes.
- The VM is configured with `192.168.20.3` and uses the host as its gateway over the TAP.
- For IPv6, use NDP proxying (`proxy_ndp` and `ip neigh add proxy <addr> dev enp39s0`).
- Check how microvm.nix and NixOS networking create the TAP and routes before implementing.

### Host firewall (rules keyed on `tap-dmz`, not on addresses)

- **input from `tap-dmz`:** drop. The VM gets no access to the host, except
  anything explicitly needed.
- **forward from `tap-dmz`:** allow out to the internet and replies; drop
  everything else (LAN, gaming VLAN, the rest of the DMZ).
- **`rp_filter` on `tap-dmz`:** drop VM packets whose source isn't `192.168.20.3`.
- Keep the proxy ARP entry to that single address. The `proxy_arp` sysctl
  answers for anything the host has a route to.

### Why not a bridge

A bridge puts the VM on the same L2 segment as the host and the router:

- Its frames reach the VLAN directly: ARP spoofing of the router or host,
  broadcasts, and traffic to other DMZ devices that the host never sees.
- A host rule like "drop from `192.168.20.3`" matches an address the VM chooses itself, so it can be bypassed.
- Filtering it properly means bridge-family nftables rules on the VM's bridge
  port, which is doable but easy to forget.

With a TAP, the only way out is through the host, and rules match the interface the packet arrived on, which the VM can't fake.

### Alternatives considered

| Option | VM address | Host filters VM traffic? | Router change? |
|---|---|---|---|
| Bridge | `192.168.20.3` on the VLAN | Only with L2 bridge rules | No |
| **Proxy ARP (chosen)** | `192.168.20.3` | **Yes, by interface** | **No** |
| Routed subnet | e.g. `192.168.21.2/30` | Yes, by interface | Static route `192.168.21.0/30 via 192.168.20.2` |

"Host down means VM down" isn't a downside of any option, because the VM runs on the host anyway.

## Resource estimates

### RoboServer today (measured)

16 GB RAM, 12 threads. About 4.6 GB in use, about 11 GB of disk cache.

| Service | RAM | Notes |
|---|---|---|
| `mc-whalefall` | 2.07 GB | `INIT_MEMORY=2G`, `MAX_MEMORY=6G`. Peak about 7.5 GB (heap plus ~25% for the JVM outside the heap). |
| shlink (+ web) | ~730 MB | RoadRunner PHP workers |
| `retronas-retronas-1` + copyparty | ~240 MB | |
| Compiler Explorer (`ce`) | 138 MB idle | Compiles add compiler processes (estimate: hundreds of MB to ~1–2 GB for heavy C++). Compilers on disk: **291 GB**. |
| `conan_server` | 88 MB | |
| nginx (26 processes) | 169 MB | |
| Docker (dockerd, containerd, shims, proxies) | ~290 MB | |
| `mc-router` | 7 MB | |

### What a VM adds over running the same services on bare metal

| Resource | Extra | Notes |
|---|---|---|
| RAM, always in use | **+0.2–0.45 GB** | Guest kernel plus minimal NixOS (~150–250 MB), hypervisor process (~20–60 MB). Add ~150 MB if the host keeps Docker too. |
| RAM, duplicate disk cache | 0 to several GB | Files shared from the host (CE compilers) can be cached in both guest and host. Configure shares and disks to bypass the host cache. |
| RAM, headroom | the VM's ceiling | Not extra usage. With ballooning and free page reporting, unused memory goes back to the host. |
| CPU | a few % | Mostly in disk and network I/O. |
| Disk | a few GB | Guest root disk. Share the host's `/nix/store`. |

These are estimates, not measurements of a test VM.

### Sizing the DMZ VM (microvm.nix)

```nix
microvm = {
  vcpu = 8;        # idle vCPUs cost nothing
  mem = 3072;      # ceiling, not a reservation, once balloon is on
  balloon = true;  # also enables free page reporting (QEMU / cloud-hypervisor / crosvm)
  # deflateOnOOM = true;   # default
  # hotplugMem / hotpluggedMem: virtio-mem, to raise the ceiling at runtime (manual)
};
```

- **Growing:** the guest uses up to `mem` as services need it. Add a service by adding it to the VM's config.
- **Shrinking:** free page reporting returns freed pages to the host within seconds.
- **Caveat:** the guest's own disk cache isn't "free", so a busy guest drifts toward
  its ceiling. Either accept that (it's CE's useful compile cache), or periodically
  drop or reclaim cache inside the guest.
- Raising the ceiling while running is manual (virtio-mem via the hypervisor). Otherwise change `mem` and restart.
- Without Minecraft: expect about 0.6 GB idle and a ~2–3 GB ceiling. With Minecraft
  the VM would need ~10 GB (~60% of RAM), which is why Minecraft stays out.
- With Forgejo in the VM, raise the ceiling to about 4 GB (`mem = 4096`).

### If everything lands on RoboServer

Rough peaks (estimates, except Minecraft's, which follows from its settings):

| Workload | Peak |
|---|---|
| Minecraft | ~7.5 GB |
| DMZ VM with Forgejo | ~4 GB |
| PancakeSlicer | 2–4 GB (guess; measure on MilesPrower) |
| Host and RetroNAS VM | ~1.5–2 GB |
| **Total** | **~15–17.5 GB of 16 GB** |

The peaks rarely coincide, but there is no margin. Cap the slicer's memory so it
fails instead of Minecraft. A Forgejo Actions runner on top of this would need more RAM.

## Minecraft

- **Placement:** hardened container on the host, with mc-router alongside on the host network.
- **Address:** uses the host's DMZ IP. The router forwards 25565 to
  `192.168.20.2`, and mc-router sends it on to `127.0.0.1:25566`, then the
  container's private Docker bridge IP. The container isn't on any VLAN itself,
  but all its traffic leaves through RoboServer's DMZ interface.
- **NAT:** Docker's published port is NAT internal to the host. This is accepted as
  the one exception. The NAT-free alternative is giving the container its own DMZ address
  (macvlan or a bridge port), which means moving or dropping mc-router.
- **Hardening:** `--cap-drop=ALL`, `--security-opt=no-new-privileges`, a read-only
  root except `/data`. Network: inbound only from mc-router; outbound only to the
  internet (Modrinth, Mojang auth), not to the LAN.
- **If it ever moves to its own VM:** ~+0.3 GB overhead. Keep `INIT_MEMORY` below
  `MAX_MEMORY` (don't set Xms = Xmx), and let G1 release heap when idle
  (`-XX:G1PeriodicGCInterval`, JEP 346, via `JVM_XX_OPTS`). Give it a ~8 GB ceiling
  with `balloon = true`. Performance would be close to native. Lag comes from CPU
  contention, which you fix with pinning or `CPUWeight=`, in a VM or not. Hugepages
  (`microvm.hugepageMem`) help the JVM.

## RetroNAS VM

- TAP bridged onto the gaming VLAN. The host has **no IP** on that bridge, so reaching
  the gaming VLAN from the host requires root to reconfigure networking.
- The switch port is a trunk: server VLAN untagged (native), gaming VLAN tagged.
- Web UI: served from the gaming VLAN itself or from its own namespace. **Not**
  proxied by RoboServer's nginx, which would need DMZ → gaming access.
- Avoid double caching: use direct I/O (`cache=none`) for its disks.
- **Caveat:** a VM doesn't protect the NAS from a compromised *host* (see below).
  That's acceptable if its contents are recoverable (ROMs, game files).

## Forgejo (possible)

- **Cost:** the VM's overhead is already paid for, so Forgejo adds only its own usage
  (estimate: a few hundred MB). The docs give no RAM figures.
- **Which VM (undecided):** CE runs arbitrary code, so whoever takes over the DMZ VM
  also gets Forgejo's repos, tokens and password hashes.
  - Mostly public code or mirrors: share the DMZ VM.
  - Private repos or credentials that matter: its own small VM (~+0.2–0.45 GB).
- **Settings:** SQLite and a smaller `twoqueue` cache suit low activity. Keep repos and
  the database on a virtual disk, not a shared host folder.
- **Crawlers:** require sign-in where possible, and disallow `/*/*/archive/` in
  `robots.txt` (archives are generated on demand and use disk).
- **Actions runner:** it runs code by design. If CI is wanted, give the runner its own VM
  with CPU and RAM caps, and limit who can run jobs.

## PancakeSlicer (planned)

Based on reading its docs and server source (December 2026, around v0.6.0). Nothing here
has been tested.

### Stage 1: MilesPrower

Miles can already reach the printers, so Send and live status should work with no
network changes.

- Port `127.0.0.1:6868`, behind nginx as `slicer.int.phazonicridley.com`, internal only.
  nginx needs response buffering off, large uploads (512 MB) and long timeouts (40 min).
- `ORCA_WEB_MAX_JOBS=1`, `ORCA_WEB_BEARER_TOKEN` from sops, a container memory limit,
  and a pinned image version.
- Save printers as `https://<name>.int.phazonicridley.com`, never by IP, so they keep
  working after a move. Include `https://`: without it PancakeSlicer assumes `http://`
  and doesn't follow redirects.
- `ORCA_WEB_PRINTER_NETWORK=192.168.67.4`, because those names resolve to Miles. The
  container may need `--add-host` entries to resolve them.
- Back up `/data` (projects and profiles).
- **Test:** slice the largest real model with real settings; watch time and peak memory.
  Slow is acceptable. Running out of memory isn't, because Miles also runs the proxies
  and Tailscale routing.

### Stage 2: RoboServer, only if Miles can't cope

**Not before the DMZ VM exists.** Until then, public code runs on the host that would
get access to Miles. If the slicer has to move earlier, download G-code and upload it by hand.

```
browser → Miles nginx (slicer.int) → PancakeSlicer on RoboServer (192.168.20.2)
                                          │ https://<printer>.int…
                                          ▼
                       Miles nginx :443 (upload and status paths only) → printer
```

Hardened container on the host, not in the DMZ VM: someone who escaped CE could
otherwise tamper with G-code. Drop all capabilities, `no-new-privileges`, read-only root
except `/data` and `/tmp`, and memory, CPU and PID limits. Only `192.168.67.4` may reach
its port (`DOCKER-USER` rule, since published ports skip the NixOS firewall).

This needs **one exception to "the DMZ may not initiate traffic to the LAN"**, limited at each hop:

1. **Router:** `192.168.20.2` → `192.168.67.4`, TCP 443 only.
2. **RoboServer:** only the slicer container may use it. Docker masquerades container
   traffic as `192.168.20.2`, so without a `DOCKER-USER` rule Minecraft would match the
   router exception too. The DMZ VM (`.3`) gets no exception.
3. **Miles nginx:** from `192.168.20.2`, allow only these paths on the printer vhosts,
   and deny every other vhost (especially `ha`). `coreNginx.internalSources` currently
   covers all of `192.168.0.0/16`, which includes RoboServer.
   - `/server/files/upload`
   - `/server/info`, `/server/files/metadata`
   - `/printer/objects/list`, `/printer/objects/query`

**Remaining risk:** a compromised slicer container or host could upload tampered G-code,
start a print (`print=true`) or write to Moonraker's `config` root. nginx filters paths,
not form fields. A small upload filter on Miles could force `print=false` and `root=gcodes`.

**Rejected:**

- *Remote slicing worker:* PancakeSlicer has none, and it checks the engine binary's
  hash, so a wrapper means maintaining a patch.
- *Polling daemon on Miles:* needs no exception, but sends show as failed and there is no
  live status. The fallback if the exception ever becomes unacceptable.

## Concepts (reference)

- **VM and namespace isolation only works one way.** They protect the host
  from the guest, not the guest from the host. Host root, or a malicious kernel
  module, controls every VM and namespace on the machine. Only separate hardware
  protects against a compromised host.
- **Namespace vs microVM:**
  - **Namespace:** shared kernel, near-zero cost; escapes come through kernel bugs.
  - **MicroVM:** own kernel under KVM, dedicated RAM; escapes need a hypervisor bug.
  - Use VMs only for the least-trusted code.
- **veth:** a virtual cable between two namespaces. Used when host nginx proxies to
  a backend in a namespace. The namespace's only path is that cable.
- **macvlan:** a child interface on a NIC with its own MAC, so it appears as its own
  device on the VLAN. **The host can't reach its own macvlan children through the
  parent** (kernel restriction). The workaround is a host-side macvlan "shim", or a bridge.
  Don't give one namespace both a veth to the host and a macvlan into an internal
  VLAN, because that makes the host a path into the internal VLAN.
- **TAP vs TUN:**
  - **TAP:** an L2 Ethernet device. VMs use it because a virtio-net card is Ethernet.
  - **TUN:** an L3 IP-only device, used by VPNs (`tailscale0`, WireGuard).
  - The name "TAP" comes from the older `ethertap` driver ("Ethernet tap", like a
    network tap on a cable). Krasnyansky's TUN/TAP replaced it around 1999.
- **Proxy ARP:** a host answers ARP for an address that isn't its own, then routes the traffic on.

## DNS HA

The goal is that taking either server offline doesn't break name resolution.

- Run dnsmasq on both RoboServer and MilesPrower, generated from **one shared
  module** so their answers never differ. RoboServer's `dns.nix` already reads
  `milesprower/proxies.nix`; move the address lists into a module both import.
- DHCP hands out both, **MilesPrower first**. Many clients only try the second
  server after a timeout (glibc's default is 5 s), so maintenance on RoboServer then
  goes unnoticed.
- VRRP or a floating IP isn't possible: the two servers are on different VLANs, and VRRP needs a shared L2 segment.
- Before taking one down, check the other: `dig @<other> int.phazonicridley.com`.
- **Security:** dnsmasq on RoboServer is acceptable once public code is off the host.
  - It's still part of RoboServer's trust level: whoever controls a DNS server controls where clients' names resolve.
  - HA protects availability, not integrity.
  - Keep dnsmasq updated (DNSpooq, 2021, was fixed in 2.83).
  - Enable DNSSEC validation (`dnssec`, `trust-anchor`).
  - Make sure the router doesn't forward port 53 from the WAN.

## Issues found while planning

- [ ] **`libhal.phazonicridley.xyz` → `localhost:3000`: nothing listens on 3000**, so it returns 502.
- [ ] **`ce` (10242) and `conan_server` (9300) listen on `0.0.0.0`.** Docker-published ports
  skip the NixOS firewall, so these services can be reached directly, without nginx
  or Cloudflare, from any network that can reach RoboServer.
  - `conan_server`: change `ports` in `hosts/robo-server/systemd.nix` to `"127.0.0.1:9300:9300"`.
  - `ce`: recreate it with `-p 127.0.0.1:10242:…` (see the CE TODO in `systemd.nix`).
- [ ] `retronas_lan` proxy (`tls = "lanCert"`) has no `internal = true`. It's only
  allow-listed because the `internalHosts` entry for the same name applies
  `withInternalOnly`. Add `internal = true` before removing either definition.
- [ ] `coreNginx.proxies.<name>.internal` defaults to `false` (fails open). Consider
  an assertion on RoboServer requiring non-Cloudflare proxies to set `internal = true`, or to be on an explicit public list.

## Suggested order

1. Fix the `0.0.0.0` bindings and the dead `libhal` backend.
2. Move the light internal services, and a second dnsmasq with the shared DNS module, to MilesPrower.
3. Build the DMZ VM (routed TAP + proxy ARP), move nginx, CE and conan into it, and point the router's 443 forward at `192.168.20.3`.
4. Harden the Minecraft container.
5. Build the RetroNAS VM on the gaming VLAN. Drop the host's IP on the gaming VLAN.

PancakeSlicer stage 1 doesn't depend on any of this. Stage 2 and Forgejo come after step 3.

## References

- [microvm.nix: network interfaces](https://astro.github.io/microvm.nix/interfaces.html)
- [microvm.nix: simple network setup](https://astro.github.io/microvm.nix/simple-network.html)
- [microvm.nix: advanced network setup](https://astro.github.io/microvm.nix/advanced-network.html)
- [microvm.nix: options](https://astro.github.io/microvm.nix/microvm-options.html) (source: `nixos-modules/microvm/options.nix` in [microvm-nix/microvm.nix](https://github.com/microvm-nix/microvm.nix))
- [NixOS Containers (wiki)](https://wiki.nixos.org/wiki/NixOS_Containers)
- [extra-container (rebuild cost of declarative containers)](https://github.com/erikarvstedt/extra-container)
- [Docker: macvlan network driver](https://docs.docker.com/network/macvlan/)
- [LXD: macvlan network](https://canonical.com/lxd/docs/latest/reference/network_macvlan/)
- [Linux kernel: Universal TUN/TAP device driver](https://docs.kernel.org/networking/tuntap.html)
- [Linux kernel: ethertap (obsolete)](https://ftp.fs.cvut.cz/kernel/people/marcelo/linux-2.4/Documentation/networking/ethertap.txt)
- [Balloon vs virtio-mem](https://agentconn.com/blog/balloon-vs-virtio-mem-agent-sandboxes/)
- [itzg docker-minecraft-server: JVM options](https://docker-minecraft-server.readthedocs.io/en/latest/configuration/jvm-options/)
- [JEP 346: Promptly return unused committed memory from G1](https://openjdk.org/jeps/346)
- [DNSpooq: seven vulnerabilities in dnsmasq (Tenable)](https://www.tenable.com/blog/dnspooq-seven-vulnerabilities-identified-in-dnsmasq)
- [PancakeSlicer](https://github.com/ZimengXiong/PancakeSlicer) and its [self-hosting docs](https://pancake.cooking/self-hosted/)
- [Moonraker: file upload API](https://github.com/Arksine/moonraker/blob/master/docs/external_api/file_manager.md)
- [Forgejo: recommended settings](https://forgejo.org/docs/latest/admin/setup/recommendations/)
- [Forgejo: Actions security](https://forgejo.org/docs/latest/admin/actions/security/)
- [Forgejo: search engines and `robots.txt`](https://forgejo.org/docs/latest/admin/advanced/search-engines/)
- [What is a DMZ in networking (TechTarget)](https://www.techtarget.com/cybersecurity/definition/What-is-a-DMZ-in-networking)
