import Foundation
import HolosCore
import HolosStorage
import os

/// What `voiceislocal session recover` does (docs/meeting/recorder.md §5.6), as a library call: the CLI parses its arguments
/// and prints the outcome, so the one-lease chain is tested here.
///
/// The processing lease is taken once and kept for `SessionArchive.recover(at:lease:)`,
/// `TranscriptRebuilder.rebuild(lease:)`, and `MeetingPostProcessor.run(lease:)`, so no other process can start
/// labelling (or delete the meeting) in between.
public enum SessionRecoveryCommand {
    private static let log = Logger(subsystem: "ca.orlenko.holos.app", category: "recorder")

    public struct Request: Sendable {
        public var session: URL
        /// Transcribe the audio live transcription missed (`--no-transcribe` turns it off).
        public var transcribe: Bool
        /// Label speakers and rewrite the exports afterwards (`--no-postprocess` turns it off).
        public var postProcess: Bool
        /// Rebuild the transcript even when it was already rebuilt, or the meeting was not interrupted.
        public var force: Bool
        /// Recognition vocabulary for the replay; nil reads vocabulary.json. Given, post-processing keeps the rebuilt
        /// transcript (`PostProcessingOptions.keepTranscript`): the languages stage would transcribe the meeting
        /// again with vocabulary.json and replace it.
        public var vocabulary: [String]?
        /// Explicit opt-in to transcribe an audio-only recording in this language.
        public var recordingLocale: String?
        /// Only make a Record Audio recording's missing file (`--audio-file-only`): its transcript, if any, stays as it
        /// is, and nothing is transcribed or labelled.
        public var audioFileOnly: Bool

        public init(session: URL, transcribe: Bool = true, postProcess: Bool = true, force: Bool = false,
                    vocabulary: [String]? = nil, recordingLocale: String? = nil, audioFileOnly: Bool = false) {
            self.session = session; self.transcribe = transcribe; self.postProcess = postProcess
            self.force = force; self.vocabulary = vocabulary
            self.recordingLocale = recordingLocale
            self.audioFileOnly = audioFileOnly
        }
    }

    /// `session recover --current-vocabulary`: the vocabulary a meeting in this session's languages (meeting.json's,
    /// else the recording's locale) would get if it started now, from the word list, people's names and learned
    /// corrections (`RecognizerVocabulary.meeting`), for this replay only: vocabulary.json keeps what the meeting was
    /// recorded with, so a later rebuild without the flag replays as the recording heard.
    public static func currentVocabulary(session: URL, wordList: [String], names: [String],
                                         corrections: CorrectionList) -> [String] {
        let manifest = try? SessionArchive.readManifest(at: session)
        let languages = manifest.flatMap { manifest in
            (try? SessionFiles.meetingInfo(session: session, manifest: manifest))?.languages
                ?? [manifest.locale]
        } ?? []
        return RecognizerVocabulary.meeting(wordList: wordList, names: names, corrections: corrections,
                                            languages: languages)
    }

    /// A step of the chain that has finished; the lease is still held.
    public enum Step: String, Sendable, Equatable {
        case recovered, rebuilt, postProcessed
    }

    public struct Outcome: Sendable {
        /// Read before the rebuild, so its manifest has the status recovery left (for example `interrupted`); see
        /// `status` for the status at the end.
        public var recovery: RecoveryReport
        /// The manifest status once the whole chain ended (for example `recovered`); nil when it cannot be read.
        public var status: String?
        /// Nil when the transcript did not need rebuilding.
        public var rebuild: RebuildReport?
        /// Nil when post-processing did not run.
        public var postProcessing: PostProcessingRecord?
        /// For stdout: "Recovered 212 chunks (1:46:10). Transcript rebuilt from 1812 saved phrases; transcribed 0:31
        /// of uncovered audio. Speaker labels: 9 speakers."
        public var summary: String
        /// For stderr: audio that could not be recovered, skipped journal lines, speaker-labelling problems.
        public var warnings: [String]
        /// 0 done; 3 done, but speaker labelling was partial or failed; 1 some saved audio could not be recovered, or
        /// the rebuilt transcript is current but the rebuild could not be recorded.
        public var exitCode: Int32
    }

    /// Manifest statuses whose transcript is rebuilt without `force`: an interrupted recording, and one recovered
    /// before (which the rebuild's idempotence answers).
    static let rebuiltStatuses: Set<String> = [ArchiveStatus.interrupted, ArchiveStatus.recovered]
    /// Manifest statuses whose transcript is rebuilt without `force` only when the recorder saved none: a recorder
    /// that stopped with transcription unfinished saved a transcript that can hold more than the journal (text
    /// transcribed from saved audio at stop, phrases whose journal write failed), so it is kept.
    static let rebuiltWithoutTranscriptStatuses: Set<String> = [
        ArchiveStatus.incomplete, ArchiveStatus.transcriptionIncomplete,
    ]

    /// Whether recover rebuilds the transcript of a session with manifest `status` without `force`.
    ///
    /// `stoppedCapturing`: the manifest was `processing` when recovery marked it `interrupted` (the recorder had
    /// stopped capturing and was transcribing, or had saved the transcript and died before `finish`). Such a session
    /// is treated like `rebuiltWithoutTranscriptStatuses`: a transcript the stop path saved is kept.
    ///
    /// A saved transcript is kept only while it can be read (`SessionFiles.readableCurrentTranscriptID`): a pointer or
    /// revision that is missing, damaged, or holds another ID counts as none (a rebuild adds a revision and deletes
    /// none). One written by a newer Holos throws `unavailable`.
    ///
    /// Only a transcript the recorder saved is kept: one a rebuild saved (a rebuild event in `events` names it) whose
    /// status or `transcriptRebuilt` could not be recorded goes to the rebuild again, which finishes recording it.
    static func rebuilds(status: String, stoppedCapturing: Bool = false, events: [ArchiveEvent] = [],
                         session: URL) throws -> Bool {
        try rebuilds(status: status, stoppedCapturing: stoppedCapturing, events: events) {
            try SessionFiles.readableCurrentTranscriptID(session: session)
        }
    }

    /// `rebuilds` with the readable current transcript given by `current` (nil: none, or missing or damaged), read
    /// only when the status keeps a saved transcript. The Meetings window's Recover button asks this with the
    /// catalog's transcript (`MeetingActionPolicy.recovers`), so the button and the command decide alike.
    static func rebuilds(status: String, stoppedCapturing: Bool = false, events: [ArchiveEvent] = [],
                         current: () throws -> String?) rethrows -> Bool {
        let keepsSavedTranscript = rebuiltWithoutTranscriptStatuses.contains(status)
            || (status == ArchiveStatus.interrupted && stoppedCapturing)
        if !keepsSavedTranscript, rebuiltStatuses.contains(status) { return true }
        guard keepsSavedTranscript else { return false }
        guard let current = try current() else { return true }
        return TranscriptRebuilder.rebuildSaved(current, events: events)
    }

    /// `error` from a step after the archive was recovered, saying so. A refusal (`unavailable`, such as a file
    /// written by a newer Holos) stays a refusal; anything else is `incomplete`.
    static func afterRecovery(_ what: String, _ error: any Error) -> HolosError {
        let message = "The archive was recovered and its audio is kept, but \(what): \(error.localizedDescription)"
        if case .unavailable? = error as? HolosError { return .unavailable(message) }
        return .incomplete(message)
    }

    /// Whether the manifest's `interrupted` status was set by a recovery that found it `processing`: the last
    /// `archiveRecovered` event that marked a stale status (`previousStatus` `recording` or `processing`) says
    /// `processing`. Recovery writes that event before it rewrites the status, and no later recovery marks it again.
    static func stoppedCapturing(_ events: [ArchiveEvent]) -> Bool {
        let stale: Set<String> = [ArchiveStatus.recording, ArchiveStatus.processing]
        let marked = events.last { event in
            event.kind == MeetingEventKind.archiveRecovered && event.details["previousStatus"].map(stale.contains) == true
        }
        return marked?.details["previousStatus"] == ArchiveStatus.processing
    }

    /// Recovers the archive, rebuilds its transcript, then labels its speakers, all under one lease; `step` is called
    /// after each step while the lease is still held, `progress` with short messages (never transcript text).
    ///
    /// Throws, and changes nothing more, when the lease is held elsewhere, recovery refuses (missing or damaged
    /// audio, an unreadable manifest, an active recorder), or the transcript cannot be rebuilt (the archive recovery
    /// is kept). A post-processing failure does not throw: it is reported in `warnings` with exit code 3. A file that
    /// the chain would read or replace and that a newer Holos wrote (the current transcript pointer or revision,
    /// vocabulary.json, postprocess.json, the speaker head or run) throws `unavailable` (schema rule 3, §1.6), with
    /// the archive recovery kept. `profiles` is passed to the post-processor (voice suggestions), and
    /// `languages` (a meeting in several languages, §4.14) and `wordFixes` (docs/design.md "Meeting word fixes") too.
    /// With `profiles`, `voiceSamples` brings the voice samples from this meeting in step with what the labels show
    /// (docs/meeting/online-calls-echo.md §5.11: an echo mask saved now or by an earlier pass changes which turns they may use).
    public static func run(_ request: Request, voiceSamples: VoiceSampleSource, diarizer: (any SpeakerDiarizer)?,
                           makeSpeech: LiveSpeechFactory? = nil,
                           freeSpace: any FreeSpaceProvider = VolumeFreeSpace(),
                           profiles: SpeakerProfileStore? = nil,
                           languages: LanguageDetectionDependencies = .live,
                           wordFixes: WordFixDependencies = .none,
                           progress: @escaping @Sendable (String) -> Void = { _ in },
                           step: @escaping @Sendable (Step) -> Void = { _ in }) async throws -> Outcome {
        let session = request.session
        // Checked before the lease is taken too, so a recording that is about to hand its lease to post-processing
        // (§4.6) is not kept waiting while recovery finds out it is still running.
        if try SessionArchive.isActive(at: session) {
            throw HolosError.unavailable("This meeting is still recording. Stop it before recovering it.")
        }
        let lease = try SessionArchive.acquireProcessingLease(at: session)
        defer { lease.release() }
        if request.recordingLocale != nil {
            guard request.transcribe, !request.force else {
                throw HolosError.invalidInput("Transcribing a recording cannot be combined with forced or text-only recovery.")
            }
            try TranscriptRebuilder.checkAudioRecording(session: session, manifest: SessionArchive.readManifest(at: session))
        }
        if request.audioFileOnly {
            guard request.recordingLocale == nil, !request.force else {
                throw HolosError.invalidInput("Making only the audio file cannot be combined with transcribing or a forced recovery.")
            }
            guard AudioRecordingFile.isAudioRecording(session: session, manifest: try SessionArchive.readManifest(at: session)) else {
                throw HolosError.unavailable("Only a Record Audio recording has an audio file.")
            }
        }

        progress("Recovering the saved audio…")
        // Recovery rewrites `processing` to `interrupted`; the status before it decides whether a transcript saved
        // at stop is kept.
        let statusBefore = (try? SessionArchive.readManifest(at: session))?.status
        let recovery = try await SessionArchive.recover(at: session, lease: lease)
        if request.recordingLocale != nil, recovery.needsAttention {
            throw HolosError.incomplete("Some saved audio is unreadable. No transcript was made.")
        }
        step(.recovered)
        // A maintenance command marks a dead recorder's status exited (§4.1), with the recovered archive status.
        do { try RecorderChannel.markDeadRecorderExited(session: session) } catch {
            log.error("Session \(recovery.manifest?.id ?? "unknown", privacy: .public): cannot check the recorder status during recovery: \(error.localizedDescription, privacy: .private)")
        }
        var warnings: [String] = []
        for path in recovery.unindexedChunks { warnings.append("Unindexed audio: \(path)") }
        for path in recovery.unrecoveredChunks { warnings.append("Could not safely recover: \(path)") }
        if let skipped = journalNote(recovery.unreadableEventLines) { warnings.append(skipped) }
        var exitCode: Int32 = 0

        let status = recovery.manifest?.status ?? ""
        let stoppedCapturing = status == ArchiveStatus.interrupted
            && (statusBefore == ArchiveStatus.processing || Self.stoppedCapturing(recovery.events))
        let chunks = recovery.manifest?.chunks.count ?? 0
        var parts = ["Recovered \(chunks) \(chunks == 1 ? "chunk" : "chunks") "
            + "(\(clock(recovery.manifest?.savedSeconds ?? 0)))."]
        var rebuild: RebuildReport?
        var record: PostProcessingRecord?
        let isAudioRecording = recovery.manifest.map {
            AudioRecordingFile.isAudioRecording(session: session, manifest: $0)
        } ?? false
        let rebuildsTranscript: Bool
        // A Record Audio recording nobody asked to transcribe is finished as its recorder would have finished it.
        let finishesRecording: Bool
        do {
            rebuildsTranscript = try request.recordingLocale != nil || request.force
                || rebuilds(status: status, stoppedCapturing: stoppedCapturing, events: recovery.events,
                            session: session)
            finishesRecording = try rebuildsTranscript && isAudioRecording && request.recordingLocale == nil
                && !request.force && !TranscriptRebuilder.startedAudioRecordingTranscript(recovery.events)
                && SessionFiles.readableCurrentTranscriptID(session: session) == nil
        } catch {
            throw afterRecovery("its transcript cannot be read", error)
        }
        let postProcess = request.postProcess && !finishesRecording && !request.audioFileOnly
        if finishesRecording {
            if chunks == 0 {
                // Its status stays as it is: there is no recording to finish.
                parts.append("No audio was saved, so there is no recording to keep. You can delete it.")
            } else {
                do {
                    try await SessionArchive.openForMaintenance(at: session, lease: lease)
                        .finish(status: ArchiveStatus.audioOnly)
                } catch {
                    throw afterRecovery("it could not be saved as an audio recording", error)
                }
            }
        } else if request.audioFileOnly || (!rebuildsTranscript && isAudioRecording && status == ArchiveStatus.audioOnly) {
            // Only its file can be missing.
        } else if rebuildsTranscript {
            progress("Rebuilding the transcript…")
            do {
                rebuild = try await TranscriptRebuilder.rebuild(
                    session: session, lease: lease, force: request.force, transcribe: request.transcribe,
                    vocabulary: request.vocabulary, recordingLocale: request.recordingLocale, makeSpeech: makeSpeech,
                    progress: { fraction in
                        guard fraction > 0, fraction < 1 else { return }
                        progress("Transcribing audio live transcription missed (\(Int(fraction * 100))%)…")
                    })
            } catch let error where !(error is CancellationError) {
                throw afterRecovery("the transcript could not be rebuilt", error)
            }
            step(.rebuilt)
        } else if stoppedCapturing {
            parts.append("Nothing to rebuild: the recorder was interrupted after it stopped capturing and keeps the "
                + "transcript saved when it stopped. Use --force to rebuild its transcript from the saved phrases "
                + "anyway.")
        } else if rebuiltWithoutTranscriptStatuses.contains(status) {
            parts.append("Nothing to rebuild: the meeting is \(status) and keeps the transcript saved when it "
                + "stopped. Use --force to rebuild its transcript from the saved phrases anyway.")
        } else {
            parts.append("Nothing to rebuild: the meeting is \(status.isEmpty ? "unknown" : status). "
                + "Use --force to rebuild its transcript anyway.")
        }
        if isAudioRecording, chunks > 0, !AudioRecordingFile.exists(session: session),
           (try? SessionFiles.audioDeleted(session: session, sessionID: recovery.manifest?.id)) == false {
            progress("Preparing the audio file…")
            do {
                try await AudioRecordingFile.export(session: session)
                parts.append("Made its audio file.")
            } catch let error where !(error is CancellationError) {
                parts.append("Its audio is saved, but the audio file could not be made. Choose Create Audio File to try again.")
                warnings.append("The audio file could not be made: \(error.localizedDescription)")
                exitCode = 3
            }
        }
        if let rebuild {
            parts.append(rebuildSentence(rebuild))
            if let problem = rebuild.recordingError {
                warnings.append("The transcript was rebuilt, but recording the rebuild failed: \(problem) "
                    + "Run voiceislocal session recover again once this is fixed.")
            }
        }
        // The transcript to label: the rebuilt one, or the one a recorder interrupted before `finish` saved (its
        // post-processing never ran). Labels already made for the same transcript are kept.
        // A kept transcript counts only while it can be read; `rebuilds` already refused one from a newer Holos.
        var kept: String?
        if rebuild == nil, stoppedCapturing {
            do { kept = try SessionFiles.readableCurrentTranscriptID(session: session) } catch {
                throw afterRecovery("its transcript cannot be read", error)
            }
        }
        if postProcess, let transcriptID = rebuild?.transcriptID ?? kept {
            let unchanged = rebuild?.reused ?? true
            // Read after a new rebuild too: a postprocess.json or speaker head written by a newer Holos is refused
            // (thrown, `unavailable`), never treated as absent and replaced by post-processing.
            var labels: PostProcessingRecord?
            var unreadable: (any Error)?
            do {
                labels = try currentLabels(session, transcriptID: transcriptID, canLabel: diarizer != nil)
            } catch {
                if request.recordingLocale == nil, case .unavailable? = error as? HolosError {
                    throw afterRecovery("its speaker labels were not updated", error)
                }
                unreadable = error
            }
            // Asked only of labels that are otherwise up to date: it can check speech models.
            let keepTranscript = request.vocabulary != nil || request.recordingLocale != nil
                || TranscriptRebuilder.startedAudioRecordingTranscript(recovery.events)
            let languageWork = unreadable == nil && unchanged && labels != nil && !keepTranscript
                ? await languageWorkPending(session, transcriptID: transcriptID, dependencies: languages) : false
            let liveHintWork: Bool
            if unreadable == nil, unchanged, labels != nil,
               let transcript = try? SessionFiles.transcript(id: transcriptID, session: session) {
                liveHintWork = LiveHintStage.hasPendingWork(session: session, transcript: transcript)
            } else {
                liveHintWork = false
            }
            if let unreadable {
                warnings.append("Speaker labels were not updated: \(unreadable.localizedDescription)")
                exitCode = 3
            } else if unchanged, let current = labels, !languageWork, !liveHintWork {
                // A success without labels repeats why (the setup hint) instead of calling them up to date.
                parts.append(current.runID == nil ? (current.message ?? "No speaker labels.")
                    : "Speaker labels are up to date.")
            } else {
                do {
                    let processor = MeetingPostProcessor(voiceSamples: voiceSamples, diarizer: diarizer,
                                                         options: PostProcessingOptions(
                                                             keepTranscript: keepTranscript,
                                                             reconcileLiveHints: keepTranscript),
                                                         freeSpace: freeSpace, profiles: profiles,
                                                         languages: languages, wordFixes: wordFixes)
                    let result = try await processor.run(session: session, lease: lease) { progress($0.message) }
                    record = result
                    step(.postProcessed)
                    if let sentence = speakerSentence(result, session: session) { parts.append(sentence) }
                    if result.state == .partial || result.state == .failed {
                        warnings.append(result.message ?? "Speaker labelling \(result.state.rawValue).")
                        exitCode = 3
                    }
                } catch let error where !(error is CancellationError) {
                    if request.recordingLocale == nil, case .unavailable? = error as? HolosError {
                        throw afterRecovery("its speaker labels were not updated", error)
                    }
                    warnings.append("Speaker labels were not updated: \(error.localizedDescription)")
                    exitCode = 3
                }
            }
        }
        // A call's acoustic echo analysis that is still missing (§5.11, worked out from the files: a pass that failed,
        // or a meeting from before it existed) is made once per Recover, unless post-processing just tried it.
        if postProcess, record?.stages.contains(where: { $0.stage == .echo }) != true,
           EchoAnalysisStage.needed(session: session), let manifest = try? SessionArchive.readManifest(at: session) {
            do {
                let stored = try EchoAnalysisStage.analyzeSession(session: session, manifest: manifest,
                                                                  freeSpace: freeSpace, progress: progress)
                parts.append(EchoAnalysisStage.message(stored.record))
            } catch let error where !(error is CancellationError) {
                // Nothing was saved, so the next Recover (or echo-analyze, or relabel) tries again.
                warnings.append("The microphone echo was not analysed: \(error.localizedDescription)")
                exitCode = max(exitCode, 3)
            }
        }
        // Transcript files written with another echo mask than the labels show now (one just saved, or one saved by a
        // pass whose rewrite failed) are written again: worked out from the files, whatever ran this time.
        if postProcess, !SessionExports.echoMaskIsCurrent(session: session) {
            do {
                try SessionExports.regenerate(session: session, people: profiles)
            } catch let error where !(error is CancellationError) {
                warnings.append("The transcript files were not rewritten: \(error.localizedDescription)")
                exitCode = max(exitCode, 3)
            }
        }
        // The voice samples from this meeting, brought in step as after an edit. Worked out from the files: a sample
        // whose inputs (the turns the labels show, with the echo mask saved by this pass or an earlier one) changed
        // is recomputed or removed, and one up to date is left alone, so this costs little when nothing changed.
        if postProcess, let profiles, let makeExtractor = voiceSamples.extractor {
            do {
                try await VoiceProfileService.refreshSamplesIfLearned(session: session, makeExtractor: makeExtractor,
                                                                      store: profiles)
            } catch let error where !(error is CancellationError) {
                warnings.append("A voice sample learned from this meeting could not be updated: "
                                + error.localizedDescription)
                exitCode = max(exitCode, 3)
            }
        }
        if recovery.needsAttention {
            warnings.append("Some saved audio still needs attention; see voiceislocal session inspect.")
            exitCode = 1
        }
        if rebuild?.recordingError != nil { exitCode = request.recordingLocale == nil ? 1 : 3 }
        let finalStatus = (try? SessionArchive.readManifest(at: session))?.status
        return Outcome(recovery: recovery, status: finalStatus, rebuild: rebuild, postProcessing: record,
                       summary: parts.joined(separator: " "), warnings: warnings, exitCode: exitCode)
    }

    /// "N unreadable journal lines were skipped." when N > 0.
    public static func journalNote(_ unreadableLines: Int) -> String? {
        guard unreadableLines > 0 else { return nil }
        return unreadableLines == 1 ? "1 unreadable journal line was skipped."
            : "\(unreadableLines) unreadable journal lines were skipped."
    }

    /// h:mm:ss.
    static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(max(0, min(seconds, 1e9)).rounded()) : 0
        return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    /// m:ss below an hour, h:mm:ss from one hour.
    static func duration(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(max(0, min(seconds, 1e9)).rounded()) : 0
        return total < 3600 ? String(format: "%d:%02d", total / 60, total % 60) : clock(seconds)
    }

    private static func rebuildSentence(_ report: RebuildReport) -> String {
        let phrases = "\(report.journalSegments) saved \(report.journalSegments == 1 ? "phrase" : "phrases")"
        if report.reused { return "The transcript was already rebuilt from \(phrases)." }
        let replayed = report.replayedSeconds.values.reduce(0, +)
        guard replayed > 0 else { return "Transcript rebuilt from \(phrases)." }
        return "Transcript rebuilt from \(phrases); transcribed \(duration(replayed)) of uncovered audio."
    }

    /// "Speaker labels: 9 speakers." when the record names a run; else the record's message, if any.
    private static func speakerSentence(_ record: PostProcessingRecord, session: URL) -> String? {
        if let runID = record.runID, let run = try? SessionSpeakerStore.readRun(id: runID, session: session) {
            let count = run.speakers.count
            return "Speaker labels: \(count) \(count == 1 ? "speaker" : "speakers")."
        }
        return record.state == .partial || record.state == .failed ? nil : record.message
    }

    /// The last post-processing record when it succeeded for `transcriptID`, so a rebuild that changed nothing does
    /// not diarize the meeting again (and recover run twice changes nothing). A record that names a run counts only
    /// while the saved labels are usable for `transcriptID`: `SpeakerSessionSnapshot.load` uses the head's run (it and
    /// its transcript are readable and its spans fit it; `SavedSpeakerState`) and that run was built from that
    /// transcript; a missing,
    /// damaged, or other transcript's head is replaced by post-processing instead of being called up to date. A
    /// success without labels (speaker models were not installed) counts only while nothing can label (`canLabel`
    /// false). Anything else (no record, a run that was interrupted or failed, labels possible now) gives nil:
    /// post-processing runs again.
    ///
    /// postprocess.json, the head, and the head's run are validated first, whatever the record says
    /// (`SavedSpeakerState`, as the catalog validates them), so post-processing never starts over a file it must not
    /// replace: one written by a newer Holos throws `unavailable` (schema rule 3, §1.6), and one that cannot be read
    /// now throws too. A damaged or missing postprocess.json, head, run, or transcript gives nil (post-processing
    /// replaces it).
    ///
    /// A `partial` record counts like a success when what kept it from one would be met again unchanged
    /// (`speakerStagesSettled`: a language missed or not recorded, or edited labels of this transcript): labelling
    /// again would change nothing unless the languages stage has work now, which the caller asks next
    /// (`languageWorkPending`), so Recover settles.
    static func currentLabels(_ session: URL, transcriptID: String, canLabel: Bool) throws -> PostProcessingRecord? {
        let saved = SavedSpeakerState.read(session: session)
        if let refusal = saved.refusal { throw refusal }
        if !saved.problems.isEmpty {
            let message = saved.problems.map(\.localizedDescription).joined(separator: " ")
            log.error("Speaker files are unusable and will be replaced: \(message, privacy: .private)")
        }
        guard let record = saved.record,
              record.state == .succeeded || (record.state == .partial && speakerStagesSettled(record)),
              record.transcriptID == transcriptID else {
            return nil
        }
        guard record.runID != nil else { return canLabel ? nil : record }
        // `headRun` is set only when the snapshot loader uses the head's run as the labels (its transcript read, its
        // spans fit), so this only adds that the run was built from `transcriptID`.
        guard saved.problems.isEmpty, let run = saved.headRun, run.transcriptID == transcriptID else { return nil }
        return record
    }

    /// Whether the speaker stages and the exports of `record` went as they would again: each speaker stage that ran
    /// succeeded, or was skipped for a reason a new run would meet unchanged (speaker models not installed, no track
    /// to label, the transcript unchanged, speaker labels of this transcript that were edited), recognition did not
    /// fail, and the exports were written. What made such a record `partial` is the languages stage (a language
    /// missed, or languages asked for that could not be recorded), the word-fix stage, or edited labels, which a run
    /// without `--force` keeps again. A stage this build does not know counts as unsettled.
    static func speakerStagesSettled(_ record: PostProcessingRecord) -> Bool {
        let unchangedSkips: Set<String> = [
            SpeakerAnalysis.modelsMissing, SpeakerAnalysis.noTrackToLabel, SpeakerAnalysis.transcriptUnchanged,
            SpeakerAnalysis.editedHead,
        ]
        guard record.stages.contains(where: { $0.stage == .export && $0.result == .succeeded }) else { return false }
        return record.stages.allSatisfy { outcome in
            switch outcome.stage {
            case .transcript, .languages, .export:
                return true
            case .wordFixes:
                // A failure (an unreadable corrections.json or words.json, say) is tried again once it may pass;
                // a fix made, kept, or skipped over edited labels is what a new run would do again.
                return outcome.result != .failed
            case .recognize:
                return outcome.result != .failed
            case .echo:
                // Informational (§5.11): whether the analysis is still needed is read from the meeting's files, not
                // from this record (`EchoAnalysisStage.needed`), and Recover makes it itself.
                return true
            case .render, .diarize, .align:
                return outcome.result == .succeeded
                    || (outcome.result == .skipped && outcome.message.map(unchangedSkips.contains) == true)
            default:
                return false
            }
        }
    }

    /// Whether post-processing still has language work for transcript `transcriptID` that it would do now
    /// (`LanguageStage.hasPendingWork`): a merge in which the recorded transcript stood in for a language, or that
    /// missed one of meeting.json's languages, is retried once that language can be had (its speech model is
    /// installed), so Recover after installing the missing speech model does not call the labels up to date, and
    /// Recover before that (or with edited speaker labels) does not label the speakers again for nothing. False when
    /// the manifest or the transcript cannot be read.
    static func languageWorkPending(_ session: URL, transcriptID: String,
                                    dependencies: LanguageDetectionDependencies) async -> Bool {
        guard let manifest = try? SessionArchive.readManifest(at: session),
              let transcript = try? SessionFiles.transcript(id: transcriptID, session: session) else { return false }
        return await LanguageStage.hasPendingWork(session: session, manifest: manifest, transcript: transcript,
                                                  dependencies: dependencies)
    }
}
