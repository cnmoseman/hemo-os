#!/usr/bin/env bash
# hemo-public-sync.sh — copy Dev's product tree into a clone of the PUBLIC repo
# (github.com/cnmoseman/Hemo-OS, branch main), scan it, and stage it. It never
# commits or pushes: you read the staged list, show it to the owner, then commit
# as the owner (no AI attribution) and the owner pushes with a Hemo-OS token.
#
# Why: the public repo has its own history (first commit "Hemo OS 0.1.0"), and
# for 0.1.0 it was edited directly, so it drifted from Dev and had to be merged
# back by hand at 0.1.1. The rule now: change Dev, then run this. Never edit public.
#
#   scripts/hemo-public-sync.sh [--public DIR]      (default DIR: ~/hemo-public)
#
# Internal files (never public) are listed in INTERNAL below. Add new internal
# docs there, not to the public repo's .gitignore.
set -euo pipefail
PROG=${0##*/}
DEV=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PUB=$HOME/hemo-public
URL=https://github.com/cnmoseman/Hemo-OS.git
while [ $# -gt 0 ]; do
  case $1 in
    --public) PUB=${2:?}; shift 2 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "$PROG: unknown argument $1" >&2; exit 2 ;;
  esac
done
die()  { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 1; }
note() { printf '>> %s\n' "$*" >&2; }

# Dev-only. A path here, or under a directory here, never goes public.
INTERNAL='^(HANDOFF\.md|CLAUDE\.md|BUILD-HOST\.md|VMWARE-BUILD\.md|RELEASE\.md|website/)'

[ -z "$(git -C "$DEV" status --porcelain)" ] || die "Dev has uncommitted changes; commit them first"
if [ ! -d "$PUB/.git" ]; then
  note "cloning the public repo into $PUB"
  git clone -q "$URL" "$PUB"
fi
git -C "$PUB" fetch -q origin main
git -C "$PUB" checkout -q main
[ -z "$(git -C "$PUB" status --porcelain)" ] || die "$PUB has local changes; resolve them first"
git -C "$PUB" merge -q --ff-only origin/main || die "$PUB main has diverged from origin/main"

# Anything committed to public that Dev doesn't have = someone edited public directly.
drift=$(comm -13 <(git -C "$DEV" ls-files | sort) <(git -C "$PUB" ls-files | sort))
[ -z "$drift" ] || { printf '%s\n' "$drift" >&2; die "files above exist only in public: bring them into Dev first (see RELEASE.md, 'public drift')"; }

list=$(mktemp); trap 'rm -f "$list"' EXIT
git -C "$DEV" ls-files -z | grep -zvE "$INTERNAL" > "$list"
note "replacing the public tree with Dev's $(tr -cd '\0' < "$list" | wc -c) product files"
git -C "$PUB" ls-files -z | (cd "$PUB" && xargs -0 rm -f)
(cd "$DEV" && tar --null -T "$list" -cf -) | tar -C "$PUB" -xf -
git -C "$PUB" add -A

# Scan what would be published. Any hit stops the sync: fix it in Dev, re-run.
hits=$(git -C "$PUB" grep --cached -n -I -i -E \
  'claude\.ai|anthropic|co-authored-by|generated with|\b(win|vm|img|build)-cc\b|BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]|github_pat_|r2\.cloudflarestorage\.com|aws_secret_access_key *= *[A-Za-z0-9]' \
  | grep -vE '^scripts/hemo-public-sync\.sh:|^scripts/hemo-release-pack\.sh:.*r2\.cloudflarestorage\.com' || true)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits" | cut -c1-160 >&2
  git -C "$PUB" reset -q --hard HEAD; git -C "$PUB" clean -qfd   # back to origin/main (checked clean above)
  die "the lines above must not go public (AI/instance traces or secrets). Fix them in Dev."
fi
note "scan clean (no AI/instance traces, keys or tokens)"
note "staged in $PUB:"
git -C "$PUB" status --short >&2
git -C "$PUB" diff --cached --stat | tail -1 >&2
cat >&2 <<EOF

Next (RELEASE.md step 8):
  1. Show the owner the list above. Also scan it for the owner's name and other
     personal strings (the denylist lives only in the owner's head; ask them).
  2. Commit as the owner, no attribution lines:
       git -C $PUB -c user.name=cnmoseman -c user.email=43527835+cnmoseman@users.noreply.github.com commit -m "Hemo OS X.Y.Z"
       git -C $PUB -c user.name=cnmoseman -c user.email=43527835+cnmoseman@users.noreply.github.com tag -a vX.Y.Z -m "Hemo OS X.Y.Z"
  3. The owner pushes, in their own terminal, with a Hemo-OS token:
       cd $PUB && git -c credential.helper= push origin main vX.Y.Z
EOF
