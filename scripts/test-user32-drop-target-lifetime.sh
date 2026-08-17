#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
patch="$root/patches/0099-user32-Release-drop-target-at-the-end-of-drag_drop_d.patch"
base="$root/vendor/wine-base-5c23dd1c.tar.zst"

fail() { printf 'not ok - %s\n' "$*" >&2; exit 1; }
ok() { printf 'ok - %s\n' "$*"; }

[ -f "$patch" ] || fail "missing user32 drop-target lifetime patch"
[ -f "$base" ] || fail "missing pinned Wine source archive"

grep -q '^From: Zhou Zhang <zhangzhou@uniontech.com>$' "$patch" \
    || fail "upstream author is not preserved"
grep -q '^Date: Fri, 17 Jul 2026 15:22:15 +0800$' "$patch" \
    || fail "upstream author date is not preserved"
grep -q '^Subject: \[PATCH\] user32: Release drop target at the end of drag_drop_drop and$' "$patch" \
    || fail "upstream subject first line is not preserved"
grep -q '^ drag_drop_leave\.$' "$patch" \
    || fail "upstream subject continuation is not preserved"
ok "preserves upstream mail authorship and subject"

# Main path: drag_drop_leave must notify, release, and clear a retained target
# before releasing the retained data object.
grep -q '^+    if (!(object = get_data_object( TRUE ))) return;$' "$patch" \
    || fail "leave path does not keep the upstream no-object return"
grep -q '^+        IDropTarget_DragLeave( object->drop_target );$' "$patch" \
    || fail "leave path does not notify the retained drop target"
grep -q '^+        IDropTarget_Release( object->drop_target );$' "$patch" \
    || fail "leave path does not release the retained drop target"
grep -q '^+        object->drop_target = NULL;$' "$patch" \
    || fail "leave path does not clear the retained drop target pointer"
ok "covers drag_drop_leave retained-target cleanup"

# Edge path: drag_drop_drop must no longer release the target immediately after
# DragLeave, because later drop-file/data-object work still runs before final
# drop-target cleanup.
grep -q '^-        IDropTarget_Release( object->drop_target );$' "$patch" \
    || fail "drop path does not remove the early release"
grep -q '^-        object->drop_target = NULL;$' "$patch" \
    || fail "drop path does not remove the early pointer clear"
grep -q '^+     if (object->drop_target)$' "$patch" \
    || fail "drop path does not add the upstream final guarded release"
ok "covers delayed drop-path release after drop processing"

# Error/empty path: the patch must apply cleanly to the pinned source archive;
# this catches context drift around the get_data_object(FALSE) error path and
# ensures the new cleanup is not merely text in an unrelated patch.
tmp_parent="$root/.test-tmp"
mkdir -p "$tmp_parent"
tmp="$(TMPDIR="$tmp_parent" mktemp -d "$tmp_parent/user32-drop-target.XXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/src"
zstd -dc --long=27 "$base" | tar -C "$tmp/src" --strip-components=1 -xf -
(
    cd "$tmp/src"
    git init -q
    git config user.email test@example.invalid
    git config user.name test
    git add dlls/user32/clipboard.c
    git commit -q -m base-user32
    git apply --check "$patch"
)
ok "applies cleanly to pinned Wine user32 source context"

printf 'ok - user32 drop-target lifetime patch invariants: 4 checks\n'
