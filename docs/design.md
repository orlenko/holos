# Holos: design proposal

Draft dated 2026-09-22. This is a proposal for discussion, not an implementation
claim. English first is confirmed. The user will provide Otter and Wispr audio and
text before implementation evaluation. Permission to use downloaded, open-source
models for missing native capabilities remains an open product choice.

## Recommendation

Build one Swift package with shared libraries, a `holos` command, and a small
`Holos.app` background application for dictation. Keep meeting recording and reading
aloud independently usable from the terminal. Subcommands give separate workflows
without duplicating engines; standalone aliases can follow if useful.

Target this Apple Silicon Mac and macOS 27 initially. Most core APIs also exist on
macOS 26, but supporting older systems is a separate decision and test obligation.
Use the installed Swift 6.4 toolchain in Swift 6 language mode.

All speech and language-model inference runs locally. Fetching a requested article,
initially downloading speech/voice/model assets, and the update check the user allows
(docs/release.md "Updates") may use the network. An offline
operation with missing assets reports what is missing. It does not choose a server
model. In particular, explicitly use `SystemLanguageModel` for corrections; macOS 27
Foundation Models also exposes remote providers, which are outside this design.

## What the available APIs actually cover

| Need | Proposed implementation | Qualification |
| --- | --- | --- |
| Long recordings and timestamped text | Speech framework: `SpeechAnalyzer` + `SpeechTranscriber` | Designed for conversational and long-form audio; manage model assets and incremental results. [1, 2] |
| Short dictation | Benchmark `SpeechTranscriber` against `DictationTranscriber` | Do not select solely by the class name. Vocabulary customization is specifically documented for `DictationTranscriber`. [3] |
| Microphone audio | AVFoundation / AVAudioEngine | Capture with explicit start/stop and retain timing information. |
| Remote meeting audio | ScreenCaptureKit system/app audio; separate microphone output | Capturing the microphone alone is insufficient when using headphones. ScreenCaptureKit supports both sources. [4] |
| Speaker turns | Separate diarization stage | No public speaker IDs were found in the installed Speech SDK/result API. This is a finding from the inspected surface, not proof of all future Apple capabilities. [2] |
| Natural-language correction decisions | Foundation Models, bounded structured responses | Optional; rules and transcription still work if the model is unavailable. [5] |
| Speech playback and audio export | `AVSpeechSynthesizer` with buffer output | Audition installed voices and test file export per voice. Do not assume availability implies the desired quality. [6] |
| Global hotkey and insertion | AppKit, CoreGraphics events, Accessibility | Behavior depends on the focused application's accessibility support. [7] |
| PDFs and scanned documents | PDFKit text extraction, then Vision OCR | Later input adapters; Vision is not the speech recognizer. |

There is no verified native-only route here to reliable automatic multi-speaker
labeling. A practical optional candidate is FluidAudio's local Swift/Core ML
diarization. Evaluate its offline pipeline and review the chosen code/model
licenses, download size, and memory usage before selecting a version. [8]

Three concepts must stay separate: **transcription** produces words,
**diarization** groups turns as Speaker 1/2/3, and **identification** associates a
speaker with a known person. Renaming a session's speaker is straightforward;
recognizing that person in future sessions needs an additional opt-in enrollment
and matching feature. Foundation Models cannot infer reliable speaker identity
from transcript prose. Holos now has that feature, opt-in and limited to
confirmed labels (see "Voice profiles" below).

### Observed on this Mac

Read-only checks on 2026-09-22 found:

- macOS 27.0, build 26A428; arm64; Swift 6.4; Command Line Tools SDK available.
- `SystemLanguageModel.default.availability == .available`.
- The model reports an **8,192-token** context window. Query this at runtime;
  older documentation describing 4,096 tokens must not become a fixed constant.
- Both transcribers advertise English locales including `en_CA` and `en_US`.
- The checked `SpeechTranscriber` configuration for `en_CA` reports asset status
  `.supported`, not `.installed`. Setup must verify/install the required assets.
- `AVSpeechSynthesisVoice.speechVoices()` reports 187 entries, including English
  entries of enhanced quality. No synthesis or export quality was tested.
- For a possible later Ukrainian milestone, `DictationTranscriber` advertises
  `uk_UA`; the checked `SpeechTranscriber` and Foundation Models language lists do
  not advertise Ukrainian. Each engine needs its own capability check.

These checks did not record audio, install models, request permissions, or assess
recognition quality. The public Speech interface contains timestamps, alternatives,
and confidence attributes, but no speaker identifier was found.

## User-facing tools

The command spelling is provisional. `record start` is foreground by default;
Ctrl-C stops capture, flushes the recording, and finalizes pending text. The same
session can be stopped from another terminal using its printed ID.

```sh
holos doctor
holos setup --locale en-CA

holos dictate enable                 # start the background app
holos dictate disable
holos corrections add "whisper flow" "Wispr Flow"
holos corrections list

holos record start --name "Planning" --source mic+system
holos record status
holos record stop <session-id>
holos transcribe ./interview.m4a
holos session speakers <session-id>
holos session rename-speaker <session-id> speaker-2 "Alex"
holos session play <session-id> --from 00:12:30
holos session export <session-id> --format markdown

holos say "The build is ready."
printf '%s\n' "Piped text" | holos say
holos say --output greeting.m4a "Hello."
holos read https://example.com/article --play
holos read ./article.md
holos voices list
```

`doctor` checks capabilities without prompting. `setup` explains/downloads required
assets and invokes only permissions needed by the selected feature. Permission
denials should give a useful action and leave unrelated commands working.

### Dictation

Use an accessory/menu-bar application in the user's login session, with an optional
login item and a stable bundle identifier. It owns the hotkey, microphone session,
small non-activating status overlay, and Accessibility integration. A system daemon
is not appropriate for interacting with the logged-in desktop.

On hotkey down, capture the focused application/element/selection and start audio.
Show provisional words only in the overlay. The overlay fits its words, from one line to four, and its bottom edge stays
put as it grows. While listening its title is "Listening", with the keys to finish or cancel beside it and bars showing the microphone's
last few levels, so it is plain the app hears you before any words appear; only the loudness is used. Anything that
needs the user, such as text that could not be written, carries a warning sign and keeps the words on screen. On release,
finalize, apply corrections, revalidate the destination, and insert once. Esc cancels without insertion. The
recognizer may stay warm while enabled, but the microphone is active only while
dictating. Readiness must be visible so initial syllables are not silently lost.
A held hotkey sends no further key events, so a long pause would leave the Mac idle
and start the screensaver, which takes focus from the destination. From press until
release, cancel or failure, hold an idle display-sleep assertion; it does not stop a
lock the user asks for (a hot corner, Lock Screen).

Settings › Dictation has independent **Live shortcut** and **Accurate shortcut** controls. Live defaults
to Right Option. For the default Accurate shortcut, hold Right Command and then press and hold Right Option.
Release Right Option to finish, and let go of both keys. The shortcut selects one mode for the whole utterance.
Either shortcut can use another listed chord or be set to Off, and the same binding cannot serve both modes.
Existing Live shortcut preferences and the selected Accurate model are retained.
Choose **WhisperKit large-v3 turbo** or **Parakeet Ultra** in the Accurate model picker.
The picker checks the selected model on this Mac and offers Download when it is missing. The same explicit
installs are available through `voiceislocal setup --whisper` and `voiceislocal setup --parakeet`.
Add `--status` to either command to check its installation. Accurate mode can run without Apple speech assets.

Accurate mode shows microphone levels while listening. On release it drains capture, closes the private
audio file, and runs the selected model in a local `voiceislocal` helper. The destination receives text only
after recognition and the selected cleanup steps finish. Focus and selection are checked at insertion,
with Copy Result available if the destination changed. Esc, disable, sleep and quit cancel the utterance.
An interrupted recording, helper failure or ten-minute finalization timeout discards the attempt.

Whisper receives the approved word list and the intended words from saved corrections, limited to the
dictation vocabulary and the model’s 110-token prompt budget. Parakeet uses the selected language without
a vocabulary prompt. Both results go through the usual filler removal, correction rules and optional cleanup.
Learning comes from edits confirmed through Learn or review and from explicitly maintained words. Merely
dictating or retaining a History entry adds no vocabulary.

Sleep or an inactive login session cancels the current utterance and releases the hotkey.
Wake and session activation restore dictation when it was enabled or enabling before the
interruption. Overlapping sleep and session changes wait for both to end. A user who turned
dictation off keeps it off. Returning never resumes the interrupted utterance; the next
hotkey press starts a fresh one. Deferred setup completion cannot enable while suspended;
return retries a pending model-install enable even when no hotkey was ready before sleep.

Prefer supported Accessibility text-range insertion. Use paste as a fallback with
careful preservation of clipboard types and change-count checks. Never overwrite
an entire field just because selected-text replacement is unsupported. Clipboard
restoration has a race with asynchronous paste consumers; test it per application,
and offer explicit copy if reliable insertion/restoration cannot be established.

Check focus and selection again immediately before writing. If the user switched
fields, retain the result for an explicit paste. Exclude secure/password fields and
respect secure input. Do not synthesize Return or auto-submit. A terminal must not
receive an unexpected trailing newline. "Anywhere" means broad tested coverage,
with a visible copy fallback for unsupported fields.

Native text fields and editable web content are recognized through Accessibility without an app list. Terminals
use an explicit bundle-identifier list because their input may expose no editable field. Herdr (`dev.herdr.app`)
uses this terminal keystroke path, with the same focus checks and no synthesized Return.

Rex translates synthetic input from physical key codes. Its dictation events carry the key code and Shift state
that produce each character in the active keyboard layout, as well as the Unicode text. Each chunk is checked in
full before typing. Characters needing a dead key, Option, an input method or a different keyboard layout keep
that chunk for Copy Result; typing never substitutes a different character or sends terminal modifier shortcuts.

The first app matrix should include TextEdit, a browser textarea/contenteditable,
VS Code, a terminal, and the user's actual chat/mail applications. The latter list
can be supplied with the Wispr references. The app needs Microphone and
Accessibility. Its hold-to-talk key uses an active CGEvent tap (it consumes the
shortcut), which macOS authorises with Accessibility; Input Monitoring is what
listen-only taps need, so it is not requested. Only if `CGEvent.tapCreate` still
fails with Accessibility granted does the app name Input Monitoring as the fallback
and show it in Settings. Validate under the actual installed app identity, not just
`swift run`.

#### Dictation language and recognizer

Dictation listens in one language, chosen in Settings and the Setup Assistant from the
languages of both of Apple's recognizers, grouped English, French, then the rest
(`DictationLanguage.groups`). `SpeechTranscriber` (backend `speech`, the progressive preset)
has English, French and a few more; `DictationTranscriber` (backend `dictation`, the
time-indexed long-dictation preset with volatile results) has about fifty more, among them
Russian and Ukrainian. For Live and Run Again, `RecognizerLocales.backend(for:)` (HolosCore) is the one place that
picks a language's recognizer: `speech` when `SpeechTranscriber` has the language, else
`dictation` when `DictationTranscriber` has it, then the same by language alone ("ru"),
`speech` first; `speech` when neither has it, so the recognizer reports it as unsupported.
The default for someone who has not picked a language (`preferredDictation`) is the one
closest to the macOS preferred languages over both lists, taken from `SpeechTranscriber`'s
list whenever it has that language.

The app retains each recognizer's last populated language list and retries a missing
backend's list on a later language load. Picker groups are rebuilt from those cached lists.
Each backend's supported-language query waits at most five seconds, with a timeout treated
as a missing list to retry. An asset check is discarded if its language or recognizer has
changed while it ran.
`DictationLanguageState` derives picker groups from the snapshot and coalesces an entire
asset refresh, including its language load. Enable and Settings share an in-flight status
request for the same locale/backend; an obsolete request cannot clear a newer one.
Starting and finishing an install invalidates earlier checks, including checks for the
same configuration, before the install's result or a fresh check publishes readiness.
Deferred setup resumes from confirmed installed, supported or downloading states; a failed
check remains unknown and waits for another check.
Asset checks wait at most fifteen seconds, and an install at most fifteen minutes; a timeout
ends the app's wait with an error and cancels the request. Doctor recommends an installation
command only when a supported-language list confirms the backend, including `--backend dictation`
for a language that needs it; incomplete lists without a match ask for another check.
The same configuration check covers failed enable attempts and install completion:
a stale enable result retries the current choice, and a stale install result refreshes
the current choice's asset state while retaining any deferred setup intent.
Every validated asset refresh can fulfill that intent when the current model and permissions
are ready. Finish defers enabling while an older install is running, even when the recovered
language's model is already installed; the pending intent clears once enabling succeeds.
If the recovered choice still needs a model, the pending setup installs that model instead.
An enable that confirms a missing model resumes the pending install even if a concurrent
refresh completed while enabling. Cancellation applies recovered settings as it reaches idle.
Known language lists are shared within the process between live dictation and Run Again,
so a temporarily empty response cannot make replay choose a different recognizer. When
a recovered list changes the default language, an active dictation keeps its original
language through History and text processing; the new default rechecks assets between
utterances before dictation is enabled again.

`DictationController` reads the language and picks its recognizer when each utterance
starts (`begin`), so a change applies from the next one. The speech model that Settings and
the Setup Assistant check and install is the chosen recognizer's for that language, and Run
Again recognizes with the recognizer the current language needs.
App Run Again awaits the app's language snapshot and pins its locale/backend for that
request, so replay cannot select a backend whose recovery the app has not applied.
History records each dictation's language, not its recognizer, which follows from the language. The contextual
strings (word list and learned corrections) go to either recognizer through
`AnalysisContext`, best effort as before. The language-specific text steps stay limited to
English and French: joining at pauses ("Pauses inside a sentence"), filler removal, spoken
code's symbol words and Apple Intelligence's fix; in another language (German, Russian,
Ukrainian alike) results join as recognized, no fillers are removed, the fix is shown as
"not yet tried", and spoken code runs without the model, on the English and French symbol
words.

Meetings keep `SpeechTranscriber` and its languages: the start panel lists only those, and
with no meeting language chosen it takes the dictation language when `SpeechTranscriber` has
it, else the closest one it has (`RecognizerLocales.meetingLanguage`).
The fallback matches the speech list directly and waits while that list is unknown.
Failed asset checks are shown as unknown rather than unsupported, so Install remains
available for another attempt in the meeting start panel and dictation setup.

#### Spoken paths and commands

Settings › Dictation › **Write spoken paths and commands as code** (on by default)
writes "scripts slash restart dash app dot es aytch" as `scripts/restart-app.sh` and
"slash Q C" as `/qc`; **Wrap them in backticks** (on by default) adds the backticks,
never for a terminal (Terminal, iTerm2, Ghostty, WezTerm, kitty, Alacritty, Warp, Rex, Herdr),
which gets the token itself. It is its own step (`SpokenCodeFormatter`), after
learned corrections and before Apple Intelligence's fix, on each committed chunk and
on the rest at release; Run Again runs it with the current settings (without
backticks for a dictation History marks as a terminal's), and History's Fixes line
counts the tokens ("1 spoken path or command as code").

The contract (`SpokenCode`): a code token has no spaces, at least one symbol of
`/ \ . - _ ~ : @ * = + # $ |` and one letter, and parts that are not all function
words (`/the` is "slash the"). Its spoken form is its symbols and parts in order:
each symbol said as its word ("slash", "dot", "dash", "underscore", "tilde",
"backslash", "colon", "at", "star", "equals", "plus", "hash", "dollar", "pipe",
"double dash"; French "barre oblique", "point", "tiret", "tiret bas", "arobase"…) or
written as itself, each part said as its words (up to three joined, accents kept, a
function word only as a whole part: "slash the price" is never `/theprice`), letters spelled
("S. H.", "es aytch", "Q C") or digits said. Only a recognizer's all-capitals run of
four letters or more may be one letter off ("ZHRC" for `zshrc`). The source must say
at least one strong symbol word (below), so "e.g." is never wrapped and "back at noon"
is never `back@noon`; "@" stands only between parts. A span starts and ends at word
boundaries.

Apple's on-device model (greedy, the fix's guardrails, only for chunks with a strong
symbol word: slash, dot, dash, underscore, tilde, backslash) proposes spans in
backticks. The text outside them must be the chunk's own, character for character
but for runs of spaces, or the whole reply is refused; the output takes only the
tokens from the reply. A span whose source does not say its token is read again
without the model with the model's edges (its words and symbol words alternate, no
function word at its edges), or left as said. Words a learned correction produced
stay letter for letter inside any token, each in its place; text already in
backticks stays as it is (the model sees those backticks as quotes). A terminal's
token takes the sentence mark right after it (`cd ~/.config`, not `cd ~/.config.`).
Apple Intelligence's fix then keeps every token as it is, with the characters next to
it (a fix that changes one is dropped); a chunk that ends with a terminal's token gets
no closing punctuation; and the fix gets only what spoken code left of the chunk's
1.5 s. When the model is unavailable, times out,
fails, or its reply is refused, runs that can be read one way are converted on their
own: words joined by strong symbol words within a clause and a line, two symbol
characters at least, standing as in paths and options ("dash dot line" is not
`-.line`), ending with a word; the word before the first symbol belongs to the token
after "dash" or "underscore", not before "dot slash", "tilde" or "dash dash" nor when
it is a function word; a single "slash", "dot" or "backslash" after another word, a
run next to another run, a number word other than a digit's, or a function word at
the end leaves the run as said. While streaming, a trailing run that more words may
continue is held back, from the spelled letters or content word before its first
symbol word, until it ends or the key is released; so is a last content word or run
of spelled letters, which a symbol word may still follow.

#### Pauses inside a sentence

Apple's speech transcriber gives one result per stretch of speech between pauses and
formats each as a sentence: a capital first word, sometimes a closing period. A pause in
the middle of a sentence therefore left a capital there ("we are cleaning up our big
Pull request", "you're saying that It will"). Dictation joins the results in one place,
`DictationSeams` (HolosCore), which the preview, the committed text that streams into the
field, the final text, History's "heard" and written text, and Run Again all go
through (`DictationStatus.transcript`, `DictationTextPipeline.transcript`). It runs first,
before filler removal, learned corrections, spoken code and Apple Intelligence's fix, so
each of them sees the sentence starts the speaker meant: a correction that copies the
capital of the words it replaces does not carry the pause's capital over, filler removal
capitalizes after a filler only where a sentence began, and the fix, which counts a
capitalized word inside a sentence as a name it may not change, no longer protects a word
that is only capitalized because of a pause.

Where the text before a pause does not end a sentence (no `.`, `!`, `?` or `…` at its
end, past closing quotes, brackets and spaces in any order, so French `« C’est fini. »`
ends one; and no line break in the spaces around the pause or in a result of spaces alone
between), the first letter of the next result is lowered, unless:

- the result opens with a quote or bracket (a quoted sentence), or not with a capital;
- the word is "I" or one of its contractions (English);
- the word has another capital, a digit or a symbol ("PR", "NASA", "GPT-4", "McDonald's");
- it is one letter ("plan B", "dash P"), but for the one-letter words "A" (and French "À", "Y");
- a term of the word list, a learned correction's meant phrase, or a person's name in People
  has the word with a capital (asked as each dictation starts; People's names are the ones last
  read: `PeopleNames` reads them in the background at launch and whenever a dictation starts
  after the store's file changed, decoding the names alone, never the voice samples, and
  never on the main thread; Run Again uses the same names);
- `NLTagger` (name type, in the dictation language) tags it as a person, place or
  organization, reading the result before the pause and the one after it as one text;
- the spell checker of the dictation language does not know its lowercase form ("alice",
  "london", "monday" in English), or has not answered yet. Hesitations ("Um", "Euh") are
  lowered without asking.

The spell checker is a service another process runs and may stall, so joining, which runs on
the main actor with each recognizer update, never waits for it (`SeamSpelling`): the answers
are kept per word and language for the process, a word not answered yet is asked once on the
spell checker's queue, and meanwhile keeps its capital. A result still being recognized is
decided again at each revision, so it is lowered once the answer comes (usually within the
same result: a lookup takes about 0.3 ms); a final result is decided once, with what is known
then, and keeps that decision for the utterance, so the committed text stays a prefix of what
follows and a late answer never changes a word already written. Run Again, which has its results
at once, asks about them first and waits at most 2 s. The tagger runs in the process (about 1
ms at the 95th percentile; its model is loaded in the background when the first dictation in a
language starts).

Only English and French dictation is changed; other languages (German capitalizes its
nouns) are joined as before, one space between trimmed results.

A word that is both a product name and a dictionary word ("Slack", "Outlook") is not
recognized as a name and is lowered after a pause; adding it to the word list keeps its
capital. The periods a pause puts inside a sentence ("…the second step. which runs
later") are left as the recognizer wrote them.

### Main window

The app's windows other than the transient ones are one main window, "Voice is Local"
(`MainWindowController`, Sources/HolosApp/MainWindow): an `NSSplitViewController` with a
native source-list sidebar and the selected section's content. Sections: Dictation ›
History (⌘1), Corrections (⌘2), Tidy Up (⌘6, see "Tidy Up"); Meetings › Meetings (⌘3), People (⌘4); Listen ›
Reading (⌘5, see "Reading section"); Settings (⌘,). A section with nothing in it shows a symbol, a headline, a sentence and
at most its one action (`SectionEmptyView`): Turn On Dictation in History while dictation is off or Open Meetings in
People. The recording controls stay in the Meetings header even when the list is empty. A status card at
the sidebar's bottom shows the dictation state and message, independently of any
meeting recording. The sidebar can be hidden, so the window fits beside a call's window
(Teams, Zoom) during a meeting: View › **Hide Sidebar** / **Show Sidebar** (⌃⌘S), the
toolbar's sidebar button, or a drag of the divider to the edge. Hidden, the section takes the
whole window, ⌘1–⌘6, ⌘, and the menus still choose sections, and the keyboard focus moves
from the sidebar to the section; it stays hidden for the next opening and launch
(UserDefaults `mainWindowSidebarHidden`). Showing it in a window too narrow for it widens
the window to the left. The window is 1280 × 800 by default and at least 560 points high;
its width goes down to 400 points with the sidebar hidden (the section's minimum) and to
601 with it shown (the sidebar's 200, the divider, and the section's 400). Every section
fits 400 points: rows of buttons wrap (History), labels truncate or wrap,
checkbox titles in Settings wrap, People's tables scroll sideways, the live transcript's
‹ Meetings and Stop and Save… and a reading's Show Text and Share… show only their
symbols. The window
remembers its frame and sidebar width, and opens from the menu's
**Open Voice is Local** (⌘0), from History / Meetings / Settings… there, from the main
menu's Go and Window menus (shown while the window is key), and from every "Setup…"
path (the launch with dictation off, a refused enable, the assistant's "Open Settings").
Each section is a view controller created on first use and kept: Corrections, Meetings,
and People are the former windows' view hierarchies unchanged in behaviour (Meetings
still drives Quick Look through the main window, `PreviewingWindow`; its 2 s refresh and
People's reread run while the section is on screen). Settings is the former Setup window
in cards: General (Open the Voice is Local window when it starts, Appearance),
Permissions (Microphone, Accessibility, System audio, Input Monitoring only
after macOS refused the hotkey tap; Accessibility, System audio, and Input Monitoring not granted
show two buttons that each do one thing: **Allow…** only asks macOS, which adds Voice is Local to
the list (again after its entry was removed) and shows macOS's own prompt if it still will, and the
**System Settings…** link only opens the page, so one click never shows both; nothing is inferred
or remembered, since macOS cannot tell whether its prompt will appear; granted, one **Open
Settings** opens the page; Microphone keeps Request… while not determined, then Open Settings; the
Setup Assistant's permission rows use the same two buttons), Dictation (on/off, Live and Accurate shortcuts, language,
speech model, fillers, Apple Intelligence fix, preview and its opacity), Meetings (record
system audio, deep transcription, titles and summaries with Apple Intelligence, speaker
labels, a link to People for remembered voices), Reading (default
voice, speed, output folder), Dictation history (Keep dictations, the count, Clear
History…, Keep the audio of dictations and its disk use, and a note that its settings never
remove meetings, which stay until deleted in Meetings), and Run Setup Assistant…; it polls
the permissions every second while on screen.

Settings stays one scrolling page, with chapters and a search field (`SettingsChapter`,
`SettingsChapterTracking`, `SettingsSearch`). A setting's caption is one line, with the rest behind a help button
(`SettingsCaption`, `HelpPopoverButton`), and search looks in both. What is sent, and what stays on this Mac, stays in the
line that shows. The sidebar lists the cards under Settings as
chapters (General, Permissions, Dictation, Meetings, Reading, Dictation history), always
shown and indented under it. Choosing a chapter scrolls its card to the top, smoothly when
Settings was already on screen (at once with Reduce Motion), and clears a search. While the
user scrolls, the sidebar marks the chapter whose card has reached the top (within 60 points);
at the end of the page, where the last cards cannot reach the top, it keeps the chapter the
user chose in the sidebar (or went to with Return) while its card is in view, else marks the
last one; scrolling that card out of view ends the choice, and a chapter scrolling marked never
counts as chosen. Scrolling from the top with the Settings row marked marks General at once.
Clicking the marked chapter (or Settings) again goes back to its top. The Settings row shows the page
from the top; ⌘, and the menus' Settings… show it where it was left (the sidebar marks the
chapter it shows, or Settings at the top). While a search is open the sidebar marks the
Settings row, whatever the filtered page shows. A search field above the page (⌘F while Settings
shows) filters as the user types: each word of the query must match a setting's title,
caption (a status row's current detail line), or keywords, ignoring case, diacritics, and
width, as the text's start, a word's start, inside a word (three letters or more), or as
letters in order within one word of a title or keyword ("dctn"); a title counts three times,
a keyword twice, a caption once, and ties keep page order. Only the matching settings show,
in page order, under their cards' headings; a row its state hides (Input Monitoring) is never
shown; "No settings match" when none does. Titles and captions are searched as shown now
("Speech model: French (Canada)"). When one changes under an open search (a status row's
detail, a permission granted meanwhile; the reading folder chosen again; another dictation
language), the search runs again; the page stays where it is
unless the best match changed. The best match is outlined: Return clears the
search, scrolls to it, outlines it for a moment, and moves the focus to its control when the
control can take it (Full Keyboard Access); the sidebar marks its chapter, or, for Run Setup
Assistant… (below the cards, in no chapter), the chapter at its place as scrolling there would
mark it (Dictation history at the end of the page). Escape clears the search and returns to where the
page was. VoiceOver hears how many settings match and where Return goes. The meeting's
transcript and editable review are part of Meetings (see "Live transcript"). The Setup
Assistant, meeting start panel, and dictation preview use separate windows.

Launch and closing (`MainWindowLaunch`): the first launch opens the Setup Assistant (and
the check after its reopen), and a launch with dictation off opens Settings, as before.
When launch opens a window, an indeterminate **Starting Voice is Local…** panel shows
while the app prepares it. Startup does not wait for temporary-file cleanup.
Any other launch opens the main window when Settings › General › **Open the Voice is
Local window when it starts** is on (UserDefaults `openWindowAtLaunch`, on by default):
on Meetings while a meeting records or saves (the app reattached to it), else on the section the
window last showed (`mainWindowLastSection`, saved each time a section other than
Settings comes on screen, since Settings also opens on its own; History when none was
saved or this build does not know it). The window comes forward
like any app's on a manual launch. Closing it never quits
(`applicationShouldTerminateAfterLastWindowClosed` returns false): the menu bar item,
dictation, meeting recordings, and readings keep running, and only Quit in the menu bar
menu or ⌘Q quits. While any of its windows is open the app is a regular one (Dock,
⌘-Tab); a click on the Dock icon brings the main window back, also when another window
(Review) keeps the icon there: restored when minimised, else opened on its last section. The
`voiceislocal` recorder the app starts for a meeting never gets an icon of its own:
`Resources/CLI-Info.plist`, embedded in the binary, sets `LSUIElement`.

Appearance (`AppearanceChoice`, UserDefaults `appearance`: `system`, `light`, `dark`;
System by default): Settings › General › Appearance sets `NSApp.appearance` at launch
and at once on a change (nil, `.aqua`, `.darkAqua`), so every window follows it: the
main window (with the live transcript), the dictation preview, Review, the Setup
Assistant, the meeting start panel, and alerts. Views draw with semantic colours only (layer colours
are set in `updateLayer`, custom drawing in `draw(_:)`), so they redraw for either.

Keyboard: ⌘1–⌘6 and ⌘, switch sections; ⌘F focuses the section's search field (History,
Meetings, Settings); ↑↓ move
in lists, Return opens (History: the text; Meetings: the live transcript, Review, or the
transcript), ⌫ deletes
after a confirmation (History: the dictation; Meetings: Delete Meeting…; People:
Forget…); in History, Space plays or pauses the selected dictation's audio and ⌘R runs it
again; Tab reaches the sidebar, list, and detail. A key does exactly what its button
does and only while that button is enabled (Meetings: `MeetingActionPolicy`, so ⌫ on a
meeting another process holds only beeps; People: not while a change saves; History:
⇧⌘C only for a dictation the fixes changed, ⌘R only for one with audio and no Run Again
running); Edit › Copy is off with no dictation
selected. Escape keeps `AppKeyboard`'s rule
(it closes the key window unless a field is being edited or a dictation runs). Controls
are standard AppKit controls with semantic colours, so light and dark mode, Full
Keyboard Access, and VoiceOver work without custom handling.

### Menu bar menu

The menu bar menu is for when a call starts and the window is not at hand, so it keeps only what is needed then:

- **Start Meeting Recording…** first, with a red record symbol and bold type so it is found at a glance. While a meeting
  records: its state and clock, then **Stop and Save…** (a red stop symbol, bold), then Pause or Resume Recording and Add Marker… (a moment, with an optional label, noted in the recording; the app has no other place for it).
  The microphone and live transcription are in the state line's tooltip; a transcription falling behind and the
  recorder's warnings get their own lines.
- Dictation's state only when it is not simply ready (off, starting, dictating), Cancel Dictation while one runs, and
  **Copy Result** while a result is kept, with **Copy Original (As Heard)** when a fix changed it (a cancelled dictation, or any
  with History off, has no History record to copy it from).
- Stop Reading Aloud while the shortcut's reading plays, **Open Voice is Local** (⌘0), and **Quit**.

Everything else is in the window: dictation's switch in Settings, correcting a dictation in History or Corrections
(its **Last Dictation** button puts the newest dictation since launch in the box, History off or on),
the live transcript and naming speakers in Meetings, About and **Check for Updates…** in the app's Voice is
Local menu. A meeting waiting for names still shows a dot beside the menu bar icon.

### Live transcript

The meeting being recorded is the first row of Meetings, its name in bold and its State
"● Recording" in red ("● Paused", "Starting…", or "Saving…" while it is in those
phases; `MeetingOpenPolicy.ordered`, `LiveMeetingPhase`). A meeting recorded by the
`voiceislocal` tool in a terminal counts too. Opening a meeting (double-click, Return, or
the Open button) opens the meeting inside the main window. Recording, processing, and saved
meetings share that entry point and the same Back to Meetings button. A meeting with usable
speaker labels shows the editable review there; other meetings show their transcript and
processing status. Choosing Meetings in the sidebar, including when it is already selected,
returns to the list through the same Back action. Pending transcript edits save first and
the meeting stays selected. A live recording continues.

Starting a meeting from the app opens its live transcript in the main window as soon as
the recorder starts, even before the meeting appears in the list.

The live transcript (`LiveMeetingViewController`) replaces the list inside Meetings: a
header with ‹ Meetings (also Escape) back to the list (the meeting stays selected), the
meeting's name, and its state (a red dot and the clock while recording; orange while
starting or paused; blue "Saving … — labelling speakers 42%" after the stop; green
"Saved" once done), then the words. Beside the state, while the app records the meeting
(starting, recording, paused), are **Pause** / **Resume** (a pause or play symbol) and
**Stop and Save…** (a red stop symbol with its title, only the symbol below 640 points so the
name and clock keep their room; "Stop Recording" while the recorder starts); their tooltips
and VoiceOver labels always name them. They follow the menu bar's Pause Recording / Resume
Recording and Stop and Save… exactly (`MeetingRecordingControls`): Pause only while
recording or waiting for audio, Resume while paused, Stop off once a stop was asked for or
the recorder is stopping; and they take its path (`performMeetingRecordingCommand`, which
checks the rules again): the same question, shown as a sheet on the main window (a modal
alert from the menu bar), then `MeetingController.confirmStop()`. They hide once the meeting
saves, and a meeting the `voiceislocal` tool records has none. They have no key equivalents
(Escape is ‹ Meetings, Return the finished meeting's button; ⌘. would be Escape too); Tab
with Full Keyboard Access and VoiceOver reach them. The meeting's menu in the list (a
right-click on its row) offers the same Pause Recording / Resume Recording and Stop and
Save… while it records. One paragraph per turn of a track: a small header
(a blue dot for Mic, purple for System, the track, the session time) over its words.
Words appear as they are spoken: the recorder writes the words live speech has heard but
not finalized (volatile results) to the session's `live.json` at most every 200 ms
(`LiveTextPublisher`, removed when live speech ends), and the view reads it and the
journal's `transcriptFinalized` events four times a second, off the main actor
(`LiveTranscriptReader`, the newest 1,000 segments). Volatile words are drawn in the
secondary label colour and turn into label-coloured text when their final result arrives.
The recorder keeps a volatile copy in `live.json` until its final segment is in the
journal, and the view reads `live.json` before the journal, so words are never missing
from both; a volatile word that starts inside a final segment of its track is already in
it and is left out (words outside every final segment stay, such as an older speech
session's still finishing after a capture restart). While the user is at the bottom (within 24 points) the view follows
the newest words; scrolling up, or selecting a finalized phrase while recording, stops that and
shows a "Jump to Live" pill at the bottom, which (like scrolling back down, or End) follows again
(`LiveFollow`).

Selecting one finalized phrase while recording enables **Correct Text…** and **Name
Speaker…**, which are also the first items of the phrase's right-click menu (a right-click
selects the word under the pointer). The selection stays on its phrase while new words
arrive (`LiveSelectionAnchor`), new words wait while a drag selects, and Jump to Live ends
the selection. Correct Text… opens with the selected words highlighted
(the word at the insertion point when nothing is selected), so typing replaces only them.
Name Speaker… offers the names already given in this meeting, then the people in People
(`LiveSpeakerNames`, read off the main actor when the view comes on screen), and still takes
a new name: the field does not complete a typed name into a known one. Text corrections appear in the live view at once; safe small mishearing pairs
are also learned in `corrections.json` for later dictations and meetings. Re-editing a
phrase reconciles the rules learned by all live edits: a shared rule remains while any
latest phrase still confirms it, and a matching rule that predated live editing is never
claimed or removed. Both actions are
saved atomically in the session's `live-hints.json`, independently of the recorder-owned
event journal. Post-processing seals the sidecar under the same lock used by writers, so
a late modal save is either included in its final snapshot or refused rather than silently
omitted. Each hint carries the finalized segment ID, track, word range, words, and
session times. After the final/replayed transcript exists, `LiveHintStage` first uses the
ID and words, then the same-track words overlapping or at most one second from those
times, and publishes corrected text before ordinary word fixes and speaker alignment.
The revision's `liveCorrectedFrom`
keeps speaker mapping in the original word space even when its words have no measured
times; automatic fixes retain both that lineage and the live-correction marks. On a retry
after automatic fixes already ran, the hint is first rebased onto their saved unfixed
revision and those fixes are rebuilt on top. After
alignment, a speaker hint names the machine speaker owning those words (or overlapping
that time) before exports. A later Review rename, including clearing a name, wins over a
live hint on later processing runs.

Microphone echo is hidden with post-processing's own rule (`LiveTranscript`, using
`EchoFilter.echoSpans` with `SpeakerAnalysis.alignmentParameters` of the meeting, so only
in a call): a run of at least three microphone words that repeat the system track's words
in order, each starting at most 1 s after (and at most 0.25 s before) its system word, is
left out; a microphone segment with no other word is not shown, and the words left on
either side of an echo are placed at their own times (before and after the system's phrase). Only the words shown take
part (a volatile word a final segment replaced is not heard twice); volatile words of both
tracks do, so an echo disappears as soon as the system track has heard the same
words. The user speaking over the call, a short reply that repeats one or two words, and
microphone words ahead of the system's stay. The first one or two volatile words of an echo
can show until the third makes it a run.

When recording stops, the screen stays on the meeting while it saves. It adopts the current
saved transcript, then the editable review when speaker labels are ready and background jobs
have released the meeting, without another
Open action or a separate window. Back returns to the list with the meeting selected; an
open word edit and pending edits pass through the review's save gate first. Navigation to
another meeting waits for a successful save and follows only the latest destination; a
refused save or navigation elsewhere cancels the request. Closing the main
window uses the same gate; a refused save cancels that close request. A meeting whose recorder stopped before it was saved shows
"Interrupted" (orange); recovery is in Advanced. A failed or damaged one shows its status.

Processing progress appears in the meeting header and list. A progress bar and percentage
use `postprocess.json`'s current stage fraction. Final transcription reports the share of
audio transcribed; stages without a fraction show activity. These describe the current
step, not an estimate of remaining time. Foreground speaker labelling also reports progress
when the saved meeting is already complete. A temporarily unreadable saved transcript leaves
the last readable revision visible. Volatile words cannot be corrected;
their finalized run supplies the durable identity and timing first.

### Reading section

Reading (⌘5, `ReadingPane`) makes the same file as `voiceislocal read` from inside the
app. A **New reading** card holds one field ("Paste a link, or drop a PDF, Word, HTML,
Markdown or text file here") with **Choose File…**, a row with the Voice picker and
**▶ Preview**, and a row with the Speed slider and **Make Audio** (Return), so it fits
the section's narrowest width. The field takes an `https://` link with any host (an intranet
name or an IP address included; a bare "example.com/page", which must look like a site, gets
`https://`; `http://` is refused with a hint, as in the CLI), a
`file://` URL, or a path; files are the extensions `DocumentLoader` reads
(`ReadingSourceParser`, HolosContent). Files and links dropped anywhere on the section, or
pasted with ⌘V outside a field, go through the same parser: file URLs first, then web URLs,
then each line of text; one source fills the field, several are all added at once, and the
ones that cannot be read are named under the card.

The Voice picker opens a compact popover, shared with Settings › Reading: **Search voices**,
a **Language** filter, **Automatic**, and a scrolling list (`ReadingVoiceList`, HolosSynthesis).
The list is alphabetical by voice name across natural and system voices, then by region; versions
of the same voice in one region show Premium before Enhanced before System. Every row separates
the voice's name from its language, region and quality. Novelty voices are omitted. Search matches
every typed word across the name, language, region and quality, ignoring case and accents; a language
filter includes every region of that language. The list shows the match count and an explanation when
there are no matches. Up/Down moves the highlight, Return chooses it, a row click chooses immediately,
and Escape dismisses without changing the voice. Automatic is available regardless of filters; a
download hint points to Settings › Reading when a natural pack is missing. Installing voices refreshes
an open picker while keeping its search and an available language filter; browsing and refreshing do
not change the chosen voice or saved preferences. The button shows the chosen voice and quality,
with the full language and region in its tooltip and accessible value.

Automatic resolves once the text is loaded, as `voiceislocal read` does (the declared or detected
language, `NativeSpeechRenderer.bestVoice`). Natural voices, once downloaded, are what Automatic
picks for English and French (see "Natural voices"). Preview speaks a
sentence in the voice's language (English for languages without one) with
`AVSpeechSynthesizer.speak`; a second press stops it. Speed is 0.8×–1.4× in steps of 0.1
(`ReadingSpeed`): 1× passes no rate (the renderer's default, as the CLI without
`--rate`), 0.8× is rate 0.42 and 1.4× is 0.6, linear in between. `AVSpeechUtterance`'s
rate scale is not documented as a multiplier, so these anchors are an estimate, not
measured.

Each reading is a `ReadingEntry` (source, title, requested and actual voice, speed, output
path, render cache, state, progress, duration, chapters) in an index,
`Application Support/Holos/ReadingLibrary/library.json` (0600, written atomically;
`ReadingLibraryStore`; schema version 2, which adds text selected in another app as a source, kept only as the
reading's saved text; a version 1 index is read as it is and saved as version 2). An index that
cannot be decoded is renamed aside
(`library.json.unreadable-<date>`) and a new list starts; one a newer build wrote (a higher
schema version) is shown exactly as saved: nothing in it is continued, changed, or
deleted, and its rows refuse Try Again, Resume, and Delete (`ReadingLibrary.launchPlan`).
While the list cannot be saved (that case, or an index that could not be read) no new
reading is made: it would leave the list at the next launch and keep its cache with no row
to delete it from. An index not found in a folder that cannot be reached (a support folder,
`HOLOS_SUPPORT_DIR`, on a drive or share that is not connected) is not an empty list: the list
is unavailable, never written, and read again when the section shows or its window comes back
(so is one that could not be read, an I/O error or a permission); nothing is written in its
place. A save writes over only the index the store read or last wrote (by its file identity),
checked and replaced under a lock across processes (`flock` on `.library.lock`; on a volume
without `flock`, a reservation file made exclusively, `.library.reservation`, taken over when
its process ended; saved texts and the launch's sweep take the same lock): one put there since
(another disk mounted at that path, another copy of the app) is kept and the save fails. A
support folder reached through a link counts where the link leads. A saved text is never replaced (an exclusive
rename), and one not found in a folder that cannot be reached is not "none saved". Each
reading keeps the output folder Settings › Reading named when it was added. The index
is read at launch, and every save of it (and the removal of made readings' saved texts after
it) runs off the main actor, one at a time in the order asked; a save a reading must wait for
(Add, Delete's mark, the output chosen before rendering) is awaited, other saves wait while a
Delete's mark is being saved (so none writes a mark whose own save failed), and the quit saves
synchronously, waiting at most 10 s (a folder that does not answer is a failed save, which the
quit says), leaving out an addition whose own save is not known yet. Every save is flushed
(`fsync` of the file, then of its folder) before it counts, and a saved text is placed without
ever replacing one (an exclusive rename, else `ExclusivePublisher`'s exclusive copy). A Delete
whose support drive goes away meanwhile keeps the reading. An index larger than the 64 MiB `load` reads is not saved (the one there
stays), and a save that adds a reading stops at 32 MiB, so a full list can still be changed
and deleted from. A save a quit or crash cut off leaves a `.<name>.<UUID>.tmp`
temporary: the launch removes the index's and the saved texts', and Delete removes its
reading's. Document paths, typed or dropped, keep their spelling too; they are looked up off
the main actor (a drag passing over is judged from what the pasteboard offers alone).
The loaded document is saved beside it (`Documents/<id>.json`) before anything is
rendered, and kept until the reading is deleted, so Resume and Try Again read the same text
without fetching the page again, and **Show Text** shows it; a document that cannot be saved,
or a saved one that cannot be read back, fails the reading rather than loading the source again.

**Chapter Files…** (under ··· on a made reading with chapters) asks for a folder (the last one chosen is offered again, such as one
that syncs to a phone) and makes a folder there named after the reading: one `.m4a` per chapter, `01 Chapter Name.m4a`,
tagged with the chapter and the reading's title, and `Playlist.m3u8` (`ReadingChapterFiles`; `voiceislocal read
--chapter-files`, beside the finished file). The audio is copied from the finished file without encoding it again. It is
made under a hidden name and named last, a name already taken gets a number, and it is the person's from then on:
deleting the reading leaves it. The one file remains the reading, which the app plays and follows.

**Show Text** opens `ReadingTextWindow`, one window at a time, to read along with the voice: the
saved text (`ReadableDocument.plainText`, the same string the script speaks), selectable and copyable
but never editable, over ▶ Play, a seek bar, **Follow Voice**, and **Copy Text** (the whole text). Space
plays or pauses. The bar of a reading not loaded in the player starts it from the place chosen. The
sentence being spoken is highlighted with a rendering attribute, so it never touches the text, the
selection, or what is copied, and the view scrolls to keep it in view while Follow Voice is on. Scrolling
or selecting turns Follow Voice off so the place being read stays put; the highlight keeps moving, and
turning it on goes back to the voice. The window closes with the main window and when its reading leaves
the list. A reading an earlier version made has no saved text and says so.

The times come from `ReadingTimeline` (HolosContent), read from the manifest the render cache keeps
after the file is made, so readings already made follow too, without rendering again. A part's start is
exact: its rendered duration, plus the silences the joiner put before it (`ReadingPart.silenceBefore`,
the one rule both use). Inside a part, up to 3,000 UTF-16 units, a sentence's time is estimated from its
place in the part's text, since no renderer reports word times, so the highlight can lead or lag within
a part and is corrected at the next one. A manifest whose durations are missing, or whose parts' text hashes do not match the saved
text, gives no timeline: the text shows with no highlight and Follow Voice is off and says why.

`ReadingController` (HolosApp) runs the readings one at a time through
`ReadingWorkQueue` (HolosContent): first come, first made; Stop takes a waiting one out at
once and cancels a running one, which ends as stopped unless it finished anyway. The work
loads the source (`DocumentLoader`, or `WebArticleExtractor`'s offscreen web view on the
main thread), fixes the voice, picks the output (`<folder>/<Title>.m4a`, "Title 2.m4a"…
when the name is on disk or taken by another reading in the list; `ReadingLibrary.outputURL`),
and renders with `ReadingPipeline` in this process into the pipeline's cache in
`Application Support/Holos/Readings/Output-<hash>` (the explicit-output cache of
`voiceislocal read -o`), resuming it when it exists. The chosen output and cache are saved
in the index before rendering starts; a save that fails stops the reading. The pipeline reports progress
(`ReadingRenderProgress`: each part as it starts, then the join) to the row, and each part once it is made and
saved (`partMade`, a `ReadingMadePart`: its file in the cache, duration, and the silence the joined file puts before
it, `ReadingAudioFormat.silenceBefore`; on a resume, the parts it keeps once their checksums are checked again). The
joiner and anything playing the parts place them by the same rule (`ReadingAudioFormat.silenceFrames`). The pipeline is
main-actor isolated, so it runs as a task on the main actor: speech synthesis and AAC
encoding happen on AVFoundation's threads, and a document file is loaded and every part and
finished file is hashed on a detached task (`DocumentLoader` uses none of AppKit's
main-thread-only HTML importer), so the window stays responsive; a web page is extracted on
the main thread, which `WKWebView` requires. The output and cache are chosen off the main
actor too (`ReadingLibrary.location`); the render's start (locations checked, lock and
reservation taken, cache made or its manifest read: `ReadingPipeline.prepare`), its manifest
saves, and its part-file moves run there; and the finished file is published there (on a volume
without an exclusive rename, the copy into place is written and flushed there, its identity
saved in the manifest first; a copy whose removal cannot be confirmed, because the place it is
moved aside to is taken or its drive went away, keeps that identity) and the part files
removed. What is left on the main actor is releasing the lock and the reservation and removing
the run's joined file when it ends. A Stop reaches every checksum
between its 1 MiB chunks, and a resume stopped while it checks a finished file ends stopped,
never made. Delete's checks and removals run on a detached
task too, while the entry stays saved marked for deletion (hidden). A new reading is queued
only once the index saving it succeeds, and its output is recorded as the path the pipeline
writes (links in the folder resolved); a manifest that names the file through another path
still counts when both name the same file (`ReadingPathIdentity`). A new name is compared with
the other readings' outputs through their folders' links resolved, and a name whose render
cache another reading holds (the same text and settings reach the same cache through the
same file) is never used, so two readings never share, or delete, one file.

Rows show the title and one detail line, and keep their actions in fixed columns, so they line up down the list
whichever a row offers: the main action, Show Text, Share… (Stop or Resume for the conversion), and **···** with what
is seldom needed (Show in Finder, Chapter Files…, Delete…), which a right-click on the row offers too, after the row's
own actions. The detail line starts with where the reading came from: the site without "www.", the kind of document
("PDF", "Word", "Markdown"), or the app of a selection; the file's name and size are in its tooltip. Then: waiting
(Stop); loading, or "Making · part N of M" with a bar, adding "playable from the start" once its first part is made
(Stop); joining; made (length · chapters · voice, and the speed when not 1×) with **▶ Play** (an
`AVAudioPlayer` in the app, Space or double-click, one reading at a time; stopped when the
window closes). The reading loaded in the player has a taller row with a seek bar
(`ReadingSeekBar`): elapsed time, the bar, the length. Play or Pause stands on that line too, apart from the conversion's Stop
above it, which leaves what is ready playing; the conversion's Resume then stops that, and Play is offered again once the
resumed run has checked its parts. While it plays from its parts the bar moves through what is made ("4:10…" for the
length so far). The release of a drag seeks, the player does
not move the knob meanwhile, and ← and → with the row selected (and VoiceOver) move 15 seconds, since a pixel of a long
book's bar can be nearly a minute. **Show Text** opens the text window (see below); **Share…** (`NSSharingServicePicker`, ⇧⌘S);
**Show in Finder** and **Delete…** (⌫) under ···; in a row narrower than 600 points Show Text and Share…
show only their symbols and the columns take only what they need; failed (the error, **Try Again**); stopped (where,
**Resume**). A
made reading whose file is no longer there, or was replaced by another file (its file
identity, saved when it was made, differs), says so and offers only Delete; Play, Share…,
and Show in Finder use only that same file (Play reads the file opened and checked, through /dev/fd; Share… hands over a clone or copy made from it). A file's identity is its
volume's UUID where it has one (else its device number), its file ID, and its creation time:
a file whose identity is not the recorded one (a share mounted again gets a new device
number), or one made where its identity could not be read, is read once, off the main actor,
and when its checksum is the reading's its identity is recorded anew; meanwhile the row says
"Checking its file…". Rows show only what the last check of the files found
(`ReadingController.refreshFiles`, `ReadingLibrary.fileStatus`, off the main actor, at
launch, after a reading is made, and when the section shows or its window comes back):
nothing is looked up while a row is drawn or the player's position ticks, and Play and
Share… open the file off the main actor; a FIFO or device put at a reading's path (or at its
index, saved text, manifest, or a document to read) is refused at once, never waited on.
Playback that fails (a file that cannot be decoded, or that does not continue after a pause)
says so; a Play whose file opens slowly is dropped when another Play, a Pause, or a Stop comes
first.

A reading plays while it is made, once its first part is made (`ReadingController+Playing`): its row offers
**▶ Play** beside Stop, and Play, Space and the read-aloud shortcut start it. Its parts play in order as the pipeline
makes them (`ReadingPartFeeds` collects them from `partMade`; `PartQueuePlayback` reads each into memory two parts
ahead and plays it through an `AVAudioEngine`, `EngineSegmentOutput`), each after the silence the finished file puts
before it, so the timeline is the file's frame for frame. When playing catches up with making, it waits: the row says
"Waiting for part N of M…", still offers Pause, and goes on when the part is made; it is neither an error nor the end.
The position shows the length made so far with "…" ("1:23 / 4:10…") until every part is made. Once the reading is
made, what was not queued yet plays from its finished file, opened and checked as for any Play, from the start of the
next part's silence (`AVAudioPlayer`, sought there), playing or paused as it was; the parts are no longer needed, so
the pipeline removing them is harmless. Stop on its row stops both the making and the playing; Pause only silences
it. When making fails, what was made plays, then playback stops and says why ("Playback stopped at part N of M: …"),
never as the end of the reading. An audio device change pauses it, and Play continues. Nothing of this is saved: the
parts are the render cache's, as before. A file whose checksum cannot be read, or that changed while it was read, is shown
unavailable and read again at the next check (a file is read once per version: its identity,
size, and last change). One whose folder cannot be reached says
"Unavailable — the drive or share “<name>” is not connected" (`ReadingOutput.unreachableReason`:
a path in `/Volumes/<name>` with no volume mounted there, an empty leftover mount folder
included, or an automounted share not mounted), and Delete keeps its row, cache, and saved
text until the drive is back and the file can be looked for: not found is "gone" only where
its folder can be reached. A drop of things that cannot be read is taken
so its reason shows under the card. Delete (⌫, with a
confirmation) first saves the entry marked for deletion (`deletePending`, hidden from the
list), stops it if it is being made, then moves the reading's finished file to the Trash
(only when its SHA-256 matches the one saved at completion or in the cache's manifest: a
file put at that path since, or the file edited in place, is left alone, and Delete says so; the file is first moved into a private
`.holos-delete-<UUID>` folder beside it under its own name and checked there, so the file
trashed is the file checked, and one that no longer matches goes back;
`ReadingLibrary.trashVerified`), removes a copy a crash cut off (the manifest's
`publishing` identity, never for a made reading, whose copy was finished: its file edited in
place keeps that identity; nor for a file with that identity as large as the finished file,
whose size the manifest saves with its checksum (`outputSize`): a crash after the copy was
done, then an edit; a Delete moves a partly written file to the Trash too, in case it was
that file shortened; `ReadingLibrary.ownership`) the same way (moved into a private
`.holos-delete-…` folder, its identity checked there, then removed; every removal that
depends on which file is at a path, the pipeline's and `ExclusivePublisher`'s included,
goes through `ExclusivePublisher.removeVerified`; a file goes back only by an exclusive rename
or a hard link, never over a file put there meanwhile, and one that cannot go back stays
aside, its place saved with the entry, `outputAside`, for the next Delete; a reading's
Delete moves its file to `.holos-delete-<entry ID>`, so one a quit or crash cut off after
the move finds it there next time; a render removes its own partly written file through
`.holos-delete-<cache key>.publish`, and keeps that file's identity in the manifest until the
removal is confirmed, so the next resume or Delete finishes one a crash cut off (a joined
file's copy goes through `.holos-delete-<join name>`, which the same sweeps find); Delete also
removes the joined files a cut-off render left beside the output, and keeps the reading while
that folder cannot be reached and its render got to joining; all of it holds the cache's render lock, so a
`voiceislocal read --resume` of the same cache keeps the reading until it ends), removes the render cache only when it is
an `Output-<16 hex>` folder directly in the Readings cache folder, and removes the saved
text; only then does the entry leave the index. A file that cannot be
removed brings the row back with the reason, to delete again; a quit or crash in between is
finished at the next launch.

Files go to `~/Music/Voice is Local/Readings` unless Settings › Reading names another
folder: a folder the user sees in Finder, outside Documents and Desktop, which iCloud
Drive's "Desktop & Documents Folders" would upload. The default folder is created when
missing; a chosen one is not (its disk may be disconnected, and creating the path would
write to the startup disk), so the reading fails asking to connect it or choose another.
Documents dropped or chosen are the files `DocumentLoader` reads, RTFD packages included.
Nothing is uploaded; the only network access is loading the page the user pasted and, when the user chooses
Download in Settings › Reading, the natural voice packs.

Quitting while a reading is made or waits asks: **Keep Rendering** (quit now; the index
marks those readings, and the next launch queues them again, the one being made first),
**Stop** (they are saved as stopped, with Resume), or Cancel; while the index cannot be
saved (unreadable, a newer build's, or its last save failed) only Stop and Cancel are
offered, and a Keep Rendering whose save fails cancels the quit (the readings go on) and says so. A
Stop whose save fails cancels the quit (the saved list may still ask the next launch to
continue the reading) and says why; with nothing rendering, a quit first saves again a list
whose last save failed, and asks Quit Anyway or Cancel when it still cannot. The output folder and each file's path are kept spelled
as chosen (`ReadingOutput.fileURL(keepingSpelling:)`), so an NFC name on a share that keeps
NFC and NFD apart is the folder the user picked. Playback stops when the playing reading's
file is moved, deleted, or replaced. A deletion waiting
for a render the quit stopped finishes once that render ends if the quit is cancelled
(`ReadingWorkQueue.onAbandonedEnd`). The render in progress is
cancelled either way; the pipeline's next run removes what that leaves. A reading found
waiting or being made at launch without that mark (the app crashed or was killed) shows as
stopped, with Resume. When the quit is cancelled after that question, at once (a meeting's
question answered Cancel) or later (a meeting that could not be stopped,
`waitBeforeQuitting`), the kept readings continue at once (`quitCancelled`).

### Read the selection aloud

**⌃⌥⌘R** in any app reads the text selected there aloud (`ReadAloud`, HolosApp). The text is
read through Accessibility (`SelectedText`, HolosDesktop): the focused element's selected
text, or, for web content whose focus sits on a child, that of the nearest of its first 8
ancestors that has one; Chromium and Electron apps are first asked to build their
accessibility tree (`TextInsertion.enableAccessibility`). Nothing is copied: the pasteboard is
left alone, so an app that does not tell Accessibility its selection gives "No selected text
found". A secure input or password field is refused, as in dictation, and so is a press while
Accessibility is not granted.

The selection becomes a reading in the Reading list (see "Reading section"): its source is
`ReadingSource.selection` with the app's name ("Selected in Notes"), its text is
`ReadableDocument.selection` (paragraphs as in a plain text file, `PlainTextReader`; titled by
a first line that looks like a title, else by its first 8 words), saved before the index names
the reading, since it is the only copy. It is made with Settings › Reading's voice and speed,
like any other reading, and plays in the app as soon as its first part is made (the rest as it
is made, see "Reading section"), after the readings the shortcut added before it: they play in
the order asked, each once its first part is made and nothing else plays; one that fails or is
stopped before it plays is skipped, and one whose making fails while it plays stops once what
was made has played (a failure says so either way). A short notice under the
pointer, like dictation's, says "Making audio…" with its title, or why nothing is read. The
readings stay in the list with their text (Show Text), file, and row like any other.

The menu bar menu shows **Stop Reading Aloud** while a reading the shortcut added plays or
waits: it stops the one playing, and the waiting ones are still made but not played. Closing
the main window stops a reading played from its row, never one the shortcut started. The
section's ▶ Play and the shortcut share one player, so the row of a reading the shortcut
plays shows Pause and its position.

The shortcut is a Carbon hot key (`ChordHotkey`, `RegisterEventHotKey`): macOS gives it to
this app alone and the front app never sees it, and it needs no Accessibility or Input
Monitoring of its own. It is on unless turned off in Settings › Reading › **Read the selection
aloud** (UserDefaults `readSelectionAloud`), whose row says when Accessibility is missing or
another app holds the chord.

### Natural voices

Reading can use natural (neural) voices besides Apple's: Kyutai's Pocket TTS (CC BY 4.0) in Fluid Inference's
Core ML conversion, run with FluidAudio 0.17.3 (the version the app already pins). Voice identifiers are
`pocket:<language>:<voice>` (`pocket:en:alba`, `pocket:fr:estelle`); `NaturalVoiceCatalog` (HolosSynthesis) lists
them with the licence of the recording each voice prompt was made from (the Pocket TTS model card maps voices to
recordings; https://huggingface.co/kyutai/tts-voices gives their licences). Only voices whose recording allows
commercial use are offered: 19 English voices (Alba, CC BY 4.0; twelve VCTK voices, CC BY 4.0; six CC0 voices) and
Estelle in French (Kyutai's own recording, CC0). `cosette` (Expresso) and `jean` (EARS) are CC BY-NC 4.0 and are
listed but never offered; voices not offered are deleted from the downloaded packs. The picker shows "Alba"
with "English · Natural" below it, the CLI "Alba (Natural)" with quality `natural`. Preview with a natural voice has the tool
render the sample sentence (a few seconds), then plays it.

**Where it runs.** The app does not link FluidAudio (as for speaker labels and deep transcription): a part of a
natural reading is rendered by the bundled tool, `voiceislocal say --voice pocket:… --text-file <part text> --output
<part file> [--rate R]` (`HelperNaturalRenderer`, HolosApp), and the pipeline's renderer routes by identifier
(`RoutingSpeechRenderer`, HolosContent: `pocket:` voices to the tool, the rest to `NativeSpeechRenderer` in the
app). The model's memory (peak footprint 0.6 GB for English, 1.6 GB for French) stays out of the app and goes with
the process; Stop sends it SIGTERM. One helper runs at a time in the app (`NaturalVoiceHelperGate`): a Preview
asked for while a reading's part renders waits behind it, and a Preview started again waits until the helper it
replaced has exited, so the model is never loaded twice at once. The tool runs detached, so quitting Voice is Local stops every natural-voice
helper still running (a reading's part, a Preview) and removes their temporary folders (`NaturalVoiceHelpers`,
from `applicationWillTerminate`); a part cut off so is rendered again on Resume. A crash or SIGKILL skips that, so
the app also passes its pid (`--parent-pid`): the tool watches it (a process-exit event, and `getppid()` once the
watch is set, for an app that ended before) and, when it ends, cancels the render (its temporary file beside the
part goes) and removes the app's folder for it, only when that folder is the one the app made for it (a
`holos-natural-<UUID>` folder in the temporary folder holding a marker that names the app's pid;
`NaturalHelperScratch`), never another folder named with `--scratch-directory` (`NaturalHelperRun`, HolosSynthesis). A tool started so also takes a
lock on its output (`NaturalOutputLock`: one file per output path in `holos-output-locks` in the temporary folder),
so the tool a relaunched app starts for the same part waits until one an ended app left running has exited. The
tool's own temporary files (the
recognizer's and the system voice's) go in the folder the app gives it (`--scratch-directory`), the one it deletes;
at launch the app removes `holos-natural-`, `holos-preview-`, `holos-check-`, and `holos-fallback-` folders a day
old that a crash left in the temporary folder (`NaturalVoiceTemporaries`). Each part loads the compiled model again: about 3 s for English and 11 s for
French, against about 3,000 characters (three minutes of speech, 40–90 s of rendering) per part. `voiceislocal read` and `say` render natural voices in their own process
(`NaturalSpeechRenderer` with `PocketSpeechBackend`, HolosPocket), keeping the model loaded across parts.

**Defaults.** Automatic picks the pack's default voice once that pack is installed: Alba for English, Estelle for
French (`NaturalVoiceCatalog.defaultVoice(language:installed:)`); until then, and for other languages, the best
Apple voice. A reading keeps the voice it started with, so a resume never switches voice: the app saves it in the
reading's entry before rendering, and `voiceislocal read --resume` without `--voice` uses the voice in the reading's
manifest (`ReadingResumeVoice`: for an explicit output, whose cache is keyed by every setting, the saved manifests
for the same file, text, part plan, rate, and metadata are read off the main actor and the one written to last
continues, whatever voice it used, or only one made with `--voice` when it is given; a natural reading from another
commit of the voices is refused as such before any voice or pack is checked (`ReadingResumeVoice.checkRevision`, the
app's Resume included), and one whose pack is gone says to install it again). A reading also saves its renderer's
settings when it starts (`ReadingManifest.rendererSettings`: a natural voice's fallback system voice and whether
paragraphs are heard back), and every part, a resume's included, is rendered with them (`HOLOS_NATURAL_CHECK=0`
changes only the default for new readings); the app passes them to the
tool (`--fallback-voice`, `--check`). A natural voice whose pack is gone fails with where to
download it. Preview of Automatic speaks with the voice Make Audio would use for the user's first language
(`ReadingVoices.automatic`); a sample that does not start playing is reported under the card, not left as Stop.
`say --text-file` reads only a regular file, at most 16 MB, decoded strictly.

**Models.** `voiceislocal setup --natural-voices [--language fr]` downloads a pack into
`Application Support/Holos/Models/pocket-tts/<pack>/` (`$HOLOS_POCKET_MODELS_DIR` to use another folder; FluidAudio
takes the base folder as `PocketTtsManager(directory:)`, so nothing goes to its default `~/.cache/fluidaudio`):
English about 530 MB, French (24-layer pack) about 1.9 GB, as listed on Hugging Face on 2026-10-08 (491 MB on disk
for English after the voices not offered are removed). Everything comes from one reviewed commit of the repository,
`NaturalVoiceModels.revision` (91748676fe3c8b2eb3007b3125253bcd898202c3; models and voices alike, the voices being
its `constants_bin/*.safetensors`), never the moving `main`: the listing, FluidAudio's downloads (through
`ModelRegistry.revisionOverrides`), and, for the French pack, the root `encoder_recover_pinv.bin` that FluidAudio
would otherwise fetch from `main` at every load. The marker records the commit; a pack counts as installed only when no install
holds its lock and its files are there (each model's files and each offered voice, not empty; a cheap look, so one
damaged since is repaired by the next setup); a pack from another commit counts as not installed, and the next setup downloads it again at the pinned one. A reading made with a natural voice records
the commit in its cache key and manifest (`ReadingManifest.modelRevision`; none for an Apple voice, whose key is
unchanged), so after the commit changes it is never resumed with parts of two versions: the resume says the voices
changed and the reading must be made again. The app's Resume and Try Again reopen the reading's own saved cache
(`ReadingLibrary.savedLocation`), not the one its settings would name now, so the refusal shows on its row and Delete
removes the old parts (the constant is updated with the FluidAudio
pin, after checking the new commit's card, licences, and listing). It downloads into `<pack>.download/`: the
repository's listing is read first through FluidAudio's `ModelRegistry` (its host and mirrors), at the pinned commit
(each file's size and digest: SHA-256 for LFS files, the Git blob SHA-1 for the others), every listed file is ensured
with FluidAudio's
`ModelHub.download(subdirectory:)` (a file already there is kept, a partial one resumed), and every file is then
checked against the listing (`NaturalVoicePackFiles`); one that fails is removed and the download fails, keeping the
rest for the next try. FluidAudio's own `ensureModels` is not used for this: it skips the download once the pack's
top-level folders exist, so a download cancelled inside the last model's weights would pass. Only a complete pack is
renamed into place, loaded, and made to speak a test sentence there (the first load compiles the models for this
Mac; Core ML keys compiled models by path, so this happens where they are used); `installed.json` is written next,
and only then are the voices not offered removed (a setup that finds the pack installed removes them again, in case
one was cut off). A pack in place without the marker (an interrupted setup, maybe an older one) is first checked against the
pinned commit's listing (sizes and SHA-256s); only then is it warmed up again without a download. One that does not
match, cannot be checked (offline), or does not load there goes back to `<pack>.download/`, where the next download checks it and fetches only what is missing or
damaged. A lock file per pack keeps two installs of it apart, and a shared one (`.install.lock`) lets only one install of any pack download or warm up at a time, whatever starts it. Settings › Reading has a row per pack: Download
(with the size), the tool's progress line and Cancel while it runs (SIGTERM; what was downloaded is kept), and the
failure's reason (offline, for instance) with Try Again; one pack downloads at a time (the other row's Download waits;
a download started anyway, before the app saw the other install, is refused by the setup),
so two models are never set up together; Apple's voices stay available throughout. The app looks at the packs' files
off the main actor and keeps what it found (`NaturalVoicesAppState.refresh`) for the menus, Preview, the renderer and
Settings. The voice menus
end with a disabled "Natural voices: download them in Settings › Reading" while a pack is missing; when a download
ends, they are filled again with the new voices and keep the voice and speed chosen on the Reading card; a pack
installed from Terminal meanwhile is noticed when the app becomes active (`NaturalVoicesWatch`), and while
another process is installing one (its install lock held) the app looks again every 3 s until it ends
(`NaturalVoicesInstallPoll`).

**Spoken form.** Before a paragraph is spoken and checked, its text is rewritten as it is said (`SpokenForm`,
HolosSynthesis), in two stages. The first is our own rules, for what a general normalizer reads badly: a file path is
said as its last part without the extension (`flight-tools/notes/BENCH_RESULTS_2026-10-25.txt` → "BENCH RESULTS
2026-10-25"), a web address as its host, `snake_case` as words, units after a number that the second stage does not
know (`MP`, `Mbit/s`, `GB`, `fps`, `ms`, …), number ranges with an en dash ("0.5 to 6"), arrows ("to", "then" in a
block with two or more, "to and from" for `⇄`), ports (`:8090` → "port 8090"), versions ("1 point 2 point 3"), a
slash between words ("dev slash ops"; `1/2` is left as a fraction), `§`, `~`, `#`, `&`, `±`, `×`, and a few
abbreviations and codec and resolution names (`e.g.`, `H.265`, `1080p`). The second is NVIDIA NeMo's rule-based
normalizer (compiled grammars, no model) that FluidAudio already bundles (`NemoSpokenForm`, HolosPocket, in the tool):
numbers, dates, times, money and common units in words. Both stages handle English and French; other text is spoken
as written. The check compares what it hears with the spoken form, and a failed paragraph's system voice reads the
spoken form too. A reading saves whether it uses spoken forms (`NaturalRenderSettings.spokenForm`, `say
--spoken-form`): readings started before have none and are resumed without them. The rules are not versioned, so a
reading resumed after an update that changed them may say a few words differently in its later parts. Measured on
the first 45 paragraphs of a technical onboarding guide (2026-10-28), the recognizer heard the new wording in the
audio ("port 8,090", "0.5 to 6 megabits per second", "frames per second", "megapixel", "section 9", "then slew
then"). The check failed about as often as before (11 paragraphs kept after two failed takes, against 12), now
mostly on names the recognizer cannot spell (a camera brand, repository and service names), which no normalizer fixes;
the user's pronunciation list (docs/design.md "Pronunciations") is applied before both stages.

**Rendering a part.** `NaturalSpeechPlan` splits the part into paragraphs (blank lines, spaces or tabs on them allowed; line breaks inside one read
as spaces) and feeds Pocket TTS one paragraph at a time; it splits a paragraph into sentences itself. A paragraph
over 1,000 characters (a text without blank lines is one paragraph) is fed in groups of whole sentences of at most
1,000 characters (a longer sentence split after its clauses, then between words), with no pause between groups but
the voice's own, so every block's samples stay small (about a minute of speech). Pauses: 0.6 s
between paragraphs, 0.9 s after a heading (a first block followed by others that is at most 100 characters and ends
without sentence punctuation), none after the last block (the pipeline's 0.5 s and 1 s gaps go between parts). No
extra pause is put between sentences: measured on a made-up 4-paragraph text, Pocket TTS leaves 190–350 ms between
its sentences. Each paragraph is a fresh session (`PocketTtsManager.makeSession(voice:seed:)`) with one fixed seed,
so a resumed reading sounds as it would have: two renders of the same text were byte-identical (also across debug
and release builds). The samples get FluidAudio's own post-processing (rumble removed, de-essed), as its one-shot
synthesis does. Each paragraph is written to a temporary file beside the output as soon as it is made (the file is
published once whole), so a long text never holds more than one paragraph's samples; a part is at most about 3,000
characters anyway.

**Speed.** Pocket TTS has no speed control. The slider's speed (the inverse of `ReadingSpeed.rate(for:)`, so 1.2× is
1.2×; continued linearly for `--rate` outside the slider, within 0.5×–2×) time-stretches each paragraph's speech
afterwards with `AVAudioUnitTimePitch` rendered offline (`TimeStretch`), pitch kept; the pauses are not stretched.

**Per-paragraph check.** After a paragraph is rendered it is heard back with Apple's on-device recognizer
(SpeechAnalyzer, `AppleSpeechChunkChecker` in the tool: no extra model, already installed for dictation) and compared
with its text (`SpeechChunkCheck`): words case-, accent-, and punctuation-folded, and numbers left out on both
sides, whichever way they are written: words with digits ("2015", "3,5", "2nd", "1er"), English and French number
words ("twenty fifteen", "trois virgule cinq", "deuxième"), and "and", "point", "et", "pour" between two of them. The
voice reads "2015" as words the recognizer may write as digits or spell out; leaving numbers out on both sides makes
the check blind to a misread number but never fails a right one. It fails
when the word edits exceed 15 % of the paragraph's words (at least 2), when the lengths differ by more than 8 words
(cut off or run on), or when nothing is heard. A failed paragraph is rendered again with the next seed. One that
fails again is also read by the best Apple voice for the language (converted to 24 kHz), and that reading is heard
back the same way: it replaces the better of the two takes only when its word error rate is at least 15 points lower
(`NaturalSpeechRenderer.fallbackMargin`); otherwise, or when its reading cannot be checked, the natural voice keeps
the paragraph. Technical text (code names, paths, units, arrows) is heard wrong whichever voice reads it: on a
45-paragraph onboarding guide (2026-10-28) 11 paragraphs went to Ava before this comparison, and Ava was heard no
better than Alba on any of them (worse on 7), so none does now. A paragraph the model cannot make at all is read by
the Apple voice unchecked. The tool says what it chose on stderr ("Paragraph 3 is read by Ava…", "Paragraph 3 keeps
the natural voice: Ava … was heard with 40% of its words wrong, against 31%."; the app logs it). With no recognizer installed for the
language the check is skipped (said once, and not looked for again by the same renderer: a book's parts in
`voiceislocal read`; the app logs the note once per launch), and a recognizer error is said per paragraph and keeps the take;
`HOLOS_NATURAL_CHECK=0` turns it off. The locale is the first of the language's whose assets are installed, the
user's regions first (the inventory lists `fr_FR` while only `fr_CA`'s assets may be there). Measured cost: 1.4 s
of checking for 53.5 s of English speech in 4 paragraphs (9 % of a 15.4 s render), 0.6 s for 24.7 s of French
(2.5 %).

**Measured** (M4 Pro, macOS 27, release build, 2026-10-08): English Alba, 53.5 s of speech in 15.4 s with the check
(3.5× real time overall, about 4.9× once the pack is loaded); 24–29 s while other builds kept the machine busy.
French Estelle, 24.7 s in 24.1 s with the check (about 1×, of which 11 s is loading the 24-layer pack; about 2×
after). The opt-in integration test rendered 13.3 s of English in 3.6 s. The warm-up after the download loaded the
English pack in 3.5 s and spoke its test sentence in 4.2 s (the research had seen 1–7 minutes for a first load; not
here). Installing took 99 s for English and 621 s for French (download included).
`HOLOS_NATURAL_STATS=1 voiceislocal say …` prints a render's timings. The opt-in test
`HOLOS_POCKET_INTEGRATION=1 ./scripts/test.sh --filter PocketIntegrationTests` renders a paragraph with the real
model (skipped by default, so the suite stays offline).

### Pronunciations

Names and jargon no rule can know how to say ("XIMEA" is "zay mee ah") are said by a spelling the user gives:
Settings › Reading › Pronunciations, or `voiceislocal pronunciations set XIMEA "zay mee ah"` (`list`, `remove`).
Edit… opens a sheet over the main window (`PronunciationsSheet`): the list, a field for the word as written and one
for how to say it (choosing a row fills them), Save (adds the word or changes its spelling), Remove (or ⌫), and
▶ Listen, which says the spelling with Settings › Reading's voice and speed (a natural voice's sample is made by the
bundled tool, a few seconds). The
list is `Application Support/Holos/pronunciations.json` (`PronunciationStore`, HolosStorage): versioned, written
whole and atomically (0600) under an exclusive lock (`pronunciations.json.lock`) on the list as it is on disk then; a
damaged file or one from a newer Voice is Local is refused, never overwritten, and fails the renders that read it.
At most 1,000 entries; each side at most 100 characters, whitespace collapsed.

- Matching (`PronunciationList.respelled`, HolosCore): whole words only (no letter or digit on either side, so
  "XIMEAs" and "XIMEA2" are left), a space in an entry matching any run of whitespace. Smart case: an entry written
  in lower case matches in any case ("ximea" also matches "XIMEA" and "ximea-server"); one with a capital matches only
  as written ("US" never matches "us"). One pass over the text, so a spelling is never respelled; where entries
  overlap, the one starting first wins, then the longer, then the one written exactly as the text has it.
- Every reading voice uses it: Apple's voices (`NativeSpeechRenderer`) and the natural voices
  (`NaturalSpeechRenderer`), in readings, `voiceislocal say` and `voiceislocal read`. The natural voices respell
  before the spoken form (docs/design.md "Natural voices"), so an entry matches the text as written. A paragraph a
  system voice reads in a natural voice's place gets the respelled text.
- The list is read when each part starts (in the app: the natural voices' helper reads it itself for its part), so
  an edit counts from the next part rendered, a reading being made included. It is not part of a reading's saved
  settings or of the cache key of `voiceislocal read --output`.
- The per-paragraph check cannot hold a made-up spelling against what it hears ("zay mee ah" is written "Xiamia"):
  each word of a spelling used in the paragraph may be heard as any 0 to 3 words at no cost
  (`SpeechChunkCheck.maximumWordsPerSpelledWord`), and a paragraph heard as nothing still fails.

### Dictation history

Each finished dictation that produced text is recorded (`DictationRecord`, HolosCore):
its utterance ID, time, the target app's display name (the typed-into app for keystroke
targets, else the owner of the Accessibility target or the frontmost app at key-down,
through `NSRunningApplication`), the locale, the text as written (or as offered for Copy
when it could not be written), the recognizer's text before filler removal, corrections,
and Apple Intelligence, the fixes (fillers removed, corrections applied, words the
on-device fix changed, counted with `WordDiff`), the outcome (inserted, typed, needsCopy,
unverified, targetChanged, partly written or not, with the reason), for a partly written
one the rest exactly as Copy Result offered it (`unwritten`, with its leading space;
History's Copy copies it, and the detail shows it under the whole text), the seconds from
Listening to release, and the word count. Every way a dictation ends builds its record by
one rule (`DictationRecord.endText`, `Outcome.afterFailure`): a failed dictation that had
recognized words keeps the text as written or offered, with Apple Intelligence's fix and
its changed-word count, and the outcome the stream left (unverified after an unconfirmed
write, targetChanged after the app or field changed, else not inserted; partly written
when a prefix went in); a cancelled one, one that recognized nothing, and one
refused at key-down (a secure or password field, secure input on) are not: the draft a
record is made from exists only after the key-down checks passed, and nothing is
recorded while secure input is on at the end either.

Storage (`DictationHistoryStore`, HolosStorage): `<supportRoot>/History/dictations.jsonl`
(Application Support/Holos unless `HOLOS_SUPPORT_DIR` is set), one compact JSON line per
dictation appended with `AtomicFile.append` (0600, folder 0700). Reads stream the file a
line at a time, so a Forever history of any size stays readable; a line longer than 8 MiB
(or damaged, or torn by an append in progress) is skipped, never the whole file. Deleting
one, Clear History, and the retention sweep rewrite the file atomically; every sweep,
Forever and Off included, also drops lines that cannot be read. A line of a later schema
version (a newer Voice is Local) is not shown but is kept byte for byte by every rewrite
(the retention sweep removes it only when it can read its date and it is past the cutoff;
Clear History removes it), so opening the history with an older build loses nothing; such
lines count as kept (History and Settings say so, and Clear History and History Off's
offer stay available). A history file that cannot be read is reported (footer, status,
Settings), never shown as an empty history, and Clear History stays available (a Clear
that succeeds makes it readable and empty again). History and Settings read the file again
whenever they come on screen or the window becomes key, so a `voiceislocal history clear`
run meanwhile shows at once. Writes hold
`dictations.lock` (flock), so the app and `voiceislocal history clear --yes` never
interleave. The app (`DictationHistoryService`, HolosStorage) runs every file operation on
one serial queue off the main actor, keeps the records in memory for the History section,
applies changes made while a reload reads the file to what it read (a dictation finished
during the launch load is merged, not lost), and waits for the queue (at most 5 seconds)
when it quits, so a dictation just recorded, deleted, or cleared reaches the file. A change
shows at once; when its write then fails (a full disk, a folder that cannot be written),
the History footer and the status message say so ("The dictation could not be deleted;
it is still kept on this Mac.") and the records are read again from the file, so a failed
delete or clear shows its dictations again and a failed append is not shown as kept. Once
a later write succeeds, the footer and the status message stop reporting the failure. A
final transcript that comes back empty after text was written while the user spoke is
still recorded, as unverified, with the text written (or its fixed form).
Turning History Off offers to clear what is kept once the history has been read, so an Off
chosen before the launch load finished still counts the dictations on disk.
Retention is UserDefaults `historyRetention`: `off`, `7`, `30` (the default), or
`forever`, swept at launch, once a day, and when it changes. Off stops recording and
offers to clear what is kept. The text never goes to `os.Logger`, and the clipboard is
touched only by the user's Copy or Copy As Heard (History) and Copy Result / Copy
Original (menu). History's Correct… opens Corrections with that dictation: the last one
is compared with its text as recognized, as before; an older one with its text as
written, the only form History keeps. Corrections knows which dictation it holds by ID,
so learning from an older one never replaces what Correct… on the last dictation opens, even
when the two have the same text.

The History section (`HistoryPane`) shows the list (a search field, "Search dictations",
over the dictations grouped by day) and the selected dictation's detail side by side, split
by a divider. The list starts at 40% of the section's width, from 220 to 360 points; the
divider widens it until the detail is down to its minimum (240 points) and narrows it to
200 points, where the search field's placeholder still reads whole. The width a drag leaves
is kept for the next opening and launch (UserDefaults `VoiceIsLocalHistoryListWidth`);
resizing the window is not a drag. Whenever the section's width changes the list gets its
width again (the default for the new width, or the dragged one) as far as the detail keeps
its minimum; it goes under 200 points, down to 150, only when the window is too narrow for
both minimums (400 points with the sidebar hidden), and once the window widens again the
list returns to its width rather than staying where the narrow window left it. The
list's width is set by moving the divider (`setPosition`), never by a width constraint: a
preferred-width constraint at the detail's holding priority left the split's layout
ambiguous, and AppKit then refused to move the divider at all.

### Dictation audio and Run Again

History can keep each recorded dictation's microphone audio, so a change to the corrections,
the language, filler removal, or Apple Intelligence's fix can be tried on what was really
said. Settings › Dictation history › **Keep the audio of dictations (for Run Again)**
(UserDefaults `historyKeepAudio`, on unless turned off) shows what the audio takes on disk;
turning it off stops keeping new audio and offers to delete the audio already kept (the text
stays). History Off keeps no audio either.

Accurate mode uses a temporary copy of the microphone audio in the same recording format, including
when History is off. It removes the recording, prompt settings and helper output on completion,
failure or cancellation. Quit waits up to five seconds for cleanup. App launch sweeps abandoned capture
folders after their owning processes exit. The History audio setting controls the separate retained copy.
Run Again continues to use the Apple recognizer for the chosen language.

For the History copy, `DictationController.frameTap` hands the app every microphone frame the recognizer
took, with its utterance ID, in order and before the result; the app gives them to a
`DictationAudioWriter` (HolosAudio) made at key-down, only once the secure-field checks passed
and only when History records and keeps audio. The writer converts and encodes on its own
queue (AAC, mono, 16 kHz, about 32 kbit/s; roughly 4 KB a second plus a 25 KB container)
into `<supportRoot>/History/audio/<id>.partial.m4a` (0600, folder 0700), made on the first
frame. When the dictation's History record is added, the history queue finishes the file
and, holding `dictations.lock`, renames it to `audio/<id>.m4a` and appends the record, which
links it (`audio: {file, seconds}`; an optional field, so the schema stays 1 and older builds
read the line). A dictation History does not record (cancelled, refused at key-down, nothing
recognized, History or the audio setting off, secure input on at the end) deletes its
partial file. Audio that cannot be finished or moved is deleted and the record kept without
it.

Retention follows the text: Delete removes the dictation's audio, Clear History and
`voiceislocal history clear` remove all of it (but a partial file younger than an hour, a
dictation still in progress), and every retention sweep removes the audio of the records it
removes, audio no kept record links (its record is gone, or an older build rewrote the line
without the link, so nothing could play it), and partial files older than an hour (at
launch, all of them). Audio of a newer build's lines is kept with them. Each of these, and
Delete Audio, first moves the audio aside (`<id>.m4a.removing`), rewrites the file, then
deletes it; a rewrite that fails puts it back, so a failure never leaves a record without
the audio it links. Audio a crash left aside is put back by the next sweep when its record
still links it, else deleted. Update History keeps the audio link the file has. In memory,
the audio link lands once the append finished (`linkAudio`), under the changes made since
(a Delete Audio or an Update History made meanwhile stays), and an Update History whose
record another writer removed meanwhile leaves it removed.

Run Again (History detail, ⌘R; `voiceislocal history rerun`) reads the file back as 0.1 s
frames and feeds them to the recognizer live dictation uses (`AppleSpeechSession`, the
current dictation language with the recognizer it needs, "Dictation language and
recognizer", the word list and the learned corrections' words as contextual strings), then
runs the text steps of live dictation
(`DictationTextPipeline`, HolosCore): the results joined as dictation joins them ("Pauses
inside a sentence"), filler removal and corrections as on the final text,
and, when Apple Intelligence's fix is on and available, the fix as dictation streams it:
each recognizer result is taken as committed in turn (the last one too: the recognizer
commits it when it finishes, before the result) and each new part, cleaned as streaming
cleans it, is fixed as a chunk; what streaming held back (a trailing comma, the start of a
correction) is fixed on release as final; with the same model, sessions, and timeout
(`OnDeviceFix`, HolosDictation, which the app's `DictationFixPipeline` uses too). This is
dictation writing into a field; the live grouping of chunks (those queued while the model
is busy are fixed together) depends on timing, so a fix may differ slightly from the live
one. The comparison (`DictationRerunReport`) shows the
text as heard and as written, then and now, with the words that differ marked; what each
step did now (word changes); and `changedBy`, the steps that behaved differently from then:
the recognizer heard other words; filler removal removed fillers where it did not (in the
words heard now, or replayed on the words heard then); the corrections replaced a different
number of phrases (the same two ways) or, with no other explanation, other words; Apple
Intelligence changed a different number of words. Nothing is typed anywhere and nothing is
copied: **Copy New Result** copies only when chosen, and **Update History…** (after a
confirmation) replaces the record's text, text as heard, fixes, and language, keeping its
date, app, outcome, and audio. The player row plays the file (▶/⏸, position; Space with the
list focused) and stops when another dictation is selected or History leaves the screen.

`voiceislocal history rerun <id|latest> [--json] [--no-ai-fix] [--language xx-YY]` prints
the same comparison; `--all [--since 7d] [--json]` runs every dictation with audio and
reports, per dictation, whether the text changed and `changedBy`, with a summary per step,
to judge a change on the user's real dictations. The command reads the history, the
corrections file (Application Support/Holos/corrections.json), the word list (words.json),
and the app's saved settings
(its defaults domain `ca.orlenko.holos.app`: `dictationLocale`, `removeFillers`,
`aiFixMisheard`); it writes nothing. Without a saved language it takes the app's default
(`RecognizerLocales.preferredDictation`).
The command selects one recognizer backend for the invocation, including every record in
an `--all` batch, so a later inventory recovery cannot change recognition settings mid-batch.
The recognizer needs the language's speech model installed for the process running it
(`voiceislocal setup --locale ru-RU --backend dictation`
for a language only `DictationTranscriber` has).

### Tidy Up

Long dictation made while thinking comes out with the pauses in it: the recognizer ends each stretch of speech
between pauses with a period, so "Sometimes I stop and think. And continue. A sentence." is one sentence said
slowly. It has no paragraphs, lists or quotes either. Tidy Up rereads such a text with a language model on the Mac
and rejoins the split sentences, fixes punctuation and capitals, breaks the text into paragraphs, makes a list where
the speaker lists items and quotes where they quote someone, and drops fillers ("um"), false starts and repeated
words. Nothing leaves the Mac and nothing is copied.

`voiceislocal tidy [FILE] [--model qwen|qwen4b|s1-mini|muesli|apple] [--json]` tidies a file or standard input (at most 1 MB of UTF-8
text) and prints the result; `--json` prints `TidyCommand.Outcome`: the text, each part as sent and as used, and the
words it changed. The model is Qwen3.5 9B when it is installed, else Apple's on-device model. Apple's model
(`OnDeviceTidy`, the model of Apple Intelligence's fix) needs Apple Intelligence turned on and tidies English and
French text, as the fix does.

**Model Options…** chooses a model for the next run. Qwen3.5 4B uses the same instructions as 9B. S1-mini by
Superwhisper and Muesli Qwen3.5 2B are smaller English dictation models with their own prompts and shorter parts.
All use the same output check and word-change review. The selection applies to Tidy Up in the open window. Choose
another model and press **Tidy Up** again to compare against the same input. **Automatic** uses 9B or Apple as above.

Qwen (`QwenTidy`, HolosLlama) gave the best paragraphs and lists when the two were compared on long dictation, and
tidies languages written with spaces between words (the check counts words by them) whose words take at most about 5
tokens each: English, most European and Indian languages, Armenian and Georgian; a part that does not fit the
context keeps its own text. It runs with llama.cpp (a prebuilt framework that Package.swift pins by SHA-256) on the
GPU, in only the `voiceislocal` tool: the app tidies through that tool, and the build scripts copy the framework
into the app's `Contents/Frameworks` and sign it. The model is one GGUF file of about 5.7 GB (`TidyModel`: Unsloth's
Q4_K_M quantization, pinned by Hugging Face commit, size and SHA-256), installed in `<supportRoot>/Models/tidy` by
`voiceislocal setup --tidy-model`. The download resumes from the unfinished `.download` file (from the start when
the server sends the whole file instead; a response is checked before any of it is written, and the unfinished part
goes only once new bytes arrive), and the file is moved into place only once its SHA-256 matches; a damaged download
is deleted. With `--from FILE` (a link is followed), setup copies a file already on the Mac under its own name and
checks its size and SHA-256; the person's own file is never moved or deleted, and a file that is not the model
leaves an unfinished download as it was. Installing either way deletes what the other way left. `setup
--remove-tidy-model` deletes the model and any unfinished download. One process at a time installs or removes it (a
lock file), and `doctor --json` reports it as `tidyModel` ("downloading" while a process holds the lock). Each
request is the model's chat format with its thinking turned off (the chat markers `<|im_start|>` and `<|im_end|>` in
the person's text stay text), decoded greedily from an empty context of 16,384 tokens, so a part is up to 1,200
words, and a reply may take one and a half times the part's tokens and 256 more, and 5 minutes; a 250-word part
takes about 12 s on an M-series Mac.

`TextTidier` (HolosCore) sends the text in parts, so the instructions, a part and its edit fit the model's context
(1,200 words for Qwen, 600 for Apple's model). A part ends at the strongest break after one of the last two thirds
of its words, the latest of equals: a blank line, then a line break, then a sentence end, then any space; a short
first line ("Dear John,") stays with the text after it. Each part is exactly the text as given, its spacing and line
breaks included, and the whitespace that followed it stays between the parts in the result, so a part that keeps its
own text comes back unchanged. Each part is one request under the same instructions, which carry three worked
before-and-after examples of pause periods: without them the models kept most of those periods. A reply loses a
reasoning block, code fences and a leading "Text:" label (the prompt's own, when the reply says "text" more often
than the part), and nothing else: a line the model added ("Here is the edited text:") is left for the check below
and for the person, who sees it marked as added. The reply's line breaks become `\n`, its lines lose trailing
spaces, `*` or `•` bullets become `- `, and the edit gets the text's own line ending (`\r\n` or `\n`). The
whitespace before the first word and after the last is kept.

A part keeps its own text, and the result says why, when the model fails, takes longer than the part's limit (5
minutes for Qwen, 60 s for Apple's model), or gives an edit that is plainly not one (`TextTidier.verdict`). The
check is lenient: the person sees every word the edit removed and added before using the text, so heavy tidying of
rambling speech passes, and so can a dropped sentence, which shows as removed. Fillers (`FillerWords`) never count,
and a removed word with another copy within four words of it that the edit keeps (a repeat) does not count towards
the total. The edit fails when it leaves out more than two thirds of the other words (a summary; at least 2) or more
than 16 of any 20 words in a row (a dropped passage), or adds more than a tenth of the words (at least 2) or a run
of more than 3 (an answer, or a sentence of the model's own). Words are runs of letters and digits with inner
apostrophes, compared lowercased (`WordChanges`), so punctuation, capitals and line breaks never count. The changes
reported (`WordChanges.between`, a shortest edit script over the words) are the words the edit added, with their
place in the tidied text in UTF-16 offsets, and the words it removed there; the person reviews them before using the
text, and the command says on standard error how many there are. It exits 1 when no model could run or every part
kept its own text. Cancelling a tidy-up returns nothing.

The main window's Tidy Up section (Dictation › Tidy Up, ⌘6, `TidyPane`) runs the same command on a text pasted or
typed into its editor, the newest dictation (**Last Dictation**), or one chosen in History (**Tidy Up…**). The
editor fills the panel until **Tidy Up** is pressed. The panel then splits into equal columns, with the original
on the left and an animated progress indicator, the result, or an error on the right. Both columns scroll
independently. Cancelling or loading another text brings back the full-width editor. The app
writes the text to a private temporary file (0600), runs `voiceislocal tidy --json` on it as a child process (it
never links llama.cpp), and removes the file when the command ends; **Cancel** stops it, and so does quitting, which
deletes the file too. A text over 1 MB is refused before anything runs. The edit shows the words the model removed
struck through in red where they were, after a sentence's punctuation when they ended it (punctuation followed by a
space or the end), and the words it added underlined in green (`TidyReview`, HolosAppModel), with how many of each;
a part left as it was says why. **Copy Tidied Text** copies the edit without the struck-through words, and nothing
is copied otherwise: the edit cannot be selected, and VoiceOver reads it with each change named ("(removed: We)",
"(added: to)"). The model controls show download size and progress. **Use a File Already Downloaded…** checks
and copies a GGUF from this Mac. The commands `setup --tidy-model --model <name>` and
`setup --remove-tidy-model --model <name>` manage the named download independently, with `qwen` the default.
Each download is pinned by publisher revision, byte count, and SHA-256. One tidy-up or model change runs in
the window at a time.

### First-launch setup

A first launch opens the Setup Assistant, one page at a time, ordered so the app
reopens at most once: (1) Welcome, with Start or "Skip — Show All Settings" (Settings in
the main window); (2) the dictation language and the microphone, both in-app (macOS's own
prompt), plus "Also set up meetings", checked by default; leaving this page starts the
speech model download and, for meetings, the speaker models, which continue in the
background; (3) Accessibility, granted in System Settings and effective at once: the
page polls `AXIsProcessTrusted()` and explains removing and re-adding a stale entry;
(4) the permissions that take effect only after a reopen, grouped: Screen & System
Audio Recording (optional; without it meetings record the microphone only) and, only
when the hotkey tap was refused with Accessibility on, Input Monitoring. The user is
told to choose Later when macOS offers Quit & Reopen. Since
`CGPreflightScreenCaptureAccess()` usually reports true only after reopening, the
request counts, not the reported state; (5) Finish re-checks everything. When a
reopen-requiring permission was requested, its button reopens the app through the
normal quit (a recording meeting still asks first; a cancelled quit does not reopen):
a detached `/bin/sh` waits for the process to exit, then `open`s the bundle, and the
next launch shows the check page once. Dictation turns on when Microphone,
Accessibility and the speech model allow it, or when the download ends; when the
hotkey tap was refused, Input Monitoring is a prerequisite too: requested this run,
enabling waits for the reopen (the check page reports the outcome), otherwise
dictation stays off. Waiting for the download survives a quit and the reopen
(`setupAssistantEnableAfterSpeechModel`): the next launch resumes the install and
turns dictation on when it ends. A speaker-model install the assistant started and
that had not ended (`setupAssistantSpeakerModelsPending`) is resumed at launch too,
after the detached earlier run, which still holds the install lock, exits.

`SetupAssistantFlow` (HolosAppModel) holds these decisions and is unit-tested. UserDefaults
`setupAssistantDone` is absent before the assistant ever ran, false once it started,
true once finished or skipped; `setupAssistantAwaitingReopenCheck` asks for the check
page. An install from before the assistant (dictation on, or Microphone and
Accessibility granted) is marked done silently. Closing the window keeps the progress
for that run; the next launch shows the assistant again until it is finished.

### Learning corrections

Maintain a local database of vocabulary, explicit substitutions, and confirmed
examples. This is memory and retrieval, not automatic fine-tuning of Apple's model.

1. Apply confirmed, scoped rules with token/phrase boundaries and deterministic
   precedence. Scope by locale and optionally application/domain.
2. When supported by the chosen recognizer, pass a small relevant vocabulary set.
   Apple's documented contextual-string support is for `DictationTranscriber`;
   do not assume it also biases `SpeechTranscriber`. [3]
3. For an ambiguous candidate, ask the local language model to select among known
   replacements or leave unchanged. Validate the selected edit in code.
4. Keep the raw transcript and the applied edit record. Never allow a correction
   pass to invent a new sentence or rewrite unrelated names, amounts, or negation.

Start with an explicit "correct last dictation" action: select the corrected text,
invoke the action, and review the extracted correction. Subsequently, offer an
opt-in observer restricted to the recently inserted span in the same field. Expire
it after a short window, focus change, or unrelated editing. Accessibility does not
provide reliable general-purpose edit tracking in every app; uncertain diffs become
suggestions, not permanent rules. Edits may reflect changed intent, not recognition
mistakes. Do not learn from ordinary typing elsewhere.

The opt-in misheard-word fix (`TranscriptFixer`) shows Apple's on-device model only
the learned pairs whose whole heard phrase is in the chunk, word for word and in
order, with no sentence or clause mark, line break, bracket, quote or path symbol
("/", "@", "#") between its words, and an opening quote never taken for a closing one: its function words exactly, and each content word (not a function word of the
language dictated, English or French, and at least three letters) as is or, where the
chunk's word is not a real word, misheard again a little differently (the same
pronunciation key and half the letters the same: "a bundu" says "a Bundo"; "a point",
"a band" and "bulk request" for "bull request" do not, nor "bat" for "bit"). Sharing a
word like "a" or "on", part of the phrase, or a word of the meant side does not count:
listed that way, "a Bundo -> ubuntu" and "Onobunto -> on Ubuntu" made the model turn
"on a Windows machine" into "on a Ubuntu machine". Each text word is compared once with
each distinct heard word, and the choice and the guard run inside the fix's time limit.

The guard's contract is narrow on purpose: the fix must never change what was said,
and refusing a good fix costs less than letting one change the meaning. It accepts
only the chunk with some misheard words replaced one for one, the words lined up in
order with the same count, and nothing else:

1. A learned pair spelled exactly where its heard phrase was said, words and marks
   ("Onobunto" becomes "on Ubuntu", "common free" "comment-free", "slash QC" "/qc");
   the pair's words are then frozen, so no further change reaches them, not even a
   homophone of them.
2. A word the dictation language does not know ("bundu", "timux", "semicolen")
   replaced by one real word said alike (the same letters, the same pronunciation key
   with silent letters dropped, or the same rough consonants with half the letters the
   same), never by its opposite through a prefix ("unencripted" is not "encrypted").
3. A real word replaced by a listed homophone of the language ("their", "there" and
   "they're", "right" and "write", "one" and "won", "by" and "buy", "pears" and
   "pairs"; "ces" and "ses", "a" and "à", "peut" and "peux", "contes" and "comptes").
   Accents count: "pécher" is not "pêcher".
4. Commas and apostrophes between words, closing marks at the very end (not inside a
   closing quote or bracket: "“go.”" does not become "“go”."), and the capital that
   starts a sentence (and the pronoun "I").

A word is real when the system spell checker knows it in the dictation language
(lowercased or capitalized, so names such as "Mary" count), when it has a digit, or
when it is a word of a meant phrase the speaker taught or of a word-list term (see
"Word list"). Everything else is refused:
another real word however alike it sounds ("bat" and "bit", "want" and "wanted",
"tooth" and "teeth", "no" and "none"); a word added, dropped, split, joined or moved,
so articles ("a elephant" stays, as "to store" does), contractions ("do not" and
"don't"), repetitions ("vous vous") and hesitations stay as said; numbers written
another way ("ten" and "10", "1,000" and "1000", "quatre-vingt-dix-huit" and "98"); a
case change inside a sentence ("us" and "US", "windows" and "Windows"); any change to a
word in a unit, number, address, path, tag, option or identifier ("5 mW",
"team@right.com", "/tmp/site.py", "#right", "--right", "GitHub"); a name (a capitalized word, sentence starts included, but
"I", function words, hesitations such as "Hmm", words under three letters and guarded
words), which may change only in its apostrophes ("Jai" and "J'ai"); a comma between two
numbers coming or going ("1,5" and "1 5"); any other mark added, removed or moved; more
than 2 replaced words, or 20 %. Every change also keeps the word's negation, modal,
auxiliary, unit, quantity, person and number ("can" is not "can't", "He" not "She",
"Ship 10 units" not "Ship 100 units"). Words a learned correction produced stay, each
where it was. Function words and homophones are those of the language dictated
(English or French). Without a spell checker dictionary for the language, every word
counts as real.

The spell checker runs in another process and a call may stall, so the fixer asks it
about the chunk's words, and then the reply's, on its own serial queue, waiting at most
250 ms each time; a word it did not reach counts as real. The model runs with the
`permissiveContentTransformations` guardrails: with the defaults about half the fixes in
a day's log failed in about 200 ms, ordinary sentences refused as "May contain unsafe
content". A refusal that still happens leaves the chunk as recognized. The recognizer's
contextual strings are the word list's terms, then the content words of the meant
phrases, once each ignoring case ("on Ubuntu" and "ubuntu" give one "Ubuntu").

### Word list

A correction needs a misheard side, so a term the recognizer gets wrong in ways not
yet seen ("Keycloak", "AtmoSys", "Urban Sky") had no place to go. The word list is
that place: terms the recognizer should expect (names, products, jargon), kept in
`Application Support/Holos/words.json`:

```json
{ "schemaVersion": 1,
  "entries": [ { "text": "Urban Sky", "addedAt": "2026-09-29T14:02:11Z", "source": "user" },
               { "text": "Claude", "addedAt": "2026-09-30T09:12:40Z", "source": "user",
                 "heardAs": [ "cloud", "clot", "clod" ] } ] }
```

- A term keeps the case it was written in and may be several words; whitespace is
  collapsed. Two terms that differ only in case or spacing are one term, spelled as it
  was first added. At most 1,000 terms of at most 100 characters. `source` is `user`
  (the Corrections section, `voiceislocal words`) or `review` (a meeting's Review, for
  later); an unknown value from a newer version is kept as written.
- The file is written whole and atomically (0600). Every change is made under an
  exclusive lock (`words.json.lock`) on the list as it is on disk then, so the app and
  the CLI never lose each other's changes. A damaged file, or one with a newer schema
  version, is refused and never overwritten: the list is then empty for recognition
  and the Corrections section says why.
- The recognizer's contextual strings (`RecognizerVocabulary`) are the word list's terms
  as written (whole phrases: contextual strings take phrases), then, for dictation, the
  content words of learned corrections; for a meeting, people's names and then those
  correction words. Each string once, ignoring case and spacing, the first spelling kept,
  at most 100 in all. `AnalysisContext.contextualStrings` (SpeechAnalyzer) documents no
  limit; `SFSpeechRecognitionRequest.contextualStrings`, the same feature in the older
  API, says to keep the total to 100 phrases. Past 100 the word list, which comes
  first, crowds out the rest; `voiceislocal words` says so. Names come before
  correction words so a long correction list never pushes the meeting's people out.
- Dictation: the app reads `words.json` at launch and again whenever the file changed
  (its inode, size, modification or status-change time), or could not be read last time
  (checked at each dictation, meeting start, Run Again, and when the Corrections section
  shows or the window comes back from Terminal), and sets the next dictation's
  contextual strings, as a correction does. A dictation already listening keeps the
  strings it started with. Run Again and `voiceislocal history rerun` use today's list.
- Meetings: the list is part of the vocabulary handed to the recorder at start and
  saved in the meeting as `vocabulary.json` (docs/meeting/recorder.md §4.12). Replays,
  rebuilds and `session languages` use that saved vocabulary, never today's list: it is
  part of what makes a meeting's transcript reproducible. `voiceislocal session recover
  --current-vocabulary` is the one way to ask for today's list (with names and
  corrections) instead, for the audio that run transcribes again; `vocabulary.json` is
  not rewritten, so a later rebuild without the flag replays as the recording heard.
  Speakers are then labelled on that rebuilt transcript as it is: the languages stage,
  which would transcribe a meeting in several languages again with `vocabulary.json`,
  does not run.
  `session languages` has no such flag: its transcriptions are reused across runs,
  and a different vocabulary would make a reused one and a fresh one disagree.
- Apple Intelligence's fix: the words of each term count as real words for the guard
  (`Lexicon`), and nothing else about the guard changes. A word the language does not
  know may become a close-sounding word of a term ("keycloack" becomes "keycloak"), and
  a word of a term is never replaced but by a listed homophone or a taught pair. No word
  is split or joined for a term ("key cloak" stays two words), the case of a term is not
  brought into a sentence, and a capitalized name stays as written: a correction is the
  way to teach those.
- **Often heard as.** Some terms come out as real words ("Claude" as "cloud", "clot",
  "clod"), where a correction would be wrong: "cloud" is often meant. A term may list such
  words (`heardAs`, at most 20, each at most 100 characters with a letter or digit, never
  the term itself, once each ignoring case; left out of the file when there are none, so
  older lists read and write as before, and the schema stays 1: an older build that saves
  the list drops them). They are candidate swaps the on-device model decides from the
  context, never made on their own (`WordList.heardAsPairs`, heard → term; a word heard for
  two terms counts for the last). In dictation, after Apple Intelligence's fix (which is
  never told the pairs, and whose guard still refuses a real word replaced by a term), each
  place in the chunk where such a word was said (whole words, any case; at most 3 per
  chunk, after the base fix is validated) is one separately bounded question to
  the model, as for meetings (`HeardAsJudge`, below, with the chunk as the passage and no
  title); only a reply that is
  exactly the term replaces exactly that place, spelled exactly as listed ("iPhone" stays
  "iPhone" at a sentence start). A question that times out keeps the validated base fix,
  every earlier term choice, and that place as written. A place that overlaps a meant phrase
  of a learned correction is never asked about (the chunk is already corrected, so with "clawed → cloud"
  every "cloud" stays, as the guard keeps it); meetings leave out what the corrections
  changed there. Told the pairs as candidates in the fix's own instructions instead, the
  model put "Claude" in 2 of 3 invented sentences about the cloud; asked this way it kept
  all 3 and put the term in the 2 where a coding assistant was talked to. Meetings:
  "Meeting word fixes" below.
- The Corrections section's "Word list" card lists the terms with a search field and a
  count; the field below adds (Return adds; a paste of several lines adds one term per
  line; a term that could not be added, too long or with the list full or unsaved, stays
  in the field), Remove or ⌫ removes the selected terms. Its "Often heard as" column is
  edited in place (double-click, comma-separated, saved when the field is left), and its hint shows on the
  selected row only, or the first when none is selected; the search finds those words too. `voiceislocal words list|add <term>… [--heard-as a,b]|
  remove <term>…|import <file>|heard-as [<term>] [--add a,b] [--remove a,b]` does the same
  from Terminal (import: one term per line, `-` for standard input; `--heard-as` with one
  term, added to those a listed term has). Nothing is added automatically.

LLM decisions have a bounded latency budget. On timeout, refusal, unsupported
language, model unavailability, or invalid output, use deterministic rules plus
the transcript. A valid structured response is not evidence that the edit is right.
General prose polishing can be a separate opt-in feature after correctness is measured.

### Meeting word fixes

Meetings use a lot of jargon the recognizer misses, and contextual strings barely help (on a
real meeting, term hits went from 30 of 82 to 32 of 82 with the word list). Learned
corrections used to reach dictation only. The post-processor's stage 1d `wordFixes`
(`WordFixStage`, after the languages stage and before the speakers, so speakers are
labelled on the fixed text) applies them to meetings, and the word list's "often heard as"
words with the on-device model:

1. *Corrections.* Every segment gets the learned corrections as dictation applies them
   (`CorrectionList.matches`: whole words and phrases, any case and spacing, the longest
   heard phrase first, a sentence's capital carried over unless the saved heard phrase
   has one). Deterministic.
2. *Often heard as.* Each place where a term's heard word is written (matched the same way,
   outside what the corrections changed) is one question to Apple's on-device model
   (`HeardAsJudge`; `SystemLanguageModel` with the fix's permissive guardrails, greedy, a
   fresh session per question, 10 s each, at most 500 places per run, one after another in
   the background): the passage (the segment with the place marked `[[cloud]]`, at most 300
   characters before and 200 after; for a segment of fewer than 8 words also the end of
   the segment before it in time and the start of the next, any track, 120 characters
   each), the meeting's title, and "At [[cloud]], did the speaker say "cloud" or
   "Claude"?". Only a reply that is exactly the term (ignoring case and the spaces, quotes
   and marks around it) replaces that place, by the term as listed; any other complete reply
   keeps it. An error or a time-out keeps the current fixed revision on a rerun, rather than
   taking an unanswered place for a rejection and undoing a term chosen before. On invented
   sentences: asked yes or no, the model answered
   no every time; asked to choose, it never put the term where it was not meant (single
   sentences: 13 of 15 right; the stage's own path on a 10-sentence invented meeting: the
   cloud kept in all 4 places it was meant, "Claude" in 3 of the 6 where it was, the misses
   being "The cloud code session…", "Cloud wrote most of this function…" and "Let's ask
   cloud to summarize…"). Given the neighbouring sentences of that meeting (alternating
   topics) for every place, it found "Claude" in 2 of 6 and once put it where it was not,
   which is why neighbours come only with short segments. It runs only with "Fix misheard words with Apple Intelligence" on
   (`DictationPreferences.aiFix`, read from the app's defaults domain) and the model usable
   for the place's language (English and French, as for dictation); otherwise only the
   corrections are made and the stage says why.
3. *Timings.* A replaced phrase takes the time span of the whole words it touched, its new
   words share that span evenly (lowest confidence of the replaced words), every other word
   keeps its time, and offsets are rebuilt for the new text (`WordFixes`). Segment IDs,
   starts and ends stay, so turns and exports find their segments. A segment whose word
   offsets do not fit its text is left alone.
4. *Versions.* The result is a new revision with `fixedFrom` naming the one it was fixed
   from (kept), each change marked on its segment (`fixes`: the effective words, what was
   heard, `correction` or `term`), journaled as `wordsFixed {transcriptID, base,
   corrections, terms, asked}` before it is saved as current (under the writer and speaker
   locks, as the languages stage publishes). Fixes are always made from the transcript
   before any fix: the same corrections and terms keep the current transcript ("The words
   were already fixed"), changed ones make a new revision from that base, and none left
   undo the fixes in a new revision. A fixed transcript stands for its base in every
   bookkeeping that names transcripts by ID (`WordFixStage.unfixedID`: a merge's
   `languagesDetected`, a rebuild's events, `recordedTranscriptID`,
   `leftAudioUntranscribed`), so the languages stage and Recover treat it as the transcript
   it was fixed from.
5. *When it runs.* After every recording, import and recovery (stage 1d of each run), and
   on request: Label Speakers and `session diarize` (with today's corrections and terms),
   and `voiceislocal session fix-words <session> [--force]`, which records the stage even
   with nothing to fix and keeps the speaker labels when the transcript does not change.
   Nothing is recorded without corrections, terms with heard-as words, or an earlier fix.
   The review window's relabels (`--keep-transcript`) never run it. Automatic processing
   leaves a transcript with edited speaker labels alone. A named, unforced `fix-words`
   instead creates an immutable run for the new transcript, maps every machine turn by word
   timing (or by each fix's original-word provenance for an untimed segment, whose estimated
   times move when its word count changes), and replays the effective edit journal (including splits, assignments, merges,
   names, links, rejections and enrollment exclusions); it does not diarize again. `--force`
   labels speakers again instead (names carry over). Without the model,
   a transcript whose terms the model chose before is kept rather than undone. The same is
   true when any term question fails, times out, is skipped after three consecutive timeouts,
   or lies past the 500-question limit: an incomplete rerun publishes no replacement. A
   cancellation before publication publishes nothing; once the mapped head is published,
   exports catch up before cancellation is honoured. A corrections.json or words.json that
   cannot be read keeps the transcript and makes the record partial.
6. *Review.* Each fixed word is underlined with dots in the review window; its tooltip and
   its VoiceOver actions say what was heard and whether a correction or a word-list term
   made it. Its contextual menu and VoiceOver offer **Revert to “…”**. Reverting makes a new
   transcript revision with only that visible mark removed and its original words restored, maps
   the current immutable speaker run to the new word positions, and replays its effective
   edit journal without diarizing; other word fixes and speaker edits stay. A hidden
   `reviewRevert` mark protects that decision from automatic word-fix passes (including Label
   Speakers); an explicitly requested `session fix-words` checks all words again. If the
   transcript pointer is saved but publishing its mapped speaker head fails, Review retries
   that publication from the still-current old head; a later automatic pass does the same
   before it may relabel or export. Words the person types in Review's edit mode are a
   `reviewEdit` fix made in the unfixed base as well (docs/meeting/review-window.md §5.10, "Editing
   words"), so every later pass keeps them and never replaces them; their Revert is another
   edit back to what the recognizer wrote. Deleting every word of a segment there empties the
   segment in both revisions and keeps what it held beside it (`TranscriptSegment.removed`): a
   pass finds nothing to fix in it, and its Restore brings the words back as they were.
7. *Evaluation.* `eval apply --add-vocabulary`: where a reviewed passage replaced local
   real words by a term of the word list or a marked one (local "cloud", cloud "Claude"),
   the pair, without the neighbour a correction is learned with, is proposed and added as
   an often-heard-as word of that term instead of a correction; a pair with a word that is
   not a real word stays a correction. The longest listed term in the meant side is found
   first ("cloud code" → "Claude Code" with only "Claude Code" listed), and a term's own
   marks tell terms apart ("C#", "C++", ".NET"); the model's reply is compared the same way.
8. *Recovery and journaled languages.* Recover counts a failed word-fix stage as unsettled
   (it runs again once the files can be read). Languages asked for by name are journaled
   for the transcript a fixed one stands for, so a later fix keeps answering them.
9. *Known race (shared with the languages stage and `fix-words --force`).* A speaker edit
   saved to the old head while the new transcript's speakers are being labelled is an edit
   of the replaced labels: names carry over, turn-level changes do not (docs/meeting/languages.md §4.14 step 6).

### Deep transcription after meetings

The live transcript is what Apple's recognizer heard while the meeting ran; it misses
names and jargon (on a 53-minute call, 20.9 % WER against a cloud reference and 31 of 82
word-list terms). Nothing waits for the final transcript, so after the meeting the saved
audio can be transcribed again by a larger local model: Whisper large-v3 turbo through
WhisperKit, on the Neural Engine, prompted with the word list, measured 11–14 % WER and
56–66 of 82 terms on the same call; the pass as built measured 14.6 % and 63 of 82 there. It
takes about 8–11 minutes per hour of audio on an M4 Pro (each chunk is decoded with and without
the prompt).
Everything stays on the Mac; only the one-time model download (about 1.6 GB, from Hugging
Face) uses the network.

- *Model.* `voiceislocal setup --whisper` downloads it into Application Support
  (`Models/whisperkit/`), resuming an interrupted download, and loads it once before it
  counts as installed; `voiceislocal doctor` reports it.
- *The pass.* `voiceislocal session deep-transcribe <session> [--force]` renders each
  track to 16 kHz (long gaps shortened, as for speaker labels), transcribes it in pieces
  with the meeting's language and a prompt made of the meeting's name, the word list and
  people's names (the terms this meeting's vocabulary used first, within the 111 prompt
  tokens WhisperKit keeps), and maps the words back to session time. Whisper's known failures are
  guarded against: a passage over near-silence (below −50 dBFS) where the live transcript
  has no words ("Thank you." in a capture gap) is left out, and so is each repeat of a
  passage written three or more times in a row.
- *Versions and what follows.* The result is a new transcript revision (`engine`
  "whisper:<model>"; the recorded one is kept), journaled as `deepTranscribed`. Live
  corrections, meeting word fixes, speaker labels (names carry over), recognition and the
  exports then run on it as after a recording, including the echo filter of calls. Edited
  speaker labels are respected as the other text-changing stages respect them: the pass
  is skipped with the standard message unless `--force`. A transcript the model already
  made is kept unless `--force`.
- *Languages.* English meetings only, for now: a meeting in another language keeps Apple's
  transcript unless `--any-language`, and meetings in several languages are not transcribed again
  (Whisper's language detection cannot be limited to the meeting's languages). Tried on a real
  French and English meeting, Whisper did worse than Apple's speech recognition, in French
  above all (status.md).
- *In the app.* Settings › Meetings offers the model's download (1.6 GB) and "Deep
  transcription after meetings", off until the model is installed. When on, each English
  meeting is queued once it is saved and transcribed again on AC power, one at a time
  (on battery it waits for the power adapter); the queue survives a quit or crash, and an
  interrupted pass starts over. The Meetings list shows "Final transcript queued", "… waits
  for power" or "… in progress…"; a meeting's right-click menu offers Make Final Transcript
  Now (also on battery; it labels speakers again, names carried over) and Cancel Final
  Transcript. Meetings saved while the app was closed are queued when it next opens. One pass
  runs at a time on the Mac: the command holds a lock file for its whole life, and the app
  knows another pass is running (one started before a relaunch or in Terminal) only from that
  lock; it manages only the passes it starts, and waits for any other. A Make Final Transcript
  Now that fails or is incomplete says why in an alert.
- *Evaluation.* `voiceislocal eval local <session> --backend whisper` makes the same
  transcription as a candidate, so `eval compare --local latest` measures it against a
  cloud run without changing the meeting.

docs/meeting/deep-transcription.md §4.16 has the stage, files, thresholds and measurements.

### Audio recordings

Choose **Record Audio…** in the Meetings toolbar or menu bar to capture the microphone without generating a
transcript or running speaker labelling. When computer audio is already allowed, the source
picker can include it. **Stop and Save…** closes the recording and combines its captured tracks
into one M4A file without changing the original chunks. Open the **Audio only** row in Meetings to
select the file in Finder, where it can be copied, moved, or shared directly. To add a transcript,
choose **Transcribe Recording…** from the row’s ··· menu, then choose the spoken language.
Voice is Local can download the on-device speech model with permission. The recording stays
unchanged. Once a transcript is ready, Open shows the meeting and **Show Audio File in Finder**
still reveals the M4A.

For quick capture, choose a chord under **Settings › Meetings › Audio recording shortcut**.
It is off by default. Tap the chord from any app to start recording the system-default microphone
without bringing Voice is Local forward. Tap again to stop and save, without a confirmation.
The shortcut needs microphone access already granted, and it never captures computer sound
or screen contents. It only stops audio recordings started by Voice is Local. Use the Record
Audio panel when the recording also needs computer sound.

The file lives in the recording's session, under `audio/Recording.m4a`. Delete Audio and Delete
Meeting remove it along with the original audio. Automatic meeting audio cleanup leaves saved
recordings alone, including after transcription and while the file is missing. If the file could not
be made, Voice is Local keeps the original chunks and can still transcribe them, and **Create Audio
File** in the row’s ··· menu makes it from them.

A recording cut short by a crash or a power loss is offered for recovery like a meeting. Recover keeps
it as an audio-only recording and makes its file; nothing is transcribed until **Transcribe Recording…**
is chosen.

### Meetings list

The Meetings section lists the meetings as a grid, one line per meeting, grouped under day
headers (Today, Yesterday, This Week, then by month), newest first (the meeting being recorded or
saved first). The columns are Name (the meeting's title in bold, with small badges at its right),
When (the start, as the time alone today and yesterday, the weekday this week, else the date, and
the length), Description (the first line of the summary, else the people its speaker labels name,
"Alex, Sam and 2 others"; the whole of both on hover), and, while the row is the only one selected or
under the pointer, Open and a ··· that act on their own row whatever is selected. Open is the meeting
screen, where speakers are named, or reveals the shareable file of an audio-only recording in Finder.
The ··· holds View Transcript (exports/transcript.md in the app that
opens Markdown; off without a saved transcript, and a beep when the file is missing), Copy Path (the
meeting's folder, for an agent or Terminal), and Delete Audio… and Delete Meeting… (off when
`MeetingActionPolicy` refuses them, for example while the meeting records or is worked on, or for
Delete Audio… with no audio). Compare Recognition… opens the Parakeet Ultra comparison for a finished
meeting with saved audio. Download & Compare installs the optional model. Compare runs locally and
displays the current transcript alongside the candidate, grouped by audio track. Their states come from the catalog read, so drawing a row reads no files.
VoiceOver offers the same actions on every row, as custom actions of its name, and names the meeting
on each row's Open and ···. Where
the list is narrower than 470 points (beside a call's window) the When and
Description columns are hidden and each meeting takes two lines: the title and its
badges, then its length and the summary (else the people), whole in the name's
tooltip with the start, length and people. The start time ("10:05 AM" under Today
and Yesterday, "Tue 9:05 AM" this week, "Oct 27" this year, else "Dec 6, 2025") sits
at the row's right end, where Open and ··· take its place on the one selected row and
the one under the pointer. The day headers still say the day. Start Meeting… and Record Audio…
are titled Meeting… and Audio… in the narrow layout. Badges appear only when there is something to say:
● Recording (red), ● Paused, Starting…, Saving…, what a command is doing ("Labelling speakers…",
"Final transcript queued", "Writing summary…"), Interrupted, Failed, Damaged, Transcript incomplete,
Audio only, No audio, Speakers not labelled, Speaker labels failed, Language missing; a squeezed
badge ends in "…" and shows its text on hover. The size and the state are in the name's tooltip,
and VoiceOver reads the whole row from the name; the footer keeps the total and free space. A
search field above the list (⌘F) filters by title, name, summary, key points, action items and
people, ignoring case and accents.

Delete Audio on one meeting (its row's ··· or the menu) asks first, with "Don't ask again"
(`MeetingAudioPreferences`, UserDefaults `confirmMeetingAudioDeletion`); Delete Audio of several
meetings always asks, since it names the meetings it skips.

The title is the name the user gave the meeting (in the start panel, `--name`, or by renaming
it), else the title Apple Intelligence wrote for the current transcript, else the default name
("Meeting 2026-10-03 14:00"); a generated title never replaces a name the user gave. The
Markdown transcript file's heading follows the same rule.

A meeting is renamed in its row: a click on the title text of the meeting already selected alone
(once no second click follows and nothing opened a meeting meanwhile, as in the Finder), or Advanced › Rename… (⌘R in the list), turns
the title into a text field spanning the Name cell, with the title selected. Double-clicking any
part of the row opens the meeting. Inside the meeting, the three-dot menu's Rename… opens a name
sheet on the main window. In the list, Return saves it, Escape
cancels, and clicking elsewhere saves it, as in the Finder. The name is one line of at most 60
characters (a longer one is cut as titles are, at a space when it can be); leaving the field
empty gives the meeting back its generated title, and so does the menu's Use Generated Title,
shown while a name the user gave hides one. The name shows at once in the list, the search,
Review's window title and the live transcript's header, and the transcript files are rewritten
so the Markdown heading follows (nothing is summarized again). Renaming remains available during
recording and processing. The title saves independently of transcript-file updates; an export
problem leaves the title saved and reports a warning. Unreadable naming metadata prevents a rename.
When a meeting's transcript files are out of date (another title in their heading, or a rewrite
that did not finish, whoever wrote them), the meeting says so below the list and its menu offers
Update Transcript Files, which rewrites them for the title shown. The open meeting screen's title follows
renames and new generated titles. `voiceislocal session rename` does the same from Terminal.

Titles and summaries are written on this Mac by
Apple's on-device model once a meeting's transcript is final, and again when a final transcript
replaces it, in the background, one meeting at a time, never while a meeting records or saves
(Settings › Meetings › "Title and summarize meetings with Apple Intelligence", on by default).
Without Apple Intelligence the rows show the date, length and people, with no error. The
transcript files get the summary, key points and action items (Markdown and JSON);
`voiceislocal session summarize` makes them from Terminal. docs/meeting/titles-summaries.md §4.17 has the
method, files and measurements.

The Meetings page offers Start Meeting… and Record Audio… beside the search field, even with
an empty list. They open the same start panels as the menu bar. Both are available while the
recorder is idle or failed; recording, starting, and saving keep them off.
The ··· beside it holds the selection's Advanced actions and Delete Meeting…, and is off with nothing
selected; Delete Meeting… is also ⌫, a row's ··· and the right-click menu. A row's Open, Return, and double-click
all enter the same meeting screen inside the main window. The row context menu keeps Open
and Delete Meeting… at the top; Advanced contains export, transcript-file preview, Finder,
Copy Path, rename, summaries, final transcription, recovery, speaker labelling, and audio deletion.
The meeting screen's three-dot button exposes these advanced actions too. Editable review
keeps its playback, correction, speaker, and export controls inside that screen. Right-clicking
a row selects it. A processing state changes which advanced actions are available, not how
Open is named or where it navigates.

Several meetings can be selected as in any Mac list: click, ⇧-click for a range, ⌘-click to add
or remove one, ⌘A for all, ⇧↑/↓ to extend. Day headers are never selected; a range over one
selects the meetings on both sides. The selection is kept by meeting, not by row, when the list
is read again (when the section shows, when its window becomes key, when the app changes a meeting, and every 2 s while a
meeting records or a command or job works on one; with nothing working, nothing polls), and once every
selected meeting is deleted the meeting after the first of them is selected (the one before when
they were last); for a deletion of several, once it ended, from the list as it was when it began,
however the refreshes in between saw them go. One selected meeting's title, length and size are on the line under the list unless something is
happening to it. With several selected, that line sums them up ("5 meetings selected ·
3 h 12 min · 1.2 GB") and VoiceOver announces the count. Show in Finder reveals all of them;
Delete Meeting… (also ⌫ and ⌘⌫) and Delete Audio… act on every selected meeting that
`MeetingActionPolicy` allows, the rule a single deletion follows; the actions for one meeting
(Open, Recover…, Label Speakers, Save Transcript, Rename, Clean Up) are off. The bulk context
menu keeps Delete Meetings… at the top and puts Finder and audio deletion in Advanced.
One confirmation names the count and what goes ("Delete 5 meetings?": the folders, with their
audio, transcripts, speaker data and screen captures, go to the Trash; Delete Audio: the audio
and screen captures, for good), offers to forget the voice samples learned from them, and says
how many selected meetings are skipped and why (being recorded, being saved, being worked on by
Voice is Local or held by another command, no audio to delete). The deletions then run one
meeting at a time through the single deletion's own path (registered as in use, a Review of it
closed or paused as for one meeting, the `voiceislocal session delete` child holding the lease
and locks), off the main thread. Right after the confirmation every target is reserved in the
app's meetings in use ("Waiting to move to the Trash…"), so no background job (speaker
relabel, summary, final transcript, echo catch-up) starts on one still waiting its turn; each
turn takes its reservation over. The status line shows the progress, a meeting that fails does
not stop the rest, and one alert at the end lists those that failed and why. Quitting meanwhile
asks first: Finish Deleting quits once the run ended, Quit Now once the meeting being deleted
now is done (the rest are left as they are and released), Cancel keeps running. The list of
failures then waits for the quit, and is shown if the quit does not go ahead after all. A damaged
meeting is skipped by Delete Audio as damaged, since its audio may still be there. A right-click on a row of the selection acts on
all of it (Show N in Finder, Delete Audio of N Meetings…, Delete N Meetings…); a right-click on
another row selects that row and acts on it alone, as in the Finder.

### Automatic audio cleanup

Settings › Meetings › "Delete the audio of meetings older than [7] days" (off by default; 1 to 365
days, saved in `MeetingAudioPreferences`) deletes the audio of old meetings on its own, as Delete
Audio does: the audio and screen captures gone for good, the transcript, speaker labels and
transcript files kept, and the voice samples waiting to be learned from the meeting forgotten.

A meeting qualifies (`AudioCleanupPolicy.refusal` names why not) once it is at least that many days
old, has audio, is complete or recovered with a readable transcript and a readable meeting.json, has
its speakers labelled with no language left to detect, and no final transcript (queued, being decided
on, or a Make Final Transcript Now whose languages are being read) or echo analysis is queued on it;
never while it records, is worked on by any command, or is open. Only positive evidence lets the audio
go (`AudioCleanupPolicy.audioNeeded`, read off the main actor and again under the lease): a readable
manifest; a meeting.json of this meeting (a missing one reads as a one-language meeting, so meetings from
before meeting.json keep their audio); an event journal that is there and reads whole, with no torn or unreadable line (the catalog
reads a missing or unreadable one as no language work left); a current transcript not rebuilt without
transcribing audio it leaves out (`session recover --no-transcribe`, a `recovered` meeting;
`TranscriptRebuilder.leftAudioUntranscribed`); and speaker labels made for that transcript or one it was
corrected from (`WordFixStage.correctionChain`: Review's edits and automatic fixes keep the labels).
Anything that cannot be read or established keeps the audio.

It runs as automatic background work (`AudioCleanupJobs`: after final transcripts, echo analyses and
summaries, one meeting at a time, oldest first, and nothing before the launch's final-transcript
reconciliation ends or while one runs, as summaries wait; a reconciliation that starts stops a cleanup
running then), from a scan of the sessions folder made
at launch, hourly while the app runs, and when the setting changes. Each pick is read again off the
main actor, then checked again on it just before it starts (the setting unchanged, nothing queued on
the meeting meanwhile unless its deletion is under way). The command, `voiceislocal session clean-audio <session> --older-than N`
(`SessionAudioCleanupCommand`), holds the background-job lock (kind `audioCleanup`) for its whole
run and decides again under the meeting's processing lease, so nothing that changed the meeting
since the scan is missed; it exits 0 once the audio is gone and 3 when it keeps it (with the reason).
`--dry-run` decides the same way, under the same locks, and deletes nothing (nor does it finish a
pending forget of voices first, `ForgetResumeScope`).
A review open on the meeting is held read-only and reread afterwards, as for Delete Audio.

A deletion that began and did not finish (a meeting started and stopped it, or the app quit), as the
files show it, marked deleted while its `audio/` folder is still there
(`SessionDeletion.audioDeletionUnfinished`, read by the scan, which runs again after a stopped run), is
finished first, whatever the meeting's age or state, as soon as nothing records or works on it;
Delete Audio keeps the marker and removes the rest. A run stopped before it wrote the marker left
nothing to finish, and its meeting is judged again like any other. A meeting whose cleanup failed is
tried again at the next launch. The same Settings card has "Ask before deleting a meeting's audio",
which turns back on the confirmation that "Don't ask again" turned off.

### Meetings

Record the microphone and remote/system audio into **separate timed tracks**. A
system track can contain several people and other app sounds; it is not a speaker
identity. Prefer an app filter where reliable. Headphones reduce acoustic leakage;
without them, remote speech can occur on both tracks and needs overlap/echo handling.

Treat recorded audio as the recoverable source of truth. Write bounded PCM chunks
to disk independently of transcription. Default chunk duration, e.g. 30 seconds,
must be tested and tunable. Index all chunks on a shared session timeline and keep
format changes, gaps, and discontinuities explicit. Native sample rates may differ;
create a separate normalized stream for each analyzer instead of modifying masters.

Use live text for feedback and offline finalization/reprocessing for the durable
transcript. A slow or failed recognizer must not stall recording: retain a backlog
on disk and mark the unprocessed interval. A full disk or failed writer must surface
as a recording failure, preserving existing material. Rotate/finalize chunks so a
crash risks only the active tail, with recovery behavior measured in the first spike.

Persist stream timestamps against a monotonic session origin. Drift, resampling,
device changes, and sleep/resume need explicit treatment. A switched input device
starts a new format epoch. Record interruptions as gaps; never present missing
audio as uninterrupted speech. Prevent idle sleep during an explicitly active
recording where supported; lid close and system suspension remain interruption cases.

Prefer capturing the meeting application's audio when it can be isolated; exclude
Holos's own playback where supported. Keep remote audio and microphone tracks
separate. With loudspeakers, the microphone can also hear remote voices: this causes
echo/duplicate transcription and must not be mistaken for another speaker. Headsets
are the first supported setup; evaluate echo handling before claiming speakerphone
quality. Source tracks alone distinguish microphone from system output, not all
meeting participants.

After recording, optionally run diarization across the full session. Assign stable
session speaker IDs, with editable display names. Permit unknown and overlapping
speakers; do not force every word into one speaker. Preserve word timing when
splitting a sentence across a speaker turn. Manual rename/split/merge/reassignment
are edits over machine results. Reprocessing creates a new revision and flags
ambiguous transfers of existing human edits instead of silently discarding them.
Within a meeting, the same name is the same person (ignoring case, accents and extra
spaces): speakers of one name are shown and exported as one, an edit of that speaker
reaches each of them, and nothing is merged behind the user's back, so each keeps its
own link and voice (docs/meeting/speaker-labels.md §4.9, "Speakers with the same name").

Optionally capture the screen during a meeting (Settings › Meetings, off by default;
the start panel's "Capture screen" for one meeting), so text on slides and shared
screens can help the transcript (docs/meeting/screen-context.md §4.15). It is the whole main display,
not a chosen window: picking a window in every meeting proved impractical, and since
no online model is involved the images never leave the Mac. Voice is Local's own
windows are excluded, so the live transcript is not read back into the context. Only
changes that hold still are kept, Vision OCR runs on this Mac after the recording, and
images and text are deleted with the meeting audio. OCR is untrusted evidence for the
user's word-list questions, never an automatic transcript edit.

With strict Apple-only dependencies, ship timestamped text, manual speaker tagging,
and distinguishable source tracks first. Fully automatic multi-speaker labels remain
a requirement for the eventual Otter subset, not something the native baseline
should claim to have solved.

### Text-to-speech

Preserve AITTS's useful interaction patterns: immediate speech from arguments/stdin,
queued playback, long text/URL input, saved source, and resumable rendering. Use a
per-user playback lock and stale-message timeout so concurrent terminal callers do not
talk over one another. Rendering and playback are separate stages.

Use AVSpeechSynthesizer buffer output with AVAudioFile/AVFoundation encoding.
`say` writes AAC in `.m4a` plus WAV/CAF for lossless/debug use. OpenAI-style free-form
voice instructions are not promised. Expose voice, rate, pitch, and pauses supported by
the engine. Treat rate as a documented application setting rather than claiming parity
with AITTS's speed multiplier.

A long reading is one file that is easy to send to a phone (AirDrop, Messages, Mail) and
that any phone plays: AAC in `.m4a`, mono, 22.05 kHz, about 32 kbit/s (about 14 MB per
hour; the constants live in `ReadingAudioFormat`). It plays on iPhone, Android, Windows,
and in browsers. MP3 is not offered because macOS has no MP3 encoder. The file is named
after the document's title and carries title, author, and "Voice is Local" as encoder
metadata, plus a chapter at each heading (an MPEG-4 timed-text chapter track, which Apple
Books, Podcasts, QuickTime, VLC, and ffmpeg read). The AITTS prototype's multi-part
playlist existed only because of the OpenAI request limit; it is gone.

Every extractor, for local files and for web pages alike, produces a `ReadableDocument`
(title, author, language, and sections of paragraphs under headings); the reading
pipeline reads only that. The text is split at
semantic boundaries that never cross a section, and the parts are synthesized in order
into a cache of lossless PCM parts with a manifest. Resume re-renders only failed,
missing, or changed parts, keyed by hashes of the text and by voice and rate; a changed
source, voice, rate, title, or output is refused. A web page is loaded and extracted
again on `--resume`, so a page whose text changed since is refused the same way. The parts are then joined and encoded
once into the `.m4a`, with a short pause between parts and a longer one before a
section. The checksum of the finished file is saved before it is published, and the
cache is deleted after, so the finished file is the only large thing kept. A failed
reading publishes nothing and returns a nonzero status. Publishing never replaces a file:
an exclusive rename, or, on volumes without one, an exclusive create whose identity is
saved in the manifest before the finished bytes are copied into it (so `--resume`
recognizes a copy a crash cut off). A lock on the cache (`flock` in the support folder) and a
reservation of the output stop a second reading for the same file before it renders anything.
The reservation is a hidden `.holos-output-<hash>.lock` beside an explicit `--output`, created
exclusively (mode 0644) and holding the host, process ID and start time, and user ID of the
reading that made it, so it needs no `flock` on the destination's volume and works across
users and support folders. It is removed when the reading ends; one left by a reading that was
killed is taken over when its process (same ID and start time) is no longer running on this
Mac. One made on another computer, one that cannot be read, or one that cannot be removed (another
user's file in a sticky shared folder) is refused with its path, to be deleted by hand once no
reading of that file is running. Ctrl-C cancels the page load or the render, removes the partly joined
file, and exits 130 (SIGTERM: 143); every run also removes temporaries earlier runs of the
same reading left behind, recognized by a per-reading marker in their names.

Local files use built-in readers: text and Markdown (Foundation's Markdown parser; markup
is dropped, link text kept, code blocks and images skipped, YAML front matter read for
title and author), HTML (the tidying XML parser; scripts, navigation, forms, footers, and
asides skipped), PDF (PDFKit text reflowed into paragraphs; one or two short unpunctuated
lines between a finished sentence and body text become headings, so chapters; scanned
PDFs need OCR, which is not supported), and RTF, RTFD, Word, and OpenDocument (AppKit's document readers,
headings from heading styles or larger/bold short lines). The voice is the best installed
voice for the text's language (NaturalLanguage detects it): Premium over Enhanced over
default, then the user's preferred regions, then the voice macOS uses for that language.
`--voice` takes a name as `say -v '?'` prints it or an identifier.

Swift has no built-in equivalent of
AITTS's Trafilatura, and JavaScriptCore alone supplies no browser DOM, so web articles
use Mozilla Readability (0.6.0, Apache-2.0, vendored unmodified and compiled into the
`voiceislocal` tool) inside an offscreen `WKWebView` (`WebArticleExtractor` in
HolosContent). The web view loads the `https` page with a non-persistent website data
store and Safari's user-agent suffix, refuses HTTP error pages and non-HTML documents,
and refuses the page when the main frame leaves `https` at any point (a server
redirect, a script or meta-refresh navigation, the response, or the page finally read);
it opens no new windows. It
waits for the load (up to 30 s; a parsed page is read anyway when subresources hang)
plus a 1 s settle, then runs Readability on a copy of the live DOM, so pages built by
JavaScript work. While the page shows no article it reads again every second for 6 s
after that first read, the last read at the 6 s mark (7 s after loading). Back-matter
sections (references, notes, see also, external links, further reading) are removed
before Readability runs; headings match without case, surrounding punctuation
("References:"), or section numbers, and a heading inside wrappers that hold nothing
else starts its section at the outermost wrapper. The article HTML is reduced to ordered headings and paragraphs:
list items, quotations, and definition terms become paragraphs; code blocks (`<pre>`),
tables, figures, captions, media, forms, and bracketed marks such as `[1]` or `[edit]`
are dropped; inline code is read as text. The article becomes a `ReadableDocument`
(`WebArticle.document`) and is read exactly like a local file: its title (spoken first
unless the page opens with it; a leading heading that repeats the title is already
dropped), its byline as the author ("By " dropped; written to the file's author tag and
not spoken, as for local files), its declared language, and a section, so a chapter, at
each heading. The site name is dropped: the `.m4a` has no tag for it that players show,
and Readability's title rarely needs it. The file is named after the sanitized title
(the host when a page has none). Fewer than 50 words is "no article": the command fails and suggests
saving the text to a file, which is also the path for sign-in and paywalled pages. The
command-line tool hosts the web view itself: Swift's async `main` runs the main run
loop (`CFRunLoopRun`), which is all WebKit needs; no `NSApplication` or app round trip.
`source.txt` in the reading's cache folder preserves the text that was read, for
inspection. Vision OCR is a later adapter. Foundation Models is not the default article
extractor or narrator: it could omit source content.

Audition and export a short set of native voices before investing in the reading
pipeline. Workflow replacement is feasible; equivalence to the preferred OpenAI
voice is a subjective requirement that needs listening tests.

## Architecture and storage

```mermaid
flowchart LR
    CLI[holos CLI] --> Meeting[Meeting service]
    CLI --> Reading[Reading service]
    CLI --> Control[Local app control]
    Control --> App[Holos.app: hotkey and focus]
    App --> Dictation[Dictation service]
    Meeting --> Capture[Timed audio capture]
    Dictation --> Capture
    Capture --> Speech[Speech adapters]
    Capture --> Archive[Session audio archive]
    Speech --> Transcript[Transcript revisions]
    Dictation --> Corrections[Rules and local model]
    Corrections --> Insertion[Focused text insertion]
    Reading --> Extraction[Document extraction]
    Extraction --> TTS[Speech synthesis]
    Archive --> Speakers[Optional local diarization]
    Speakers --> Transcript
```

The shared capture box denotes library reuse, not a required global audio daemon.
Meeting capture and dictation are separate session instances. Test concurrent use;
if the hardware/API combination conflicts, keep the recording intact and report
dictation unavailable. Add a microphone broker only if measurements justify it.

Use Swift Package Manager for libraries and the CLI, Swift Argument Parser for
commands, and a thin app-bundle target/build step for macOS integration. Use a small
local control interface for app status/enable/disable. If recording needs a bundled
worker for reliable permission attribution, settle that in the permissions spike;
do not make a recording depend on the hotkey app remaining enabled.

Store app configuration and SQLite correction memory under Application Support; the
dictation history is `History/dictations.jsonl` there, its audio `History/audio/<id>.m4a`
("Dictation history" and "Dictation audio and Run Again" above).
Allow a configurable session/output root. A session is a portable directory:

```text
<id>.holos/
  manifest.json                    # version, clock, tracks, engine provenance
  audio/mic/000001.caf              # immutable finalized chunks
  audio/system/000001.caf
  events.jsonl                     # durable recording/processing events
  transcripts/<revision>.json      # immutable machine transcript
  edits.jsonl                      # rename/correction operations
  exports/transcript.md            # reproducible views
```

Use one writer/lock per session and atomic manifest/snapshot replacement. Process
events append durably; recovery tolerates a torn final record. The audio write path
must not wait for a language model or an unbounded async stream. SQLite is useful
for correction rules; it is unnecessary as the sole container for large audio.

Budget disk space from actual capture formats. For example, stereo 48 kHz float32
PCM is about 1.38 GB per hour for one track, before the microphone track. Monitor
free space and surface a clear stop condition; compression is a later measured
storage tradeoff, not an excuse to discard the full recording.

Meeting audio is retained by default until the user removes it. Dictation audio is kept
only with its History record, for as long as the text ("Dictation audio and Run Again";
Settings can turn it off); confirmed corrections are retained, while recent raw results
have a configurable short retention period. Debug logs contain timing/status rather
than full documents. No recording or transcript is committed as a test fixture
without deliberate selection.


A PDF is read as a person would read a book (`PDFBookStructure`), from what the file shows of its structure; no model
is involved, so the same file always reads the same. A PDF's chapters are the entries its outline names at chapter depth, when it has at least two: a heading-like line in the
text is not a chapter then. The outline's name stands in for the lines that say it. Without them, headings are told by their
look. The title is said first, then "By <author>" when the file names an
author that its first pages also print (a file's author field often holds an account or a tool). Parts the outline
names as cover, half title, title page (when the title is known), endorsements, copyright, contents, lists of figures,
bibliography, references, or index are left out; without an outline, a contents page, a copyright page and an index
are recognized by their look. An outline naming more than 80% of the pages is ignored. A chapter's running head with
its page number ("8 Chapter Name") goes too, when at least four pages' edge lines number along with the pages.

A note's marker is a run of digits or a footnote symbol set at most 80% of the body size, right after text, opening
a line of body text, or as a line of its own. It is never spoken. Its note is, as "Footnote: …" in a paragraph of its own after the sentence
holding the marker. Notes at a page's foot are the smaller lines closing the page that open with a marker the page uses,
including one running over from the page before. Notes in a notes section, named by the outline or recognized by its
look, pair with markers in reading order, a new block each time the numbers start over (a book numbering per chapter).
When under 60% of the markers find a note, the section is read as ordinary text and the markers go silently; otherwise a
note no marker cited is said at the end of the book, so no note is lost. A small number with no note that does not count upward with those beside it, as citations do, stays as text: H₂O, x². A note set in the body
size at a page's foot is not recognized: it stays where it stands, without its marker. Other formats and web pages do
not get this yet. A reading made before this keeps its text until it is made again.
### Voice profiles

This reverses the earlier rule "No inferred cross-meeting voiceprint database" (user
decision 2 in the [meeting-recording plan](meeting-recording-plan.md); details in
[meeting/people-voice.md](meeting/people-voice.md) §4.10). People and voices are kept apart:

- **Names are not biometric.** Linking a speaker to a person creates or reuses that
  person whatever the settings, so names carry across meetings; each meeting also keeps
  the name it was given as its own edit.
- **Voiceprints come only from confirmed labels.** "Remember voices" is on for new
  installs (user decision, 2026-10-06: naming people is the point of labelling them);
  an existing setting is kept, so a store saved off stays off. With it on, naming a speaker with voice learning on
  (the review window's box follows the setting) stores one sample per person and
  meeting: the mean embedding of that speaker's clear turns, extracted on demand.
  Post-processing never stores voice embeddings; nothing is inferred from unconfirmed
  speakers or automatic matches.
- **Recognition only suggests** ("Maybe Jim — Confirm") until thresholds are calibrated
  on the user's own confirmed meetings; suggestions never appear in exports.
- **Storage and control.** Samples live only in Application Support/Holos/Speakers
  (private, excluded from Time Machine), never in session exports. The People window
  and `holos people` list, rename, merge, forget (one sample, a person, a meeting's
  samples, or everything), and export them; forgetting is journalled so a crash cannot
  strand voice data.

## Decisions to settle during discussion

- **Speaker separation:** accept a downloaded local model, or keep the initial
  release Apple-only with manual speaker labels? The optional adapter accommodates
  either answer; no dependency is selected yet.
- **First daily-use milestone:** default recommendation is file transcription and
  TTS feasibility, then reliable push-to-talk, then robust meeting capture and
  automatic speakers. Different feature branches can proceed after contracts settle.
- **Voice bar and app coverage:** select an acceptable native narration voice and
  the actual target applications using the upcoming reference material.

Deferred: multi-language/code-switched dictation,
automatic meeting summaries, cloud sync, calendar bots, a large meeting UI, voice
cloning, and broad OS compatibility. A small transcript review window may follow
the CLI once rename/edit/playback requirements are clear.

## References

Checked 2026-09-22. Installed SDK declarations and runtime probes supplement online
documentation, which may describe earlier model versions.

1. [Apple: SpeechAnalyzer and long-form transcription](https://developer.apple.com/videos/play/wwdc2025/277/).
2. [Apple: SpeechTranscriber.Result](https://developer.apple.com/documentation/speech/speechtranscriber/result).
3. [Apple: AnalysisContext.contextualStrings](https://developer.apple.com/documentation/speech/analysiscontext/contextualstrings).
4. [Apple: ScreenCaptureKit microphone and system capture](https://developer.apple.com/videos/play/wwdc2024/10088/).
5. [Apple: Foundation Models availability and generation](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models), [runtime context size](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/contextsize).
6. [Apple: AVSpeechSynthesizer audio buffer output](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/write(_:tobuffercallback:)).
7. [Apple: AXUIElement application accessibility](https://developer.apple.com/documentation/applicationservices/axuielement_h).
8. [FluidAudio](https://github.com/FluidInference/FluidAudio), [offline diarization guide](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Diarization/GettingStarted.md), [benchmark methodology and streaming limitations](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md).
