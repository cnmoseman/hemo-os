<!-- 0.1.1 release notes. Image = seal 4 (D5 passed 2026-11-28). Hosted as a single .ova on
     Cloudflare R2 (same public bucket as 0.1.0), no 7-Zip split. -->
# Hemo OS 0.1.1 — VMware OVA

A curated, durable Kali-based pentest/red-team distro. VM-first, i3 on X11. Thin
baked core; per-role online tool install via Hemo Welcome.

## Download

One file, hosted on Cloudflare R2 (in the bucket's `0.1.1/` folder). Download the first four into one folder:

| File | Notes |
| --- | --- |
| [`hemo-0.1.1-vmware.ova`](https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev/0.1.1/hemo-0.1.1-vmware.ova) | the image (5.2 GB) |
| [`SHA256SUMS`](https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev/0.1.1/SHA256SUMS) | checksums of the image and the package list |
| [`SHA256SUMS.minisig`](https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev/0.1.1/SHA256SUMS.minisig) | minisign signature over `SHA256SUMS` |
| [`hemo-release.pub`](https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev/0.1.1/hemo-release.pub) | public key (also below) |
| [`hemo-0.1.1-packages.txt`](https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev/0.1.1/hemo-0.1.1-packages.txt) | optional: every package + version in the image |

## Import defaults

The OVA imports with **8 GB RAM and 4 CPUs** (0.1.0: 4 GB, 2 CPUs). Lower it in the VM's
settings before first boot if your host is short on memory; 4 GB still works for
light use.

## Verify

> **New signing key.** From 0.1.1, Hemo releases are signed with a new key,
> id `8CC91932BC663817` (below). The old keys are retired: the 0.1.0 download
> was signed with id `2EF98FB072F0A433`, and 0.1.0 images have id
> `60F65EEB6EF3B72E` built in. Neither secret key is available any more (lost,
> not compromised), so nothing new will be signed with them. On a 0.1.0 system,
> `hemo-verify` trusts the old built-in key and will reject this release: verify
> with the commands below and the new `hemo-release.pub` instead. The 0.1.1 image
> trusts the new key.
> On Windows, check the image with
> `Get-FileHash hemo-0.1.1-vmware.ova -Algorithm SHA256` against the hash under
> "Checksums" (that checks integrity, not the signature).

Already on a Hemo system? One command checks the signature and the checksums:

```sh
hemo-verify          # run it in the download folder
```

On any machine (the key is published below and fingerprinted
`RWQXOGa8MhnJjFPCwN0hf9jaYxf0vCq8vU34pI1DZ8uD0JMMW9aafgmt`,
id `8CC91932BC663817`):

```sh
minisign -Vm SHA256SUMS -p hemo-release.pub && sha256sum -c --ignore-missing SHA256SUMS
```

`minisign` ships in Kali and most distro repos (it is baked into Hemo). Verify
the signature **before** trusting the `hemo-release.pub` in the download — compare
its id above against a copy you already trust. The public key for this and all
Hemo releases:

```
untrusted comment: minisign public key 8CC91932BC663817
RWQXOGa8MhnJjFPCwN0hf9jaYxf0vCq8vU34pI1DZ8uD0JMMW9aafgmt
```

## First boot

Import the `.ova` in VMware Workstation/Player. Log in as **`hemo`** / **`hemo`**
(no forced change). i3 starts and Hemo Welcome opens — pick your roles to install
tools. The image ships with no network ports listening; change the password
before exposing it.

## Fixed in 0.1.1

- **Blue highlights in GTK apps.** File pickers, Thunar and other GTK apps
  highlighted selections in Kali blue. Selected rows, text selection, progress
  bars, switches and links now use the role colour.
- **Hard-to-read text on bright role colours.** Text on an accent highlight was
  always white, which is hard to read on amber, teal or lime (about 2:1). It now
  uses dark text when that reads better; every role is 4.7:1 or higher.
- **File pickers ran off the bottom of the screen.** On a small screen (such as a
  1280×800 VM), dialogs like Obsidian's or Firefox's file chooser opened taller
  than the screen, hiding Open/Cancel. A new background helper, `hemo-fit`,
  shrinks any floating window that doesn't fit and centers it below the bar.
- **Role install did nothing after switching to QTerminal.** With kitty swapped
  out in Welcome, the install terminal was launched with kitty's `-T` flag, which
  QTerminal rejects, so Install / Finish silently failed. Every Hemo tool now opens
  terminals through `hemo-term`, which works with kitty or QTerminal and still
  floats the install window. The drop-down terminal (Super+`) and the bar's
  CPU/memory click work with either terminal too.
- **QTerminal and other Qt apps showed Kali's blue theme.** A fresh image never
  ran the full Hemo theme until a role was installed. The first login now applies
  it (`hemo-role-apply --base`), so Qt apps, Firefox, btop and Neovim match the
  desktop from the start.
- **Firefox was unthemed and opened links outside the sandbox.** Firefox 153 keeps
  profiles in `~/.config/mozilla`, which the theme and the sandbox wrapper didn't
  know about. Both now handle it, and links opened from other apps go through the
  sandboxed, themed wrapper.
- **btop and GIMP were missing.** Both were on Hemo's package list but never
  installed, so clicking the bar's CPU/memory did nothing. Both are baked now.
- **A fresh clone could boot with no login screen.** Sealing resets the machine
  ID, which makes systemd apply its default unit presets on the first boot. Kali's
  defaults would turn off the login screen (lightdm), AppArmor and the Hemo
  first-boot step, and turn on the ufw firewall, a second network manager
  (systemd-networkd, which also stalls boot) and the rsync daemon. In 0.1.0 this
  only failed by luck. Hemo now ships its own preset that keeps every unit as built.
- **Black login screen after `apt upgrade`.** Kali's new login-screen package
  (lightdm-gtk-greeter 2.0.9-3) is locked down by AppArmor and could no longer
  read Hemo's login wallpaper and logo. They now live where it is allowed to read.
- **New release-signing key** (id `8CC91932BC663817`); see "Verify, then unpack".
- **The wallpaper didn't follow a window resize.** Resizing the VM window (or
  plugging in a monitor) left the old picture in place. Hemo now redraws the
  wallpaper whenever the screen size changes.
- **Text files opened in LibreOffice, screenshots in Firefox, PDFs in GIMP.** No
  default apps were set for these types. Text, config and code files now open in
  Neovim, images in nsxiv and PDFs in zathura (all already part of Hemo).
- **`autorandr.service` showed as failed after every display change.** Its hook
  asked for a "default" profile that doesn't exist. It now skips until you save a
  layout with `autorandr --save <name>`, so `systemctl --failed` stays empty.
- **Firefox filled `~/.xsession-errors` with dconf warnings** (about 2.7 MB in three
  days) because the sandbox made dconf's runtime folder read-only. That one folder
  is now writable inside the sandbox.
- **`hemo-theme <role>` crashed.** Run as your normal user (as documented), it
  rewrote the colours and then died with a permission error before reloading the
  desktop, leaving the switch half-done. It now finishes, asking sudo only to record
  the new primary role. Thunar also picks up a new role colour or light/dark mode
  right away instead of after logging out.
- **QTerminal kept its old colours after a theme change.** Changing role, accent or
  light/dark mode recoloured everything except QTerminal, because its colour schemes
  live in a system folder. A narrow sudo rule now lets Hemo rebuild just those scheme
  files (`hemo-role-apply --qterminal-schemes`, nothing else) without a password.
- **PowerShell prompt warnings.** In the PowerShell terminal (Super+Shift+Return)
  every prompt printed Starship timeout warnings, and the engagement prompt's
  "IP the target sees" segment never appeared. Prompt modules now run with `sh`.
- **The screenshot terminal wasn't a fixed size.** `hemo-shotterm` (Super+Alt+Return)
  opened as an ordinary tile, so report screenshots changed shape with your layout.
  It now floats at a fixed 900×560 with kitty or QTerminal, and opens at a clean
  prompt instead of the system-info banner (which overflowed and cut off the logo).
- **First boot could hold the login screen for up to a minute.** The first-boot step
  waited for the network even though a desktop install doesn't need it. On a lab
  network without DHCP that delayed the login screen. It no longer waits.
- **Welcome's Docs button opened the image-build runbook.** It now opens the README.
- **The image is cleaner.** Sealing now also removes Firefox's new profile folder
  (`~/.config/mozilla`), the login keyring, saved git credentials and AI
  coding-assistant state from the shipped account, as a backstop.
- **Prowler failed to install.** It doesn't support Python 3.14 yet (Kali's
  default), so the Cloud role's `prowler` install broke. hemo-pkg now installs it
  with its own Python 3.13 (pipx `--fetch-missing-python`).

## New in 0.1.1

- **Minimize with Super+M.** i3 has no real minimize, so `hemo-min` hides the
  window in the scratchpad. **Super+Ctrl+M** brings back the most recently
  minimized window as a tile: it fills the screen if nothing else is open,
  otherwise it opens beside the window under the mouse, on the side the
  pointer is nearest (like new windows do). The drop-down terminal is skipped.

- **Smoother window corners.** The active-window outline is now 1px (was 2px).
  The compositor rounds only the outer edge, so the thicker border showed a
  square corner inside the rounded one. 1px is also selectable in Settings →
  Appearance (Border width), alongside 0/2/4.

- **`/usr/share/wordlists` and rockyou.txt in Pentest and Red Team.** Kali's
  `wordlists` package wasn't in any role, so the paths every guide uses
  (`/usr/share/wordlists/rockyou.txt`) didn't exist. Both roles now install it,
  and rockyou.txt is unpacked for you.
- **The desktop resizes with the VMware window again.** Hemo's guest session
  starts Kali's `xautoresize`, but the package was never installed (it's only a
  "recommended" package, and Hemo installs without those), so resizing the VM
  window left the desktop at its old size. It's now part of the base.
- **LinPEAS actually works now.** The Pentest and Red Team roles cloned the
  PEASS-ng source to `/opt/PEASS-ng`, which has no ready-to-run `linpeas.sh`.
  They now install Kali's `peass` package (linPEAS + winPEAS builds in
  `/usr/share/peass`), and a new `linpeas` command runs it.
- **More service-enumeration tools in Pentest.** `snmp` (snmpwalk, with MIB names
  turned on), `smtp-user-enum`, `ssh-audit`, `redis-tools`, `lftp` and `odat`.
  Blue Network also gets `snmp`; Vulnerability Assessment gets `ssh-audit`.
- **VNC client in the base.** `tigervnc-viewer` (`vncviewer`) ships next to the
  RDP client.

- **Penelope in the Pentest and Red Team roles.** The Penelope shell handler
  (auto-upgrades reverse shells to a full terminal and logs every session) now
  installs from Kali's package, so `penelope` is a normal command. Red Team
  previously only cloned it to `/opt/penelope` with no command; Pentest didn't
  have it at all.

## What's in it

- Thin baked core: i3 + X11 desktop, Hemo Welcome, the `hemo-*` helpers, the
  theming and role tooling. Full tool sets install per role, online, on first use.
- OS identifies as "Hemo OS (Kali Rolling)".
- Baseline package list: `hemo-0.1.1-packages.txt` (2,149 packages).

## Checksums

```
27b006e8a56444193f13408dd9805d74c598e861c90fdc66d292fc555e8779c1  hemo-0.1.1-vmware.ova
2181abfec1ff04b9c026083f821a36c8da9b6903a40c39b41f4d5279fe0e887f  hemo-0.1.1-packages.txt
```
