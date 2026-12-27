.pragma library

function getCollectionLength(col) {
    if (!col) return 0
    if (col.length !== undefined) return Number(col.length)
    if (col.count !== undefined) return Number(col.count)
    return 0
}

function sanitizeFilename(rawName) {
    var s = String(rawName || "Untitled_Score").trim().replace(/[\\\/:\*\?"<>\|]/g, "_").replace(/\s+/g, "_")
    if (/^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$/i.test(s)) s = s + "_"
    return s.length === 0 ? "Untitled_Score" : s
}

function getScoreBaseName(scoreObj) {
    if (!scoreObj) return "No_Score"
    if (scoreObj.scoreName && String(scoreObj.scoreName).trim().length > 0) return sanitizeFilename(scoreObj.scoreName)
    if (scoreObj.title && String(scoreObj.title).trim().length > 0) return sanitizeFilename(scoreObj.title)
    return "Untitled_Score"
}

function getPartStaffSlice(p, partIdx, totalStaves) {
    if (!p) return { startS: 0, endS: 0 }
    var rawStartTrk = Number(p.startTrack)
    var rawEndTrk = Number(p.endTrack)
    if (!isNaN(rawStartTrk) && !isNaN(rawEndTrk) && rawEndTrk > rawStartTrk) {
        var sFromTrk = Math.floor(rawStartTrk / 4)
        var eFromTrk = Math.min(Math.floor(rawEndTrk / 4), totalStaves)
        if (eFromTrk > sFromTrk) return { startS: sFromTrk, endS: eFromTrk }
    }
    var startS = Math.min(partIdx, Math.max(0, totalStaves - 1))
    return { startS: startS, endS: Math.min(startS + 1, totalStaves) }
}

function formatPartStateTag(partShow) {
    return partShow ? "(P=v, play)" : "(P=h, no play)"
}

// Cache keys must survive voice re-tile: toggling Staff.playbackVoice merges
// notes of disabled voices into other tracks' chords, so "tick:track:index"
// keys land on the WRONG note after a show cycle. MuseScore 4 elements carry a
// stable `eid`, so prefer it; fall back to index keys for mocks/older objects.
function elementCacheKey(tick, trk, el) {
    if (el && el.eid !== undefined && String(el.eid).length > 0) return tick + ":el:" + String(el.eid)
    return tick + ":" + trk + ":el"
}

function noteCacheKey(tick, trk, nt, idx) {
    if (nt && nt.eid !== undefined && String(nt.eid).length > 0) return tick + ":n:" + String(nt.eid)
    return tick + ":" + trk + ":n" + idx
}

function graceNoteCacheKey(tick, trk, gc, gIdx) {
    if (gc && gc.eid !== undefined && String(gc.eid).length > 0) return tick + ":g:" + String(gc.eid)
    return tick + ":" + trk + ":g" + gIdx
}

function graceChildCacheKey(tick, trk, gnt, gIdx, gnIdx) {
    if (gnt && gnt.eid !== undefined && String(gnt.eid).length > 0) return tick + ":gn:" + String(gnt.eid)
    return tick + ":" + trk + ":g" + gIdx + ":n" + gnIdx
}

function formatStaffStateTag(partShow, staffVis) {
    if (!partShow) return "(S=h, no play)"
    return staffVis ? "(S=v, play)" : "(S=h, play)"
}

function buildScoreIdentityKey(scoreObj) {
    if (!scoreObj) return "no_score"
    if (scoreObj.eid !== undefined && scoreObj.eid !== null && String(scoreObj.eid).length > 0) {
        return "eid:" + String(scoreObj.eid)
    }
    if (scoreObj.firstMeasure && scoreObj.firstMeasure.eid !== undefined && String(scoreObj.firstMeasure.eid).length > 0) {
        return "meid:" + String(scoreObj.firstMeasure.eid)
    }
    var firstSeg = (typeof scoreObj.firstSegment === "function") ? scoreObj.firstSegment() : null
    if (firstSeg && firstSeg.eid !== undefined && String(firstSeg.eid).length > 0) {
        return "seid:" + String(firstSeg.eid)
    }
    var parts = scoreObj.parts
    var staves = scoreObj.staves
    var pLen = getCollectionLength(parts)
    var sLen = getCollectionLength(staves)
    var mCount = (scoreObj.nmeasures !== undefined) ? Number(scoreObj.nmeasures) : 0
    var partSpecs = []
    for (var i = 0; i < pLen; i++) {
        var p = parts[i]
        if (p) partSpecs.push(String(p.partName || "") + ":" + String(p.startTrack || 0) + "-" + String(p.endTrack || 0))
    }
    var baseName = getScoreBaseName(scoreObj)
    return baseName + "|" + String(scoreObj.title || "") +
           "|M:" + mCount + "|P:" + pLen + "|S:" + sLen + "|" + partSpecs.join(",")
}

function applyTrackMapPlayState(score, trackPlayMap, mutedNoteCache, hiddenTracks) {
    if (!score) return
    var totalTracks = getCollectionLength(score.staves) * 4
    var seg = score.firstSegment()
    while (seg) {
        var tick = seg.tick
        // Only Measure segments carry staff-track elements; skipping non-measure
        // segments (Tempo, TimeSignature, KeySignature, ...) prevents same-tick
        // cache-key collisions with the measure's elements.
        if (seg.isMeasure !== undefined && seg.isMeasure !== true) { seg = seg.next; continue }
        for (var trk = 0; trk < totalTracks; trk++) {
            if (trackPlayMap[trk] === undefined) continue
            var shouldPlay = !!trackPlayMap[trk]
            var el = seg.elementAt(trk)
            if (!el) continue
            var alreadyHiddenByPlugin = !!hiddenTracks[trk]

            if (!shouldPlay) {
                if (!alreadyHiddenByPlugin) {
                    if (el.play === false) mutedNoteCache[elementCacheKey(tick, trk, el)] = true
                    if (el.notes) {
                        var nCount = getCollectionLength(el.notes)
                        for (var n = 0; n < nCount; n++) {
                            var nt = el.notes[n]
                            if (nt && nt.play === false) mutedNoteCache[noteCacheKey(tick, trk, nt, n)] = true
                        }
                    }
                    if (el.graceNotes) {
                        var gCount = getCollectionLength(el.graceNotes)
                        for (var g = 0; g < gCount; g++) {
                            var gc = el.graceNotes[g]
                            if (gc) {
                                if (gc.play === false) mutedNoteCache[graceNoteCacheKey(tick, trk, gc, g)] = true
                                if (gc.notes) {
                                    var gnCount = getCollectionLength(gc.notes)
                                    for (var gn = 0; gn < gnCount; gn++) {
                                        var gnt = gc.notes[gn]
                                        if (gnt && gnt.play === false) mutedNoteCache[graceChildCacheKey(tick, trk, gnt, g, gn)] = true
                                    }
                                }
                            }
                        }
                    }
                }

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
                if (el.play !== undefined) {
                    var keyEl = elementCacheKey(tick, trk, el)
                    if (alreadyHiddenByPlugin && el.play === true) delete mutedNoteCache[keyEl]
                    el.play = !mutedNoteCache[keyEl]
                    delete mutedNoteCache[keyEl]
                }
                if (el.notes) {
                    var nCount2 = getCollectionLength(el.notes)
                    for (var n2 = 0; n2 < nCount2; n2++) {
                        var nt2 = el.notes[n2]
                        if (nt2) {
                            var nKey = noteCacheKey(tick, trk, nt2, n2)
                            if (alreadyHiddenByPlugin && nt2.play === true) delete mutedNoteCache[nKey]
                            nt2.play = !mutedNoteCache[nKey]
                            delete mutedNoteCache[nKey]
                        }
                    }
                }
                if (el.graceNotes) {
                    var gCount2 = getCollectionLength(el.graceNotes)
                    for (var g2 = 0; g2 < gCount2; g2++) {
                        var gc2 = el.graceNotes[g2]
                        if (gc2) {
                            var gKey = graceNoteCacheKey(tick, trk, gc2, g2)
                            if (gc2.play !== undefined) {
                                if (alreadyHiddenByPlugin && gc2.play === true) delete mutedNoteCache[gKey]
                                gc2.play = !mutedNoteCache[gKey]
                                delete mutedNoteCache[gKey]
                            }
                            if (gc2.notes) {
                                var gnCount2 = getCollectionLength(gc2.notes)
                                for (var gn2 = 0; gn2 < gnCount2; gn2++) {
                                    var gnt2 = gc2.notes[gn2]
                                    if (gnt2) {
                                        var gnKey = graceChildCacheKey(tick, trk, gnt2, g2, gn2)
                                        if (alreadyHiddenByPlugin && gnt2.play === true) delete mutedNoteCache[gnKey]
                                        gnt2.play = !mutedNoteCache[gnKey]
                                        delete mutedNoteCache[gnKey]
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

    for (var trkKey in trackPlayMap) {
        if (trackPlayMap[trkKey] === undefined) continue
        if (!trackPlayMap[trkKey]) hiddenTracks[trkKey] = true
        else delete hiddenTracks[trkKey]
    }
}
