# Menu bar dictation: setup and validation

This is a manual acceptance guide for the second milestone. The app has been
compiled, packaged, and ad-hoc signed locally, but its interactive microphone,
global hotkey, overlay, and cross-app Accessibility behavior has not yet been
smoke-tested. Do not treat a successful build or unit-test run as proof that it
will insert reliably into your everyday apps.

## Build and set up

On macOS 27 / Apple Silicon with Swift 6.4, run:

```sh
./scripts/build-app.sh
build/VoiceIsLocal.app/Contents/MacOS/HolosApp --check
open build/VoiceIsLocal.app
```

The build creates an ad-hoc-signed accessory `build/VoiceIsLocal.app`; it does not
install or launch it, create a login item, or enable dictation. `--check` is a
noninteractive packaging/read-only permission-status check. It does not prompt,
record, install a keyboard event tap, inspect a focused field, or use the
clipboard. Launch with `open` only when ready for an interactive test.

On first launch, the Setup Assistant opens (run it again with **Run Setup Assistant…**
in Settings); its checks are under [Setup Assistant](#setup-assistant) below. Later
launches, and **Skip — Show All Settings**, open the main window on **Settings**
(**Settings…** ⌘, in the app's Voice is Local menu, or the window's sidebar). Use its Permissions card to grant Microphone and
Accessibility access explicitly (Input Monitoring is not needed; its row appears only if
macOS refuses the hold-to-talk key with Accessibility on); in the Dictation card pick the
**Dictation language** (English (Canada) by default; Russian, Ukrainian and the other
languages only Apple's dictation recognizer has are listed too). Install Apple's speech model
for the language to use Live. Accurate has its own downloadable models. A new language applies
from the next dictation. Then turn dictation on in Settings.
The **Live shortcut** defaults to **Right Option**. For the default **Accurate shortcut**,
hold **Right Command**, then press and hold **Right Option**. Wait for Listening before
speaking and release Right Option when finished. Accurate shows microphone activity
while you speak and recognizes the recording after release. In either mode, Esc or
**Cancel Dictation** cancels, including while finalizing.

Choose another chord or Off for either shortcut in Settings › Dictation. When
only Accurate uses Right Option, a plain Right Option press reaches the focused app.
Release all chord modifiers for accurate insertion in Screen Sharing.

## Setup Assistant

None of these checks has been run yet. To see the assistant as a new user would, run
`defaults delete ca.orlenko.holos.app setupAssistantDone` with Voice is Local quit, and
remove Voice is Local from Microphone and Accessibility in System Settings; or use
**Run Setup Assistant…** in Settings, which starts at Welcome without either.

1. **Welcome**: Start goes to the next page; **Skip — Show All Settings** opens
   Settings in the main window, and the next launch does not show the assistant.
2. **Language and microphone**: Next stays off until the microphone is allowed
   (**Allow Microphone** shows macOS's prompt once; when access was turned off before,
   the button reads Open Settings). Clicking Next starts the speech model download, and
   the speaker model download when "Also set up meetings" is checked; their progress
   shows at the bottom of the following pages.
3. **Accessibility**: **Allow…** only shows macOS's prompt (or nothing, once macOS has
   shown it); **System Settings…** under it only opens the page. Neither click does both.
   The row turns green on its own within a second of switching Voice is Local on, with no
   reopen. Continue Without is offered while it is off.
4. **Permissions that need a reopen**: Allow… (or System Settings…) for Screen & System
   Audio Recording; when macOS offers Quit & Reopen, choose Later. The main button reads
   Skip until either was clicked, then Next. The page is passed over when system audio
   is already allowed (and Input Monitoring is not needed).
5. **Finish**: lists each item's real state. After Allow… or System Settings… on the previous page,
   the button is **Reopen Voice is Local**: the app quits and opens again by itself, then
   shows **Setup check** once with system audio now allowed. Start a meeting recording
   first and click Reopen: the usual "A meeting is recording" question appears, and
   Cancel keeps the app running and does not reopen it later when you quit. Without a
   request the button is **Done**.
6. Dictation turns on at the end when Microphone, Accessibility and the speech model
   allow it; when the model is still downloading, it turns on once the download ends.
7. Close the window midway, quit and reopen: the assistant shows again. An existing
   install (dictation already on) does not see it after updating.

**Input Monitoring is not needed** (unverified on the target Mac until this is run):
in System Settings → Privacy & Security → Input Monitoring, switch Voice is Local off
(or remove it), quit and reopen Voice is Local, then dictate: the hold-to-talk key
should still work, and Settings should show no Input Monitoring row. If instead the menu
says macOS refused the hold-to-talk shortcut although Accessibility is on, Settings shows
an Input Monitoring row; switch it on there, quit and reopen, and note it here.

## Main window and history

None of these checks has been run yet; nothing of the main window has been seen on
screen. Rebuild and relaunch with `./scripts/restart-app.sh` (only when no meeting is
recording), then:

1. **Open with ⌘0**: open the menu bar menu and choose **Open Voice is Local** (⌘0): one
   window, about 1280 × 800 the first time, with the sidebar (Dictation: History,
   Corrections; Meetings: Meetings, People; Listen: Reading; Settings) and the status card
   at its bottom ("Dictation ready" and the current message, independently of meetings).
   Resize it, close it, reopen it: same size
   and place. The app shows in the Dock and ⌘-Tab while it is open. Check light and dark
   mode.
2. **⌘1–⌘6 and ⌘,**: with the window key, each switches section (History, Corrections,
   Meetings, People, Reading, Tidy Up, Settings), and the menu bar shows Voice is Local, Edit, Go,
   and Window menus with those items (Settings… under Voice is Local, Find… under Edit). With the window closed and another Voice is Local window key (the
   Setup Assistant, Review), ⌘1 opens it on History.
3. **⌘F** in History focuses the search field; typing filters by text and app; Escape
   in the field clears it. Tab and ⇧Tab reach the sidebar, the list, and the detail's
   buttons; ↑↓ move in the list; Return moves to the text; ⌫ asks before deleting.
   With Full Keyboard Access on, every button and pop-up is reachable. VoiceOver reads
   each row (app, time, badge, text) and the status card.
4. **A dictation is recorded**: dictate a sentence with a filler ("um") into TextEdit,
   one into Terminal, and one into a field that cannot be written (a web page's
   read-only area, or switch apps while speaking). History shows each under Today with
   the time, the app (TextEdit, Terminal, …), a two-line preview, and **Fixed** (filler
   removed or a correction applied) or **Not inserted**. The detail shows the full text,
   **As heard, before fixes** with the changed words marked, Result ("Inserted into
   TextEdit", "Typed into Terminal", "Not inserted — … Use Copy."), Language, Fixes, and
   Length. With Apple Intelligence's fix on, Fixes counts the words it changed.
5. **Copy only on request**: after each dictation, the clipboard still holds what it
   held before. **Copy** (or ⌘C with the list focused) and **Copy As Heard** (⇧⌘C) put
   that text there; nothing else does. **Correct…** (⌘E) opens Corrections with that
   dictation's text.
6. **Password fields are not recorded**: try to dictate into a password field (and with
   Terminal's Secure Keyboard Entry on); History gets no entry.
7. **Retention Off stops recording**: Settings › Dictation history › Keep dictations
   → Off; when dictations are kept it asks whether to clear them (try Keep Them). Dictate:
   no new entry, and History says it is off. Set it back to 30 days.
8. **Clear History**: **Clear History…** (History's footer or Settings) asks first, then
   empties the list; `voiceislocal history list` prints "No dictations in the history."
   `ls -l ~/Library/Application\ Support/Holos/History` shows `dictations.jsonl` as
   `-rw-------`.
9. **Menu**: the menu bar menu shows **Start Meeting Recording…** first (red symbol, bold),
   dictation's state only when it is not ready, Copy Result (and Copy Original when a fix
   changed it) only while a result is kept,
   Open Voice is Local ⌘0, and Quit. While a meeting records, **Stop and Save…** (red,
   bold) comes right after its state, then Pause and Add Marker…. Check for Updates… is in the app's
   Voice is Local menu.
10. **Hosted sections**: Meetings (Review…, Recover…, Quick Look of a transcript, Save
    Transcript As… as a sheet, Delete Meeting… with ⌫) and People (Rename…, Merge,
    Forget…) behave as their windows did. While a meeting records or is processed (by
    the app or `voiceislocal` in Terminal), Delete Meeting… is disabled and ⌫ on it only
    beeps, with no confirmation.
11. **Open at launch**: with dictation on and no meeting recording, choose Reading in the
    window, quit (⌘Q), and open `build/VoiceIsLocal.app` from Finder: the window opens on
    Reading, in front, with the app in the Dock. Go to Settings, quit, and reopen: it opens
   on Reading again (Settings is not remembered). Settings › General shows **Open the Voice
    is Local window when it starts** checked (the default). Uncheck it, quit, and open the
    app again: only the menu bar item appears, and ⌘0 in its menu opens the window on the
    last section. With dictation off, Settings opens at launch either way. Check it again.
    Start a meeting recording, quit Voice is Local with **Keep Recording**, and reopen it:
    the window opens on Meetings.
12. **Closing never quits**: during a dictation-ready state (and again while a meeting
    records), close the window with the red button or ⌘W: the menu bar item stays, the
    Dock icon goes away, the hold-to-talk key still dictates, and the meeting keeps
    recording (`voiceislocal meeting status`). Only **Quit** in the menu bar menu or ⌘Q
    quits.
13. **Dock icon reopens the window**: with the window and the live transcript open, close
    the window (the transcript keeps the Dock icon), then click the Dock icon: the main
    window opens on its last section. Minimise the window and click the Dock icon: it
    comes back from the Dock.
14. **Appearance**: with macOS in Dark mode, choose Settings › General › Appearance →
    Light: at once the main window (every section), and then the dictation preview,
    Review, the Setup Assistant (Run Setup Assistant…), the meeting start panel, the live
    transcript, and an alert (Clear History…) are light, and text, cards, badges, and the
    sidebar's status card read well. Choose Dark with macOS in Light mode: the same, dark.
    Choose System: they follow macOS again when it switches. The choice survives a quit.

## Reading section

None of these checks has been run yet. Rebuild and relaunch with
`./scripts/restart-app.sh` (only when no meeting is recording), open the main window,
and press ⌘5. Keep a short PDF, a .docx, a .md, and a folder at hand, and have at least
one Premium voice installed (System Settings › Accessibility › Spoken Content › System
Voice › Manage Voices).

1. **Layout**: the New reading card (field with its placeholder, Choose File…, Voice,
   ▶ Preview, Speed with 1.0×, Make Audio) over "Readings" and its empty text, and a
   footer naming `~/Music/Voice is Local/Readings`. Make Audio is off while the field is
   empty. Check light and dark mode and a narrow window (900 pt).
2. **Voices**: the Voice button opens a picker with Search voices, a Language filter,
   Automatic, and an alphabetical list; each row shows the name, then language, region and
   quality; no novelty voices (Bubbles, Zarvox). "English premium" finds the Premium English
   voices; choosing French in the filter lists French voices of every region. ↑/↓ move,
   Return chooses, Escape closes without changing the voice. Settings › Reading has the same
   picker. ▶ Preview speaks one sentence in the chosen voice's language at the
   chosen speed and turns into ■ Stop; pressing it again stops at once; moving the Speed
   slider while it speaks restarts it at the new speed. 0.8× and 1.4× should sound
   clearly slower and faster than 1.0× without sounding broken (the mapping is an estimate:
   note if 1.4× is far off).
3. **A link**: copy an article's `https://` address, click in the list, press ⌘V: the
   address fills the field. Press Return: the row appears at the top with the site
   ("nytimes.com"), "Loading the page…", then "Rendering part N of M" with the bar moving,
   then "Joining…", then length · chapters · size · voice. The file is in
   `~/Music/Voice is Local/Readings/<Title>.m4a`. `http://…` and "just words" are refused
   under the card with a hint.
4. **Files**: drop a PDF onto the list area (the section shows a dashed outline while it is
   over it): the field shows its path; Make Audio. Drop the .docx, the .md, and the folder
   together: the two documents are added at once and the folder is named as unreadable.
   Choose File… with several files does the same. A second reading of the same title is
   named "<Title> 2.m4a".
5. **Queue and Stop**: add three readings quickly: only the first renders, the others say
   "Waiting". Stop on a waiting one: it becomes "Stopped." with Resume. Stop on the running
   one: it becomes "Stopped at part N of M." and the next starts. Resume: it continues from
   part N, not from the start (watch the part numbers).
6. **Play and keys**: ▶ Play plays in the app, the button turns ❚❚ Pause and the position
   counts up; Space on the selected row pauses and continues; ↑↓ move between rows; playing
   another row stops the first. Closing the window stops playback.
   **A book**: run `voiceislocal read BOOK.pdf --print-text` on a book with an outline and on one without: it opens with
   the title and "By <author>", has no contents, index, or running heads, no stray numbers in sentences, and each note
   reads "Footnote: …" after its sentence, the right note for the sentence.
   **Seek**: the playing reading's row grows a bar with elapsed time and length. Drag the knob:
   the time follows it, the audio moves only on release, and the knob does not jump meanwhile. Click
   the bar to jump. On a selected (blue) row the filled part stays visible. With the bar focused
   (full keyboard access), ← and → move 15 seconds.
   **Show Text**: opens a window; the text can be selected and copied (⌘C, Copy Text) but not typed
   into. Press Play there (Space works too): the spoken sentence is highlighted and stays in view; the
   highlight stays with the voice across a chapter and a long part, by ear. Scroll or select: Follow
   Voice turns off and the view stays, the highlight goes on; turn it on: back to the voice. Check dark
   mode, a reading not loaded (the bar starts it from that place), and a book-length reading (opening
   and jumping stay quick). Close the main window: the text window closes too.
7. **Share and Finder**: Share… (and ⇧⌘S on the selected row) shows AirDrop, Messages,
   Mail…; send one to an iPhone and play it there (Files or Books), with its chapters.
   Show in Finder selects the file.
8. **Missing file and Delete**: move a made file away in Finder and come back: its row
   says the file is no longer there and offers only Delete…. ⌫ on a row asks first; Delete
   moves a made file to the Trash, and `ls ~/Library/Application\ Support/Holos/Readings`
   no longer has its `Output-…` folder. With a USB drive chosen as the output folder in
   Settings › Reading, make a reading, then eject the drive: its row says "Unavailable —
   the drive or share “<name>” is not connected"; Delete says so and keeps the row. Plug the
   drive back in and come back to the window: the row plays again, and Delete moves the file to the Trash.
9. **Failures**: a page behind a sign-in fails with the reason and Try Again; turn Wi-Fi
   off and try a link: it fails, then Try Again after Wi-Fi is back makes it.
10. **Relaunch and quit**: quit with nothing rendering: no question. Start a long reading
    and quit (⌘Q): the question offers Keep Rendering, Stop, Cancel. Keep Rendering: after
    reopening, the reading continues by itself from where it stopped. Stop: after
    reopening, its row says Stopped with Resume. Made readings are still listed after a
    relaunch.
11. **Settings › Reading**: change the default voice and speed: the Reading card follows.
    Choose… another output folder: the next reading goes there, earlier ones keep playing
    from where they are. The folder shows abbreviated with "~".
12. **Privacy**: with Little Snitch or `nettop`, a reading of a local file makes no network
    connection; a link fetches only that page (and what it loads).

## Dictation audio and Run Again

Not run yet. With History on (30 days) and Settings › Dictation history › **Keep the
audio of dictations (for Run Again)** on (the default):

1. **Audio is kept**: dictate a sentence with a word the recognizer gets wrong (for
   example "Ubuntu") into TextEdit. In History, the dictation's detail shows **Play**
   with "0:00 / 0:04" (its length) and **Run Again**. `ls -l ~/Library/Application\
   Support/Holos/History/audio` shows `<id>.m4a` as `-rw-------` (the ID is the one
   `voiceislocal history list --json` prints) and no `.partial.m4a` left. Settings shows
   "Dictation audio uses … on this Mac".
2. **Play it**: **Play** plays what you said, from the start (the position counts up;
   the button becomes **Pause**). With the list focused, Space pauses and plays again.
   Selecting another dictation, or another section, stops it.
3. **Run Again after a correction**: in Corrections, teach the misheard phrase → the
   right word. Back in History, select the dictation and press ⌘R (or **Run Again**).
   After a few seconds the Run Again box shows Heard then / Heard now, Written then /
   Written now with the differing words marked, the steps ("Corrections: “a boon to” →
   “Ubuntu”"; Apple Intelligence off or its change), and "Different: Corrections".
   Nothing was typed into the frontmost app and the clipboard still holds what it held.
   **Copy New Result** copies the new text; **Update History…** asks, then the
   dictation's text in History becomes the new text (its audio stays).
4. **Terminal**: `voiceislocal history rerun latest` prints the same comparison;
   `voiceislocal history rerun latest --json --no-ai-fix` prints it as JSON without the
   fix; `voiceislocal history rerun --all --since 1d --json` lists each dictation of the
   last day with `changed` and `changedBy`, and dictations without audio as skipped.
   (The CLI needs the language's speech model installed for itself: if it says the
   speech assets are missing, run `voiceislocal setup --locale <language>` first.)
5. **Off stops keeping audio**: untick **Keep the audio of dictations**; it asks whether
   to also delete the audio already kept; choose **Keep It**. Dictate: the new dictation
   has no audio row and no Run Again, and no new file appears in `audio/`. Tick
   it again, untick it and choose **Delete Audio**: `audio/` is empty, the older
   dictations show no audio row, and their text stays. Tick it again.
6. **Cancelled and refused dictations leave no audio**: press Escape while dictating,
   and try a password field: no file appears in `audio/`.
7. **Delete and Clear remove audio**: Delete one dictation (⌫): its `.m4a` is gone.
   **Clear History…**: `audio/` is empty. `voiceislocal history clear --yes` also
   removes the audio.

## Result and privacy behavior

Live dictation previews the current recognition hypothesis. Words the recognizer has
finalized are written into the target while you are still speaking; volatile words
stay in the preview until they settle, and releasing the shortcut writes whatever
the final transcript adds. Text is only ever appended, never rewritten. Surrounding
whitespace/newlines are trimmed and no Return or newline is ever written.

For a regular text field, each chunk is a direct Accessibility `AXSelectedText`
replacement, attempted only when the focused field is a supported writable,
non-secure plain text field and the app, field, selection, text length, and nearby
text still match the snapshot taken at key-down or after the previous chunk. Each
write is read back. For a known terminal app (Terminal, iTerm2, Ghostty, WezTerm,
kitty, Alacritty, Warp, Rex, or Screen Sharing), which has no writable text field, chunks are typed as
keystrokes posted only to the terminal that was frontmost at key-down, and only
while the terminal session focused at key-down still has focus: before each chunk
(and every 16 characters within one) Voice is Local checks that the terminal is
still frontmost and that its focused window and focused element, as reported to
Accessibility, are the ones captured at key-down. Terminal and iTerm2 are expected to
report a text area per session, so switching tabs, panes or windows stops typing and
keeps the rest for Copy Result. A terminal that reports only its focused window is
tracked by window, so a switch of pane inside one window is not detected there; one
that reports neither is tracked only by staying frontmost. Typed text cannot be read
back. A focused editable field that
has no direct Accessibility write, such as a web rich-text editor, is typed into the
same way, but only while that exact element keeps focus. Chromium browsers and
Electron apps are asked to expose accessibility (`AXManualAccessibility`) when they
become active, since they otherwise report no focused element. A password/secure
field or Secure Keyboard Entry is refused.

Rex receives physical key codes and Shift states matching the active keyboard layout. Check a mixture of lower-
and uppercase letters, spaces and punctuation at an empty prompt without pressing Return. Characters the layout
cannot type directly (including emoji and dead-key combinations) keep the entire unwritten chunk for Copy Result.
Check another keyboard layout too: letters must follow that layout, and text requiring another layout must be
kept for copying. No Option or Control combinations are synthesized.

Screen Sharing gets the same physical keys, and Shift pressed and released as its own key, with the flags a real Left Shift reports (it ignores a Shift without the device bit). What runs on the other
computer is unknown, so it is treated as a terminal: code tokens get no backticks. Dictate into a terminal and a text
editor on the other Mac, and check uppercase letters and punctuation. Both Macs need the same keyboard layout, which
Voice is Local cannot check. Live dictation with Right Option types as you speak. Other chord modifiers reach the
other computer before dictation starts. If text is ready while any of those modifiers are still held, the app
leaves it for Copy Result. Moving to another Screen Sharing window stops typing.

Hesitation sounds ("um", "uh", "ah", "erm", "hmm") and the commas around them are
removed before corrections are applied, unless **Remove filler words** is turned
off in Settings. "mm", "hm", and "er" are kept because they collide with
units and abbreviations. French dictation removes "euh", "heu", "hum", "hmm", and
"bah" instead, and keeps words such as "ah", "ben", "bon", "hein", "genre", and
"tsé", which carry meaning. Other languages keep every word.

The first refusal stops writing for the rest of that utterance. Text already
written stays in place, and the unwritten remainder is kept for **Copy Result** in the
menu until it expires or the next dictation replaces it. Voice is Local never puts dictated text on the
clipboard by itself (dictation can be sensitive, even a password) and never pastes;
only choosing Copy Result or Copy Original writes the clipboard. The same applies to committed words
left unwritten when an utterance fails. If the
recognizer's final transcript no longer starts with what was already written,
nothing more is written and Copy Result holds the full transcript. Direct insertion
support is target-app dependent and has not been broadly established. If insertion
is reported as unverified, inspect the field before copying to avoid duplicating
text.

Listening has no fixed duration limit: keep holding the shortcut while speaking,
then release it to finish. Escape or **Cancel Dictation** in the menu cancels it;
sleep/session changes and a disabled hotkey event tap also cancel it. Startup
still has a 120-second timeout, and finalization after release has a 30-second
timeout, so a hung recognizer or microphone cannot leave those phases waiting
indefinitely. Audio capture and recognition use bounded queues, and optional
History audio is encoded to disk as it arrives; transcript text and History audio
still grow with the dictation. Removing the cutoff does not guarantee recovery
from every missed key-release event: use Escape or Cancel Dictation if needed.
The overlay hides eight seconds after a result, but its text remains
in app memory and the menu's Copy actions for up to ten minutes (unless
replaced, cleared when the Mac sleeps or the session changes, or the app quits). Only a later dictation that produces a
result replaces it: recognized text, or text left unwritten. A press that is
cancelled, released before Listening, or recognizes nothing leaves the earlier
result, its menu items and its ten-minute expiry as they were. The system clipboard is overwritten only when
**Copy Result** or **Copy Original** is chosen, or **Copy** / **Copy As Heard** / **Copy New Result** in History. Dictation audio
is kept only with its History record (unless Settings turns it off; [Dictation audio and Run Again](#dictation-audio-and-run-again)); the text of finished dictations is kept in History on this Mac for 30 days
unless Settings says otherwise ([Main window and history](#main-window-and-history)).

## Corrections

Corrections opens with the last dictation as Voice is Local wrote it (an empty box takes one
made since when Corrections is shown again). **Last Dictation** puts the newest one since
Voice is Local started in the box, replacing what it holds (History off or on; a failed or
cancelled dictation does not count, and with none since launch the box is kept). History's
**Correct…** opens it with the chosen dictation instead.
With **Fix misheard words with Apple Intelligence** on, that is the fixed text, so
learning picks up only your own edits; **Copy Original (As Heard)** in the menu while the
result is kept, or Copy As Heard in History, still has the
text as recognized.
Fix misheard words there and choose **Learn Corrections**; Voice is Local compares the two
versions and keeps short word swaps (up to a few words; insertions, deletions, and
longer rewrites are ignored). A misheard single word that is itself a dictionary
word is kept with a neighbouring word, so "bull" → "pull" becomes "bull request" →
"pull request" instead of rewriting every "bull". Pairs can also be added or removed
by hand in the same section. They are stored in
`~/Library/Application Support/Holos/corrections.json`, one list shared by every
dictation language.

**Fix misheard words with Apple Intelligence** is offered for English and French
dictation; other languages show it as unavailable until they have been tried.
The model sees a learned pair only when its whole heard phrase (or, for words the
spell checker does not know, the same words misheard a little differently) is in the
chunk. The fix may only replace words one for one: a word the spell checker does not
know by one real word said alike, or a real word by a listed homophone; it may add or
remove commas and change the closing mark at the end, and apply a learned pair where
its heard phrase was said. Anything else (another real word, an article, a
contraction, a number in digits, a case change inside a sentence) is refused. Check with pairs such as "Onobunto" → "on Ubuntu" and "a Bundo" →
"ubuntu": "The build runs Onobunto" becomes "The build runs on Ubuntu", while "Let's
develop it on a Windows machine first" and "That's the point" stay as said.

Corrections are applied, whole-word and case-insensitively, to the preview and to
every streamed and final chunk. While streaming, trailing words that could start a
multi-word phrase are held back until the next words arrive. The distinctive words
of the corrected phrases (no function words, once each ignoring case) are also passed
to the recognizer as contextual strings, after the word list's terms, which is best effort.
Learning does not change text already inserted into other apps.

## Word list

Not run yet. The Corrections section's **Word list** card holds terms the recognizer
should expect (names, products, jargon); `voiceislocal words` edits the same list
(`~/Library/Application Support/Holos/words.json`).

1. **Baseline**: with an empty list, dictate into TextEdit a sentence with each term
   below, a few times, and note how each is written ("We moved the Keycloak realm to
   AtmoSys", "The Husky bus crossed the Geofence", "Ask Davin about the Urban Sky ops
   review", "Volpe lite ships on Apex", "Fab is down").
2. **Add in Terminal**: `voiceislocal words add "Volpe lite" "Husky bus" Davin Geofence
   Apex "Urban Sky" ops AtmoSys Fab Keycloak` prints "Added: …" and "The word list has 10
   terms." Run it again: each is "Already in the word list" on stderr, and the count
   stays 10. `ls -l` shows `words.json` as `-rw-------`.
3. **The app picks it up**: without relaunching, open Corrections: the card lists the ten
   terms in that order with "10 terms". Dictate the sentences of step 1 again: the terms
   should come out as written more often (record which improved; it is best effort).
4. **The card**: type "keycloak" in the add field and press Return: "Already listed:
   Keycloak." Paste three lines ("Jira", blank, "Confluence") into the field and press
   Return: two terms added. Type "sky" in the search field: "1 of 12 terms" and only Urban
   Sky. Clear the search, select Jira and Confluence (⌘-click) and press ⌫: both removed.
   ⌘F from the section focuses the search field. The section scrolls when the window is
   at its smallest height.
5. **Terminal and app together**: with the section open, `voiceislocal words remove Fab`
   in Terminal; switch back to the window: Fab is gone. Add a term in the card, then
   `voiceislocal words list` prints it.
6. **Apple Intelligence**: with the fix on, a non-word the recognizer writes for a term
   (for example "keycloack") may become the term in lowercase; "key cloak" stays two words
   and "Daven" (a capitalized name) stays as written: teach a correction for those.
7. **Meetings**: start a meeting: its `vocabulary.json` (in the session folder) starts
   with the word list's terms, then people's names. Remove a term and run `voiceislocal
   session recover <id> --force`: the replay uses the saved vocabulary; with
   `--current-vocabulary` it uses today's list.
8. **A damaged file**: put `{` in `words.json` and open Corrections: the card says it could
   not read words.json and the list is off; adding a term there says it could not be saved,
   and the file still holds `{`. Remove the file: the card shows an empty list.

Insertion decisions (target kind, chunk lengths, outcomes, and why streaming
stopped) are logged without transcript text:

```sh
/usr/bin/log stream --style compact --predicate 'subsystem == "ca.orlenko.holos.app"'
```

## Manual acceptance matrix

Use disposable text and a short utterance; avoid sensitive content while checking
permissions and targets. Record the app, field type, expected behavior, actual
behavior, and permission owner for each row.

| Scenario | Expected check |
| --- | --- |
| TextEdit plain text, empty caret and selected text | One insertion/replacement, with no extra newline or duplicate text. |
| Browser text field and rich editor (e.g. ChatGPT in Chrome) | Phrases are typed as you pause while that field keeps focus; moving focus stops typing and keeps the rest for Copy Result. |
| Native field without direct Accessibility writes | Typed into while it keeps focus; a field that fails a safety check (large selection, unreadable range) is not typed into and its text is kept for Copy Result. |
| Terminal input (shell prompt and a TUI such as Claude Code) | Phrases are typed as you pause; never a Return; Secure Keyboard Entry refuses. Switching tab, split pane or window while speaking stops typing; nothing lands in the new session, and the rest is kept for Copy Result. Check Terminal and iTerm2 (tabs and split panes), and one of Ghostty, WezTerm, kitty, Alacritty, Warp or Rex (the log line "focus tracked by session/window/app" shows which level that terminal supports). |
| Both dictation shortcuts | In the same field, use Right Option for Live, then hold Right Command and press Right Option for Accurate. Release both keys after speaking. Verify the Accurate shortcut inserts only after release. Change one binding, confirm the other mode still works, and set Live to Off to check that plain Right Option reaches the front app. |
| Accidental press after a dictation that left text for Copy Result | Tap the shortcut and release before Listening, press and Esc, or hold without speaking: Copy Result and Copy Original still offer the earlier text, which still expires ten minutes after its own dictation. A later dictation that recognizes words replaces it. |
| Learn "bull request" → "pull request", then dictate it | Corrected in preview and in the field; "bull market" unchanged. |
| Long utterance with pauses in TextEdit | Finalized phrases appear while speaking, the tail on release, no duplicates or missing spaces. |
| Password or secure field | Refuse dictation/insertion; no text lands in the field. |
| Switch app, field, caret, selection, or nearby text during speech | Writing stops; earlier chunks stay, the remainder is kept for Copy. |
| Release before “Listening” | Stop startup cleanly, no late insertion, then allow a fresh attempt. |
| Esc during listening and again during finalizing | Stop and suppress late results/insertion; already-streamed text stays. |
| Rapid repeat presses and unrelated typing while holding | One utterance at a time; no stuck mic or duplicate insertion. |
| Missing/denied permissions or assets | Clear setup status; no implicit asset download or microphone prompt on shortcut press. |
| Long dictation and delayed finalization | Hold and speak beyond three minutes: Listening continues and finalized words keep streaming. Release to finish normally with the unwritten remainder handled as usual. Escape/Cancel Dictation still cancel. Startup does not hang past 120 seconds, and post-release finalization does not hang past 30 seconds. |
| Unwritable target after a streamed prefix | The clipboard is unchanged; Copy Result holds only the unwritten tail, with its leading space, so pasting it after the prefix gives correctly spaced text. |
| Silent hold past the screensaver delay | Set the screensaver to start after 1 minute. Hold the shortcut, say a few words, stay silent and still for 2 minutes, then speak and release. The screensaver does not start, the field keeps focus, and the last words land. After release, the screensaver starts again on its usual delay. |
| Sleep/lock and wake | Capture stops; shortcut stays paused until manually re-enabled. |
| Pick Russian (Russia) as the dictation language, then dictate a sentence into TextEdit | The picker lists it among the other languages; Settings checks (and, if missing, installs) its speech model; dictation turns on, the preview shows Cyrillic words while you speak, and the sentence lands in the field. The meeting start panel does not list Russian. |
| Pick Ukrainian (Ukraine), then dictate a sentence into TextEdit | The same as Russian: its model is checked, the preview shows the words, and the sentence lands. Pick English again: the next dictation is in English. |
| Run Again on a Russian or Ukrainian dictation with that language chosen | The saved audio is recognized again in that language and the comparison shows it; Apple Intelligence's fix reports "not yet tried". |

Also test the clipboard: after text Voice is Local could not write, the clipboard should
still hold whatever was there before; **Copy Result** should then copy the retained
text; Discard should remove the retained result. After a
completed utterance, check that the overlay hides after about eight seconds and
the retained result expires after about ten minutes. If the app reports an
unverified Accessibility write, inspect the target before using Copy.

The CLI workflows are unchanged. For separate microphone/system-audio recording
and archive checks, use the [live-recording checklist](hardware-validation.md).

### Audio recording shortcut

On the signed build, confirm **Settings › Meetings › Audio recording shortcut** starts Off.
Grant microphone access, choose a chord, and switch to another app. Tap once and check the
menu bar shows recording without raising the Voice is Local window. Hold and release the
chord once to stop. Confirm there is one M4A in Meetings, no transcript yet, and that
**Transcribe Recording…** is available. Check that the shortcut does not stop a regular
meeting, and that turning it Off releases the chord without stopping an active recording.
On a test login without microphone access, a shortcut start should fail without a permission prompt.
