# KeyTemper 0.2.0

Native MoonBit library for Scala scale and keyboard-map interpretation, musical MIDI processing, tuning interchange and PCM16 audio. No external runtime package or FFI in the six library packages. The separate hosts in the source distribution provide file access, JSON and browser interaction.

| Import | Use |
|---|---|
| `local/keytemper` | Parse/write SCL and KBM, compute 128 MIDI frequencies/holes, import/export frequency CSV, re-anchor and select scale modes. |
| `local/keytemper/smf` | Read/write SMF type 0 and 1 with PPQN timing. Recover notes, sustain, tempo, meter and pitch-wheel/RPN trajectories. |
| `local/keytemper/mts` | Encode/decode MIDI Tuning Standard SysEx; apply changes to stored tuning programs. A no-change entry does not mute a key. |
| `local/keytemper/bend` | Represent target Hz as base note + bend, assign concurrent tones to compatible melodic MIDI channels. |
| `local/keytemper/score` | Retune a song, project a time window of sounding notes, profile usage. Strictly rejects unsupported expression unless simplification is explicit. |
| `local/keytemper/render` | Render polyphonic band-limited/sine oscillators into PCM16, read WAV metrics, estimate single-tone fundamental in a chosen interval. |

```moonbit
let s = @kt.parse_scl("Two steps\n2\n600.0\n2/1")
let notes = @kt.tuning_table(s, @kt.default_mapping())
assert_eq(notes[69], Some(440.0))
```

MIDI files are bounded to the documented profiles. The score package can partition an arrangement into synchronized MIDI files for independent receivers when a single receiver runs out of compatible channels. Synthesized sound is an offline oscillator rendering, not General MIDI sound-bank emulation. The musical project, interface contracts, worked examples, limit tests and comparison evidence are included in the complete source ZIP. Local package namespace; not published to Mooncakes. MIT.
