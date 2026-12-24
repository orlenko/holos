#!/bin/sh
# Tests what scripts/release.sh refuses to tag, publish or merge. Everything it reaches is made here in a temporary folder:
# local Git repositories stand in for GitHub's, and small scripts for gh, the keychain, the notary, and the website's
# publisher. Nothing is signed, built, or sent anywhere.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/test-release.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

export GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
git config --global user.name Test
git config --global user.email test@example.invalid
git config --global init.defaultBranch main
git config --global advice.detachedHead false

plist=Resources/App-Info.plist
old=$(plutil -extract CFBundleShortVersionString raw -o - "$root/$plist")
new=99.0.0
key=$(plutil -extract SUPublicEDKey raw -o - "$root/$plist")

# --- Stand-ins --------------------------------------------------------------------------------------------------
bin=$work/bin
mkdir "$bin"
stub() {
    { printf '#!/bin/sh\n'; cat; } >"$bin/$1"
    chmod +x "$bin/$1"
}
stub security <<'STUB'
echo '  1) 0 "Developer ID Application: Bjola Software Inc. (LC28ZF5453)"'
STUB
stub xcrun <<'STUB'
exit 0
STUB
stub sleep <<'STUB'
exit 0
STUB
# gh, as far as release.sh uses it. $STATE/holos.json and tap.json are GitHub's check runs for a commit; when there
# is a tap.json.next, it replaces tap.json after one read. Every call goes to $STATE/calls.
stub gh <<'STUB'
echo "gh $*" >>"$STATE/calls"
filter=.
previous=
for argument in "$@"; do
    [ "$previous" != --jq ] || filter=$argument
    previous=$argument
done
case "$*" in
    "release view "*)
        [ -f "$STATE/released" ] || { echo 'release not found' >&2; exit 1; }
        jq -r "$filter" "$STATE/released" ;;
    "release create "*)
        printf '{"isDraft":false,"assets":[{"name":"VoiceIsLocal-%s.dmg","digest":"sha256:%s"}]}\n' \
            "$NEW" "$(shasum -a 256 "$4" | cut -d' ' -f1)" >"$STATE/released" ;;
    "repo clone "*) git clone --quiet "$STATE/tap.git" "$4" ;;
    "api repos/orlenko/holos/commits/"*/check-runs*) jq -r "$filter" "$STATE/holos.json" ;;
    "api repos/orlenko/homebrew-tap/commits/"*/check-runs*)
        jq -r "$filter" "$STATE/tap.json"
        [ ! -f "$STATE/tap.json.next" ] || mv "$STATE/tap.json.next" "$STATE/tap.json" ;;
    "api repos/orlenko/homebrew-tap/contents/"*)
        git -C "$STATE/tap.git" show main:Casks/voiceislocal.rb | base64 ;;
    "pr view "*) exit 1 ;;
    "pr create "*) ;;
    "pr merge "*) git -C "$STATE/tap.git" update-ref refs/heads/main "refs/heads/$3" ;;
    *) echo "unexpected: gh $*" >&2; exit 1 ;;
esac
STUB

# Every command below runs with this PATH, never through a login or interactive shell or zsh, whose startup files can
# put the real gh first. Should a real tool run all the same, it has no credentials, and Git reaches only local folders.
PATH=$bin:$PATH
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN ENV BASH_ENV DEVELOPER_ID NOTARY_PROFILE BUILD
export PATH GH_CONFIG_DIR="$work/no-gh-login" GH_HOST=example.invalid GH_PROMPT_DISABLED=1
export GIT_ALLOW_PROTOCOL=file GIT_TERMINAL_PROMPT=0
stand_ins_only() {
    for tool in gh security xcrun sleep; do
        [ "$(/bin/sh -c "command -v $tool")" = "$bin/$tool" ] \
            || { printf 'test-release: %s is not the stand-in; stopped.\n' "$tool" >&2; exit 1; }
    done
}
stand_ins_only

# runs NAME STATUS CONCLUSION...: GitHub's answer for a commit's check runs, oldest first.
runs() {
    printf '{"check_runs":['
    separator=
    minute=10
    while [ $# -gt 0 ]; do
        printf '%s{"name":"%s","status":"%s","conclusion":"%s","started_at":"2030-01-01T00:%s:00Z","app":{"slug":"github-actions"}}' \
            "$separator" "$1" "$2" "$3" "$minute"
        separator=,
        minute=$((minute + 1))
        shift 3
    done
    printf ']}\n'
}

# A clone whose origin has the version change merged, ready for the run that tags and publishes it.
prepare() {
    STATE=$work/$1
    NEW=$new
    export STATE NEW
    clone=$STATE/clone
    mkdir -p "$STATE" "$clone/scripts" "$clone/Resources" "$clone/Sources/HolosCLI"
    git init --quiet --bare "$STATE/origin.git"
    git init --quiet "$clone"
    cp "$root/$plist" "$root/Resources/CLI-Info.plist" "$clone/Resources/"
    cp "$root/Sources/HolosCLI/Holos.swift" "$clone/Sources/HolosCLI/"
    cp "$root/scripts/release.sh" "$clone/scripts/"
    # The real list of owner-run items, so a change to AGENTS.md that hides it from release.sh fails here.
    cp "$root/AGENTS.md" "$clone/"
    printf '.build/\nbuild/\n' >"$clone/.gitignore"
    # The build: a file for the DMG, different each time, and an appcast offering it.
    cat >"$clone/scripts/release-app.sh" <<'BUILD'
#!/bin/sh
mkdir -p build/release
echo build >>"$STATE/builds"
echo "$1, build $(wc -l <"$STATE/builds")" >"build/release/VoiceIsLocal-$1.dmg"
printf '<enclosure url="https://example.invalid/VoiceIsLocal-%s.dmg" length="%s"/>\n' "$1" \
    "$(stat -f %z "build/release/VoiceIsLocal-$1.dmg")" >build/release/appcast.xml
BUILD
    chmod +x "$clone/scripts/release-app.sh"
    sparkle=$clone/.build/artifacts/sparkle/Sparkle/bin
    mkdir -p "$sparkle"
    printf '#!/bin/sh\necho "%s"\n' "$key" >"$sparkle/generate_keys"
    printf '#!/bin/sh\nexit 0\n' >"$sparkle/sign_update"
    # The website's publisher; it refuses to publish while $STATE/site-down exists.
    cat >"$STATE/publisher" <<'SITE'
#!/bin/sh
echo "site $*" >>"$STATE/calls"
case "$*" in *--dry-run*) ;; *) [ ! -f "$STATE/site-down" ] ;; esac
SITE
    chmod +x "$sparkle/generate_keys" "$sparkle/sign_update" "$STATE/publisher"
    printf '## What'"'"'s new\n\n- Something.\n' >"$STATE/notes.md"
    git -C "$clone" add -A
    git -C "$clone" commit --quiet -m "Before"
    git -C "$clone" remote add origin "$STATE/origin.git"
    git -C "$clone" switch --quiet -c "release/v$new"
    sed -i '' "s|<string>$old</string>|<string>$new</string>|" "$clone/$plist" "$clone/Resources/CLI-Info.plist"
    sed -i '' "s|version: \"$old\"|version: \"$new\"|" "$clone/Sources/HolosCLI/Holos.swift"
    git -C "$clone" commit --quiet -am "Set the version to $new"
    version_commit=$(git -C "$clone" rev-parse HEAD)
    git -C "$clone" switch --quiet main
    git -C "$clone" merge --quiet --no-ff -m "Merge the version" "release/v$new"
    git -C "$clone" push --quiet origin main

    git init --quiet "$STATE/tap"
    mkdir "$STATE/tap/Casks"
    printf 'cask "voiceislocal" do\n  version "%s"\n  sha256 "0"\nend\n' "$old" >"$STATE/tap/Casks/voiceislocal.rb"
    git -C "$STATE/tap" add -A
    git -C "$STATE/tap" commit --quiet -m "Cask"
    git clone --quiet --bare "$STATE/tap" "$STATE/tap.git"

    : >"$STATE/calls"
    : >"$STATE/builds"
    runs checks completed success tests completed success >"$STATE/holos.json"
    runs build-test completed success audit completed success >"$STATE/tap.json"
}

# release [OPTION...]: the run that tags, builds and publishes, without a terminal.
release() {
    status=0
    SITE_PUBLISHER="$STATE/publisher" "$clone/scripts/release.sh" "$new" --notes "$STATE/notes.md" "$@" \
        >"$STATE/out" 2>&1 </dev/null || status=$?
}
# release_checked: the same, by someone who then tries the build and confirms it.
release_checked() {
    release
    release --smoke-passed "$(dmg_start)"
}
# release_typing TEXT: the same in a terminal, where TEXT is typed.
release_typing() {
    status=0
    SITE_PUBLISHER="$STATE/publisher" python3 -c '
import os, pty, subprocess, sys
ours, theirs = pty.openpty()
os.write(ours, sys.argv[1].encode() + b"\n")
sys.exit(subprocess.run(sys.argv[2:], stdin=theirs, timeout=60).returncode)
' "$1" "$clone/scripts/release.sh" "$new" --notes "$STATE/notes.md" >"$STATE/out" 2>&1 || status=$?
}
# The start of the SHA-256 of the DMG that is built, which confirms its smoke check.
dmg_start() { shasum -a 256 "$clone/build/release/VoiceIsLocal-$new.dmg" | cut -c1-12; }

failures=0
shown=
bad() {
    printf 'FAIL %s: %s\n' "$name" "$*" >&2
    # The run's output once per case.
    [ "$shown" = "$STATE" ] || sed 's/^/    | /' "$STATE/out" >&2
    shown=$STATE
    failures=$((failures + 1))
}
tagged() { git -C "$STATE/origin.git" rev-parse --quiet --verify "refs/tags/v$new^{commit}" 2>/dev/null; }
called() { grep -q "^$1" "$STATE/calls"; }

# refused NAME TEXT: nothing was tagged, and the message has TEXT.
refused() {
    [ "$status" -ne 0 ] || bad "the release went ahead"
    [ -z "$(tagged)" ] || bad "v$new was pushed"
    grep -Fq "$1" "$STATE/out" || bad "the message does not say '$1'"
}
# unpublished TEXT: nothing went to GitHub's releases, the website or the cask, and the message has TEXT.
unpublished() {
    [ "$status" -ne 0 ] || bad "the release says it succeeded"
    ! called 'gh release create' || bad "the GitHub release was created"
    ! called 'site ' || bad "the website's publisher ran"
    ! called 'gh pr ' || bad "the cask was touched"
    grep -Fq -- "$1" "$STATE/out" || bad "the message does not say '$1'"
}
published() {
    [ "$status" -eq 0 ] || bad "exit $status"
    called "gh release create v$new " || bad "no GitHub release was created"
    called "site $new .*/build/release\$" || bad "the website's publisher did not run"
    called 'gh pr merge ' || bad "the cask was not merged"
}
built_times() { [ "$(wc -l <"$STATE/builds")" -eq "$1" ] || bad "built $(wc -l <"$STATE/builds") times, not $1"; }
# cask_refused TEXT: the cask was left alone, and the message has TEXT.
cask_refused() {
    [ "$status" -ne 0 ] || bad "the release says it succeeded"
    ! called 'gh pr merge' || bad "the cask pull request was merged"
    grep -Fq "$1" "$STATE/out" || bad "the message does not say '$1'"
}

# --- Cases ------------------------------------------------------------------------------------------------------
name="the version pull request"
prepare version
status=0
(cd "$clone" && SITE_PUBLISHER="$STATE/publisher" scripts/release.sh patch) >"$STATE/out" 2>&1 || status=$?
[ "$status" -eq 0 ] || bad "exit $status"
called "gh pr create .*--title Set the version to 99.0.1 " || bad "no version pull request was opened"
# The review-record check reads this line, and the pull request cannot merge without it.
[ "$(tail -1 "$STATE/calls")" = "Tier: Release; triggers: none" ] || bad "its description does not end with the Tier line"

name="green checks"
prepare green
runs build-test queued null audit in_progress null >"$STATE/tap.json"
runs build-test completed success audit completed success >"$STATE/tap.json.next"
release_checked
[ "$status" -eq 0 ] || bad "exit $status"
[ "$(tagged)" = "$version_commit" ] || bad "v$new is not the version commit"
called 'site ' || bad "the website's publisher did not run"
called "gh pr merge voiceislocal-$new .*--match-head-commit [0-9a-f]\{40\}" || bad "the cask was not merged at its checked commit"
[ ! -f "$STATE/tap.json.next" ] || bad "the cask was merged without looking at its checks"

name="running again after a failure"
rm -rf "$STATE/released"
: >"$STATE/calls"
echo '{"check_runs":[]}' >"$STATE/holos.json"
release
[ "$status" -eq 0 ] || bad "a tag already pushed is not published again: exit $status"

name="a failed check"
prepare failed
runs checks completed success tests completed failure >"$STATE/holos.json"
release
refused "tests: failure"

name="a check that failed, then passed when run again"
prepare rerun
runs checks completed success tests completed failure tests completed success >"$STATE/holos.json"
release_checked
[ "$status" -eq 0 ] || bad "exit $status"

name="a check that passed, then failed when run again"
prepare rerun-failed
runs checks completed success tests completed success tests completed failure >"$STATE/holos.json"
release
refused "tests: failure"

name="a cancelled check"
prepare cancelled
runs checks completed success tests completed cancelled >"$STATE/holos.json"
release
refused "tests: cancelled"

name="a check still running"
prepare running
runs checks completed success tests in_progress null >"$STATE/holos.json"
release
refused "tests: still running"

name="no checks"
prepare none
echo '{"check_runs":[]}' >"$STATE/holos.json"
release
refused "tests: no run"

name="main moved on"
prepare moved
echo later >"$clone/later.txt"
git -C "$clone" add later.txt
git -C "$clone" commit --quiet -m "A fix merged too late"
git -C "$clone" push --quiet origin main
release
refused "A fix merged too late"

name="the tap reports no checks"
prepare tap-none
echo '{"check_runs":[]}' >"$STATE/tap.json"
release_checked
cask_refused "no checks"

name="the tap's checks fail"
prepare tap-failed
runs build-test completed success audit completed cancelled >"$STATE/tap.json"
release_checked
cask_refused "audit: cancelled"

name="a build nobody confirmed"
prepare "it's unconfirmed"
release
unpublished "/scripts/release.sh' $new --notes "
[ "$(tagged)" = "$version_commit" ] || bad "v$new is not the version commit"
for text in "1. Dictate into a terminal" "4. Leave the app idle" "/clone/build/release/VoiceIsLocal-$new.dmg"; do
    grep -Fq "$text" "$STATE/out" || bad "it does not show '$text'"
done
! grep -Fq "Owner decisions" "$STATE/out" || bad "it shows more of AGENTS.md than the list"
[ "$(git -C "$clone" symbolic-ref --short HEAD)" = main ] || bad "the clone was left on the tag"
release
unpublished "--smoke-passed $(dmg_start)"

name="the command it prints, run from another folder"
command=$(tail -1 "$STATE/out")
status=0
stand_ins_only
case "$command" in
    "SITE_PUBLISHER='$work/"*) ;;
    *) printf 'test-release: the printed command does not name the stand-in publisher; not running it: %s\n' "$command" >&2; exit 1 ;;
esac
(cd / && /bin/sh -c "$command") >"$STATE/out" 2>&1 </dev/null || status=$?
published
built_times 1

name="a confirmation of another build"
prepare rebuilt
release
earlier=$(dmg_start)
rm "$clone/build/release/appcast.xml"
release
built_times 2
unpublished "--smoke-passed $(dmg_start)"
release --smoke-passed "$earlier"
unpublished "'$earlier' is not the start"
release --smoke-passed "$(dmg_start | cut -c1-11)"
unpublished "12 characters or more"
release
unpublished "nobody has confirmed"

name="a build made after a confirmed one"
touch "$STATE/site-down"
release --smoke-passed "$(dmg_start)"
rm "$STATE/released" "$clone/build/release/appcast.xml"
: >"$STATE/calls"
release
built_times 3
unpublished "nobody has confirmed"

name="a confirmation before the build"
prepare early
release --smoke-passed 0123456789ab
refused "confirms a finished build"
built_times 0

name="the website failing after the confirmation"
prepare site-down
touch "$STATE/site-down"
release_checked
[ "$status" -ne 0 ] || bad "the release says it succeeded"
called "gh release create v$new " || bad "no GitHub release was created"
rm "$STATE/site-down"
release
published
built_times 1

name="typing the confirmation in a terminal"
prepare typed
release_typing yes
unpublished "'yes' is not the start"
release_typing ''
unpublished "nobody has confirmed"
release_typing "$(dmg_start)"
published
built_times 1

name="building without publishing"
prepare no-publish
release --no-publish
[ "$status" -eq 0 ] || bad "exit $status"
grep -Fq "Not published (--no-publish)" "$STATE/out" || bad "it does not say that nothing was published"
! grep -Fq "smoke" "$STATE/out" || bad "it asks for the smoke check"
release --no-publish --smoke-passed "$(dmg_start)"
unpublished "leave out --no-publish"

name="a DMG whose SHA-256 cannot be computed"
prepare no-hash
release
start=$(dmg_start)
real_path=$PATH
mkdir "$STATE/broken"
PATH=$STATE/broken:$real_path
# No output, a cut hash, and 64 characters that are not a hash; the last one is right once, then fails, which is the
# file going bad while the question stands.
for body in 'exit 1' 'exit 0' 'echo "0123456789abcdef  x"' 'printf "%064d  x\n" 0 | tr 0 g' \
    '[ ! -f "$0.used" ] || exit 1; : >"$0.used"; exec /usr/bin/shasum "$@"'; do
    printf '#!/bin/sh\n%s\n' "$body" >"$STATE/broken/shasum"
    chmod +x "$STATE/broken/shasum"
    case "$body" in
        *used*) release_typing "$start" ;;
        *)
            release --smoke-passed "$start"
            unpublished "SHA-256"
            release
            ;;
    esac
    unpublished "stopped before publishing"
    [ ! -e "$clone/build/release/VoiceIsLocal-$new-smoke-passed" ] || bad "a confirmation was saved"
done
PATH=$real_path

name="no list of items"
prepare no-list
echo "Nothing to try." >"$clone/AGENTS.md"
git -C "$clone" commit --quiet -am "Drop the list"
git -C "$clone" push --quiet origin main
git -C "$clone" tag -a "v$new" -m "Tagged" "$version_commit"
git -C "$clone" push --quiet origin "v$new"
release
unpublished 'no "Owner-run items" list'

name="the workflow's job names"
STATE=$work/names
mkdir "$STATE"
: >"$STATE/out"
required=$(sed -n 's/^required_checks="\(.*\)"$/\1/p' "$root/scripts/release.sh")
[ -n "$required" ] || bad "release.sh has no required_checks"
for check in $required; do
    grep -q "^  $check:\$" "$root/.github/workflows/ci.yml" || bad "ci.yml has no job $check"
done

[ "$failures" -eq 0 ] || { printf '%s failed.\n' "$failures" >&2; exit 1; }
printf 'release.sh: every case passed.\n'
