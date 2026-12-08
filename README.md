# FabricLink — Ableton Link for Fabric

A Fabric plugin (`FabricLink.fabricplugin`) that adds two nodes: **Link Clock** (read tempo, beat and phase from the Link session) and **Link Transport** (set tempo, start and stop).

```
 Live / LinkHut / Heltec monitor  ──(Wi-Fi, UDP multicast)──┐
                                                             ▼
 Fabric Editor ─loads─► FabricLink.fabricplugin
                         ├─ LinkClockNode.swift   (Fabric Node: ports, per-frame execute)
                         ├─ LinkSession.swift     (one shared Link peer per process)
                         └─ abl_link.cpp          (Link's C wrapper, from ../link)
```

## Folder layout (must stay side by side)

```
FablricLink/
├── Fabric/                  upstream, treat as read-only
├── link/                    upstream Ableton Link
├── FabricLinkPlugin/        ← this project
│   ├── project.yml          XcodeGen spec (the source of truth)
│   └── Sources/
└── FabricLink.xcworkspace   opens Fabric + plugin together
```


## Built against

This repo holds only the plugin. It expects this layout next to it:

```
<workbench>/
├── Fabric/            git clone --recurse-submodules https://github.com/Fabric-Project/Fabric
├── link/              git clone --recurse-submodules https://github.com/Ableton/link
└── FabricLinkPlugin/  this repo
```

Last known good: Fabric `c1da6639` (2026-11-06), Link `a8486ac` (2026-12-07).
The plugin must be built from the same Fabric commit as the editor that loads it.

## First build

1. `brew install xcodegen`
2. `cd FabricLinkPlugin && xcodegen generate` (re-run whenever project.yml changes or you add files)
3. Quit Xcode if `Fabric.xcodeproj` is open, then open **FabricLink.xcworkspace**.
   Both projects share one package checkout and one build, so the plugin and
   the editor are always built from the same Fabric.
4. Scheme **FabricLink** → My Mac → **⌘B**.
   The scheme's post-action copies the plugin to
   `~/Library/Application Support/Fabric/Plugins/`.
5. Scheme **Fabric Editor** → **⌘R**. Add a **Link Clock** node to a patch.
6. First time only: macOS asks whether Fabric may find devices on your local
   network → **Allow**. (System Settings → Privacy & Security → Local Network.)

## Link Clock node

| Port | Type | What it is |
|---|---|---|
| Enabled | in, Bool | join/leave the session |
| Quantum | in, Number | beats per bar (default 4) |
| Offset (ms) | in, Number | latency nudge; + = visuals earlier |
| Start/Stop Sync | in, Bool | follow peers' transport |
| Tempo | out | BPM |
| Beat | out | running beat count |
| Phase | out | 0 → Quantum, shared bar position |
| Bar Phase / Beat Phase | out | 0 → 1 ramps |
| On Beat / On Bar | out, Bool | true for one frame at each beat / bar |
| Playing | out, Bool | transport state |
| Peers | out, Int | other peers in the session |

## Link Transport node

Writes to the session. Runs every frame even with nothing wired to it.

| Port | Type | What it is |
|---|---|---|
| Tempo | in, Number | sets the tempo for all peers, **only when it changes** |
| Start / Stop | in, button | transport start/stop for peers with Start/Stop Sync on |
| Quantum | in, Number | Start lands beat 0 on the next bar |

Opening a patch never pushes its saved Tempo: the first frame is ignored, so
Live keeps its tempo until you actually change the value.
Pair it with a Link Clock to see the result (Clock → Tempo out).

Quick test: **Beat Phase → LFO / Easing → a Mesh's scale**, or **On Beat → a color switch**.

## Test peers

- Ableton Live with Link on
- Your Heltec Link monitor
- LinkHut (no Live needed): in `../link`
  `mkdir build && cd build && cmake .. && cmake --build . --target LinkHut`

## Troubleshooting

- **Node not in the library:** the load error is in Xcode's debug console
  (Fabric records it in `NodeRegistry.pluginLoadErrors`). Restart Fabric Editor
  after installing a new build: plugins load once at launch.
- **Code signature / Team ID error:** the plugin and Fabric Editor must be
  signed the same way. Both are "Sign to Run Locally" (`-`) by default; if that
  fails, set both targets to your Personal Team.
- **Crashes / missing symbols after updating Fabric:** rebuild both the editor
  and the plugin. The plugin binds to the editor's Fabric.framework.
- **Peers = 0:** check the Local Network permission, same Wi-Fi, and that Link
  is enabled in the other app.

## License

GPLv2 or later, see [LICENSE.md](LICENSE.md). Ableton Link is GPLv2+, so this plugin is too. Not affiliated with Ableton.
