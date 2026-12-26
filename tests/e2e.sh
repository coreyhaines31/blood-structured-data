#!/bin/sh
# End-to-end tests for the sdcheck binary: local fixtures, and URLs served by a
# local HTTP server (tests/serve.py). Nothing here touches the public internet.
#
# Usage: tests/e2e.sh [path/to/sdcheck]   (default: ./sdcheck, built if missing)
set -u
cd "$(dirname "$0")/.."
bin=${1:-./sdcheck}
if [ ! -x "$bin" ]; then
    blood build -o "$bin" || exit 1
fi

pass=0
fail=0
tmp=$(mktemp -d)
server_pid=
cleanup() {
    [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT

# expect NAME WANT_EXIT ARGS...: runs sdcheck and checks its exit status.
expect() {
    name=$1
    want=$2
    shift 2
    "$bin" "$@" >"$tmp/out" 2>"$tmp/err"
    got=$?
    if [ "$got" -eq "$want" ]; then
        pass=$((pass + 1))
        echo "ok    $name"
    else
        fail=$((fail + 1))
        echo "FAIL  $name: exit $got, want $want"
        sed 's/^/      /' "$tmp/out" "$tmp/err"
    fi
}

# contains NAME TEXT: checks the last run's stdout and stderr hold TEXT.
contains() {
    if grep -qF -- "$2" "$tmp/out" "$tmp/err"; then
        pass=$((pass + 1))
        echo "ok    $1"
    else
        fail=$((fail + 1))
        echo "FAIL  $1: output lacks: $2"
    fi
}

# json_ok NAME WANT: checks the last run printed valid JSON whose "ok" is WANT.
json_ok() {
    if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if str(d["ok"]).lower()==sys.argv[2] else 1)' "$tmp/out" "$2"; then
        pass=$((pass + 1))
        echo "ok    $1"
    else
        fail=$((fail + 1))
        echo "FAIL  $1: stdout is not JSON with \"ok\": $2"
    fi
}

expect "article passes" 0 fixtures/article.html
contains "article summary" "PASS: 2 JSON-LD blocks, 2 entities, 0 errors, 0 warnings"
expect "@graph passes with warnings" 0 fixtures/graph.html
expect "missing fields fail" 1 fixtures/missing-fields.html
contains "missing address reported" 'LocalBusiness: missing required "address"'
expect "invalid JSON fails" 1 fixtures/invalid-json.html
contains "invalid JSON line" "invalid JSON at line 11, column 1"
expect "bad @context fails" 1 fixtures/bad-context.html
expect "no JSON-LD fails" 1 fixtures/no-jsonld.html
contains "no JSON-LD reported" "no JSON-LD found"
expect "JSON output for a pass" 0 --json fixtures/article.html
json_ok "JSON output parses (pass)" true
expect "JSON output for a failure" 1 --json fixtures/missing-fields.html
json_ok "JSON output parses (failure)" false
expect "missing file" 2 fixtures/does-not-exist.html
expect "no arguments" 2
expect "unknown option" 2 --strict fixtures/article.html
expect "help" 0 --help
contains "help text" "usage: sdcheck"
expect "version" 0 --version
contains "version text" "sdcheck 0.1.0"

python3 tests/serve.py "$tmp/port" &
server_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [ -s "$tmp/port" ] && break
    sleep 0.25
done
port=$(cat "$tmp/port" 2>/dev/null)
if [ -z "$port" ]; then
    echo "FAIL  local HTTP server did not start"
    exit 1
fi
base="http://127.0.0.1:$port"

expect "URL: article passes" 0 "$base/article.html"
contains "URL: source is the URL" "sdcheck: $base/article.html"
expect "URL: missing fields fail" 1 "$base/missing-fields.html"
expect "URL: redirect is followed" 0 "$base/redirect"
expect "URL: 404 cannot be read" 2 "$base/nope.html"
contains "URL: 404 explained" "could not fetch $base/nope.html"
expect "URL: JSON output" 1 --json "$base/no-jsonld.html"
json_ok "URL: JSON parses" false
kill "$server_pid" 2>/dev/null
wait "$server_pid" 2>/dev/null
server_pid=
expect "URL: connection refused" 2 "$base/article.html"

echo
echo "e2e: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
