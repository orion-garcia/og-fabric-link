//
//  LinkSession.swift
//  FabricLink
//
//  One Ableton Link peer for the whole Fabric process, shared by every Link
//  node. Nodes "retain" the session while they want to be on the network, so
//  ten Link Clock nodes in a patch still show up as a single peer in Live.
//

import Foundation

final class LinkSession: @unchecked Sendable
{
    static let shared = LinkSession()

    /// What a node reads once per frame.
    struct Snapshot
    {
        var tempo: Double = 120
        var beat: Double = 0          // running beat count (local magnitude)
        var phase: Double = 0         // 0 ..< quantum, shared with every peer
        var isPlaying: Bool = false
        var numPeers: Int = 0
        var isEnabled: Bool = false
    }

    private let link: abl_link
    private let state: abl_link_session_state
    private let lock = NSLock()
    private var users = 0

    private init()
    {
        self.link = abl_link_create(120)
        self.state = abl_link_create_session_state()
    }

    // The shared instance lives for the life of the process, so there is no
    // deinit: destroying Link while Fabric is quitting only risks a crash.

    // MARK: - Joining / leaving the network

    func retain()
    {
        lock.lock(); defer { lock.unlock() }
        users += 1
        if users == 1 { abl_link_enable(link, true) }
    }

    func release()
    {
        lock.lock(); defer { lock.unlock() }
        guard users > 0 else { return }
        users -= 1
        if users == 0 { abl_link_enable(link, false) }
    }

    // MARK: - Reading

    /// Captures the session at "now + offset". A positive offset looks ahead,
    /// which compensates for the time a frame takes to reach the screen.
    func snapshot(quantum: Double, offsetMicros: Int64) -> Snapshot
    {
        lock.lock(); defer { lock.unlock() }

        abl_link_capture_app_session_state(link, state)
        let time = abl_link_clock_micros(link) + offsetMicros
        let q = max(quantum, 1)

        return Snapshot(tempo: abl_link_tempo(state),
                        beat: abl_link_beat_at_time(state, time, q),
                        phase: abl_link_phase_at_time(state, time, q),
                        isPlaying: abl_link_is_playing(state),
                        numPeers: Int(abl_link_num_peers(link)),
                        isEnabled: abl_link_is_enabled(link))
    }

    // MARK: - Writing (app-thread versions: Fabric makes no audio)

    func setStartStopSync(_ enabled: Bool)
    {
        lock.lock(); defer { lock.unlock() }
        if abl_link_is_start_stop_sync_enabled(link) != enabled
        {
            abl_link_enable_start_stop_sync(link, enabled)
        }
    }

    func setTempo(_ bpm: Double)
    {
        guard bpm >= 20, bpm <= 999 else { return }
        lock.lock(); defer { lock.unlock() }
        abl_link_capture_app_session_state(link, state)
        abl_link_set_tempo(state, bpm, abl_link_clock_micros(link))
        abl_link_commit_app_session_state(link, state)
    }

    /// Start or stop transport; on start, beat 0 lands on the next bar line.
    func setPlaying(_ playing: Bool, quantum: Double)
    {
        lock.lock(); defer { lock.unlock() }
        abl_link_capture_app_session_state(link, state)
        abl_link_set_is_playing_and_request_beat_at_time(state, playing,
                                                         abl_link_clock_micros(link),
                                                         0, max(quantum, 1))
        abl_link_commit_app_session_state(link, state)
    }
}
