#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
patch="$root/patches/0099-user32-release-drop-target-at-drag-drop-end.patch"
archive="$root/vendor/wine-base-5c23dd1c.tar.zst"
expected_base='b5db6491a1f0738baf8a9b824e8c41731cf115a46c457bac7f4efbee7b2bcd22'
expected_result='ebd54e80e9c1ec2cb741b30f678c3042ae1e10ce11414e14977e9fcd40179f3b'

tmp="$(mktemp -d "${TMPDIR:-/tmp}/ableton-user32-drop-target.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
    printf 'not ok - %s\n' "$*" >&2
    exit 1
}

[ -r "$patch" ] || fail "missing Wine drop-target backport: ${patch#$root/}"
[ -r "$archive" ] || fail "missing vendored Wine base: ${archive#$root/}"
grep -qF 'Upstream-commit: 8ca473d0c6aa3b2d2711de4b6d24fe2c85fa6c48' "$patch" \
    || fail 'backport does not identify the exact upstream Wine commit'

tar -C "$tmp" -I zstd -xf "$archive"
source_file="$(find "$tmp" -path '*/dlls/user32/clipboard.c' -type f -print -quit)"
[ -n "$source_file" ] || fail 'vendored Wine base has no dlls/user32/clipboard.c'

base_sum="$(sha256sum "$source_file" | awk '{print $1}')"
[ "$base_sum" = "$expected_base" ] \
    || fail "unexpected Wine 11.13 clipboard.c base: $base_sum"

source_root="${source_file%/dlls/user32/clipboard.c}"
git -C "$source_root" apply --check "$patch" \
    || fail 'drop-target backport does not apply cleanly to the vendored Wine base'
git -C "$source_root" apply "$patch"

result_sum="$(sha256sum "$source_file" | awk '{print $1}')"
[ "$result_sum" = "$expected_result" ] \
    || fail "patched clipboard.c differs from upstream Wine commit 8ca473d0: $result_sum"

printf 'ok - Wine drop-target backport exactly reproduces upstream 8ca473d0\n'
