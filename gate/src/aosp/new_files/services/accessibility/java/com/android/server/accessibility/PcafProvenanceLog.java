/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.server.accessibility;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Transient, in-memory, per-uid log of which source packages' content was dispatched to an
 * accessibility service, plus a bounded snippet of that content. Lets system_server (the
 * AppFunctions broker), not the agent, (a) attest the content-source set and (b) bind a call's
 * sensitive argument values to the source whose content carried them. Not persisted; uid-scoped;
 * tiny fixed ring; never holds the AMS lock.
 */
final class PcafProvenanceLog {
    private static final int RING = 32;
    private static final int MAX_TEXT = 2048; // bounded content snippet per entry

    /** Shared instance so the node-fetch callback wrapper and the manager record into one log. */
    static final PcafProvenanceLog SHARED = new PcafProvenanceLog();

    private static final class Entry {
        String pkg;
        String text;
        long ts;
    }

    private final ConcurrentHashMap<Integer, Entry[]> mByUid = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<Integer, Integer> mIdx = new ConcurrentHashMap<>();

    /** Record that {@code pkg} content (snippet {@code text}) reached uid {@code uid} at {@code ts}. */
    void record(int uid, String pkg, String text, long ts) {
        if (uid < 0 || pkg == null || pkg.isEmpty()) {
            return;
        }
        if (text == null) {
            text = "";
        }
        if (text.length() > MAX_TEXT) {
            text = text.substring(0, MAX_TEXT);
        }
        Entry[] ring = mByUid.computeIfAbsent(uid, k -> new Entry[RING]);
        synchronized (ring) {
            int idx = mIdx.getOrDefault(uid, 0);
            int last = (idx - 1 + RING) % RING;
            if (ring[last] != null && pkg.equals(ring[last].pkg) && ts - ring[last].ts < 1000) {
                ring[last].ts = ts;
                if (text.length() > ring[last].text.length()) {
                    ring[last].text = text; // keep the richer snippet for the same burst
                }
                return;
            }
            Entry e = ring[idx];
            if (e == null) {
                e = new Entry();
                ring[idx] = e;
            }
            e.pkg = pkg;
            e.text = text;
            e.ts = ts;
            mIdx.put(uid, (idx + 1) % RING);
        }
    }

    /** Distinct source packages recorded for {@code uid} at or after {@code sinceUptimeMillis}. */
    List<String> getRecent(int uid, long sinceUptimeMillis) {
        Entry[] ring = mByUid.get(uid);
        if (ring == null) {
            return Collections.emptyList();
        }
        LinkedHashSet<String> out = new LinkedHashSet<>();
        synchronized (ring) {
            for (Entry e : ring) {
                if (e != null && e.pkg != null && e.ts >= sinceUptimeMillis) {
                    out.add(e.pkg);
                }
            }
        }
        return new ArrayList<>(out);
    }

    /**
     * Recent (package, content-snippet) pairs for {@code uid} since {@code sinceUptimeMillis},
     * for argument-to-source binding. Each element is {@code [pkg, text]}.
     */
    List<String[]> getRecentWithContent(int uid, long sinceUptimeMillis) {
        Entry[] ring = mByUid.get(uid);
        if (ring == null) {
            return Collections.emptyList();
        }
        ArrayList<String[]> out = new ArrayList<>();
        synchronized (ring) {
            for (Entry e : ring) {
                if (e != null && e.pkg != null && e.ts >= sinceUptimeMillis) {
                    out.add(new String[] {e.pkg, e.text == null ? "" : e.text});
                }
            }
        }
        return out;
    }
}
