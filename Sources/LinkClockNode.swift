//
//  LinkClockNode.swift
//  FabricLink
//
//  Joins the Ableton Link session and outputs tempo, beat and phase every
//  frame, plus beat/bar triggers for driving animation.
//

import Foundation
import Satin
import Metal
import Fabric

public class LinkClockNode : Node
{
    override public class var name: String { "Link Clock" }
    override public class var nodeType: Node.NodeType { .Parameter(parameterType: .IO) }
    override public class var nodeExecutionMode: Node.ExecutionMode { .Provider }
    override public class var nodeTimeMode: Node.TimeMode { .TimeBase }
    override public class var nodeDescription: String {
        "Ableton Link clock. Joins the Link session on the local network (Live, other apps, hardware) and outputs its tempo, beat and phase every frame. Quantum sets beats per bar, Offset shifts the clock in milliseconds to line visuals up with the music."
    }

    // Per-node state. All have defaults so Node's required initialisers are inherited.
    private var holdsSession = false
    private var lastBeatIndex: Int? = nil
    private var lastBarIndex: Int? = nil

    // MARK: - Ports

    override public class func registerPorts(context: Context) -> [(name: String, port: Fabric.Port)]
    {
        let ports = super.registerPorts(context: context)

        return ports +
        [
            ("inputEnabled",   ParameterPort(parameter: BoolParameter("Enabled", true, .toggle, "Join the Link session. Off leaves the session and holds the outputs"))),
            ("inputQuantum",   ParameterPort(parameter: FloatParameter("Quantum", 4.0, 1.0, 16.0, .inputfield, "Beats per bar. Peers with the same quantum share bar lines"))),
            ("inputOffsetMs",  ParameterPort(parameter: FloatParameter("Offset (ms)", 0.0, -500.0, 500.0, .inputfield, "Latency compensation. Positive values push visuals earlier"))),
            ("inputStartStopSync", ParameterPort(parameter: BoolParameter("Start/Stop Sync", true, .toggle, "Follow transport start/stop from peers that share it"))),

            ("outputTempo",    NodePort<Float>(name: "Tempo",       kind: .Outlet, description: "Session tempo in BPM")),
            ("outputBeat",     NodePort<Float>(name: "Beat",        kind: .Outlet, description: "Running beat count")),
            ("outputPhase",    NodePort<Float>(name: "Phase",       kind: .Outlet, description: "Position in the bar, 0 up to Quantum. Shared with all peers")),
            ("outputBarPhase", NodePort<Float>(name: "Bar Phase",   kind: .Outlet, description: "Position in the bar, 0–1")),
            ("outputBeatPhase", NodePort<Float>(name: "Beat Phase", kind: .Outlet, description: "Position in the current beat, 0–1. Feed it to a waveform for pulses")),
            ("outputBeatTrigger", NodePort<Bool>(name: "On Beat",   kind: .Outlet, description: "True for the one frame on which a new beat starts")),
            ("outputBarTrigger",  NodePort<Bool>(name: "On Bar",    kind: .Outlet, description: "True for the one frame on which a new bar starts")),
            ("outputPlaying",  NodePort<Bool>(name: "Playing",      kind: .Outlet, description: "Transport playing (needs Start/Stop Sync on the peers)")),
            ("outputPeers",    NodePort<Int>(name: "Peers",         kind: .Outlet, description: "Number of other Link peers in the session")),
        ]
    }

    // MARK: - Port proxies

    public var inputEnabled: ParameterPort<Bool>        { port(named: "inputEnabled") }
    public var inputQuantum: ParameterPort<Float>       { port(named: "inputQuantum") }
    public var inputOffsetMs: ParameterPort<Float>      { port(named: "inputOffsetMs") }
    public var inputStartStopSync: ParameterPort<Bool>  { port(named: "inputStartStopSync") }

    public var outputTempo: NodePort<Float>       { port(named: "outputTempo") }
    public var outputBeat: NodePort<Float>        { port(named: "outputBeat") }
    public var outputPhase: NodePort<Float>       { port(named: "outputPhase") }
    public var outputBarPhase: NodePort<Float>    { port(named: "outputBarPhase") }
    public var outputBeatPhase: NodePort<Float>   { port(named: "outputBeatPhase") }
    public var outputBeatTrigger: NodePort<Bool>  { port(named: "outputBeatTrigger") }
    public var outputBarTrigger: NodePort<Bool>   { port(named: "outputBarTrigger") }
    public var outputPlaying: NodePort<Bool>      { port(named: "outputPlaying") }
    public var outputPeers: NodePort<Int>         { port(named: "outputPeers") }

    // MARK: - Lifecycle

    override public func startExecution(renderer: GraphRenderer) throws
    {
        self.lastBeatIndex = nil
        self.lastBarIndex = nil
        try super.startExecution(renderer: renderer)
    }

    override public func stopExecution(renderer: GraphRenderer) throws
    {
        self.leaveSession()
        try super.stopExecution(renderer: renderer)
    }

    override public func disableExecution(renderer: GraphRenderer) throws
    {
        self.leaveSession()
        try super.disableExecution(renderer: renderer)
    }

    deinit
    {
        if holdsSession { LinkSession.shared.release() }
    }

    private func joinSession()
    {
        guard !holdsSession else { return }
        LinkSession.shared.retain()
        holdsSession = true
    }

    private func leaveSession()
    {
        guard holdsSession else { return }
        LinkSession.shared.release()
        holdsSession = false
        lastBeatIndex = nil
        lastBarIndex = nil
    }

    // MARK: - Per frame

    override public func execute(renderer: GraphRenderer,
                                 executionInfo: GraphExecutionInfo,
                                 renderPassDescriptor: MTLRenderPassDescriptor,
                                 commandBuffer: MTLCommandBuffer)
    throws
    {
        let enabled = self.inputEnabled.value ?? true
        if enabled { joinSession() } else { leaveSession() }
        guard enabled else { return }

        let session = LinkSession.shared
        session.setStartStopSync(self.inputStartStopSync.value ?? true)

        let quantum = Double(max(self.inputQuantum.value ?? 4, 1))
        let offsetMicros = Int64((self.inputOffsetMs.value ?? 0) * 1000)
        let snap = session.snapshot(quantum: quantum, offsetMicros: offsetMicros)

        // Beat / bar edge detection. No trigger on the first frame after joining.
        let beatIndex = Int(floor(snap.beat))
        let barIndex = Int(floor(snap.beat / quantum))
        let onBeat = lastBeatIndex.map { $0 != beatIndex } ?? false
        let onBar  = lastBarIndex.map { $0 != barIndex } ?? false
        lastBeatIndex = beatIndex
        lastBarIndex = barIndex

        let beatPhase = snap.beat - floor(snap.beat)

        self.outputTempo.send(Float(snap.tempo))
        self.outputBeat.send(Float(snap.beat))
        self.outputPhase.send(Float(snap.phase))
        self.outputBarPhase.send(Float(snap.phase / quantum))
        self.outputBeatPhase.send(Float(beatPhase))
        self.outputBeatTrigger.send(onBeat)
        self.outputBarTrigger.send(onBar)
        self.outputPlaying.send(snap.isPlaying)
        self.outputPeers.send(snap.numPeers)
    }
}
