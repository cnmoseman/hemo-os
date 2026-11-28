#!/usr/bin/env bash
# hemo-release-pack.sh — package an approved OVA for release.
#
# Hemo ships one .ova, hosted on Cloudflare R2 (GitHub caps release files at
# 2 GiB). The GitHub release carries only the small files that let people check
# the download. Given hemo-<version>-vmware.ova, this writes to --outdir:
#
#   SHA256SUMS               the .ova's checksum (+ the package list's, with --pkglist)
#   SHA256SUMS.minisig       minisign signature over SHA256SUMS
#   hemo-release.pub         the public key
#   hemo-<ver>-packages.txt  copy of --pkglist (optional)
#   RELEASE-NOTES-<ver>.md   release/RELEASE-NOTES.template.md, filled in
#
# R2 layout (0.1.1 on): every release lives in its own folder, <bucket>/<version>/,
# holding all of the files above except the notes. The bucket root keeps only the
# legacy hemo-0.1.0-vmware.ova (its 0.1.0 notes link there). Never put new files
# in the root.
#
# Steps, each optional where noted:
#   --audit    read-only look inside the OVA's disk, without importing or
#              mounting it: is the release key built in the current one, is the
#              machine-id 'uninitialized', is the hostname hemo, are there extra
#              home dirs? Needs qemu-utils and e2fsprogs; no root needed.
#   sign       minisign prompts for the key password, so run it in a real
#              terminal. --no-sign skips signing and prints the command to run later.
#   --upload   aws s3 cp every file to s3://<bucket>/<version>/ on R2's S3 endpoint,
#              then fetch each PUBLIC URL and check it against the local file.
#              Credentials come from the environment, typed by the owner in their own
#              terminal (never in chat, never in a file):
#                AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, R2_ACCOUNT_ID
#              (or a configured awscli profile via --profile, still with R2_ACCOUNT_ID).
#              The R2 dashboard caps uploads at 300 MB, which is why this uses the CLI.
#
# It never pushes, tags, or creates the GitHub release; the owner does that.
# The minisign SECRET key never lives in the repo.
set -euo pipefail

PROG=${0##*/}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)

BUCKET=hemo-os
PROFILE=
PUBLIC_BASE=https://pub-2837a6191ae149fcb82eca0c04982e0a.r2.dev

die()  { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 1; }
note() { printf '>> %s\n' "$*" >&2; }

usage() {
  cat >&2 <<EOF
Usage: $PROG --ova PATH [options]

  --ova PATH          the approved image, named hemo-<version>-vmware.ova (required)
  --outdir DIR        where to write the release files (default: <ova-dir>/release-<version>)
  --audit             read-only check of the OVA's disk before anything else
  --no-sign           skip minisign (prints the command to sign later)
  --pkglist PATH      dpkg package list from the TEST import (hemo-<ver>-packages.txt);
                      copied in and covered by SHA256SUMS
  --upload            upload to R2 <bucket>/<version>/ and verify the public URLs
  --seckey PATH       minisign secret key (default: \$HEMO_MINISIGN_SECKEY or ~/.minisign/hemo-release.key)
  --pubkey PATH       public key (default: $REPO_DIR/release/hemo-release.pub)
  --bucket NAME       R2 bucket (default: $BUCKET)
  --profile NAME      awscli profile (default: none; use AWS_* env vars)
  --account-id ID     Cloudflare account id for the endpoint (default: \$R2_ACCOUNT_ID)
  --public-base URL   public bucket URL (default: $PUBLIC_BASE)
  -h, --help          this help

Typical release (see RELEASE.md):
  $PROG --ova ~/hemo-release/hemo-X.Y.Z-vmware.ova --pkglist ~/hemo-release/hemo-X.Y.Z-packages.txt --audit --no-sign
  # owner, in a real terminal (prompts for the key password):
  #   minisign -S -s ~/.minisign/hemo-release.key -m <outdir>/SHA256SUMS -t "Hemo OS X.Y.Z (vmware)"
  # owner, same terminal: type the R2 credentials (RELEASE.md step 6), then
  $PROG --ova ~/hemo-release/hemo-X.Y.Z-vmware.ova --pkglist ~/hemo-release/hemo-X.Y.Z-packages.txt --no-sign --upload
EOF
}

ova="" outdir="" audit=0 do_sign=1 upload=0 pkglist=""
account=${R2_ACCOUNT_ID:-}
seckey=${HEMO_MINISIGN_SECKEY:-$HOME/.minisign/hemo-release.key}
pubkey="$REPO_DIR/release/hemo-release.pub"

while [ $# -gt 0 ]; do
  case $1 in
    --ova)         ova=${2:?--ova needs a path}; shift 2 ;;
    --outdir)      outdir=${2:?--outdir needs a path}; shift 2 ;;
    --audit)       audit=1; shift ;;
    --no-sign)     do_sign=0; shift ;;
    --upload)      upload=1; shift ;;
    --pkglist)     pkglist=${2:?--pkglist needs a path}; shift 2 ;;
    --account-id)  account=${2:?}; shift 2 ;;
    --seckey)      seckey=${2:?}; shift 2 ;;
    --pubkey)      pubkey=${2:?}; shift 2 ;;
    --bucket)      BUCKET=${2:?}; shift 2 ;;
    --profile)     PROFILE=${2:?}; shift 2 ;;
    --public-base) PUBLIC_BASE=${2:?}; shift 2 ;;
    -h|--help)     usage; exit 0 ;;
    *) usage; die "unknown argument: $1" ;;
  esac
done

[ -n "$ova" ] || { usage; die "--ova is required"; }
[ -f "$ova" ] || die "ova not found: $ova"
[ -f "$pubkey" ] || die "public key not found: $pubkey"
ova=$(cd -- "$(dirname -- "$ova")" && pwd)/$(basename -- "$ova")
base=$(basename -- "$ova")
[[ $base =~ ^hemo-([0-9]+\.[0-9]+\.[0-9]+)-vmware\.ova$ ]] || die "name must be hemo-<x.y.z>-vmware.ova (got $base)"
version=${BASH_REMATCH[1]}
[ -n "$outdir" ] || outdir=$(dirname -- "$ova")/release-$version
mkdir -p -- "$outdir"
outdir=$(cd -- "$outdir" && pwd)
url="$PUBLIC_BASE/$version/$base"
size=$(stat -c %s -- "$ova")

note "image:   $ova ($size bytes)"
note "version: $version"
note "outdir:  $outdir"
pkgbase=""
if [ -n "$pkglist" ]; then
  [ -s "$pkglist" ] || die "package list not found or empty: $pkglist"
  pkgbase="hemo-$version-packages.txt"
  # Windows copies arrive with CRLF; the list must be plain LF lines "pkg<TAB>version"
  tr -d '\r' < "$pkglist" > "$outdir/$pkgbase"
  note "package list: $(wc -l < "$outdir/$pkgbase") packages"
fi

# 1. read-only audit ----------------------------------------------------------
audit_disk() {
  local t tool
  for tool in qemu-storage-daemon debugfs sfdisk tar; do
    command -v "$tool" >/dev/null 2>&1 || die "--audit needs $tool (apt-get install qemu-utils e2fsprogs fdisk)"
  done
  t=$(mktemp -d)
  # The disk is the tar member ending in .vmdk; its data starts one 512-byte
  # header after the block number tar reports.
  local blk vsize off start dev pid
  read -r blk vsize < <(tar tvf "$ova" --block-number | awk '/\.vmdk$/{gsub(":","",$2); print $2, $5; exit}')
  [ -n "${blk:-}" ] || die "no .vmdk inside $base"
  off=$(( (blk + 1) * 512 ))
  : > "$t/disk.raw"
  qemu-storage-daemon \
    --blockdev "{\"node-name\":\"d\",\"driver\":\"vmdk\",\"read-only\":true,\"file\":{\"driver\":\"raw\",\"offset\":$off,\"size\":$vsize,\"read-only\":true,\"file\":{\"driver\":\"file\",\"filename\":\"$ova\",\"read-only\":true}}}" \
    --export "type=fuse,id=e,node-name=d,mountpoint=$t/disk.raw,writable=off" \
    --daemonize --pidfile "$t/qsd.pid" 2>/dev/null || die "could not open the disk image"
  pid=$(cat "$t/qsd.pid")
  # shellcheck disable=SC2064
  trap "kill $pid 2>/dev/null; sleep 1; rm -rf '$t'" EXIT
  start=$(sfdisk -d "$t/disk.raw" 2>/dev/null | awk -F'[=,]' '/start=/{gsub(/ /,"",$2); print $2; exit}')
  [ -n "$start" ] || die "no partition table found on the disk"
  dev="$t/disk.raw?offset=$(( start * 512 ))"
  dcat() { debugfs -R "cat $1" "$dev" 2>/dev/null; }

  local bad=0 mid host homes
  if [ "$(dcat /usr/share/hemo/hemo-release.pub)" = "$(cat "$pubkey")" ]; then
    note "audit: built-in release key matches $pubkey: ok"
  else
    note "audit: FAIL built-in /usr/share/hemo/hemo-release.pub differs from $pubkey"; bad=1
  fi
  mid=$(dcat /etc/machine-id | tr -d '\n')
  [ "$mid" = uninitialized ] && note "audit: machine-id uninitialized: ok" \
    || { note "audit: FAIL machine-id is '$mid' (should be 'uninitialized')"; bad=1; }
  host=$(dcat /etc/hostname | tr -d '\n')
  [ "$host" = hemo ] && note "audit: hostname hemo: ok" || { note "audit: FAIL hostname is '$host'"; bad=1; }
  homes=$(debugfs -R "ls /home" "$dev" 2>/dev/null | tr -s ' ' '\n' | grep -vxE '|\.|\.\.|[0-9]+|\([0-9]+\)' | tr '\n' ' ')
  [ "$homes" = "hemo " ] && note "audit: /home has only hemo: ok" || { note "audit: FAIL /home has: $homes"; bad=1; }
  dcat /etc/apt/apt.conf.d/90hemo-lock-timeout | grep -q 'Lock::Timeout' \
    && note "audit: apt lock timeout present: ok" || { note "audit: FAIL 90hemo-lock-timeout missing"; bad=1; }

  kill "$pid" 2>/dev/null; sleep 1; rm -rf "$t"; trap - EXIT
  [ "$bad" -eq 0 ] || die "audit failed; fix the image before releasing it"
}
[ "$audit" -eq 1 ] && audit_disk

# 2. checksum -------------------------------------------------------------------
sums="$outdir/SHA256SUMS"
want_names="$base${pkgbase:+ $pkgbase}"
if [ -f "$sums" ] && [ -f "$sums.minisig" ] && [ "$(awk '{print $2}' "$sums" | tr '\n' ' ' | sed 's/ $//')" = "$want_names" ]; then
  note "reusing existing SHA256SUMS (already signed)"
  sha=$(awk -v b="$base" '$2==b{print $1}' "$sums")
  [ "$(sha256sum -- "$ova" | awk '{print $1}')" = "$sha" ] || die "the .ova no longer matches the signed SHA256SUMS"
  if [ -n "$pkgbase" ]; then
    ( cd -- "$outdir" && grep " $pkgbase\$" SHA256SUMS | sha256sum -c --status ) || die "$pkgbase no longer matches the signed SHA256SUMS"
  fi
else
  note "hashing image..."
  sha=$(sha256sum -- "$ova" | awk '{print $1}')
  printf '%s  %s\n' "$sha" "$base" > "$sums"
  [ -n "$pkgbase" ] && ( cd -- "$outdir" && sha256sum -- "$pkgbase" >> SHA256SUMS )
  rm -f -- "$sums.minisig"
fi
note "sha256: $sha"
cp -- "$pubkey" "$outdir/hemo-release.pub"

# 3. sign + verify ----------------------------------------------------------------
if [ ! -f "$sums.minisig" ]; then
  if [ "$do_sign" -eq 1 ]; then
    command -v minisign >/dev/null 2>&1 || die "minisign not found (apt-get install minisign)"
    [ -f "$seckey" ] || die "secret key not found: $seckey"
    [ -t 0 ] || die "signing needs a real terminal for the password; run it there, or use --no-sign"
    note "signing (enter the key password)..."
    minisign -S -s "$seckey" -m "$sums" -t "Hemo OS $version (vmware)"
  else
    note "not signed yet. In a real terminal run:"
    echo "     minisign -S -s $seckey -m $sums -t \"Hemo OS $version (vmware)\"" >&2
  fi
fi
if [ -f "$sums.minisig" ]; then
  minisign -Vm "$sums" -p "$pubkey" >/dev/null || die "signature does NOT verify with $pubkey"
  note "signature verifies with $pubkey: ok"
fi

# 4. release notes ------------------------------------------------------------------
tmpl="$REPO_DIR/release/RELEASE-NOTES.template.md"
notes="$outdir/RELEASE-NOTES-$version.md"
if [ -f "$tmpl" ] && [ ! -f "$notes" ]; then
  human=$(awk -v b="$size" 'BEGIN{printf "%.1f GB", b/1e9}')
  sed -e '1,/-->\s*$/d' -e "s|{{VERSION}}|$version|g" -e "s|{{OVA}}|$base|g" -e "s|{{URL}}|$url|g" \
      -e "s|{{SIZE}}|$human|g" -e "s|{{SHA256}}|$sha|g" "$tmpl" > "$notes"
  note "wrote $notes (fill in What's new)"
fi

# 5. upload + public check ----------------------------------------------------------
if [ "$upload" -eq 1 ]; then
  [ -f "$sums.minisig" ] || die "refusing to upload before SHA256SUMS is signed"
  command -v aws >/dev/null 2>&1 || die "aws not found (apt-get install awscli)"
  [ -n "$account" ] || die "set R2_ACCOUNT_ID (or --account-id): the endpoint is https://<id>.r2.cloudflarestorage.com"
  if [ -z "$PROFILE" ]; then
    [ -n "${AWS_ACCESS_KEY_ID:-}" ] && [ -n "${AWS_SECRET_ACCESS_KEY:-}" ] \
      || die "R2 credentials missing: export AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY in this terminal (RELEASE.md step 6)"
  fi
  # R2 rejects the newer awscli default checksums; region is always 'auto'
  export AWS_DEFAULT_REGION=auto AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
  awsr2() { aws ${PROFILE:+--profile "$PROFILE"} --endpoint-url "https://$account.r2.cloudflarestorage.com" "$@"; }
  dest="s3://$BUCKET/$version"
  if awsr2 s3 ls "$dest/$base" >/dev/null 2>&1; then
    note "$dest/$base already exists; it will be overwritten with the local (signed) file"
  fi
  up() {  # up <local> <name>
    note "uploading $2 -> $dest/$2"
    awsr2 s3 cp "$1" "$dest/$2" --content-type "$3" --only-show-errors
  }
  up "$ova" "$base" application/octet-stream
  up "$sums" SHA256SUMS text/plain
  up "$sums.minisig" SHA256SUMS.minisig text/plain
  up "$outdir/hemo-release.pub" hemo-release.pub text/plain
  [ -n "$pkgbase" ] && up "$outdir/$pkgbase" "$pkgbase" text/plain
  note "R2 now holds:"; awsr2 s3 ls "$dest/" >&2
  note "checking the public URLs (streams the .ova once; nothing is written to disk)..."
  pubchk() {  # pubchk <local> <name>
    local u="$PUBLIC_BASE/$version/$2" l h
    l=$(curl -sfI "$u" | awk 'tolower($1)=="content-length:"{print $2}' | tr -d '\r')
    [ "$l" = "$(stat -c %s -- "$1")" ] || die "public size of $2 is '${l:-none}', expected $(stat -c %s -- "$1"): $u"
    h=$(curl -sf "$u" | sha256sum | awk '{print $1}')
    [ "$h" = "$(sha256sum -- "$1" | awk '{print $1}')" ] || die "public $2 hashes to $h, not the local file"
    note "public $2: ok"
  }
  pubchk "$ova" "$base"
  pubchk "$sums" SHA256SUMS
  pubchk "$sums.minisig" SHA256SUMS.minisig
  pubchk "$outdir/hemo-release.pub" hemo-release.pub
  [ -n "$pkgbase" ] && pubchk "$outdir/$pkgbase" "$pkgbase"
  note "public download matches: ok"
fi

# 6. summary ------------------------------------------------------------------------
echo >&2
note "download URL (site button + docs): $url"
note "attach to the GitHub release v$version:"
for f in SHA256SUMS SHA256SUMS.minisig hemo-release.pub; do
  [ -f "$outdir/$f" ] && echo "     $outdir/$f" >&2 || echo "     $outdir/$f  (MISSING)" >&2
done
note "release body: $notes"
note "nothing was pushed; the owner pushes and publishes."
