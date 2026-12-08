//
//  LinkTransportNode.swift
//  FabricLink
//
//  Sends to the Link session: tempo changes and transport start/stop.
//  Only *changes* are sent, so Live (or any peer) can still change the tempo
//  without this node fighting it every frame.
//

import Foundation
import Satin
import Metal
import Fabric

public class LinkTransportNode : Node
{
    override public class var name: String { "Link Transport" }
    override public class var nodeType: Node.NodeType { .Parameter(parameterType: .IO) }
    // Consumer: runs every frame even with no outputs connected (like the Log node).
    override public class var nodeExecutionMode: Node.ExecutionMode { .Consumer }
    override public class var nodeTimeMode: Node.TimeMode { .None }
    override public class var nodeDescription: String {
        "Controls the Ableton Link session. Changing Tempo sets the tempo for every peer. Start and Stop control transport for peers with Start/Stop Sync on; Start lands beat 0 on the next bar of Quantum. Only changes are sent, so other peers can still change the tempo."
    }

    private var holdsSession = false
    // The first frame after the patch loads or the node is added only takes
    // note of the inputs, so opening a patch never overrides Live's tempo.
    private var primed = false

    // MARK: - Ports

    override public class func registerPorts(context: Context) -> [(name: String, port: Fabric.Port)]
    {
        let ports = super.registerPorts(context: context)

        return ports +
        [
            ("inputTempo",   ParameterPort(parameter: FloatParameter("Tempo", 120.0, 20.0, 999.0, .inputfield, "Session tempo in BPM. Sent to all peers whenever it changes"))),
            ("inputStart",   ParameterPort(parameter: BoolParameter("Start", false, .button, "Start transport for all peers that share start/stop"))),
            ("inputStop",    ParameterPort(parameter: BoolParameter("Stop", false, .button, "Stop transport for all peers that share start/stop"))),
            ("inputQuantum", ParameterPort(parameter: FloatParameter("Quantum", 4.0, 1.0, 16.0, .inputfield, "Beats per bar; Start lines up beat 0 with the next bar"))),
        ]
    }

    public var inputTempo: ParameterPort<Float>   { port(named: "inputTempo") }
    public var inputStart: ParameterPort<Bool>    { port(named: "inputStart") }
    public var inputStop: ParameterPort<Bool>     { port(named: "inputStop") }
    public var inputQuantum: ParameterPort<Float> { port(named: "inputQuantum") }

    // MARK: - Lifecycle

    override public func startExecution(renderer: GraphRenderer) throws
    {
        self.primed = false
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

    private func leaveSession()
    {
        guard holdsSession else { return }
        LinkSession.shared.release()
        holdsSession = false
    }

    // MARK: - Per frame

    override public func execute(renderer: GraphRenderer,
                                 executionInfo: GraphExecutionInfo,
                                 renderPassDescriptor: MTLRenderPassDescriptor,
                                 commandBuffer: MTLCommandBuffer)
    throws
    {
        if !holdsSession
        {
            LinkSession.shared.retain()
            holdsSession = true
        }

        let tempoChanged = self.inputTempo.valueDidChange
        let startPressed = self.inputStart.valueDidChange && (self.inputStart.value ?? false)
        let stopPressed  = self.inputStop.valueDidChange && (self.inputStop.value ?? false)

        guard primed else { primed = true; return }

        let session = LinkSession.shared
        let quantum = Double(max(self.inputQuantum.value ?? 4, 1))

        if tempoChanged, let bpm = self.inputTempo.value
        {
            session.setTempo(Double(bpm))
        }

        if startPressed || stopPressed
        {
            // Transport is only shared between peers with start/stop sync on.
            session.setStartStopSync(true)
            session.setPlaying(startPressed && !stopPressed, quantum: quantum)
        }
    }
}
