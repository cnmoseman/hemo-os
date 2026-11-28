# release/

Signing material and templates for Hemo OS releases. The packaging itself is done by
`scripts/hemo-release-pack.sh`.

## Files

| File | Committed? | What it is |
| --- | --- | --- |
| `hemo-release.pub` | **yes** | minisign public key. Users verify releases with it; it is also pasted into every release's notes. |
| `hemo-release.key` | **NEVER** | minisign secret key. Lives only on the owner's machine. `.gitignore`d. |
| `RELEASE-NOTES.template.md` | yes | Fill-in template for a release's notes. |

The secret key is a credential — it never enters the repo, a commit, a log, or a
release asset. Only the owner holds it.

## One-time keypair setup (owner)

Done once, before the first release. `minisign` ships in Kali
(`sudo apt-get install minisign`).

```sh
mkdir -p ~/.minisign
minisign -G -s ~/.minisign/hemo-release.key -p /tmp/hemo-release.pub
# choose a strong password when prompted — it protects the secret key

# commit ONLY the public half:
cp /tmp/hemo-release.pub /path/to/Hemo-OS/release/hemo-release.pub
rm /tmp/hemo-release.pub
```

Then commit `release/hemo-release.pub` (public key only). Keep
`~/.minisign/hemo-release.key` backed up somewhere safe and offline; if it is
lost, future releases must switch to a new key and users re-trust it.

## Packing a release

See **`RELEASE.md`** (steps 6–9) at the repo root. In short, with the approved `.ova` on the dev VM:

```sh
scripts/hemo-release-pack.sh --ova ~/hemo-release/hemo-<version>-vmware.ova \
  --pkglist ~/hemo-release/hemo-<version>-packages.txt --audit --no-sign
# owner signs:   minisign -S -s ~/.minisign/hemo-release.key -m ~/hemo-release/release-<version>/SHA256SUMS -t "Hemo OS <version> (vmware)"
# owner uploads: (R2 credentials typed in their terminal) ... --no-sign --upload
```

It writes `~/hemo-release/release-<version>/` (`SHA256SUMS` covering the `.ova` and the
package list, `SHA256SUMS.minisig`, `hemo-release.pub`, the package list, and filled-in
notes). With `--upload` it puts all of them in R2 `hemo-os/<version>/` and checks every
public URL. It never pushes or publishes on GitHub.

## How a user verifies a download

```sh
# SHA256SUMS, SHA256SUMS.minisig and hemo-release.pub next to the .ova:
minisign -Vm SHA256SUMS -p hemo-release.pub && sha256sum -c --ignore-missing SHA256SUMS
# then import the .ova in VMware; there is nothing to unpack
```
