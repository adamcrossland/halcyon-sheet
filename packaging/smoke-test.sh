#!/usr/bin/env bash
# Starts an unzipped Halcyon package the way a player would and checks that it works:
# the roster page, its scripts and icon, and a filled-in PDF for the sample runner.
#
#   packaging/smoke-test.sh <unzipped Halcyon folder>
#
# Used by .github/workflows/build.yml. Runs on macOS, Linux and Git Bash on Windows.
set -euo pipefail

app_dir=$(cd "$1" && pwd)
repo_dir=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
log="$work/halcyon.log"
pid=""

cleanup() {
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT

fail() {
    echo "SMOKE TEST FAILED: $*" >&2
    echo "----- app output -----" >&2
    cat "$log" >&2 || true
    exit 1
}

# Use a private copy of the sample runner so nothing touches real character files.
mkdir -p "$work/characters"
cp "$repo_dir"/tests/smoke/characters/*.json "$work/characters/"
id=$(basename "$(ls "$work"/characters/*.json | head -n 1)" .json)

export HALCYON_NO_BROWSER=1
export Halcyon__DataDirectory="$work/characters"

if [[ -f "$app_dir/Halcyon.exe" ]]; then
    "$app_dir/Halcyon.exe" >"$log" 2>&1 &
else
    # Start it through the launcher players use, as if it had just been downloaded.
    if [[ "$(uname)" == "Darwin" ]]; then
        xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$app_dir/Halcyon" || true
        echo "Architecture: $(lipo -archs "$app_dir/Halcyon")"
    fi
    bash "$app_dir/Start Halcyon.command" >"$log" 2>&1 </dev/null &
fi
pid=$!

url=""
for _ in $(seq 1 60); do
    url=$(sed -n 's/.*Running at \(http[^ ]*\).*/\1/p' "$log" | tr -d '\r' | head -n 1)
    [[ -n "$url" ]] && break
    kill -0 "$pid" 2>/dev/null || fail "the app exited during startup"
    sleep 1
done
[[ -n "$url" ]] || fail "the app didn't start within 60 seconds"
echo "App is running at $url"

if [[ "$(uname)" == "Darwin" ]]; then
    codesign --verify "$app_dir/Halcyon" || fail "Halcyon isn't signed"
    echo "Signature: OK"
fi

check() {   # check <path> <description> [text the response must contain]
    local body="$work/body"
    local status
    status=$(curl -s -o "$body" -w '%{http_code}' "$url$1") || fail "$2: request failed"
    [[ "$status" == "200" ]] || fail "$2: HTTP $status for $1"
    if [[ $# -ge 3 ]]; then grep -q "$3" "$body" || fail "$2: '$3' not found in $1"; fi
    echo "$2: OK"
}

check "/" "Roster page" "Dace Holloway"
cp "$work/body" "$work/page.html"
check "/_framework/blazor.web.js" "Blazor script"
check "/favicon.ico" "Icon"

# Fetch each stylesheet and script the page links to, the way a browser does: by its fingerprinted
# name and asking for each compression. A compressed variant that the server lists but can't find
# comes back empty, which leaves the app unstyled.
links=$(grep -oE '(href|src)="[^":]+\.(css|js)"' "$work/page.html" | sed -E 's/^(href|src)="//; s/"$//')
[[ -n "$links" ]] || fail "the roster page links no stylesheets or scripts"
for link in $links; do
    for encoding in br gzip identity; do
        size=$(curl -s -o /dev/null -w '%{http_code} %{size_download}' -H "Accept-Encoding: $encoding" "$url/$link")
        [[ "$size" =~ ^200\ [1-9] ]] || fail "$link with $encoding encoding: got HTTP status and size '$size'"
    done
    echo "$link (br, gzip, plain): OK"
done
check "/characters/$id/sheet.pdf" "Filled-in PDF" "%PDF"

pdf_size=$(wc -c <"$work/body" | tr -d ' ')
[[ "$pdf_size" -gt 10000 ]] || fail "the PDF is only $pdf_size bytes"
echo "PDF size: $pdf_size bytes"
echo "Smoke test passed."
