# Releasing Voice is Local

Voice is Local ships as a direct download: a DMG with the app, signed with a Developer ID certificate and notarized by
Apple. `scripts/release-app.sh` builds it. It writes only to `build/release/`; it never touches
`build/VoiceIsLocal.app` and never installs, launches, or quits the app.

Facts about Apple's programs, prices, and forms below come from general knowledge, not from a page checked while
writing this. Where a step says **check on developer.apple.com, as of 2026-09**, confirm it there before you rely on
it.

## Build identity

Both packaging scripts record the source revision and build time in UTC in `Info.plist`; About shows them above
the credits. The revision has a `-dirty` suffix when the checkout has changed or untracked files. The metadata
is captured before compilation. A local build uses `git rev-list --count HEAD` as `CFBundleVersion`, so a new
commit changes the number; a release keeps the explicit `BUILD` value described below. The marketing version
comes from `Resources/App-Info.plist` locally, or `VERSION` for a release. Source exports without
Git metadata retain the template build number locally and identify their source as `source-export`;
a release still uses its explicit `BUILD` value.

## One-time setup

Do these once, in this order.

### 1. Enroll in the Apple Developer Program as an organization

The name users see in Gatekeeper and in the notarization record is the enrolled legal entity. To show
**Bjola Software Inc.**, enroll the corporation, not yourself. **Check on developer.apple.com, as of 2026-09.**

What the organization enrollment needs:

- **A D-U-N-S Number** for Bjola Software Inc. It is free. Apple's enrollment flow has a lookup
  (developer.apple.com/enroll/duns-lookup) that finds an existing number or starts a request. A new number from
  Dun & Bradstreet can take several business days, up to about two weeks, and Apple may take a few more days to see
  it. The legal name and address on the D-U-N-S record must match what you enter at Apple.
- **Legal binding authority**: you must be the owner or an officer who can sign agreements for the company.
- **A public company website** on the company's domain, and an Apple Account that uses **an email address on that
  domain**, not a personal address such as Gmail.
- Apple may **call to verify** your identity and authority.
- **Fee**: US$99 per year (or the local equivalent), the same as an individual membership.

Where to click: developer.apple.com/programs/enroll → Start your enrollment (or the Apple Developer app on a Mac or
iPhone) → sign in with the company-domain Apple Account → choose **Company / Organization** → enter the D-U-N-S
Number and legal details → pay once Apple approves the entity.

Once enrolled, the certificate reads `Developer ID Application: Bjola Software Inc. (TEAMID)`, and Gatekeeper and
notarization show that name.

**Alternative:** enroll as an individual now (no D-U-N-S, usually approved within a day or two; the name shown to
users is your legal name), then ask Apple Developer Support to convert the membership to an organization later.
Converting means new Developer ID certificates in the company's name. macOS keys permissions to the bundle ID and
the Team ID in the signature (see [What users see](#what-users-see)): if the conversion changes the Team ID, users
grant Microphone, Accessibility, and Screen & System Audio Recording once more after that update. Ask Apple whether the Team ID
stays. **Check on developer.apple.com, as of 2026-09.**

### 2. Create a Developer ID Application certificate

Only the **Developer ID Application** type passes Gatekeeper outside the Mac App Store ("Apple Development" and
"Apple Distribution" certificates do not). In an organization, creating Developer ID certificates is limited to the
Account Holder (and possibly Admins Apple has granted access). **Check on developer.apple.com, as of 2026-09.**

Either way puts the certificate and its private key in your login keychain:

- **Xcode:** Xcode → Settings… → Accounts → add the Apple Account → select the team (Bjola Software Inc.) →
  **Manage Certificates…** → **+** → **Developer ID Application**.
- **Website:** Keychain Access → Keychain Access menu → Certificate Assistant → **Request a Certificate From a
  Certificate Authority…** → your email, common name, "Saved to disk" → save the `.certSigningRequest`. Then
  developer.apple.com/account → Certificates, IDs & Profiles → Certificates → **+** → **Developer ID Application** →
  upload the request → download the `.cer` and double-click it to add it to the keychain.

Then back it up: Keychain Access → login → My Certificates → right-click the Developer ID Application certificate →
Export… → `.p12` with a strong password, stored somewhere safe. The private key exists only on this Mac; without the
backup, a lost Mac means a new certificate. A new certificate from the same team keeps the same Team ID, so the app's
code-signing identity (bundle ID plus Team ID) and users' permissions stay valid.

### 3. Find the identity string

```sh
security find-identity -v -p codesigning
```

The line to use looks like `1) ABCDEF… "Developer ID Application: Bjola Software Inc. (TEAMID)"`. The quoted text is
the `DEVELOPER_ID` value; `TEAMID` is your 10-character Team ID (also under developer.apple.com/account →
Membership details).

### 4. Store notarization credentials

`notarytool` needs credentials; store them once in the keychain under a profile name.

With an app-specific password (simplest):

1. account.apple.com → sign in with the developer Apple Account → **Sign-In and Security** →
   **App-Specific Passwords** → **+** → name it "notarytool" → copy the password.
2. Store it (the command prompts for the password):

   ```sh
   xcrun notarytool store-credentials voiceislocal-notary --apple-id you@your-company-domain --team-id TEAMID
   ```

With an App Store Connect API key instead (no personal password involved; good for CI later): App Store Connect →
Users and Access → Integrations → **Team Keys** → **+** (Developer access is enough) → download the `.p8` once, note
the Key ID and Issuer ID, then:

```sh
xcrun notarytool store-credentials voiceislocal-notary --key AuthKey_KEYID.p8 --key-id KEYID --issuer ISSUER-UUID
```

## Each release

Voice is Local is licensed under the GPL, version 3 or later. Every build given or sold to anyone must have its
exact source available, so a signed release is built only from a clean checkout of a pushed tag.

### With the script

On the Mac that holds the Developer ID key, in its own session (not over SSH, so the keychain can ask), on a clean
`main`. `main` takes changes only through pull requests, so a release takes two runs with a merge between them:

```sh
./scripts/release.sh            # the next patch version, 1.0.2 → 1.0.3: opens its pull request
./scripts/release.sh minor      # 1.0.2 → 1.1.0; also major, or an exact version such as 1.2.0
./scripts/release.sh 1.0.3 --notes ~/notes-1.0.3.md   # after that pull request is merged: tag, build, ask, publish
./scripts/release.sh 1.0.3 --notes ~/notes-1.0.3.md --smoke-passed <sha>   # publish the build that was tried
./scripts/release.sh 1.0.3      # after a failure: resume (build again only if the build did not finish)
./scripts/release.sh 1.0.3 --no-publish       # tag and build without publishing
```

Keep the notes file outside the clone: the script needs a clean working tree. It holds the release's `## What's new` section: Markdown bullets, which the website shows too, so they keep to
what its publisher accepts (bold, italic, `code`, and `[text](https://…)` links; no headings inside, nested or
numbered lists, HTML, bare URLs, images, or code blocks).

`scripts/release.sh` stops before changing anything when the signing identity is not in the keychain, the Sparkle
key in the keychain is missing or is not `SUPublicEDKey` (see "Updates"), or the working tree is not clean.

The first run also stops when `main` is not checked out or has commits `origin/main` lacks, or has nothing new
since the last release tag. Otherwise it fast-forwards `main`, sets the version in the three places below, and
checks that the change touches only those three lines. It commits "Set the version to X" on a new branch
`release/vX`, pushes the branch, and opens a pull request for it with `gh`. Merge it by any method.

The second run, given the version that `origin/main` now has, takes the newest commit on `origin/main` that changed
the version line. It stops, and tags nothing, when:

- `origin/main` has changes that commit lacks: the release would leave them out, so it lists them. Open the next
  version to include them;
- a job of `.github/workflows/ci.yml` (`checks`, `tests`) has not succeeded on that commit. A job still running
  counts as not succeeded; wait for it and run the script again.

Then it tags the commit `vX`, pushes the tag, and runs `scripts/release-app.sh` with the identity, the
`voiceislocal-notary` profile, and `BUILD` set to the number of release tags (1.0.0 was build 1, 1.0.1 build 2).
`DEVELOPER_ID`, `NOTARY_PROFILE`, and `BUILD` override those defaults. If the build or notarization fails after the
tag is pushed, fix the cause and run it again with the same version: the tag exists, so it builds that tag without a
new commit.

Before anything is published, someone has to try that exact build. The script lists the owner-run items of `AGENTS.md`
"Review and tests" with the DMG's path and SHA-256:

- **In a terminal** it waits. Install the app from that DMG, go through the items, and type the first 12 or more
  characters of the SHA-256, which the script shows. Any other answer stops it, unpublished.
- **Without a terminal**, as when an agent runs it, it exits with an error, unpublished, and prints the command that
  goes on: the same one with `--smoke-passed <sha>`. Run that once every item has passed.

The confirmation belongs to the DMG file, not to the version. It is saved next to the DMG, so a later run that resumes
publishing does not ask again; a DMG built again needs its own. If an item fails, do not confirm: fix the cause and
release a new version, since the tag already names this one's source. No option publishes without the confirmation.
Running the script again for a version published before it asked, or whose saved confirmation is gone, asks once.

Then it publishes, each step skipped when it is already done, so a run that stopped can be run again with the same
version. A finished build (the DMG stapled, and an appcast offering it that verifies with the Sparkle key) is not built
again: the website refuses a different file under a published name. If the GitHub release already has the DMG but
`build/release` no longer holds that finished build, the script stops instead of rebuilding; a rebuilt release needs
a new version number. The GitHub release is public before the site and the cask are updated, so if a later step
stops, run it again soon:

1. **GitHub release** `v<version>`: the notes, then the install steps and the SHA-256, with the DMG attached. Before
   it, the website's publisher checks everything in a dry run, the notes included, so a release it would refuse is not
   published anywhere.
2. **voiceislocal.com**: `scripts/publish-release.sh` from a clone of
   [orlenko/voiceislocal.com](https://github.com/orlenko/voiceislocal.com) next to this one (`SITE_PUBLISHER`
   overrides the path). It checks the DMG (notarized, stapled, signed by Bjola Software Inc., GitHub's asset digest)
   and the appcast (both EdDSA signatures, a build above the live feed's), uploads the DMG, updates and deploys the
   pages, checks the DMG link and SHA-256 on the live pages, then publishes the appcast, and comments its record on
   the site's release pull request. It needs the tailnet (`ssh root@simple-sites-tor2`), `gh` with push access to the
   site's repository, `jq`, and Python 3.11+ with `cryptography`; see that repository's README, "Releases".
   It deploys only this release's page change. If the site's main holds another merged change that is not deployed
   yet, or the live site is not a commit on its main, it stops before the deploy and says it needs the owner's
   approval: the DMG is uploaded and the page change merged, but the pages and the appcast are not live, so the
   app's update check does not offer the release yet. Do not work around this stop. Ask the owner (or the website's
   agent) to deploy the site, then run `./scripts/release.sh <version>` again; it finishes the site and then the cask.
3. **Homebrew cask**: `version` and `sha256` of `Casks/voiceislocal.rb` in
   [orlenko/homebrew-tap](https://github.com/orlenko/homebrew-tap), through a pull request it merges once the
   tap's `build-test` and `audit` jobs succeeded on it. When they fail, or none are reported within 2 minutes, the
   script stops with the pull request open; run it again once the cause is fixed.

`--no-publish` stops after the build (it still refuses to rebuild a version whose DMG is on GitHub). Without `--notes`, publishing needs the GitHub release to exist already; the
script checks this, the `gh` CLI and the publisher before it tags or builds anything.

### By hand

1. Set the version in `Resources/App-Info.plist` (or pass `VERSION` below), and the same version in
   `Resources/CLI-Info.plist` and in `voiceislocal --version` (`Sources/HolosCLI/Holos.swift`), which `VERSION`
   does not change; commit, and push.
2. Once both jobs of `.github/workflows/ci.yml` succeeded on that commit, tag it `v<version>` and push the tag before
   building:

   ```sh
   git tag v1.0.0
   git push origin v1.0.0
   ```

3. Build from a clean working tree with `HEAD` at that tag (`git status` shows nothing, untracked files included;
   ignored folders such as `build/` and `.build/` do not count):

```sh
DEVELOPER_ID="Developer ID Application: Bjola Software Inc. (TEAMID)" \
NOTARY_PROFILE=voiceislocal-notary \
VERSION=1.0.0 BUILD=1 \
./scripts/release-app.sh
```

`VERSION` becomes `CFBundleShortVersionString` and must be dot-separated integers for a signed release. `BUILD`
becomes `CFBundleVersion`; raise it with every release. Both can also be passed as arguments
(`./scripts/release-app.sh 1.0.0 1`). Without them the script uses the values in `Resources/App-Info.plist`.

The script:

1. checks the source: the working tree is clean (`git status --porcelain --untracked-files=all` is empty), the tag
   `v<VERSION>` exists and is `HEAD`, and `git ls-remote --tags origin` shows the same tag at the same commit. With
   `DEVELOPER_ID` set, any failure stops the script; a dry run prints a warning and goes on;
2. builds `HolosApp` and `voiceislocal` with `swift build -c release --disable-default-traits` (arm64 only), so the
   release `voiceislocal` has no `eval` commands (the Evaluation trait, `Package.swift`; `eval cloud` uploads audio to
   OpenAI), and stops if the OpenAI endpoint is still in the binary; then checks again that `HEAD` did not move and
   the tree is still clean;
3. assembles `build/release/VoiceIsLocal.app`: `Info.plist` with the version and, when the source check passed, the
   tag as `VoiceIsLocalSourceTag` (the About panel then links the source and `TRADEMARKS.md` at that tag instead of
   `main`), the icon when `Resources/Icon/VoiceIsLocal.icns` exists, and `LICENSE.txt`, `TRADEMARKS.md`, and
   `THIRD_PARTY_NOTICES.md` in `Contents/Resources`;
4. signs inside out with the hardened runtime and a secure timestamp: first `Contents/MacOS/voiceislocal`
   (identifier `ca.orlenko.holos.cli`, `Resources/voiceislocal-cli.entitlements`), then the bundle (identifier
   `ca.orlenko.holos.app`, `Resources/VoiceIsLocal.entitlements`). These are the identifiers of the local builds,
   so preferences and data keyed to the bundle ID carry over;
5. verifies with `codesign --verify --deep --strict`, prints both binaries' entitlements and linked libraries, and
   fails if either lacks the hardened runtime or links a library outside `/usr/lib` and `/System`;
6. zips the app, submits it with `notarytool submit --wait`, and staples the ticket to the app, so the copy users
   drag out of the DMG opens without a network check;
7. builds `build/release/VoiceIsLocal-<version>.dmg` (the app, an `Applications` shortcut, `LICENSE.txt`,
   `TRADEMARKS.md`, and `THIRD_PARTY_NOTICES.md`; compressed UDZO) and signs it;
8. submits the DMG, staples it, and validates both staples;
9. runs `spctl --assess` on the app and the DMG, then prints the DMG path, its SHA-256, and the source tag.

Keep the repository and the release tags public, and never move or delete a tag once its DMG is out. The About panel
shows the license notice and points to the `LICENSE.txt` and `TRADEMARKS.md` inside the app. The name Voice is Local
and the icon are not under the GPL: Bjola Software Inc. owns them and grants the permissions in `TRADEMARKS.md`.

A notarization that ends in any status other than Accepted stops the script with the submission ID and the command
that shows Apple's reasons: `xcrun notarytool log <id> --keychain-profile voiceislocal-notary`. Each submission
usually takes a few minutes.

With `DEVELOPER_ID` but no `NOTARY_PROFILE`, the script signs and packages but skips notarization; Gatekeeper
rejects that build on other Macs. Without `DEVELOPER_ID` it is a **dry run**: signed ad-hoc (still with the hardened
runtime and entitlements), not notarized, for local testing only. Gatekeeper blocks it on any other Mac.

The Team ID in the signature must stay the same from release to release: always sign with a Developer ID
Application certificate of the same team.

### Entitlements

The app is not sandboxed. Both entitlement files contain one entitlement,
`com.apple.security.device.audio-input`: under the hardened runtime a process can open the microphone only with it,
and both the app (dictation, in-process recording) and the `voiceislocal` recorder the app starts open the
microphone. Accessibility, the CGEvent tap (and Input Monitoring, only where macOS asks for it), speech recognition, and ScreenCaptureKit system audio
need no entitlement outside the sandbox. Apart from the two frameworks below, both binaries link only system libraries
(FluidAudio and swift-argument-parser are linked statically), so library validation needs no exception. The app loads
`Sparkle.framework` from `Contents/Frameworks`, which the script signs with the same identity before the app, so
library validation accepts it (same Team ID). The bundled `voiceislocal` loads `llama.framework` (llama.cpp, for
Tidy Up) from the same folder, signed the same way; the script deletes the tool's rpaths into the build folder, so
it finds the framework only in the bundle. An ad-hoc dry run has no Team ID: only there the app and the tool are
signed with `com.apple.security.cs.disable-library-validation` too. Every build then runs the app's `--check`
report and the tool's `tidy --help`, which fail at once if dyld refuses a framework.

## What users see

- They download the DMG, open it, and drag Voice is Local to Applications. The first open shows macOS's usual
  "downloaded from the Internet" confirmation with the developer name; there is no "cannot be opened" or
  "unidentified developer" warning.
- The first launch opens the Setup Assistant. The Microphone, Accessibility, speech recognition, and system audio
  prompts name Voice is Local. Input Monitoring is not requested (the hotkey's event tap runs on Accessibility);
  Setup shows it only if macOS refuses the tap anyway.
- Permissions persist across updates. macOS ties them to the app's designated requirement, which for a Developer ID
  signature is the bundle ID plus the Team ID, the same for every release. An ad-hoc build's requirement is the hash
  of that exact build, which is why local rebuilds could lose permissions.
- Moving from a local ad-hoc build to the first Developer ID build keeps settings, meetings, voices, and corrections
  (same bundle ID), but macOS asks for the permissions once more, because the signer changed.
- It runs on Apple Silicon Macs with macOS 27 or later only.
- From 1.0.2, the second launch asks once whether to check for updates automatically ("Updates" below).

## Why not the Mac App Store

The Mac App Store requires the App Sandbox. Voice is Local inserts dictated text into other apps through the
Accessibility API, listens for its hold-to-talk shortcut with an active CGEvent tap, records system audio
with ScreenCaptureKit, and starts its bundled `voiceislocal` tool as a recorder that keeps running after the app
quits. The sandbox forbids or heavily restricts controlling other apps and running a long-lived helper this way, so
the app would lose its core features. Developer ID distribution has none of these limits and still gets Apple's
malware scan (notarization).

## Third-party notices

`THIRD_PARTY_NOTICES.md`, the project `LICENSE` (as `LICENSE.txt`), and `TRADEMARKS.md` ship in the app
(`Contents/Resources`) and at the top of the DMG; the script copies them. `scripts/build-app.sh` copies the same
three files into local builds. The `voiceislocal` tool compiles in FluidAudio (Apache 2.0) and the code it bundles, whose
license texts the notices reproduce. The speaker diarization models are not shipped: `voiceislocal setup --speakers`
downloads them at runtime from Hugging Face under their own license (CC BY 4.0), and the notices carry their
attribution. The app includes Sparkle (MIT, with the licenses of the code it bundles), whose license the
notices reproduce too. Apple's speech assets are downloaded by macOS. When a dependency or model changes, update
`THIRD_PARTY_NOTICES.md` before the release.

## Publishing by hand

`scripts/release.sh` does all of this. By hand, in this order (the site's publisher checks GitHub's digest for the
DMG, so the GitHub release comes first). Go through the owner-run items of `AGENTS.md` "Review and tests" on the app
from that DMG before the first step; nothing asks for them here.

1. Write a short changelog, its `## What's new` section in the Markdown the website accepts (above), and publish a
   GitHub release for the tag with the DMG, that changelog, its SHA-256, and the requirements:
   `gh release create v<version> build/release/VoiceIsLocal-<version>.dmg --verify-tag --title "Voice is Local
   <version>" --notes-file <notes>`. The appcast stays on the website only.
2. Publish on voiceislocal.com: `../voiceislocal.com/scripts/publish-release.sh <version> build/release` uploads the
   DMG, puts its SHA-256 and the requirements (macOS 27 or later, Apple Silicon) on the page, deploys it, then
   publishes `build/release/appcast.xml` at `https://voiceislocal.com/downloads/appcast.xml` byte for byte (its
   signature covers the whole file), after the DMG so the app never offers a file that is not there yet.
3. Update the Homebrew cask, `Casks/voiceislocal.rb` in
   [orlenko/homebrew-tap](https://github.com/orlenko/homebrew-tap): its `version` and `sha256`. Homebrew loads casks
   from other taps only once you trust them, so users run both:

   ```sh
   brew trust --cask orlenko/tap/voiceislocal
   brew install --cask orlenko/tap/voiceislocal
   ```

   The website and the GitHub release notes give the same two commands. Trusting the cask, not the whole tap
   (`brew trust --tap`), keeps the trust to Voice is Local.

## Updates

The app updates itself with [Sparkle](https://sparkle-project.org) 2.10.0 (`HolosApp+Updates.swift`).

- **What goes online.** Nothing until the user agrees. The first launch of a build with updates says nothing; the
  second asks once, "Check for updates automatically?" (`UpdateCheckConsent`). With a yes, Sparkle downloads
  `SUFeedURL` (`https://voiceislocal.com/downloads/appcast.xml`) about once a day, with a User-Agent that names the
  app and its version. Sparkle's system profile is off (`SUEnableSystemProfiling`). The DMG downloads only when the
  user chooses to install the update it offers. Check for Updates… in the app's Voice is Local menu works whatever the answer;
  Settings › General › "Check for updates automatically" changes it.
- **What it trusts.** The app accepts an appcast only with a valid signature (`SURequireSignedFeed`), and an update
  only when the DMG's EdDSA signature matches `SUPublicEDKey` (checked before the DMG is opened,
  `SUVerifyUpdateBeforeExtraction`) and the new app is signed with the same Developer ID.
- **When it installs.** Sparkle's installer waits for the app to exit, whatever makes it quit. Not while a meeting is
  recorded, saved or labelled: recorders and labelling run from the app's bundle after the app quits, and installing
  would replace their files. A quit then asks whether to quit when the meeting is done, or not at all
  (`AppUpdates.holdsQuit`). A crash or a forced quit cannot be held back.
- **Local builds never check.** `scripts/build-app.sh` removes `SUFeedURL` from the build's Info.plist, so the app
  leaves Sparkle off and Settings shows the checkbox unavailable. They still bundle the framework, which the app
  links.

### One-time: the signing key

The private key lives in the login keychain of the Mac that builds releases, next to the Developer ID key, and
nowhere else. On that Mac, in its own session, after one `swift build` has fetched the Sparkle package:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys      # creates the key, or prints the one already there
.build/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/voiceislocal-sparkle-key   # a backup
```

Put the public key it prints in `Resources/App-Info.plist` as `SUPublicEDKey` and commit it. Store the backup
file somewhere safe and offline (a password manager), then delete it from the Desktop. Without the key no update
can ever be signed for the apps already installed, so losing it means users must download the next version by
hand. `generate_keys -f <backup>` imports it on another Mac.

`scripts/release.sh` and `scripts/release-app.sh` stop a signed release when `SUPublicEDKey` is missing or differs
from the keychain's key (`generate_keys -p`); `release.sh` checks before it commits or pushes anything.

### Each release

With `DEVELOPER_ID` and `NOTARY_PROFILE`, the script also writes `build/release/appcast.xml`: one item, this
version, whose enclosure is `$DOWNLOADS_URL/VoiceIsLocal-<version>.dmg` (default
`https://voiceislocal.com/downloads`) with the DMG's EdDSA signature and length, and the minimum macOS and Apple
Silicon requirement. It then signs the feed and checks the signature (`sign_update`, `sign_update --verify`). The
keychain may ask once to let `sign_update` use the key.

Releases before 1.0.2 have no updater: their users download 1.0.2 by hand once.

## Troubleshooting

- `errSecInternalComponent` or a keychain prompt during signing: the login keychain is locked (for example over SSH).
  Unlock it in Keychain Access or sign from a local session.
- `The timestamp service is not available`: Apple's timestamp server did not answer; run the script again.
- Notarization Invalid: run the `notarytool log` command the script prints; common causes are a binary without the
  hardened runtime or without a secure timestamp.
