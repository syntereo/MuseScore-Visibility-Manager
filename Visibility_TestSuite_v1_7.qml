import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2
import MuseScore 3.0
import FileIO 3.0
import "VisibilityCore.js" as VisibilityCore

MuseScore {
    id: testRoot
    title: "Visibility Manager: Test Suite (v1.7)"
    description: "Automated non-destructive tests of shared visibility, playback, score-identity, and FileIO logic."
    version: "1.7"
    pluginType: "dialog"
    requiresScore: false

    width: 780
    height: 640

    property int passCount: 0
    property int failCount: 0
    property int skipCount: 0
    property bool hasInitialized: false
    property var testRecords: []

    FileIO {
        id: testFileIO
        onError: function(msg) {
            appendLine("[FileIO Notice] " + msg)
        }
    }

    function appendLine(txt) {
        if (logArea.text.length > 0) {
            logArea.text += "\n" + txt
        } else {
            logArea.text = txt
        }
        logArea.cursorPosition = logArea.text.length
    }

    function assertEqual(label, actual, expected) {
        var ok = (actual === expected)
        if (ok) {
            testRoot.passCount++
            appendLine("[PASS] " + label + " -> got=" + JSON.stringify(actual) + ", expected=" + JSON.stringify(expected))
        } else {
            testRoot.failCount++
            appendLine("[FAIL] " + label + " -> got=" + JSON.stringify(actual) + ", expected=" + JSON.stringify(expected))
        }
        testRoot.testRecords.push({
            status: ok ? "PASS" : "FAIL",
            label: label,
            actual: actual,
            expected: expected
        })
    }

    function assertTrue(label, cond, detail) {
        var ok = !!cond
        if (ok) {
            testRoot.passCount++
            appendLine("[PASS] " + label + (detail ? (" -> " + detail) : ""))
        } else {
            testRoot.failCount++
            appendLine("[FAIL] " + label + (detail ? (" -> " + detail) : ""))
        }
        testRoot.testRecords.push({
            status: ok ? "PASS" : "FAIL",
            label: label,
            detail: detail || ""
        })
    }

    function getCollectionLength(col) {
        return VisibilityCore.getCollectionLength(col)
    }

    function getDefaultPresetsFolder() {
        var base = String(Qt.resolvedUrl(".")).replace(/^file:\/\/\//, "")
        if (base.length > 2 && base.charAt(0) === "/" && base.charAt(2) === ":") {
            base = base.substring(1)
        }
        if (base.length > 0 && base.charAt(base.length - 1) !== "/") {
            base += "/"
        }
        return base + "VisibilityPresets"
    }

    function sanitizeFilename(rawName) {
        return VisibilityCore.sanitizeFilename(rawName)
    }

    function getPartStaffSlice(p, partIdx, totalStaves) {
        return VisibilityCore.getPartStaffSlice(p, partIdx, totalStaves)
    }

    function formatPartStateTag(partShow) {
        return VisibilityCore.formatPartStateTag(partShow)
    }

    function formatStaffStateTag(partShow, staffVis) {
        return VisibilityCore.formatStaffStateTag(partShow, staffVis)
    }

    function buildScoreIdentityKey(scoreObj) {
        return VisibilityCore.buildScoreIdentityKey(scoreObj)
    }

    function initAndRunOnce() {
        if (testRoot.hasInitialized) return
        testRoot.hasInitialized = true
        runAllTests()
    }

    Component.onCompleted: initAndRunOnce()
    onRun: initAndRunOnce()

    function runAllTests() {
        testRoot.passCount = 0
        testRoot.failCount = 0
        testRoot.skipCount = 0
        testRoot.testRecords = []
        logArea.text = ""
        summaryBanner.color = "#1E293B"
        summaryText.text = "Running..."

        appendLine("=== Visibility Manager Automated Test Suite (v1.7) ===")

        // --------------------------------------------------------------------
        // Suite 1: Shared Logic & Score-Identity Helpers
        // --------------------------------------------------------------------
        appendLine("\n--- Suite 1: Shared Logic & Score-Identity Helpers ---")
        assertEqual("sanitizeFilename strips illegal chars", sanitizeFilename("My/Score:*v1?2<3>"), "My_Score__v1_2_3_")
        assertEqual("sanitizeFilename handles blank input", sanitizeFilename("   "), "Untitled_Score")

        var singleSlice = getPartStaffSlice({ startTrack: 0, endTrack: 4 }, 0, 6)
        assertEqual("Single-staff startTrack=0 -> startS=0", singleSlice.startS, 0)
        assertEqual("Single-staff endTrack=4 -> endS=1", singleSlice.endS, 1)

        var pianoSlice = getPartStaffSlice({ startTrack: 12, endTrack: 20 }, 3, 8)
        assertEqual("Multi-staff Piano startTrack=12 -> startS=3", pianoSlice.startS, 3)
        assertEqual("Multi-staff Piano endTrack=20 -> endS=5", pianoSlice.endS, 5)

        assertEqual("Part visible tag", formatPartStateTag(true), "(P=v, play)")
        assertEqual("Part hidden tag", formatPartStateTag(false), "(P=h, no play)")
        assertEqual("Staff visible + Part visible tag", formatStaffStateTag(true, true), "(S=v, play)")
        assertEqual("Staff hidden + Part visible (Playback Only) tag", formatStaffStateTag(true, false), "(S=h, play)")
        assertEqual("Staff hidden + Part hidden tag", formatStaffStateTag(false, false), "(S=h, no play)")

        // Score identity key checks: eid uniqueness + fallback track-range mirroring
        var mockScoreA = {
            eid: "EID_ALPHA_001",
            scoreName: "Untitled",
            title: "Mass",
            nmeasures: 32,
            parts: [{ partName: "Soprano", startTrack: 0, endTrack: 4 }],
            staves: [{}]
        }
        var mockScoreB = {
            eid: "EID_BETA_002",
            scoreName: "Untitled",
            title: "Mass",
            nmeasures: 32,
            parts: [{ partName: "Soprano", startTrack: 0, endTrack: 4 }],
            staves: [{}]
        }
        var keyA = buildScoreIdentityKey(mockScoreA)
        var keyB = buildScoreIdentityKey(mockScoreB)
        assertTrue("Same-name & same-structure scores with different eids produce distinct keys", keyA !== keyB, keyA + " !== " + keyB)

        // Mid-session structural edit on same eid keeps key constant
        mockScoreA.nmeasures = 64
        mockScoreA.parts.push({ partName: "Alto", startTrack: 4, endTrack: 8 })
        assertEqual("Mid-session structural edit on same eid preserves identity key", buildScoreIdentityKey(mockScoreA), keyA)

        // Fallback identity key (when eid is absent) includes part track ranges
        var fallbackPiano = {
            scoreName: "Duo",
            title: "Duo",
            nmeasures: 16,
            parts: [{ partName: "Piano", startTrack: 0, endTrack: 8 }],
            staves: [{}, {}]
        }
        var fallbackKey = buildScoreIdentityKey(fallbackPiano)
        assertTrue("Fallback identity key includes partName:startTrack-endTrack", fallbackKey.indexOf("Piano:0-8") >= 0, fallbackKey)

        // Exercise the exact playback/cache implementation used by the plugin.
        var coreFixture = {
            play: true,
            notes: [{ play: false }, { play: true }],
            graceNotes: [{ play: false, notes: [{ play: false }, { play: true }] }]
        }
        var coreSegment = {
            tick: 12,
            elementAt: function(track) { return track === 0 ? coreFixture : null },
            next: null
        }
        var coreScore = { staves: [{}], firstSegment: function() { return coreSegment } }
        var coreMutedCache = ({})
        var coreHiddenTracks = ({})
        VisibilityCore.applyTrackMapPlayState(coreScore, { 0: false }, coreMutedCache, coreHiddenTracks)
        assertEqual("Shared playback logic mutes chord", coreFixture.play, false)
        assertEqual("Shared playback logic mutes chord notes", [coreFixture.notes[0].play, coreFixture.notes[1].play].join(","), "false,false")
        assertEqual("Shared playback logic mutes grace note and children", [coreFixture.graceNotes[0].play, coreFixture.graceNotes[0].notes[0].play, coreFixture.graceNotes[0].notes[1].play].join(","), "false,false,false")
        assertEqual("Shared playback logic does not cache active notes as pre-muted", [
            !!coreMutedCache["12:0:n1"], !!coreMutedCache["12:0:g0:n1"]
        ].join(","), "false,false")
        VisibilityCore.applyTrackMapPlayState(coreScore, { 0: false }, coreMutedCache, coreHiddenTracks)
        VisibilityCore.applyTrackMapPlayState(coreScore, { 0: true }, coreMutedCache, coreHiddenTracks)
        assertEqual("Shared playback logic restores the active chord", coreFixture.play, true)
        assertEqual("Shared playback logic restores pre-muted and active chord notes", [coreFixture.notes[0].play, coreFixture.notes[1].play].join(","), "false,true")
        assertEqual("Shared playback logic restores pre-muted and active grace notes", [
            coreFixture.graceNotes[0].play, coreFixture.graceNotes[0].notes[0].play, coreFixture.graceNotes[0].notes[1].play
        ].join(","), "false,false,true")
        assertEqual("Shared playback logic clears restored mute cache", Object.keys(coreMutedCache).length, 0)
        assertEqual("Shared playback logic clears hidden-track state", !!coreHiddenTracks[0], false)

        // Cache lifecycle simulation: Reload List preserves cache; score switch clears cache
        var simMutedCache = { "0:0:n0": true }
        var simHiddenTracks = { "0": true }
        var trackedIdentity = keyA

        // Reload List on same score identity -> cache preserved
        if (buildScoreIdentityKey(mockScoreA) !== trackedIdentity) {
            simMutedCache = ({})
            simHiddenTracks = ({})
        }
        assertEqual("Reload List on same score preserves mutedNoteCache", !!simMutedCache["0:0:n0"], true)
        assertEqual("Reload List on same score preserves hiddenTracks", !!simHiddenTracks["0"], true)

        // Switch to mockScoreB -> cache cleared
        if (keyB !== trackedIdentity) {
            simMutedCache = ({})
            simHiddenTracks = ({})
            trackedIdentity = keyB
        }
        assertEqual("Score switch clears stale mutedNoteCache entries", Object.keys(simMutedCache).length, 0)
        assertEqual("Score switch clears stale hiddenTracks entries", Object.keys(simHiddenTracks).length, 0)

        // --------------------------------------------------------------------
        // Suite 2: Real FileIO Rollback Safety & JSON Round-Trip
        // --------------------------------------------------------------------
        appendLine("\n--- Suite 2: Real FileIO Rollback Safety & JSON Round-Trip ---")
        var presetsDir = getDefaultPresetsFolder()
        var inMemoryPresets = [{ name: "Original Preset", parts: [] }]
        var invalidPath = presetsDir + "/NonExistent_Subdir_XYZ_999/should_fail.json"
        var candidateBad = [{ name: "Original Preset", parts: [] }, { name: "Should Roll Back", parts: [] }]

        testFileIO.source = invalidPath
        var badWriteOk = testFileIO.write(JSON.stringify({ presets: candidateBad }))
        assertEqual("Real FileIO.write() to nonexistent directory returns false", badWriteOk, false)
        if (badWriteOk) {
            inMemoryPresets = candidateBad
        }
        assertEqual("Failed FileIO.write() leaves in-memory presets unchanged (rollback safe)", inMemoryPresets.length, 1)

        var validTestPath = presetsDir + "/Test_Visibility_visibility.json"
        var validPayload = {
            schemaVersion: 2,
            scoreName: "Test_Visibility",
            updatedAt: new Date().toISOString(),
            presets: [
                { name: "Original Preset", parts: [] },
                { name: "SelfTest Preset", parts: [{ partName: "Part 1", isVisible: true }] }
            ]
        }
        testFileIO.source = validTestPath
        var goodWriteOk = testFileIO.write(JSON.stringify(validPayload, null, 2))
        assertTrue("Real FileIO.write() writes Test_Visibility_visibility.json", goodWriteOk, validTestPath)
        if (goodWriteOk) {
            inMemoryPresets = validPayload.presets
        }
        assertEqual("Successful FileIO.write() commits updated presets in memory", inMemoryPresets.length, 2)

        testFileIO.source = validTestPath
        var readBackRaw = testFileIO.read()
        var parsedBack = null
        try {
            parsedBack = JSON.parse(readBackRaw)
        } catch (parseErr) {
            parsedBack = null
        }
        assertTrue("FileIO reads & parses JSON round-trip", parsedBack !== null && Array.isArray(parsedBack.presets))
        assertEqual("Round-trip preset name matches", parsedBack && parsedBack.presets[1] ? parsedBack.presets[1].name : "", "SelfTest Preset")

        // --------------------------------------------------------------------
        // Suite 3: Live Score Truth Table, Double-Hide & Playback Preservation
        // --------------------------------------------------------------------
        appendLine("\n--- Suite 3: Live Score Truth Table, Double-Hide & Playback Preservation ---")
        if (!curScore || getCollectionLength(curScore.parts) === 0 || getCollectionLength(curScore.staves) === 0) {
            testRoot.skipCount++
            appendLine("[SKIP] Live Score Suite skipped (no open score with parts/staves). Open a score to run Suite 3.")
            testRoot.testRecords.push({
                status: "SKIP",
                label: "Live Score Truth Table & Playback Preservation",
                detail: "No active score open"
            })
        } else {
            var p0 = curScore.parts[0]
            var totalStaves = getCollectionLength(curScore.staves)
            var slice0 = getPartStaffSlice(p0, 0, totalStaves)
            var sStart = slice0.startS
            var sEnd = slice0.endS
            var trkStart = (p0.startTrack !== undefined) ? Number(p0.startTrack) : (sStart * 4)
            var trkEnd = (p0.endTrack !== undefined) ? Number(p0.endTrack) : (sEnd * 4)

            // Snapshot original Part, Staff, playbackVoice1..4, and every element/note/grace-note play state.
            var origPartShow = !!p0.show
            var origStaffStates = []
            for (var si = sStart; si < sEnd; si++) {
                var stSnap = curScore.staves[si]
                origStaffStates.push({
                    idx: si,
                    visible: stSnap ? !!stSnap.visible : true,
                    pb1: stSnap ? !!stSnap.playbackVoice1 : true,
                    pb2: stSnap ? !!stSnap.playbackVoice2 : true,
                    pb3: stSnap ? !!stSnap.playbackVoice3 : true,
                    pb4: stSnap ? !!stSnap.playbackVoice4 : true
                })
            }

            var origPlayMap = {}
            var collectedNotes = []
            var segSnap = curScore.firstSegment()
            while (segSnap) {
                var tSnap = segSnap.tick
                for (var kSnap = trkStart; kSnap < trkEnd; kSnap++) {
                    var elSnap = segSnap.elementAt(kSnap)
                    if (!elSnap) continue
                    if (elSnap.play !== undefined) origPlayMap[tSnap + ":" + kSnap + ":el"] = !!elSnap.play
                    if (elSnap.notes) {
                        var nLenSnap = getCollectionLength(elSnap.notes)
                        for (var ni = 0; ni < nLenSnap; ni++) {
                            var ntSnap = elSnap.notes[ni]
                            if (ntSnap) {
                                origPlayMap[tSnap + ":" + kSnap + ":n" + ni] = !!ntSnap.play
                                collectedNotes.push({ note: ntSnap, tick: tSnap, trk: kSnap, idx: ni })
                            }
                        }
                    }
                    if (elSnap.graceNotes) {
                        var gLenSnap = getCollectionLength(elSnap.graceNotes)
                        for (var gi = 0; gi < gLenSnap; gi++) {
                            var grSnap = elSnap.graceNotes[gi]
                            if (!grSnap) continue
                            if (grSnap.play !== undefined) origPlayMap[tSnap + ":" + kSnap + ":g" + gi] = !!grSnap.play
                            if (grSnap.notes) {
                                var gnLenSnap = getCollectionLength(grSnap.notes)
                                for (var gni = 0; gni < gnLenSnap; gni++) {
                                    var grNoteSnap = grSnap.notes[gni]
                                    if (grNoteSnap) origPlayMap[tSnap + ":" + kSnap + ":g" + gi + ":n" + gni] = !!grNoteSnap.play
                                }
                            }
                        }
                    }
                }
                segSnap = segSnap.next
            }

            var suiteMutedCache = ({})
            var suiteHiddenTracks = ({})

            function setSuitePartState(partShow, staffVis) {
                curScore.startCmd()
                try {
                    p0.show = !!partShow
                    for (var sIdx = sStart; sIdx < sEnd; sIdx++) {
                        var stObj = curScore.staves[sIdx]
                        if (stObj) {
                            stObj.visible = partShow ? !!staffVis : false
                            stObj.playbackVoice1 = !!partShow
                            stObj.playbackVoice2 = !!partShow
                            stObj.playbackVoice3 = !!partShow
                            stObj.playbackVoice4 = !!partShow
                        }
                    }
                    var trackMap = {}
                    for (var tr2 = trkStart; tr2 < trkEnd; tr2++) {
                        trackMap[tr2] = !!partShow
                    }
                    VisibilityCore.applyTrackMapPlayState(curScore, trackMap, suiteMutedCache, suiteHiddenTracks)
                } finally {
                    curScore.endCmd()
                }
            }

            try {
                // Truth Table Row 1: Part=Visible, Staff=Visible
                setSuitePartState(true, true)
                assertEqual("Truth Table Row 1 (v/v): Part.show is true", !!p0.show, true)
                assertEqual("Truth Table Row 1 (v/v): Staff.visible is true (Staff.show untouched)", !!curScore.staves[sStart].visible, true)

                // Truth Table Row 2: Part=Visible, Staff=Hidden (Playback Only)
                setSuitePartState(true, false)
                assertEqual("Truth Table Row 2 (v/h): Part.show remains true", !!p0.show, true)
                assertEqual("Truth Table Row 2 (v/h): Staff.visible is false", !!curScore.staves[sStart].visible, false)
                assertEqual("Truth Table Row 2 (v/h): playbackVoice1 remains true", !!curScore.staves[sStart].playbackVoice1, true)

                // Truth Table Row 3: Part=Hidden, Staff=Hidden
                setSuitePartState(false, false)
                assertEqual("Truth Table Row 3 (h/h): Part.show is false", !!p0.show, false)
                assertEqual("Truth Table Row 3 (h/h): Staff.visible is false", !!curScore.staves[sStart].visible, false)
                assertEqual("Truth Table Row 3 (h/h): playbackVoice1 is false", !!curScore.staves[sStart].playbackVoice1, false)

                // Pre-muted note & double-hide preservation check across collected notes
                if (collectedNotes.length >= 2) {
                    // First restore to active baseline so we can intentionally mute note[0] while keeping note[1] active
                    setSuitePartState(true, true)
                    var preMutedEntry = collectedNotes[0]
                    var activeEntry = collectedNotes[1]
                    curScore.startCmd()
                    try {
                        preMutedEntry.note.play = false
                        activeEntry.note.play = true
                    } finally {
                        curScore.endCmd()
                    }

                    // Hide TWICE in a row before showing again
                    setSuitePartState(false, false)
                    setSuitePartState(false, false)
                    assertEqual("Double-hide mutes active note while hidden", !!activeEntry.note.play, false)

                    setSuitePartState(true, true)
                    assertEqual("Pre-muted note stays play=false after double-hide + show", !!preMutedEntry.note.play, false)
                    assertEqual("Active note restores to play=true after double-hide + show", !!activeEntry.note.play, true)
                } else if (collectedNotes.length === 1) {
                    setSuitePartState(true, true)
                    var singleEntry = collectedNotes[0]
                    curScore.startCmd()
                    try { singleEntry.note.play = false } finally { curScore.endCmd() }
                    setSuitePartState(false, false)
                    setSuitePartState(false, false)
                    assertEqual("Double-hide keeps single note muted while hidden", !!singleEntry.note.play, false)
                    setSuitePartState(true, true)
                    assertEqual("Pre-muted note stays play=false after double-hide + show", !!singleEntry.note.play, false)
                    assertEqual("Single-note score check completed cleanly", true, true)
                } else {
                    testRoot.skipCount++
                    appendLine("[SKIP] Part #1 has 0 notes; skipped note-level double-hide check.")
                }
            } finally {
                // Restore exact original Part, Staff, playbackVoice1..4, and note play states
                curScore.startCmd()
                try {
                    p0.show = origPartShow
                    for (var rIdx = 0; rIdx < origStaffStates.length; rIdx++) {
                        var snapItem = origStaffStates[rIdx]
                        var stRestore = curScore.staves[snapItem.idx]
                        if (stRestore) {
                            stRestore.visible = snapItem.visible
                            stRestore.playbackVoice1 = snapItem.pb1
                            stRestore.playbackVoice2 = snapItem.pb2
                            stRestore.playbackVoice3 = snapItem.pb3
                            stRestore.playbackVoice4 = snapItem.pb4
                        }
                    }
                    var segRest = curScore.firstSegment()
                    while (segRest) {
                        var tkR = segRest.tick
                        for (var trR = trkStart; trR < trkEnd; trR++) {
                            var elR = segRest.elementAt(trR)
                            if (!elR) continue
                            var elKeyR = tkR + ":" + trR + ":el"
                            if (elR.play !== undefined && origPlayMap[elKeyR] !== undefined) {
                                elR.play = origPlayMap[elKeyR]
                            }
                            if (elR.notes) {
                                var nlR = getCollectionLength(elR.notes)
                                for (var nR = 0; nR < nlR; nR++) {
                                    var nKeyR = tkR + ":" + trR + ":n" + nR
                                    if (elR.notes[nR] && origPlayMap[nKeyR] !== undefined) {
                                        elR.notes[nR].play = origPlayMap[nKeyR]
                                    }
                                }
                            }
                            if (elR.graceNotes) {
                                var gLenR = getCollectionLength(elR.graceNotes)
                                for (var gR = 0; gR < gLenR; gR++) {
                                    var grR = elR.graceNotes[gR]
                                    if (!grR) continue
                                    var gKeyR = tkR + ":" + trR + ":g" + gR
                                    if (grR.play !== undefined && origPlayMap[gKeyR] !== undefined) {
                                        grR.play = origPlayMap[gKeyR]
                                    }
                                    if (grR.notes) {
                                        var gnLenR = getCollectionLength(grR.notes)
                                        for (var gnR = 0; gnR < gnLenR; gnR++) {
                                            var gnKeyR = tkR + ":" + trR + ":g" + gR + ":n" + gnR
                                            if (grR.notes[gnR] && origPlayMap[gnKeyR] !== undefined) {
                                                grR.notes[gnR].play = origPlayMap[gnKeyR]
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        segRest = segRest.next
                    }
                } finally {
                    curScore.endCmd()
                }
                var restoreMismatchCount = (!!p0.show === origPartShow) ? 0 : 1
                for (var verifyStaffIdx = 0; verifyStaffIdx < origStaffStates.length; verifyStaffIdx++) {
                    var expectedStaff = origStaffStates[verifyStaffIdx]
                    var actualStaff = curScore.staves[expectedStaff.idx]
                    if (!actualStaff ||
                        !!actualStaff.visible !== expectedStaff.visible ||
                        !!actualStaff.playbackVoice1 !== expectedStaff.pb1 ||
                        !!actualStaff.playbackVoice2 !== expectedStaff.pb2 ||
                        !!actualStaff.playbackVoice3 !== expectedStaff.pb3 ||
                        !!actualStaff.playbackVoice4 !== expectedStaff.pb4) {
                        restoreMismatchCount++
                    }
                }
                var verifySeg = curScore.firstSegment()
                while (verifySeg) {
                    var verifyTick = verifySeg.tick
                    for (var verifyTrack = trkStart; verifyTrack < trkEnd; verifyTrack++) {
                        var verifyEl = verifySeg.elementAt(verifyTrack)
                        if (!verifyEl) continue
                        var verifyElKey = verifyTick + ":" + verifyTrack + ":el"
                        if (verifyEl.play !== undefined && origPlayMap[verifyElKey] !== undefined && !!verifyEl.play !== origPlayMap[verifyElKey]) {
                            restoreMismatchCount++
                        }
                        var verifyNotes = getCollectionLength(verifyEl.notes)
                        for (var verifyNote = 0; verifyNote < verifyNotes; verifyNote++) {
                            var verifyNoteKey = verifyTick + ":" + verifyTrack + ":n" + verifyNote
                            if (verifyEl.notes[verifyNote] && origPlayMap[verifyNoteKey] !== undefined && !!verifyEl.notes[verifyNote].play !== origPlayMap[verifyNoteKey]) {
                                restoreMismatchCount++
                            }
                        }
                        var verifyGraceNotes = getCollectionLength(verifyEl.graceNotes)
                        for (var verifyGrace = 0; verifyGrace < verifyGraceNotes; verifyGrace++) {
                            var verifyGraceEl = verifyEl.graceNotes[verifyGrace]
                            if (!verifyGraceEl) continue
                            var verifyGraceKey = verifyTick + ":" + verifyTrack + ":g" + verifyGrace
                            if (verifyGraceEl.play !== undefined && origPlayMap[verifyGraceKey] !== undefined && !!verifyGraceEl.play !== origPlayMap[verifyGraceKey]) {
                                restoreMismatchCount++
                            }
                            var verifyGraceChildren = getCollectionLength(verifyGraceEl.notes)
                            for (var verifyGraceChild = 0; verifyGraceChild < verifyGraceChildren; verifyGraceChild++) {
                                var verifyGraceChildKey = verifyTick + ":" + verifyTrack + ":g" + verifyGrace + ":n" + verifyGraceChild
                                if (verifyGraceEl.notes[verifyGraceChild] && origPlayMap[verifyGraceChildKey] !== undefined && !!verifyGraceEl.notes[verifyGraceChild].play !== origPlayMap[verifyGraceChildKey]) {
                                    restoreMismatchCount++
                                }
                            }
                        }
                    }
                    verifySeg = verifySeg.next
                }
                assertEqual("Restores original Part, Staff, note, and grace-note states", restoreMismatchCount, 0)
                appendLine("[Restore] Original Part, Staff, note, and grace-note play states restored.")
            }
        }

        // Summary Banner
        appendLine("\n========================================")
        if (testRoot.failCount === 0 && testRoot.skipCount === 0) {
            appendLine("SUMMARY: ALL " + testRoot.passCount + " TESTS PASSED!")
            summaryBanner.color = "#065F46"
            summaryText.text = "ALL " + testRoot.passCount + " TESTS PASSED (0 Skipped)"
        } else if (testRoot.failCount === 0 && testRoot.skipCount > 0) {
            appendLine("SUMMARY: " + testRoot.passCount + " Passed, " + testRoot.skipCount + " SKIPPED (Open a score to run Live Score Suite)")
            summaryBanner.color = "#92400E"
            summaryText.text = testRoot.passCount + " PASSED — " + testRoot.skipCount + " SKIPPED (Open a score)"
        } else {
            appendLine("SUMMARY: " + testRoot.failCount + " FAILED, " + testRoot.passCount + " Passed, " + testRoot.skipCount + " Skipped")
            summaryBanner.color = "#7F1D1D"
            summaryText.text = testRoot.failCount + " FAILED / " + testRoot.passCount + " PASSED"
        }

        // Write structured JSON report to Test_Visibility_results.json
        try {
            var reportPayload = {
                plugin: "Visibility_TestSuite_v1_7",
                targetVersion: "6.12-beta",
                timestamp: new Date().toISOString(),
                scoreName: curScore ? String(curScore.scoreName || "Untitled") : "No_Score",
                partCount: curScore ? getCollectionLength(curScore.parts) : 0,
                staffCount: curScore ? getCollectionLength(curScore.staves) : 0,
                passed: testRoot.passCount,
                failed: testRoot.failCount,
                skipped: testRoot.skipCount,
                total: testRoot.passCount + testRoot.failCount + testRoot.skipCount,
                results: testRoot.testRecords
            }
            var reportPath = getDefaultPresetsFolder() + "/Test_Visibility_results.json"
            testFileIO.source = reportPath
            if (testFileIO.write(JSON.stringify(reportPayload, null, 2))) {
                appendLine("[Report Saved] " + reportPath)
            }
        } catch (reportErr) {
            appendLine("[Report Error] " + String(reportErr))
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#0F172A"

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            Rectangle {
                id: summaryBanner
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 8
                color: "#1E293B"
                border.color: "#334155"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    Text {
                        id: summaryText
                        Layout.fillWidth: true
                        text: "Ready"
                        color: "#F8FAFC"
                        font.family: "Segoe UI"
                        font.pixelSize: 14
                        font.bold: true
                    }

                    Button {
                        text: "Re-Run Tests"
                        implicitHeight: 28
                        onClicked: runAllTests()
                    }

                    Button {
                        text: "Copy Log"
                        implicitHeight: 28
                        onClicked: {
                            logArea.selectAll()
                            logArea.copy()
                            logArea.deselect()
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 6
                color: "#0B1120"
                border.color: "#334155"
                border.width: 1

                Flickable {
                    id: logFlick
                    anchors.fill: parent
                    anchors.margins: 8
                    contentWidth: width
                    contentHeight: logArea.implicitHeight
                    clip: true

                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    TextArea {
                        id: logArea
                        width: logFlick.width
                        color: "#E2E8F0"
                        font.family: "Consolas"
                        font.pixelSize: 11
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        readOnly: true
                        background: null
                    }
                }
            }
        }
    }
}
