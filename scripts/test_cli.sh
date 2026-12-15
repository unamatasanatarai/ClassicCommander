#!/usr/bin/env bash
# Tests for Resources/bin/ccmd. A fake `open` records its arguments; the real app is never launched.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ccmd="$(cd "${script_dir}/.." && pwd)/Resources/bin/ccmd"

work="$(mktemp -d "${TMPDIR:-/tmp}/ccmd-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT INT TERM
work="$(cd "$work" && pwd)"

mkdir -p "$work/bin" "$work/home/dev" "$work/with space" "$work/Foo.app"
touch "$work/file.txt"
log="$work/open.log"
cat >"$work/bin/open" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$log"
EOF
chmod +x "$work/bin/open"
ln -s "$ccmd" "$work/bin/classic-commander"

failures=0
# run <expected status> <expected open args or -> <expected stderr substring or -> <dir> <command...>
run() {
    local want_status="$1" want_open="$2" want_err="$3" dir="$4"
    shift 4
    rm -f "$log"
    local status=0 err
    err="$(cd "$dir" && HOME="$work/home" PATH="$work/bin:$PATH" "$@" 2>&1 >/dev/null)" || status=$?
    local got_open="-"
    [[ -f "$log" ]] && got_open="$(<"$log")"
    if [[ "$status" != "$want_status" || "$got_open" != "$want_open" || ( "$want_err" != "-" && "$err" != *"$want_err"* ) ]]; then
        printf 'FAIL: (%s) %s\n  status %s (want %s)\n  open %q (want %q)\n  stderr %q (want *%s*)\n' \
            "$dir" "$*" "$status" "$want_status" "$got_open" "$want_open" "$err" "$want_err" >&2
        failures=$((failures + 1))
    fi
}

b="-b com.Classic.Commander --"
run 0 "$b $work"            -  "$work"           "$ccmd"
run 0 "$b $work/home/dev"   -  "$work"           "$ccmd" home/dev
run 0 "$b $work/home"       -  "$work/home/dev"  "$ccmd" ..
run 0 "$b $work/with space" -  "$work"           "$ccmd" "with space"
run 0 "$b $work/home/dev"   -  "$work"           bash -c "$ccmd ~/dev"
run 0 "$b $work/home"       -  "$work"           classic-commander home
run 0 -   -                    "$work"           "$ccmd" --help
run 1 -   "file.txt: not a directory"  "$work"   "$ccmd" file.txt
run 1 -   "nope: no such directory"    "$work"   "$ccmd" nope
run 1 -   "Foo.app: not a directory"   "$work"   "$ccmd" Foo.app
run 1 -   "classic-commander: nope"    "$work"   classic-commander nope
run 2 -   "Usage: ccmd"                "$work"   "$ccmd" home "with space"
run 2 -   "Usage: ccmd"                "$work"   "$ccmd" -x

if [[ "$failures" -ne 0 ]]; then
    printf 'ccmd: %d test(s) failed\n' "$failures" >&2
    exit 1
fi
printf '%s\n' "ccmd: all command-line tests passed"
