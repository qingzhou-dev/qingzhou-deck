package dev.qingzhou.dock

import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.IndexSeekMap
import androidx.media3.extractor.SeekMap
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Resolves Matroska (MKV) Cues across chained SeekHead pointers (common in mkvmerge outputs
 * where a tiny SeekHead at byte 0 chains to a second SeekHead at EOF pointing to Cues).
 *
 * Media3's MatroskaExtractor does not follow chained SeekHeads over HTTP, leaving those MKVs
 * unseekable (`seekTo` resets playback to 0:00). This helper fetches only the small SeekHead
 * and Cues byte ranges to build an exact Media3 [IndexSeekMap].
 */
@OptIn(UnstableApi::class)
object MatroskaChainedCues {
    private const val TAG = "ExoPlayerView"
    private const val ID_EBML = 0x1A45DFA3L
    private const val ID_SEGMENT = 0x18538067L
    private const val ID_SEEK_HEAD = 0x114D9B74L
    private const val ID_SEEK = 0x4DBBL
    private const val ID_SEEK_ID = 0x53ABL
    private const val ID_SEEK_POSITION = 0x53ACL
    private const val ID_INFO = 0x1549A966L
    private const val ID_TIMECODE_SCALE = 0x2AD7B1L
    private const val ID_CUES = 0x1C53BB6BL
    private const val ID_CUE_POINT = 0xBBL
    private const val ID_CUE_TIME = 0xB3L
    private const val ID_CUE_TRACK_POSITIONS = 0xB7L
    private const val ID_CUE_CLUSTER_POSITION = 0xF1L
    private const val MAX_CUES_BYTES = 16 * 1024 * 1024 // 16 MiB safety cap
    private const val MAX_SEEKHEAD_HOPS = 4

    fun fetchSeekMap(streamUrl: String, durationUs: Long, userAgent: String): SeekMap? {
        if (durationUs <= 0L || durationUs == C.TIME_UNSET) return null
        if (!streamUrl.startsWith("http://") && !streamUrl.startsWith("https://")) return null

        return try {
            val head = fetchRange(streamUrl, 0L, 16_383L, userAgent) ?: return null
            val (ebmlId, ebmlSizePos) = readVint(head, 0, true) ?: return null
            if (ebmlId != ID_EBML) return null
            val (ebmlSize, ebmlDataStart) = readVint(head, ebmlSizePos, false) ?: return null
            val segPos = ebmlDataStart + ebmlSize.toInt()
            val (segId, segSizePos) = readVint(head, segPos, true) ?: return null
            if (segId != ID_SEGMENT) return null
            val (_, segDataOffset) = readVint(head, segSizePos, false) ?: return null

            var cuesRel: Long? = null
            var infoRel: Long? = null
            var nextSeekHeadRel: Long? = 0L
            val visited = mutableSetOf<Long>()
            var directFirstSeekHead = true

            var hops = 0
            while (nextSeekHeadRel != null && cuesRel == null && hops < MAX_SEEKHEAD_HOPS) {
                val rel = nextSeekHeadRel
                nextSeekHeadRel = null
                if (!visited.add(rel)) break
                hops++

                val shBuf: ByteArray
                val shOffset: Int
                if (rel == 0L && segDataOffset < head.size) {
                    shBuf = head
                    shOffset = segDataOffset
                } else {
                    shBuf = fetchRange(streamUrl, segDataOffset + rel, segDataOffset + rel + 4095L, userAgent)
                        ?: break
                    shOffset = 0
                }

                val entries = parseSeekHead(shBuf, shOffset)
                var chainedFound: Long? = null
                for ((id, pos) in entries) {
                    when (id) {
                        ID_CUES -> cuesRel = pos
                        ID_INFO -> if (infoRel == null) infoRel = pos
                        ID_SEEK_HEAD -> if (chainedFound == null && !visited.contains(pos)) chainedFound = pos
                    }
                }
                if (directFirstSeekHead && cuesRel != null) {
                    // Normal MKV: Cues is already in the first SeekHead; let MatroskaExtractor handle it.
                    return null
                }
                directFirstSeekHead = false
                if (cuesRel == null) {
                    nextSeekHeadRel = chainedFound
                }
            }

            val finalCuesRel = cuesRel ?: return null
            val timecodeScaleNs = resolveTimecodeScaleNs(streamUrl, head, segDataOffset.toLong(), infoRel, userAgent)

            val cuesAbsStart = segDataOffset.toLong() + finalCuesRel
            val cuesHdr = fetchRange(streamUrl, cuesAbsStart, cuesAbsStart + 31L, userAgent) ?: return null
            val (cuesId, cuesSizePos) = readVint(cuesHdr, 0, true) ?: return null
            if (cuesId != ID_CUES) return null
            val (cuesSize, cuesDataRelOffset) = readVint(cuesHdr, cuesSizePos, false) ?: return null
            if (cuesSize <= 0L || cuesSize > MAX_CUES_BYTES) return null

            val totalLen = cuesDataRelOffset + cuesSize
            val cuesRaw = fetchRange(streamUrl, cuesAbsStart, cuesAbsStart + totalLen - 1L, userAgent) ?: return null

            val pts = parseCuePoints(cuesRaw, cuesDataRelOffset, cuesRaw.size, segDataOffset.toLong(), timecodeScaleNs)
            if (pts.isEmpty()) return null

            // Deduplicate strictly by timestamp and ensure IndexSeekMap invariants.
            pts.sortBy { it.first }
            val times = ArrayList<Long>(pts.size + 1)
            val positions = ArrayList<Long>(pts.size + 1)
            if (pts[0].first > 0L) {
                times.add(0L)
                positions.add(pts[0].second)
            }
            var lastTime = Long.MIN_VALUE
            for ((tUs, absPos) in pts) {
                if (tUs > lastTime) {
                    times.add(tUs)
                    positions.add(absPos)
                    lastTime = tUs
                }
            }
            Log.i(TAG, "Resolved chained MKV Cues: ${times.size} seek points (cuesBytes=$cuesSize, scaleNs=$timecodeScaleNs)")
            IndexSeekMap(positions.toLongArray(), times.toLongArray(), durationUs)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to resolve chained MKV Cues: ${t.localizedMessage}")
            null
        }
    }

    private fun resolveTimecodeScaleNs(
        streamUrl: String,
        head: ByteArray,
        segDataOffset: Long,
        infoRel: Long?,
        userAgent: String,
    ): Long {
        if (infoRel == null) return 1_000_000L
        val absInfo = segDataOffset + infoRel
        val buf: ByteArray
        val off: Int
        if (absInfo >= 0 && absInfo + 128 < head.size) {
            buf = head
            off = absInfo.toInt()
        } else {
            buf = fetchRange(streamUrl, absInfo, absInfo + 511L, userAgent) ?: return 1_000_000L
            off = 0
        }
        val (id, szPos) = readVint(buf, off, true) ?: return 1_000_000L
        if (id != ID_INFO) return 1_000_000L
        val (sz, dataStart) = readVint(buf, szPos, false) ?: return 1_000_000L
        val end = minOf(buf.size, dataStart + sz.toInt())
        var p = dataStart
        while (p < end) {
            val (eid, eszPos) = readVint(buf, p, true) ?: break
            val (esz, edata) = readVint(buf, eszPos, false) ?: break
            if (eid == ID_TIMECODE_SCALE && edata + esz <= buf.size) {
                val scale = readUInt(buf, edata, esz.toInt())
                if (scale > 0L) return scale
            }
            p = edata + esz.toInt()
        }
        return 1_000_000L
    }

    private fun parseSeekHead(buf: ByteArray, offset: Int): List<Pair<Long, Long>> {
        val (shId, shSizePos) = readVint(buf, offset, true) ?: return emptyList()
        if (shId != ID_SEEK_HEAD) return emptyList()
        val (shSize, shDataStart) = readVint(buf, shSizePos, false) ?: return emptyList()
        val end = minOf(buf.size, shDataStart + shSize.toInt())
        val out = mutableListOf<Pair<Long, Long>>()
        var p = shDataStart
        while (p < end) {
            val (id1, sz1Pos) = readVint(buf, p, true) ?: break
            val (sz1, d1) = readVint(buf, sz1Pos, false) ?: break
            val e1 = minOf(end, d1 + sz1.toInt())
            if (id1 == ID_SEEK) {
                var targetId: Long? = null
                var targetPos: Long? = null
                var q = d1
                while (q < e1) {
                    val (id2, sz2Pos) = readVint(buf, q, true) ?: break
                    val (sz2, d2) = readVint(buf, sz2Pos, false) ?: break
                    if (d2 + sz2 > e1) break
                    when (id2) {
                        ID_SEEK_ID -> targetId = readUInt(buf, d2, sz2.toInt())
                        ID_SEEK_POSITION -> targetPos = readUInt(buf, d2, sz2.toInt())
                    }
                    q = d2 + sz2.toInt()
                }
                if (targetId != null && targetPos != null) {
                    out.add(targetId to targetPos)
                }
            }
            p = e1
        }
        return out
    }

    private fun parseCuePoints(
        buf: ByteArray,
        start: Int,
        end: Int,
        segDataOffset: Long,
        timecodeScaleNs: Long,
    ): MutableList<Pair<Long, Long>> {
        val out = ArrayList<Pair<Long, Long>>()
        var p = start
        while (p < end) {
            val (id1, sz1Pos) = readVint(buf, p, true) ?: break
            val (sz1, d1) = readVint(buf, sz1Pos, false) ?: break
            val e1 = minOf(end, d1 + sz1.toInt())
            if (id1 == ID_CUE_POINT) {
                var cueTime: Long? = null
                var clusterPos: Long? = null
                var q = d1
                while (q < e1) {
                    val (id2, sz2Pos) = readVint(buf, q, true) ?: break
                    val (sz2, d2) = readVint(buf, sz2Pos, false) ?: break
                    val e2 = minOf(e1, d2 + sz2.toInt())
                    when (id2) {
                        ID_CUE_TIME -> cueTime = readUInt(buf, d2, sz2.toInt())
                        ID_CUE_TRACK_POSITIONS -> {
                            var r = d2
                            while (r < e2) {
                                val (id3, sz3Pos) = readVint(buf, r, true) ?: break
                                val (sz3, d3) = readVint(buf, sz3Pos, false) ?: break
                                if (d3 + sz3 > e2) break
                                if (id3 == ID_CUE_CLUSTER_POSITION && clusterPos == null) {
                                    clusterPos = readUInt(buf, d3, sz3.toInt())
                                }
                                r = d3 + sz3.toInt()
                            }
                        }
                    }
                    q = e2
                }
                if (cueTime != null && clusterPos != null) {
                    val timeUs = (cueTime * timecodeScaleNs) / 1000L
                    out.add(timeUs to (segDataOffset + clusterPos))
                }
            }
            p = e1
        }
        return out
    }

    private fun readVint(buf: ByteArray, pos: Int, keepMarker: Boolean): Pair<Long, Int>? {
        if (pos < 0 || pos >= buf.size) return null
        val first = buf[pos].toInt() and 0xFF
        if (first == 0) return null
        var mask = 0x80
        var length = 1
        while (length <= 8 && (first and mask) == 0) {
            mask = mask shr 1
            length++
        }
        if (length > 8 || pos + length > buf.size) return null
        var value = (if (keepMarker) first else (first and (mask - 1))).toLong()
        for (i in 1 until length) {
            value = (value shl 8) or (buf[pos + i].toInt() and 0xFF).toLong()
        }
        return value to (pos + length)
    }

    private fun readUInt(buf: ByteArray, pos: Int, size: Int): Long {
        var v = 0L
        for (i in 0 until size) {
            v = (v shl 8) or (buf[pos + i].toInt() and 0xFF).toLong()
        }
        return v
    }

    private fun fetchRange(urlStr: String, start: Long, endInclusive: Long, userAgent: String): ByteArray? {
        if (endInclusive < start) return null
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 30_000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", userAgent)
                setRequestProperty("Range", "bytes=$start-$endInclusive")
            }
            val code = conn.responseCode
            if (code != HttpURLConnection.HTTP_PARTIAL && code != HttpURLConnection.HTTP_OK) {
                return null
            }
            val out = ByteArrayOutputStream()
            conn.inputStream.use { inp ->
                val tmp = ByteArray(16 * 1024)
                while (true) {
                    val n = inp.read(tmp)
                    if (n <= 0) break
                    out.write(tmp, 0, n)
                    if (out.size() >= (endInclusive - start + 1L)) break
                }
            }
            out.toByteArray()
        } finally {
            conn?.disconnect()
        }
    }
}
