// MuseScore Studio 4.7.7 Plugin: Visibility Manager (v6.12-beta)
// Golden Rules: 1.Root=MuseScore dialog 1080x1080; 2.Imports=MuseScore 3.0,FileIO 3.0,QtQuick 2.15,Controls 2.15,Layouts 1.15,Window 2.15 ONLY;
// 1. Root MuseScore title: must be a static string literal without + expressions so MS 4's plugin scanner parses it cleanly.
// 3.DarkToolTip=Popup (no focusPolicy/maximumWidth); 4.Separate startCmd/endCmd per layer, NO doLayout();
// 5.Log all catches via logInspectorError; 6.Map staves via floor(startTrack/4)..floor(endTrack/4);
// 7.Store presets in root.presets ONLY after writePresetsToFile succeeds; 8.Preserve pre-muted notes via mutedNoteCache.
// 8. Staff.show is READ-ONLY in MS 4.7.7; ONLY write Part.show and Staff.visible.

import MuseScore 3.0
import FileIO 3.0
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15

MuseScore {
    id: root
    title: "Visibility Manager (v6.12-beta)"
    description: "Save and restore per-score Part & Staff visibility presets with playback preservation and live diagnostics."
    version: "6.12-beta"
    pluginType: "dialog"
    width: 1080
    height: 1080

    property bool hasInitialized: false
    property bool isBusy: false
    property bool compactRows: false
    property bool importBarOpen: false
    property bool inspectorExpanded: true
    property string lastScoreSignature: ""
    property string lastScoreIdentity: ""
    property var presets: []
    property var mutedNoteCache: ({})
    property var hiddenTracks: ({})
    property var pendingBatchAction: null
    property var pendingPresetLoad: null

    component DarkToolTip: ToolTip {
        id: tip
        delay: 450
        timeout: 5000
        contentItem: Text { text: tip.text; color: "#F8FAFC"; font.family: "Segoe UI"; font.pixelSize: 12; wrapMode: Text.WordWrap }
        background: Rectangle { color: "#0F172A"; border.color: "#475569"; border.width: 1; radius: 5 }
    }

    FileIO {
        id: presetFileIO
        onError: function(msg) { logInspectorError("FileIO", msg); statusLabel.text = "FileIO Error: " + msg }
    }

    ListModel { id: presetListModel }
    ListModel { id: liveListModel }

    function timestampNow() {
        var d = new Date()
        function pad(n) { return n < 10 ? ("0" + n) : String(n) }
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + " " + pad(d.getHours()) + ":" + pad(d.getMinutes()) + ":" + pad(d.getSeconds())
    }

    function appendToInspector(msg) {
        var line = "[" + timestampNow() + "] " + String(msg)
        var nextText = inspectorTextArea.text.length > 0 ? (inspectorTextArea.text + "\n----------------------------------------\n" + line) : line
        if (nextText.length > 120000) {
            nextText = "... [Older log entries auto-trimmed to keep Inspector fast] ...\n" + nextText.slice(nextText.length - 100000)
        }
        inspectorTextArea.text = nextText
        inspectorTextArea.cursorPosition = inspectorTextArea.text.length
    }

    function logInspectorError(context, err) {
        appendToInspector("ERROR (" + context + "): " + String(err))
        root.inspectorExpanded = true
    }

    function getCollectionLength(col) {
        if (!col) return 0
        try {
            if (col.length !== undefined) return Number(col.length)
            if (col.count !== undefined) return Number(col.count)
        } catch (e) { logInspectorError("getCollectionLength", e) }
        return 0
    }

    function getDefaultPresetsFolder() {
        var base = String(Qt.resolvedUrl(".")).replace(/^file:\/\/\//, "")
        if (base.length > 2 && base.charAt(0) === "/" && base.charAt(2) === ":") base = base.substring(1)
        if (base.length > 0 && base.charAt(base.length - 1) !== "/") base += "/"
        return base + "VisibilityPresets"
    }

    function sanitizeFilename(rawName) {
        var s = String(rawName || "Untitled_Score").trim().replace(/[\\\/:\*\?"<>\|]/g, "_").replace(/\s+/g, "_")
        return s.length === 0 ? "Untitled_Score" : s
    }

    function getScoreBaseName() {
        if (!curScore) return "No_Score"
        try {
            if (curScore.scoreName && String(curScore.scoreName).trim().length > 0) return sanitizeFilename(curScore.scoreName)
            if (curScore.title && String(curScore.title).trim().length > 0) return sanitizeFilename(curScore.title)
        } catch (e) { logInspectorError("getScoreBaseName", e) }
        return "Untitled_Score"
    }

    function getScoreFilePath() {
        var dir = String(folderInput.text || getDefaultPresetsFolder()).trim().replace(/\\/g, "/").replace(/\/+$/, "")
        return dir + "/" + getScoreBaseName() + "_visibility.json"
    }

    function getCleanLongName(obj, fallback) {
        if (!obj) return fallback
        try {
            var ln = obj.longName
            if (ln !== undefined && ln !== null) {
                var clean = String(ln).replace(/<[^>]*>/g, "").trim()
                if (clean.length > 0) return clean
            }
        } catch (e) { logInspectorError("getCleanLongName", e) }
        return fallback
    }

    function getPartStaffSlice(p, partIdx, totalStaves) {
        if (!p) return { startS: 0, endS: 0 }
        try {
            var rawStartTrk = Number(p.startTrack), rawEndTrk = Number(p.endTrack)
            if (!isNaN(rawStartTrk) && !isNaN(rawEndTrk) && rawEndTrk > rawStartTrk) {
                var sFromTrk = Math.floor(rawStartTrk / 4)
                var eFromTrk = Math.min(Math.floor(rawEndTrk / 4), totalStaves)
                if (eFromTrk > sFromTrk) return { startS: sFromTrk, endS: eFromTrk }
            }
        } catch (e) { logInspectorError("getPartStaffSlice", e) }
        var startS = Math.min(partIdx, Math.max(0, totalStaves - 1))
        return { startS: startS, endS: Math.min(startS + 1, totalStaves) }
    }

    function detectClefLabelForStaff(globalStaffIdx, instName, localIdx, staffCount) {
        var lower = String(instName || "").toLowerCase()
        if ((lower.indexOf("piano") >= 0 || lower.indexOf("harp") >= 0 || lower.indexOf("celesta") >= 0) && staffCount >= 2)
            return localIdx === 0 ? "Treble Clef" : "Bass Clef"
        if (lower.indexOf("organ") >= 0 && staffCount >= 3)
            return localIdx === 0 ? "Treble Clef" : (localIdx === 1 ? "Bass Clef" : "Pedal (Bass Clef)")
        if (lower.indexOf("trombone") >= 0 || lower.indexOf("cello") >= 0 || lower.indexOf("violoncello") >= 0 ||
            lower.indexOf("bassoon") >= 0 || lower.indexOf("tuba") >= 0 || lower.indexOf("contrabass") >= 0 ||
            lower.indexOf("double bass") >= 0 || lower === "bass" || lower.indexOf("bass ") === 0 || lower.indexOf("timpani") >= 0)
            return "Bass Clef"
        if (lower.indexOf("viola") >= 0) return "Alto Clef"
        return "Treble Clef"
    }

    function formatPartStateTag(partShow) { return partShow ? "(P=v, play)" : "(P=h, no play)" }
    function formatStaffStateTag(partShow, staffVis) { return !partShow ? "(S=h, no play)" : (staffVis ? "(S=v, play)" : "(S=h, play)") }

    // Preserves pre-muted notes/graceNotes in root.mutedNoteCache when hiding, and restores them when showing
        function applyTrackMapPlayState(trackPlayMap) {
        if (!curScore) return
        var totalStaves = getCollectionLength(curScore.staves)
        var totalTracks = totalStaves * 4
        var seg = curScore.firstSegment()
        while (seg) {
            var tick = seg.tick
            for (var trk = 0; trk < totalTracks; trk++) {
                if (trackPlayMap[trk] === undefined) continue
                var shouldPlay = !!trackPlayMap[trk]
                var el = seg.elementAt(trk)
                if (!el) continue
                var alreadyHiddenByPlugin = !!root.hiddenTracks[trk]

                if (!shouldPlay) {
                    // Only snapshot pre-existing muted notes if this track wasn't ALREADY hidden by the plugin
                    if (!alreadyHiddenByPlugin) {
                        if (el.play === false) root.mutedNoteCache[tick + ":" + trk + ":el"] = true
                        if (el.notes) {
                            var nCount = getCollectionLength(el.notes)
                            for (var n = 0; n < nCount; n++) {
                                var nt = el.notes[n]
                                if (nt && nt.play === false) root.mutedNoteCache[tick + ":" + trk + ":n" + n] = true
                            }
                        }
                        if (el.graceNotes) {
                            var gCount = getCollectionLength(el.graceNotes)
                            for (var g = 0; g < gCount; g++) {
                                var gc = el.graceNotes[g]
                                if (gc) {
                                    if (gc.play === false) root.mutedNoteCache[tick + ":" + trk + ":g" + g] = true
                                    if (gc.notes) {
                                        var gnCount = getCollectionLength(gc.notes)
                                        for (var gn = 0; gn < gnCount; gn++) {
                                            var gnt = gc.notes[gn]
                                            if (gnt && gnt.play === false) root.mutedNoteCache[tick + ":" + trk + ":g" + g + ":n" + gn] = true
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Mute chord, notes, and grace notes
                    if (el.play !== undefined) el.play = false
                    if (el.notes) {
                        var nMute = getCollectionLength(el.notes)
                        for (var nm = 0; nm < nMute; nm++) {
                            if (el.notes[nm]) el.notes[nm].play = false
                        }
                    }
                    if (el.graceNotes) {
                        var gMute = getCollectionLength(el.graceNotes)
                        for (var gm = 0; gm < gMute; gm++) {
                            var gcm = el.graceNotes[gm]
                            if (gcm) {
                                if (gcm.play !== undefined) gcm.play = false
                                if (gcm.notes) {
                                    var gnMute = getCollectionLength(gcm.notes)
                                    for (var gnm = 0; gnm < gnMute; gnm++) {
                                        if (gcm.notes[gnm]) gcm.notes[gnm].play = false
                                    }
                                }
                            }
                        }
                    }
                } else {
                    // Restore play = true EXCEPT for notes intentionally muted prior to hiding
                    if (el.play !== undefined) {
                        el.play = !root.mutedNoteCache[tick + ":" + trk + ":el"]
                        delete root.mutedNoteCache[tick + ":" + trk + ":el"]
                    }
                    if (el.notes) {
                        var nCount2 = getCollectionLength(el.notes)
                        for (var n2 = 0; n2 < nCount2; n2++) {
                            var nt2 = el.notes[n2]
                            if (nt2) {
                                var nKey = tick + ":" + trk + ":n" + n2
                                nt2.play = !root.mutedNoteCache[nKey]
                                delete root.mutedNoteCache[nKey]
                            }
                        }
                    }
                    if (el.graceNotes) {
                        var gCount2 = getCollectionLength(el.graceNotes)
                        for (var g2 = 0; g2 < gCount2; g2++) {
                            var gc2 = el.graceNotes[g2]
                            if (gc2) {
                                var gKey = tick + ":" + trk + ":g" + g2
                                if (gc2.play !== undefined) {
                                    gc2.play = !root.mutedNoteCache[gKey]
                                    delete root.mutedNoteCache[gKey]
                                }
                                if (gc2.notes) {
                                    var gnCount2 = getCollectionLength(gc2.notes)
                                    for (var gn2 = 0; gn2 < gnCount2; gn2++) {
                                        var gnt2 = gc2.notes[gn2]
                                        if (gnt2) {
                                            var gnKey = tick + ":" + trk + ":g" + g2 + ":n" + gn2
                                            gnt2.play = !root.mutedNoteCache[gnKey]
                                            delete root.mutedNoteCache[gnKey]
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
                    seg = seg.next
        }

        // Update plugin-hidden track registry after full segment walk completes
        for (var trkKey in trackPlayMap) {
            if (trackPlayMap[trkKey] === undefined) continue
            if (!trackPlayMap[trkKey]) {
                root.hiddenTracks[trkKey] = true
            } else {
                delete root.hiddenTracks[trkKey]
            }
        }
    }

    function syncPartAndStaves(partObj, staffIndices, partShouldShow, staffVisibleMap) {

        if (!curScore || !partObj) return
        curScore.startCmd()
        try { partObj.show = !!partShouldShow } catch (e1) { logInspectorError("syncPartAndStaves.part", e1) } finally { curScore.endCmd() }

        curScore.startCmd()
        try {
            var totalStaves = getCollectionLength(curScore.staves)
            for (var i = 0; i < staffIndices.length; i++) {
                var sIdx = staffIndices[i]
                if (sIdx >= 0 && sIdx < totalStaves) {
                    var st = curScore.staves[sIdx]
                    if (st) {
                        var targetStVis = partShouldShow ? !!staffVisibleMap[sIdx] : false
                        st.visible = targetStVis
                        st.playbackVoice1 = !!partShouldShow; st.playbackVoice2 = !!partShouldShow
                        st.playbackVoice3 = !!partShouldShow; st.playbackVoice4 = !!partShouldShow
                    }
                }
            }
        } catch (e2) { logInspectorError("syncPartAndStaves.staff", e2) } finally { curScore.endCmd() }

        curScore.startCmd()
        try {
            var trkMap = {}, sTrk = Number(partObj.startTrack), eTrk = Number(partObj.endTrack)
            if (!isNaN(sTrk) && !isNaN(eTrk)) { for (var t = sTrk; t < eTrk; t++) trkMap[t] = !!partShouldShow }
            applyTrackMapPlayState(trkMap)
        } catch (e3) { logInspectorError("syncPartAndStaves.play", e3) } finally { curScore.endCmd() }
    }

    function captureLiveHierarchy() {
        var result = []
        if (!curScore) return result
        try {
            var parts = curScore.parts, allStaves = curScore.staves
            var partCount = getCollectionLength(parts), totalStaves = getCollectionLength(allStaves)
            for (var pIdx = 0; pIdx < partCount; pIdx++) {
                var p = parts[pIdx]; if (!p) continue
                var pName = (p.partName !== undefined && p.partName !== null) ? String(p.partName) : ("Part " + (pIdx + 1))
                var pLong = getCleanLongName(p, pName), pShow = !!p.show
                var slice = getPartStaffSlice(p, pIdx, totalStaves)
                var startS = slice.startS, endS = slice.endS, partSpan = Math.max(1, endS - startS)
                var instList = [], pInsts = p.instruments, instCount = getCollectionLength(pInsts), runningStaffIdx = startS
                if (instCount > 0) {
                    for (var iIdx = 0; iIdx < instCount; iIdx++) {
                        var inst = pInsts[iIdx]
                        var iName = (inst && inst.name) ? String(inst.name) : pName
                        var iLong = getCleanLongName(inst, iName)
                        var iStaffCount = getCollectionLength(inst ? inst.staves : null)
                        if (iStaffCount <= 0 || iStaffCount > partSpan) iStaffCount = (iIdx === 0) ? partSpan : 0
                        var stavesData = []
                        for (var sLocal = 0; sLocal < iStaffCount; sLocal++) {
                            var globalIdx = runningStaffIdx
                            var stObj = (globalIdx < totalStaves) ? allStaves[globalIdx] : null
                            stavesData.push({ globalStaffIndex: globalIdx, localStaffIndex: sLocal, clefLabel: detectClefLabelForStaff(globalIdx, iName, sLocal, iStaffCount), isVisible: pShow ? (stObj ? !!stObj.visible : true) : false })
                            runningStaffIdx++
                        }
                        instList.push({ instrumentIndex: iIdx, name: iName, longName: iLong, staves: stavesData })
                    }
                } else {
                    var fallbackStaves = []
                    for (var gIdx = startS; gIdx < endS && gIdx < totalStaves; gIdx++) {
                        var fSt = allStaves[gIdx], fLocal = gIdx - startS
                        fallbackStaves.push({ globalStaffIndex: gIdx, localStaffIndex: fLocal, clefLabel: detectClefLabelForStaff(gIdx, pName, fLocal, partSpan), isVisible: pShow ? (fSt ? !!fSt.visible : true) : false })
                    }
                    instList.push({ instrumentIndex: 0, name: pName, longName: pLong, staves: fallbackStaves })
                }
                result.push({ partIndex: pIdx, partName: pName, longName: pLong, isVisible: pShow, startStaff: startS, endStaff: endS, instruments: instList })
            }
        } catch (e) { logInspectorError("captureLiveHierarchy", e) }
        return result
    }

    function computeScoreVisibilitySignature() {
        if (!curScore) return "no_score"
        try {
            var parts = curScore.parts, staves = curScore.staves
            var pLen = getCollectionLength(parts), sLen = getCollectionLength(staves)
            var sig = getScoreBaseName() + "|P:" + pLen + "|S:" + sLen + "|"
            for (var i = 0; i < pLen; i++) { var p = parts[i]; if (p) sig += i + ":" + (p.partName || "") + "=" + (p.show ? "1" : "0") + ";" }
            for (var s = 0; s < sLen; s++) { var st = staves[s]; if (st) sig += "s" + s + "=" + (st.visible ? "1" : "0") + ";" }
            return sig
        } catch (e) { logInspectorError("computeScoreVisibilitySignature", e); return "err" }
    }

    function getScoreIdentityKey() {
        if (!curScore) return "no_score"
        try {
            // Prefer MuseScore 4's persistent C++ Engine ID (eid) on Score, firstMeasure, or firstSegment
            if (curScore.eid !== undefined && curScore.eid !== null && String(curScore.eid).length > 0) {
                return "eid:" + String(curScore.eid)
            }
            if (curScore.firstMeasure && curScore.firstMeasure.eid !== undefined && String(curScore.firstMeasure.eid).length > 0) {
                return "meid:" + String(curScore.firstMeasure.eid)
            }
            var firstSeg = curScore.firstSegment ? curScore.firstSegment() : null
            if (firstSeg && firstSeg.eid !== undefined && String(firstSeg.eid).length > 0) {
                return "seid:" + String(firstSeg.eid)
            }

            // Fallback metadata + part track-range fingerprint
            var parts = curScore.parts
            var staves = curScore.staves
            var pLen = getCollectionLength(parts)
            var sLen = getCollectionLength(staves)
            var mCount = (curScore.nmeasures !== undefined) ? Number(curScore.nmeasures) : 0
            var partSpecs = []
            for (var i = 0; i < pLen; i++) {
                var p = parts[i]
                if (p) partSpecs.push(String(p.partName || "") + ":" + String(p.startTrack || 0) + "-" + String(p.endTrack || 0))
            }
            return getScoreBaseName() + "|" + String(curScore.title || "") +
                   "|M:" + mCount + "|P:" + pLen + "|S:" + sLen + "|" + partSpecs.join(",")
        } catch (e) {
            logInspectorError("getScoreIdentityKey", e)
            return getScoreBaseName()
        }
    }



    function autoSyncIfScoreChanged() {
        if (root.isBusy || !curScore) return
        var curIdentity = getScoreIdentityKey()
        if (curIdentity !== root.lastScoreIdentity) {
            root.mutedNoteCache = ({})
            root.hiddenTracks = ({})
            root.lastScoreIdentity = curIdentity
            loadPresetsFromDisk()
            refreshLiveStatus()
            appendToInspector("[Auto-Sync] Active score changed ('" + getScoreBaseName() + "') — cleared mute cache & reloaded presets.")
            return
        }
        var sig = computeScoreVisibilitySignature()
        if (sig !== root.lastScoreSignature) {
            refreshLiveStatus()
        }
    }


    function refreshLiveStatus() {
        liveListModel.clear()
        if (!curScore) { scoreHeaderLabel.text = "No active score open"; root.lastScoreSignature = "no_score"; return }
        try {
            var hierarchy = captureLiveHierarchy()
            scoreHeaderLabel.text = "Score: " + getScoreBaseName() + " (" + hierarchy.length + " parts, " + getCollectionLength(curScore.staves) + " staves)"
            for (var i = 0; i < hierarchy.length; i++) {
                var pData = hierarchy[i]
                var pDisplay = pData.partName + ((pData.longName && pData.longName !== pData.partName) ? (" [" + pData.longName + "]") : "")
                liveListModel.append({ rowType: "part", partIndex: pData.partIndex, globalStaffIndex: -1, parentPartVisible: pData.isVisible, isVisible: pData.isVisible, labelText: "Part #" + (pData.partIndex + 1) + ": " + pDisplay, stateTagText: formatPartStateTag(pData.isVisible) })
                for (var j = 0; j < pData.instruments.length; j++) {
                    var inst = pData.instruments[j]
                    for (var k = 0; k < inst.staves.length; k++) {
                        var st = inst.staves[k]
                        var stVisEff = pData.isVisible ? st.isVisible : false
                        liveListModel.append({ rowType: "staff", partIndex: pData.partIndex, globalStaffIndex: st.globalStaffIndex, parentPartVisible: pData.isVisible, isVisible: stVisEff, labelText: "Staff #" + (st.globalStaffIndex + 1) + ": " + inst.longName + " (" + st.clefLabel + ")", stateTagText: formatStaffStateTag(pData.isVisible, stVisEff) })
                    }
                }
            }
            root.lastScoreSignature = computeScoreVisibilitySignature()
        } catch (e) { logInspectorError("refreshLiveStatus", e) }
    }

    function toggleBadgeItem(rowType, partIdx, globalStaffIdx, currentVis) {
        if (!curScore || root.isBusy) return
        root.isBusy = true
        try {
            var parts = curScore.parts, partCount = getCollectionLength(parts), totalStaves = getCollectionLength(curScore.staves)
            if (partIdx < 0 || partIdx >= partCount) return
            var p = parts[partIdx]; if (!p) return
            var newState = !currentVis, slice = getPartStaffSlice(p, partIdx, totalStaves)
            var staffIndices = [], staffVisMap = {}
            for (var s = slice.startS; s < slice.endS; s++) {
                staffIndices.push(s)
                var st = curScore.staves[s]
                staffVisMap[s] = (rowType === "part") ? newState : ((s === globalStaffIdx) ? newState : (st ? !!st.visible : true))
            }
            var partShouldShow = (rowType === "part") ? newState : !!p.show
            if (rowType === "staff" && newState === true && !partShouldShow) partShouldShow = true
            syncPartAndStaves(p, staffIndices, partShouldShow, staffVisMap)
            refreshLiveStatus()
            var tagSummary = (rowType === "part") ? formatPartStateTag(partShouldShow) : formatStaffStateTag(partShouldShow, newState)
            statusLabel.text = "Toggled " + rowType + " -> " + (newState ? "Visible " : "Hidden ") + tagSummary
        } catch (e) { logInspectorError("toggleBadgeItem", e) } finally { root.isBusy = false }
    }

    Timer {
        id: batchActionTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.pendingBatchAction) {
                var act = root.pendingBatchAction; root.pendingBatchAction = null
                executeAllVisibilityBatch(act.partState, act.staffState, act.labelMsg, act.startMs)
            }
        }
    }

    function applyAllVisibility(partState, staffState, labelMsg) {
        if (!curScore || root.isBusy) return
        root.isBusy = true
        var shortTitle = labelMsg.split(":")[0]
        statusLabel.text = "Beginning " + shortTitle + "..."
        appendToInspector("[Progress] Beginning " + shortTitle + "...")
        root.pendingBatchAction = { partState: !!partState, staffState: !!staffState, labelMsg: labelMsg, startMs: Date.now() }
        batchActionTimer.start()
    }

    function executeAllVisibilityBatch(partState, staffState, labelMsg, startMs) {
        var shortTitle = labelMsg.split(":")[0]
        try {
            var parts = curScore.parts, partCount = getCollectionLength(parts), totalStaves = getCollectionLength(curScore.staves)
            statusLabel.text = "Running " + shortTitle + " across " + partCount + " parts & " + totalStaves + " staves..."
            appendToInspector("[Progress] Running " + shortTitle + " (" + partCount + " parts, " + totalStaves + " staves)...")

            curScore.startCmd()
            try { for (var pIdx = 0; pIdx < partCount; pIdx++) { if (parts[pIdx]) parts[pIdx].show = partState } }
            catch (e1) { logInspectorError("executeAllVisibilityBatch.parts", e1) } finally { curScore.endCmd() }

            curScore.startCmd()
            try {
                for (var sIdx = 0; sIdx < totalStaves; sIdx++) {
                    var st = curScore.staves[sIdx]
                    if (st) {
                        var tVis = partState ? staffState : false
                        st.visible = tVis;
                        st.playbackVoice1 = partState; st.playbackVoice2 = partState; st.playbackVoice3 = partState; st.playbackVoice4 = partState
                    }
                }
            } catch (e2) { logInspectorError("executeAllVisibilityBatch.staves", e2) } finally { curScore.endCmd() }

            curScore.startCmd()
            try {
                var trkMap = {}, totalTracks = totalStaves * 4
                for (var t = 0; t < totalTracks; t++) trkMap[t] = partState
                applyTrackMapPlayState(trkMap)
            } catch (e3) { logInspectorError("executeAllVisibilityBatch.play", e3) } finally { curScore.endCmd() }

            refreshLiveStatus()
            var elapsedSec = ((Date.now() - startMs) / 1000).toFixed(2)
            statusLabel.text = labelMsg + " (" + elapsedSec + "s)"
            appendToInspector("[Progress] Finished " + shortTitle + " in " + elapsedSec + "s.")
        } catch (e) { logInspectorError("executeAllVisibilityBatch", e) } finally { root.isBusy = false }
    }

    function rebuildPresetModel() {
        var prevIdx = presetListView.currentIndex
        presetListModel.clear()
        for (var i = 0; i < root.presets.length; i++) {
            var pr = root.presets[i], pCount = pr.parts ? pr.parts.length : 0
            presetListModel.append({ presetName: pr.name || ("Preset " + (i + 1)), partSummary: pCount + " part(s)", savedAt: pr.updatedAt || "" })
        }
        presetListView.currentIndex = root.presets.length > 0 ? Math.max(0, Math.min(prevIdx >= 0 ? prevIdx : 0, root.presets.length - 1)) : -1
    }

        function loadPresetsFromDisk() {
        root.presets = []
        var fileNameOnly = getScoreBaseName() + "_visibility.json"
        try {
            presetFileIO.source = getScoreFilePath()
            var raw = presetFileIO.read()
            if (raw && String(raw).trim().length > 0) {
                var parsed = JSON.parse(raw)
                if (parsed && Array.isArray(parsed.presets)) root.presets = parsed.presets
            }
            rebuildPresetModel()
            if (root.presets.length === 0) {
                statusLabel.text = "No presets saved in " + fileNameOnly + " for this score."
                appendToInspector("[Presets] No presets saved in " + fileNameOnly + " for this score.")
            } else {
                statusLabel.text = "Loaded " + root.presets.length + " preset(s) from " + fileNameOnly
                appendToInspector("[Presets] Loaded " + root.presets.length + " preset(s) from " + fileNameOnly)
            }
        } catch (e) {
            rebuildPresetModel()
            statusLabel.text = "No presets saved in " + fileNameOnly + " for this score."
            appendToInspector("[Presets] No presets saved in " + fileNameOnly + " for this score.")
        }
    }


    // Transactional write: caller assigns root.presets ONLY after this returns true
    function writePresetsToFile(candidateList) {
        var listToSave = (candidateList !== undefined) ? candidateList : root.presets
        try {
            var path = getScoreFilePath()
            var payload = { schemaVersion: 2, scoreName: getScoreBaseName(), updatedAt: timestampNow(), presets: listToSave }
            presetFileIO.source = path
            var ok = presetFileIO.write(JSON.stringify(payload, null, 2))
            if (!ok) {
                statusLabel.text = "Failed writing to " + path + " (verify VisibilityPresets folder exists)"
                logInspectorError("writePresetsToFile", "FileIO.write returned false for " + path)
                return false
            }
            return true
        } catch (e) { logInspectorError("writePresetsToFile", e); return false }
    }

    function saveOrUpdatePreset() {
        if (!curScore) { statusLabel.text = "Open a score before saving a preset."; return }
        var name = String(presetNameInput.text || "").trim()
        if (name.length === 0) { statusLabel.text = "Enter a preset name first."; return }
        try {
            var entry = { name: name, updatedAt: timestampNow(), parts: captureLiveHierarchy() }
            var existingIdx = -1
            for (var i = 0; i < root.presets.length; i++) {
                if (String(root.presets[i].name).toLowerCase() === name.toLowerCase()) { existingIdx = i; break }
            }
            var copy = root.presets.slice(0)
            var actionWord = existingIdx >= 0 ? "Updated" : "Saved"
            if (existingIdx >= 0) copy[existingIdx] = entry; else copy.push(entry)
            if (writePresetsToFile(copy)) {
                root.presets = copy
                rebuildPresetModel()
                presetListView.currentIndex = existingIdx >= 0 ? existingIdx : (root.presets.length - 1)
                refreshLiveStatus()
                statusLabel.text = actionWord + " preset: \"" + name + "\""
                appendToInspector("[Preset " + actionWord + "] '" + name + "' -> " + getScoreFilePath())
            }
        } catch (e) { logInspectorError("saveOrUpdatePreset", e) }
    }

    Timer {
        id: presetLoadTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.pendingPresetLoad) {
                var req = root.pendingPresetLoad; root.pendingPresetLoad = null
                executeSelectedPresetBatch(req.idx, req.startMs)
            }
        }
    }

    function loadSelectedPreset() {
        var idx = presetListView.currentIndex
        if (!curScore || idx < 0 || idx >= root.presets.length || root.isBusy) return
        root.isBusy = true
        var presetName = String(root.presets[idx].name || ("Preset " + (idx + 1)))
        statusLabel.text = "Beginning Load Preset: \"" + presetName + "\"..."
        appendToInspector("[Progress] Beginning Load Preset: '" + presetName + "'...")
        root.pendingPresetLoad = { idx: idx, startMs: Date.now() }
        presetLoadTimer.start()
    }

    function executeSelectedPresetBatch(idx, startMs) {
        try {
            var preset = root.presets[idx], presetName = String(preset.name || ("Preset " + (idx + 1)))
            var savedParts = preset.parts || [], curParts = curScore.parts
            var curPartCount = getCollectionLength(curParts), totalStaves = getCollectionLength(curScore.staves)
            statusLabel.text = "Running Load Preset: \"" + presetName + "\" across " + curPartCount + " parts & " + totalStaves + " staves..."
            appendToInspector("[Progress] Running Load Preset: '" + presetName + "' (" + curPartCount + " parts, " + totalStaves + " staves)...")

            var partTargetShow = {}, staffTargetVis = {}, trackTargetPlay = {}, usedCurIndices = {}
            for (var sIdx = 0; sIdx < savedParts.length; sIdx++) {
                var sp = savedParts[sIdx], matchedIdx = -1
                for (var cIdx = 0; cIdx < curPartCount; cIdx++) {
                    if (usedCurIndices[cIdx]) continue
                    var cp = curParts[cIdx]; if (!cp) continue
                    var cpName = String(cp.partName || ""), cpLong = getCleanLongName(cp, cpName)
                    if ((sp.longName && cpLong === sp.longName) || (sp.partName && cpName === sp.partName)) { matchedIdx = cIdx; break }
                }
                if (matchedIdx < 0 && sp.partIndex !== undefined && sp.partIndex < curPartCount && !usedCurIndices[sp.partIndex]) matchedIdx = sp.partIndex
                if (matchedIdx >= 0) {
                    usedCurIndices[matchedIdx] = true
                    var targetPart = curParts[matchedIdx], pShow = !!sp.isVisible
                    partTargetShow[matchedIdx] = pShow
                    var slice = getPartStaffSlice(targetPart, matchedIdx, totalStaves), savedStavesFlat = []
                    if (sp.instruments) {
                        for (var ii = 0; ii < sp.instruments.length; ii++) {
                            var stArr = sp.instruments[ii].staves || []
                            for (var kk = 0; kk < stArr.length; kk++) savedStavesFlat.push(stArr[kk])
                        }
                    }
                    for (var g = slice.startS; g < slice.endS; g++) {
                        var localOffset = g - slice.startS
                        var stVis = (localOffset < savedStavesFlat.length) ? !!savedStavesFlat[localOffset].isVisible : pShow
                        staffTargetVis[g] = { partShow: pShow, staffVis: pShow ? stVis : false }
                    }
                    var sTrk = Number(targetPart.startTrack), eTrk = Number(targetPart.endTrack)
                    if (!isNaN(sTrk) && !isNaN(eTrk)) { for (var trk = sTrk; trk < eTrk; trk++) trackTargetPlay[trk] = pShow }
                }
            }

            curScore.startCmd()
            try { for (var pKey in partTargetShow) { if (curParts[Number(pKey)]) curParts[Number(pKey)].show = partTargetShow[pKey] } }
            catch (e1) { logInspectorError("executeSelectedPresetBatch.parts", e1) } finally { curScore.endCmd() }

            curScore.startCmd()
            try {
                for (var sKey in staffTargetVis) {
                    var stObj = curScore.staves[Number(sKey)], stCfg = staffTargetVis[sKey]
                    if (stObj && stCfg) {
                        stObj.visible = stCfg.staffVis;
                        stObj.playbackVoice1 = stCfg.partShow; stObj.playbackVoice2 = stCfg.partShow
                        stObj.playbackVoice3 = stCfg.partShow; stObj.playbackVoice4 = stCfg.partShow
                    }
                }
            } catch (e2) { logInspectorError("executeSelectedPresetBatch.staves", e2) } finally { curScore.endCmd() }

            curScore.startCmd()
            try { applyTrackMapPlayState(trackTargetPlay) }
            catch (e3) { logInspectorError("executeSelectedPresetBatch.play", e3) } finally { curScore.endCmd() }

            presetNameInput.text = preset.name
            refreshLiveStatus()
            var elapsedSec = ((Date.now() - startMs) / 1000).toFixed(2)
            statusLabel.text = "Applied preset: \"" + preset.name + "\" (" + elapsedSec + "s)"
            appendToInspector("[Progress] Finished Load Preset: '" + preset.name + "' in " + elapsedSec + "s.")
        } catch (e) { logInspectorError("executeSelectedPresetBatch", e) } finally { root.isBusy = false }
    }

    function deleteSelectedPreset() {
        var idx = presetListView.currentIndex
        if (idx < 0 || idx >= root.presets.length) return
        try {
            var removedName = root.presets[idx].name, copy = root.presets.slice(0)
            copy.splice(idx, 1)
            if (writePresetsToFile(copy)) {
                root.presets = copy; rebuildPresetModel()
                statusLabel.text = "Deleted preset: \"" + removedName + "\""
                appendToInspector("[Preset Deleted] '" + removedName + "'")
            }
        } catch (e) { logInspectorError("deleteSelectedPreset", e) }
    }

    function movePreset(delta) {
        var idx = presetListView.currentIndex, target = idx + delta
        if (idx < 0 || target < 0 || target >= root.presets.length) return
        try {
            var copy = root.presets.slice(0), tmp = copy[idx]
            copy[idx] = copy[target]; copy[target] = tmp
            if (writePresetsToFile(copy)) {
                root.presets = copy; rebuildPresetModel(); presetListView.currentIndex = target
                statusLabel.text = "Reordered preset \"" + tmp.name + "\""
            }
        } catch (e) { logInspectorError("movePreset", e) }
    }

    function importPresetsFromFile() {
        var rawName = String(importNameInput.text || "").trim()
        if (rawName.length === 0) { statusLabel.text = "Enter the source score name to import from."; return }
        try {
            var dir = String(folderInput.text || getDefaultPresetsFolder()).trim().replace(/\\/g, "/").replace(/\/+$/, "")
            var clean = sanitizeFilename(rawName)
            if (clean.slice(-16) !== "_visibility.json") clean += "_visibility.json"
            var srcPath = dir + "/" + clean
            presetFileIO.source = srcPath
            var content = presetFileIO.read()
            if (!content || String(content).trim().length === 0) { statusLabel.text = "No presets found at: " + srcPath; return }
            var parsed = JSON.parse(content)
            var incoming = (parsed && Array.isArray(parsed.presets)) ? parsed.presets : []
            var existingMap = {}
            for (var i = 0; i < root.presets.length; i++) existingMap[String(root.presets[i].name).toLowerCase()] = true
            var copy = root.presets.slice(0), added = 0
            for (var j = 0; j < incoming.length; j++) {
                var item = incoming[j], baseNm = String(item.name || "Imported").trim(), candidate = baseNm, suffix = 2
                while (existingMap[candidate.toLowerCase()]) { candidate = baseNm + " (" + suffix + ")"; suffix++ }
                existingMap[candidate.toLowerCase()] = true
                copy.push({ name: candidate, updatedAt: item.updatedAt || timestampNow(), parts: item.parts || [] })
                added++
            }
            if (writePresetsToFile(copy)) {
                root.presets = copy; rebuildPresetModel(); root.importBarOpen = false
                statusLabel.text = "Imported " + added + " preset(s) from " + clean
                appendToInspector("[Preset Import] Imported " + added + " preset(s) from " + srcPath)
            }
        } catch (e) { logInspectorError("importPresetsFromFile", e) }
    }

    function dumpObjectProps(title, obj, indentLevel) {
        var pad = ""
        for (var p = 0; p < (indentLevel || 0); p++) pad += "  "
        var lines = ["", pad + "=== " + title + " ==="]
        if (!obj) { lines.push(pad + "  (null)"); return lines.join("\n") }
        try {
            for (var k in obj) {
                if (typeof obj[k] === "function") continue
                var valStr = ""
                try { valStr = String(obj[k]) } catch (eVal) { valStr = "<error reading>" }
                lines.push(pad + "  " + k + " = " + valStr)
            }
        } catch (e) { logInspectorError("dumpObjectProps(" + title + ")", e) }
        return lines.join("\n")
    }

    function inspectSelected() {
        root.inspectorExpanded = true
        if (!curScore) { appendToInspector("Inspect Selected: No active score."); return }
        try {
            var sel = curScore.selection, elems = sel ? sel.elements : null, count = getCollectionLength(elems), el = null
            for (var ei = 0; ei < count; ei++) { if (elems[ei]) { el = elems[ei]; break } }

            if (!el) {
                var lines = ["=== Score Overview (" + String(curScore.scoreName || "Untitled") + ") ==="]
                var parts = curScore.parts, pCount = getCollectionLength(parts)
                var staves = curScore.staves, sCount = getCollectionLength(staves)
                var segCount = 0, totalScoreItems = 0, totalTracks = sCount * 4, segWalk = curScore.firstSegment()
                while (segWalk) {
                    segCount++
                    for (var t = 0; t < totalTracks; t++) { if (segWalk.elementAt(t)) totalScoreItems++ }
                    if (segWalk.annotations) totalScoreItems += getCollectionLength(segWalk.annotations)
                    segWalk = segWalk.next
                }
                var activePresets = root.presets || [], presetJsonStr = ""
                try { presetJsonStr = JSON.stringify({ schemaVersion: 2, scoreName: getScoreBaseName(), updatedAt: timestampNow(), presets: activePresets }, null, 2) } catch (jsonErr) {}
                lines.push("  Total Parts: " + pCount + " | Total Staves: " + sCount + " | Total Segments: " + segCount + " | Total Items: " + totalScoreItems)
                lines.push("  Presets Loaded: " + activePresets.length + " | Preset JSON Size: " + (presetJsonStr.length / 1024).toFixed(2) + " KB (" + presetJsonStr.length + " bytes)")
                lines.push("\n  --- All Parts ---")
                for (var pIdx = 0; pIdx < pCount; pIdx++) { var p = parts[pIdx]; if (p) lines.push("    Part[" + pIdx + "]: partName=\"" + p.partName + "\" | longName=\"" + p.longName + "\" | show=" + p.show + " | tracks=" + p.startTrack + ".." + p.endTrack) }
                lines.push("\n  --- All Staves ---")
                for (var sIdx = 0; sIdx < sCount; sIdx++) { var stItem = staves[sIdx]; if (stItem) lines.push("    Staff[" + sIdx + "]: idx=" + stItem.idx + " | visible=" + stItem.visible + " | show=" + stItem.show + " | pbV1=" + stItem.playbackVoice1) }
                appendToInspector(lines.join("\n"))
                return
            }

            var out = [dumpObjectProps("Selected Element", el, 0)]
            var st = el.staff || ((el.staffIdx !== undefined && curScore.staves) ? curScore.staves[el.staffIdx] : null)
            out.push(dumpObjectProps("Parent Staff", st, 1))

            if (st && st.idx !== undefined) {
                var targetStaffIdx = Number(st.idx), sTrackStart = targetStaffIdx * 4, sTrackEnd = sTrackStart + 4
                var staffItems = [], seg = curScore.firstSegment()
                while (seg) {
                    var tickVal = seg.tick
                    for (var trk = sTrackStart; trk < sTrackEnd; trk++) {
                        var segEl = seg.elementAt(trk)
                        if (segEl) {
                            var extra = ""
                            if (segEl.notes) {
                                var nLen = getCollectionLength(segEl.notes), pFlags = []
                                for (var ni = 0; ni < nLen; ni++) { if (segEl.notes[ni]) pFlags.push("n" + ni + ":play=" + segEl.notes[ni].play) }
                                extra = " [" + pFlags.join(", ") + "]"
                            }
                            if (segEl.articulations) {
                                var aLen = getCollectionLength(segEl.articulations)
                                for (var ai = 0; ai < aLen; ai++) { var art = segEl.articulations[ai]; if (art) extra += " {art:" + art.name + " play=" + art.play + "}" }
                            }
                            staffItems.push("      tick=" + tickVal + " trk=" + trk + " | " + segEl.name + " (vis=" + segEl.visible + ", play=" + segEl.play + ")" + extra)
                        }
                    }
                    if (seg.annotations) {
                        var annLen = getCollectionLength(seg.annotations)
                        for (var ani = 0; ani < annLen; ani++) {
                            var ann = seg.annotations[ani]
                            if (ann && Number(ann.staffIdx) === targetStaffIdx) {
                                var annTxt = (ann.text !== undefined) ? " text=\"" + ann.text + "\"" : ""
                                staffItems.push("      tick=" + tickVal + " [Annotation] | " + ann.name + annTxt + " (vis=" + ann.visible + ", play=" + ann.play + ")")
                            }
                        }
                    }
                    seg = seg.next
                }
                var totalFound = staffItems.length, displayItems = totalFound > 200 ? staffItems.slice(0, 200) : staffItems
                if (totalFound > 200) displayItems.push("      ... truncated (showing first 200 of " + totalFound + " items) ...")
                out.push("\n    === Staff[" + targetStaffIdx + "] Items (" + totalFound + " total) ===")
                out.push(displayItems.join("\n"))
            }

            var pt = st ? st.part : null
            if (!pt && el.staffIdx !== undefined && curScore.parts) {
                var pLen = getCollectionLength(curScore.parts), totS = getCollectionLength(curScore.staves)
                for (var pi = 0; pi < pLen; pi++) {
                    var cand = curScore.parts[pi], sl = getPartStaffSlice(cand, pi, totS)
                    if (el.staffIdx >= sl.startS && el.staffIdx < sl.endS) { pt = cand; break }
                }
            }
            out.push(dumpObjectProps("Parent Part", pt, 1))
            if (pt && pt.instruments) {
                var iLen = getCollectionLength(pt.instruments)
                for (var ii = 0; ii < iLen; ii++) {
                    var inst = pt.instruments[ii]
                    out.push(dumpObjectProps("Instrument[" + ii + "]", inst, 2))
                    if (inst && inst.channels) {
                        var cLen = getCollectionLength(inst.channels)
                        for (var cc = 0; cc < cLen; cc++) out.push(dumpObjectProps("Channel[" + cc + "]", inst.channels[cc], 3))
                    }
                }
            }
            appendToInspector(out.join("\n"))
        } catch (e) { logInspectorError("inspectSelected", e) }
    }

    Connections {
        target: Window.window
        ignoreUnknownSignals: true
        function onActiveChanged() { if (Window.window && Window.window.active) autoSyncIfScoreChanged() }
    }

    Timer { id: autoSyncTimer; interval: 1500; running: true; repeat: true; onTriggered: autoSyncIfScoreChanged() }

    function initPlugin() {
        if (root.hasInitialized) return
        root.hasInitialized = true
        folderInput.text = getDefaultPresetsFolder()
        root.mutedNoteCache = ({})
        root.hiddenTracks = ({})
        root.lastScoreIdentity = getScoreIdentityKey()
        appendToInspector("[Startup] Visibility Manager v" + root.version + " initialized")
        appendToInspector("[Startup] Qt.resolvedUrl(\".\") = " + String(Qt.resolvedUrl(".")))
        appendToInspector("[Startup] Active folderInput.text = " + folderInput.text)
        loadPresetsFromDisk()
        refreshLiveStatus()
    }

    Component.onCompleted: initPlugin()
    onRun: initPlugin()



    Rectangle {
        id: mainSurface
        width: 1080
        height: 1080
        color: "#0F172A"

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 8; color: "#1E293B"; border.color: "#334155"; border.width: 1
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                    Text {
                        text: "Visibility Manager"
                        color: "#F8FAFC"
                        font.family: "Segoe UI"
                        font.pixelSize: 16
                        font.bold: true
                    }

                    Rectangle {
                        width: 74
                        height: 22
                        radius: 4
                        color: "#312E81"
                        border.color: "#6366F1"
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "v" + root.version
                            color: "#C7D2FE"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }

                    Text { id: scoreHeaderLabel; Layout.fillWidth: true; text: "Score: Loading..."; color: "#94A3B8"; font.family: "Segoe UI"; font.pixelSize: 12; elide: Text.ElideRight }
                    Button {
                        id: compactBtn; text: root.compactRows ? "Normal Rows" : "Compact Rows"; implicitHeight: 28; onClicked: root.compactRows = !root.compactRows
                        DarkToolTip { visible: compactBtn.hovered; text: "Toggle compact row height for large 30+ staff orchestral scores." }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 42; radius: 6; color: "#1E293B"; border.color: "#334155"; border.width: 1
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                    Text { text: "Presets Folder:"; color: "#CBD5E1"; font.pixelSize: 12; font.bold: true }
                    TextField {
                        id: folderInput; Layout.fillWidth: true; implicitHeight: 28; color: "#F8FAFC"; font.family: "Consolas"; font.pixelSize: 11; selectByMouse: true
                        background: Rectangle { color: "#0F172A"; border.color: "#475569"; border.width: 1; radius: 4 }
                    }
                    Button {
                        id: reloadFolderBtn; text: "Reload List"; implicitHeight: 28; onClicked: loadPresetsFromDisk()
                        DarkToolTip { visible: reloadFolderBtn.hovered; text: "Reload saved visibility presets from the JSON file in this folder." }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                Rectangle {
                    Layout.preferredWidth: 370; Layout.fillHeight: true; radius: 8; color: "#1E293B"; border.color: "#334155"; border.width: 1
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Saved Score Presets"; color: "#F8FAFC"; font.pixelSize: 14; font.bold: true }
                            Button {
                                id: importToggleBtn; text: root.importBarOpen ? "Close Import" : "Import..."; implicitHeight: 26; onClicked: root.importBarOpen = !root.importBarOpen
                                DarkToolTip { visible: importToggleBtn.hovered; text: "Import saved presets from another score's JSON file in VisibilityPresets." }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 68; visible: root.importBarOpen; radius: 6; color: "#0F172A"; border.color: "#475569"; border.width: 1
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 8; spacing: 4
                                Text { text: "Source score name (e.g., MyScore_v1):"; color: "#94A3B8"; font.pixelSize: 11 }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    TextField {
                                        id: importNameInput; Layout.fillWidth: true; implicitHeight: 26; placeholderText: "Source_Score_Name"; color: "#F8FAFC"; font.pixelSize: 11; selectByMouse: true
                                        background: Rectangle { color: "#1E293B"; border.color: "#475569"; radius: 4 }
                                    }
                                    Button { text: "Import"; implicitHeight: 26; onClicked: importPresetsFromFile() }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            TextField {
                                id: presetNameInput; Layout.fillWidth: true; implicitHeight: 30; placeholderText: "Preset name (e.g., Strings Only)"; color: "#F8FAFC"; font.pixelSize: 12; selectByMouse: true
                                background: Rectangle { color: "#0F172A"; border.color: "#475569"; border.width: 1; radius: 4 }
                            }
                            Button {
                                id: savePresetBtn; text: "Save / Update"; implicitHeight: 30; onClicked: saveOrUpdatePreset()
                                DarkToolTip { visible: savePresetBtn.hovered; text: "Save the current Part & Staff visibility states under this preset name." }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: "#0F172A"; border.color: "#334155"; border.width: 1
                            ListView {
                                id: presetListView; anchors.fill: parent; anchors.margins: 6; clip: true; spacing: 5; model: presetListModel
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                delegate: Rectangle {
                                    width: presetListView.width - 10; height: 44; radius: 5
                                    color: ListView.isCurrentItem ? "#312E81" : "#1E293B"; border.width: 1; border.color: ListView.isCurrentItem ? "#6366F1" : "#334155"
                                    ColumnLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; anchors.topMargin: 4; anchors.bottomMargin: 4; spacing: 1
                                        Text { Layout.fillWidth: true; text: model.presetName; color: "#F8FAFC"; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight }
                                        Text { Layout.fillWidth: true; text: model.partSummary + (model.savedAt ? ("  •  " + model.savedAt) : ""); color: "#94A3B8"; font.pixelSize: 10; elide: Text.ElideRight }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: { presetListView.currentIndex = index; presetNameInput.text = model.presetName }
                                        onDoubleClicked: { presetListView.currentIndex = index; loadSelectedPreset() }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Button {
                                id: loadPresetBtn; Layout.fillWidth: true; text: "Load Selected"; implicitHeight: 30; onClicked: loadSelectedPreset()
                                DarkToolTip { visible: loadPresetBtn.hovered; text: "Apply the selected visibility preset to the open score." }
                            }
                            Button { text: "Up"; implicitWidth: 44; implicitHeight: 30; onClicked: movePreset(-1) }
                            Button { text: "Dn"; implicitWidth: 44; implicitHeight: 30; onClicked: movePreset(1) }
                            Button { text: "Delete"; implicitWidth: 64; implicitHeight: 30; onClicked: deleteSelectedPreset() }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 8; color: "#1E293B"; border.color: "#334155"; border.width: 1
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 8
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Text { Layout.fillWidth: true; text: "Live Score Visibility"; color: "#F8FAFC"; font.pixelSize: 14; font.bold: true }
                            Button {
                                id: showAllBtn; text: "Show All"; implicitHeight: 28
                                onClicked: applyAllVisibility(true, true, "Show All: All parts & staves visible and audible (P=v, S=v, play)")
                                DarkToolTip { visible: showAllBtn.hovered; text: "Make every Part and Staff visible and audible: (P=v, play) / (S=v, play)." }
                            }
                            Button {
                                id: hideAllBtn; text: "Hide All"; implicitHeight: 28
                                onClicked: applyAllVisibility(false, false, "Hide All: All parts & staves hidden and muted (P=h, S=h, no play)")
                                DarkToolTip { visible: hideAllBtn.hovered; text: "Hide every Part and Staff and mute playback: (P=h, no play) / (S=h, no play)." }
                            }
                            Button {
                                id: playbackOnlyBtn; text: "Playback Only"; implicitHeight: 28
                                onClicked: applyAllVisibility(true, false, "Playback Only: Parts active, all staves hidden visually (P=v, S=h, play)")
                                DarkToolTip { visible: playbackOnlyBtn.hovered; text: "Keep all Parts active for audio while hiding all Staves visually: (P=v, play) / (S=h, play)." }
                            }
                            Button {
                                id: refreshLiveBtn; text: "Refresh Live"; implicitHeight: 28; onClicked: refreshLiveStatus()
                                DarkToolTip { visible: refreshLiveBtn.hovered; text: "Manually re-scan score parts, staves, and visibility flags." }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: "#0F172A"; border.color: "#334155"; border.width: 1
                            ListView {
                                id: liveHierarchyListView; anchors.fill: parent; anchors.margins: 6; clip: true; spacing: root.compactRows ? 3 : 5; model: liveListModel
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                delegate: Rectangle {
                                    width: liveHierarchyListView.width - 10
                                    height: model.rowType === "part" ? (root.compactRows ? 32 : 38) : (root.compactRows ? 26 : 32)
                                    radius: model.rowType === "part" ? 6 : 4
                                    color: model.rowType === "part" ? "#1E293B" : "#151E2E"
                                    border.width: 1; border.color: model.rowType === "part" ? "#334155" : "#1E293B"

                                    Rectangle {
                                        width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                        anchors.leftMargin: model.rowType === "part" ? 0 : 14
                                        color: model.isVisible ? "#10B981" : (model.parentPartVisible ? "#F59E0B" : "#64748B")
                                    }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: model.rowType === "part" ? 12 : 24; anchors.rightMargin: model.rowType === "part" ? 10 : 28; spacing: 8
                                        Text { visible: model.rowType !== "part"; text: "└─"; color: "#64748B"; font.family: "Consolas"; font.pixelSize: root.compactRows ? 11 : 12 }
                                        Text {
                                            Layout.fillWidth: true; text: model.labelText; color: model.rowType === "part" ? "#F8FAFC" : "#CBD5E1"
                                            font.pixelSize: model.rowType === "part" ? (root.compactRows ? 12 : 13) : (root.compactRows ? 11 : 12); font.bold: model.rowType === "part"; elide: Text.ElideRight
                                        }
                                        Text {
                                            text: model.stateTagText; color: model.isVisible ? "#6EE7B7" : (model.parentPartVisible ? "#FCD34D" : "#94A3B8")
                                            font.family: "Consolas"; font.pixelSize: root.compactRows ? 10 : 11
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: model.rowType === "part" ? 104 : 84
                                            Layout.preferredHeight: model.rowType === "part" ? (root.compactRows ? 22 : 26) : (root.compactRows ? 19 : 22)
                                            radius: 4; color: model.isVisible ? (model.rowType === "part" ? "#065F46" : "#047857") : "#7F1D1D"
                                            border.width: 1; border.color: model.isVisible ? "#10B981" : "#EF4444"
                                            Text { anchors.centerIn: parent; text: model.isVisible ? "Visible" : "Hidden"; color: "#FFFFFF"; font.pixelSize: model.rowType === "part" ? 11 : 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleBadgeItem(model.rowType, model.partIndex, model.globalStaffIndex, model.isVisible) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: root.inspectorExpanded ? 190 : 38; radius: 8; color: "#1E293B"; border.color: "#334155"; border.width: 1
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 8; spacing: 6
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { Layout.fillWidth: true; text: "Live Object Inspector & Beta Diagnostic Log"; color: "#E2E8F0"; font.pixelSize: 12; font.bold: true }
                        Button { text: root.inspectorExpanded ? "Collapse" : "Expand"; implicitHeight: 24; onClicked: root.inspectorExpanded = !root.inspectorExpanded }
                        Button {
                            id: inspectSelBtn; text: "Inspect Selected"; implicitHeight: 24; onClicked: inspectSelected()
                            DarkToolTip { visible: inspectSelBtn.hovered; text: "Inspect selected element hierarchy or full Score Overview when nothing is selected." }
                        }
                        Button { text: "Copy All"; implicitHeight: 24; onClicked: { inspectorTextArea.selectAll(); inspectorTextArea.copy(); inspectorTextArea.deselect(); statusLabel.text = "Copied Inspector log to clipboard." } }
                        Button { text: "Clear"; implicitHeight: 24; onClicked: inspectorTextArea.text = "" }
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; visible: root.inspectorExpanded; radius: 4; color: "#0B1120"; border.color: "#334155"; border.width: 1
                        Flickable {
                            id: inspectorFlick; anchors.fill: parent; anchors.margins: 4; contentWidth: width; contentHeight: inspectorTextArea.implicitHeight; clip: true
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            TextArea { id: inspectorTextArea; width: inspectorFlick.width; color: "#CBD5E1"; font.family: "Consolas"; font.pixelSize: 11; wrapMode: TextEdit.Wrap; selectByMouse: true; background: null }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 5; color: "#1E293B"; border.color: "#334155"; border.width: 1
                Text { id: statusLabel; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 10; anchors.rightMargin: 10; text: "Ready."; color: "#94A3B8"; font.pixelSize: 11; elide: Text.ElideRight }
            }
        }
    }
}
