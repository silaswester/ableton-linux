#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
scratch_parent="${ABLETON_TEST_SCRATCH:-$root/.test-work}"
mkdir -p -- "$scratch_parent"
work="$(mktemp -d "$scratch_parent/wine-patch-series.XXXXXX")"
cleanup()
{
    rm -rf -- "$work" || true
}
trap cleanup EXIT

fail()
{
    printf 'not ok - %s\n' "$*" >&2
    exit 1
}

ok()
{
    printf 'ok - %s\n' "$1"
}

mkdir -p -- "$scratch_parent" "$work/wine-src"
patch="$root/patches/0099-user32-release-drop-target-after-drop-or-leave.patch"
[ -f "$patch" ] || fail 'patch 0099 exists'

grep -F 'Backport Wine upstream commit 8ca473d0c6aa3b2d2711de4b6d24fe2c85fa6c48' "$patch" >/dev/null \
    || fail 'patch 0099 records upstream commit provenance'
grep -F 'IDropTarget_DragLeave( object->drop_target );' "$patch" >/dev/null \
    || fail 'patch 0099 preserves DragLeave before releasing the target'
grep -F 'IDropTarget_Release( object->drop_target );' "$patch" >/dev/null \
    || fail 'patch 0099 releases the cached drop target'
grep -F 'object->drop_target = NULL;' "$patch" >/dev/null \
    || fail 'patch 0099 clears the cached drop target after release'
ok 'patch 0099 records provenance and drop-target cleanup shape'

zstd -dc --long=27 "$root/vendor/wine-base-5c23dd1c.tar.zst" | tar -x -C "$work/wine-src"
cd "$work/wine-src"
git init -q
git config gc.auto 0
git config user.email build@localhost
git config user.name dist
git add -A
git commit -q -m 'base 5c23dd1c'

for p in "$root"/patches/[0-9][0-9][0-9][0-9]-*.patch; do
    if head -8 "$p" | grep -q '^From: '; then
        git am --3way "$p" >/dev/null
    else
        { printf 'From: dist <build@localhost>\nDate: Thu, 01 Jan 2026 00:00:00 +0000\n'; cat "$p"; } \
            | git am --3way >/dev/null
    fi
done

git diff --quiet HEAD -- || fail 'patch application left unstaged source changes'

grep -F 'IDropTarget_DragLeave( object->drop_target );' dlls/user32/clipboard.c >/dev/null \
    || fail 'applied tree calls DragLeave before terminal leave/drop release'
release_count="$(grep -F 'IDropTarget_Release( object->drop_target );' dlls/user32/clipboard.c | wc -l | tr -d ' ')"
[ "$release_count" -ge 1 ] || fail 'applied tree releases cached drop target at least once'
null_count="$(grep -F 'object->drop_target = NULL;' dlls/user32/clipboard.c | wc -l | tr -d ' ')"
[ "$null_count" -ge 1 ] || fail 'applied tree clears cached drop target after release'
ok 'complete Wine patch stack applies cleanly with patch 0099'
