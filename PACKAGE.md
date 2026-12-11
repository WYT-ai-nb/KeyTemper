# KeyTemper

KeyTemper interprets Scala scale and keyboard-map files, retunes Standard MIDI Files, exchanges MIDI tuning messages and renders PCM16 audio. The six library packages run on the MoonBit JavaScript and Wasm-GC targets using MoonBit core.

| Import | Use |
|---|---|
| `local/keytemper` | Parse and write SCL and KBM, calculate a 128-key frequency table, and import or export frequency CSV. An unmapped key has value `None`. |
| `local/keytemper/smf` | Read and write SMF types 0 and 1 with PPQN timing. Recover notes, sustain, tempo, meter and pitch-wheel/RPN trajectories. |
| `local/keytemper/mts` | Encode and decode MIDI Tuning Standard SysEx and apply updates to stored programs. Omitted keys keep the receiver's prior setting. |
| `local/keytemper/bend` | Represent frequencies using base notes and 14-bit bends. Assign simultaneous voices to compatible melodic channels. |
| `local/keytemper/score` | Retune a song, select a time window, profile note usage and split a score across independent MIDI receivers. Unsupported expression requires explicit simplification. |
| `local/keytemper/render` | Synthesize polyphonic PCM16, measure WAV levels, and estimate pitch on a sustained single note. |

## Query one key

Declare the version in the consuming module's `moon.mod`.

```moonbit
import { "local/keytemper@0.2.1" }
```

In the consuming test package's `moon.pkg`, give the root package the alias `kt`.

```moonbit
import { "local/keytemper" @kt } for "test"
```

Save this test in `use_test.mbt`. Run `moon test --target js` or `moon test --target wasm-gc`.

```moonbit
test "A4 and the octave above" {
  let scale = @kt.parse_scl("Two steps\n2\n600.0\n2/1")
  let notes = @kt.tuning_table(scale, @kt.default_mapping())
  assert_eq(notes[69], Some(440.0))
  assert_eq(notes[71], Some(880.0))
}
```

The source distribution includes the offline workbench, Node CLI, original examples and instructions for reproducing the independently measured MIDI and audio results. The renderer uses oscillator waveforms. MIDI files split into multiple outputs each need their own instrument instance or MIDI port. KeyTemper is distributed under the MIT license.
