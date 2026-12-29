///|
/// Scheduler retains voices at chunk boundaries; output bytes are independent
/// of the host's preferred chunk size. Song and tuning are validated at open.
pub struct Renderer {
  priv config : Config
  priv envelope : Shape
  priv triggers : Array[Trigger]
  priv voices : Array[Voice]
  priv total : Int32
  priv silent : Int32
  priv band : Int32
  priv short : Int32
  priv muted : Int32
  frames : Int32
  priv mut cursor : Int32
  priv mut index : Int32
  priv mut peak : Double
  priv mut clipped : Int32
  priv mut stolen : Int32
  priv mut contributing : Int32
  priv mut nonzero : Int32
  priv mut max_voices : Int32
}

///|
/// duration_seconds is the minimum output duration. Audible release tails may
/// extend beyond it. Silent events retain their scheduled duration.
pub fn prepare(
  table : Array[Double?],
  notes : Array[Note],
  config : Config,
  duration_seconds~ : Double = 0.0,
) -> Renderer raise RenderError {
  check_config(config)
  guard table.length() == 128 else {
    raise BadRender("frequency table needs 128 entries")
  }
  for f in table {
    if f is Some(hz) && (!finite(hz) || hz <= 0.0) {
      raise BadRender("each mapped frequency must be finite and positive")
    }
  }
  guard notes.length() <= 200000 else {
    raise BadRender("score exceeds 200000 note limit")
  }
  guard in_range(duration_seconds, 0.0, 1800.0) else {
    raise BadRender("duration_seconds must be in 0..1800")
  }
  let sr = config.sample_rate
  let env = envelope_shape(config.envelope, sr)
  let triggers : Array[Trigger] = []
  let mut frames = frame_index(duration_seconds, sr)
  let mut silent = 0
  let mut band = 0
  let mut short = 0
  let mut muted = 0
  let mut work = 0L
  for order = 0; order < notes.length(); order = order + 1 {
    let n = notes[order]
    check_note(n)
    let on = frame_index(n.start_seconds, sr)
    let off = frame_index(n.end_seconds, sr)
    if off > frames {
      frames = off
    }
    if on == off {
      short += 1
      continue
    }
    if n.velocity == 0 {
      muted += 1
      continue
    }
    guard table[n.key] is Some(f) else {
      silent += 1
      continue
    }
    if f >= sr.to_double() * 0.5 {
      band += 1
      continue
    }
    let end = off + env.release
    if end > frames {
      frames = end
    }
    work += (end - on).to_int64()
    guard work <= 500000000L else {
      raise BadRender("score exceeds 500 million potential voice-frames")
    }
    let angle = (n.pan + 1.0) * 0.7853981633974483
    triggers.push({
      on,
      off,
      end,
      increment: f / sr.to_double(),
      left: if n.pan == 1.0 {
        0.0
      } else {
        @math.cos(angle)
      },
      right: if n.pan == -1.0 {
        0.0
      } else {
        @math.sin(angle)
      },
      velocity: n.velocity.to_double() / 127.0,
      order,
    })
  }
  triggers.sort_by((a, b) => {
    if a.on == b.on {
      a.order.compare(b.order)
    } else {
      a.on.compare(b.on)
    }
  })
  {
    config,
    envelope: env,
    triggers,
    voices: [],
    total: notes.length(),
    silent,
    band,
    short,
    muted,
    frames,
    cursor: 0,
    index: 0,
    peak: 0.0,
    clipped: 0,
    stolen: 0,
    contributing: 0,
    nonzero: 0,
    max_voices: 0,
  }
}

///|
pub fn Renderer::remaining(self : Renderer) -> Int32 {
  self.frames - self.cursor
}

///|
pub fn Renderer::header(self : Renderer) -> Bytes raise RenderError {
  pcm_header(self.frames, self.config.channels, self.config.sample_rate)
}

///|
pub fn Renderer::statistics(self : Renderer) -> Stats {
  {
    total_notes: self.total,
    sounding_notes: self.triggers.length(),
    contributing_notes: self.contributing,
    nonzero_samples: self.nonzero,
    unmapped_notes: self.silent,
    out_of_band_notes: self.band,
    zero_length_notes: self.short,
    muted_notes: self.muted,
    stolen_voices: self.stolen,
    peak_voices: self.max_voices,
    clipped_samples: self.clipped,
    peak: self.peak,
    frames: self.cursor,
  }
}

///|
fn Renderer::activate(self : Renderer, t : Trigger) -> Unit {
  let v : Voice = {
    target: t,
    release_level: gate_gain(self.envelope, t.off - t.on),
    emitted: false,
    phase: 0.0,
  }
  if self.voices.length() < self.config.polyphony {
    self.voices.push(v)
    if self.voices.length() > self.max_voices {
      self.max_voices = self.voices.length()
    }
  } else {
    let mut idx = 0
    for i = 1; i < self.voices.length(); i = i + 1 {
      if should_steal(self.voices[i], self.voices[idx], self.envelope, t.on) {
        idx = i
      }
    }
    self.voices[idx] = v
    self.stolen += 1
  }
}

///|
fn Renderer::store_sample(self : Renderer, b : Buffer, x : Double) -> Unit {
  let value = x * self.config.gain
  let abs = if value < 0.0 { -value } else { value }
  if abs > self.peak {
    self.peak = abs
  }
  if clipped(value) {
    self.clipped += 1
  }
  let sample = quantize(value)
  if sample != 0U.to_uint16() {
    self.nonzero += 1
  }
  b.write_uint16_le(sample)
}

///|
/// Returns at most max_frames of PCM without a RIFF header. A valid read at
/// EOF returns empty bytes. Empty and negative chunk requests are rejected.
pub fn Renderer::read_pcm(
  self : Renderer,
  max_frames : Int32,
) -> Bytes raise RenderError {
  guard max_frames > 0 && max_frames <= 65536 else {
    raise BadRender("chunk must be 1..65536 frames")
  }
  let count = max_frames.min(self.remaining())
  let out = Buffer(capacity=count * self.config.channels * 2)
  let stop = self.cursor + count
  while self.cursor < stop {
    let now = self.cursor
    let mut pos = self.voices.length()
    while pos > 0 {
      pos -= 1
      if self.voices[pos].target.end <= now {
        ignore(self.voices.remove(pos))
      }
    }
    while self.index < self.triggers.length() &&
          self.triggers[self.index].on == now {
      self.activate(self.triggers[self.index])
      self.index += 1
    }
    let mut left = 0.0
    let mut right = 0.0
    for v in self.voices {
      let x = voice_sample(v, self.config.wave, self.envelope, now)
      // Count a voice at most once, when its individual contribution reaches
      // one nonzero PCM sample. Final mix cancellation is measured separately.
      if !v.emitted {
        let gain = if self.config.channels == 2 {
          v.target.left.max(v.target.right)
        } else {
          1.0
        }
        if quantize(x * gain * self.config.gain) != 0U.to_uint16() {
          v.emitted = true
          self.contributing += 1
        }
      }
      if self.config.channels == 2 {
        left += x * v.target.left
        right += x * v.target.right
      } else {
        left += x
      }
    }
    self.store_sample(out, left)
    if self.config.channels == 2 {
      self.store_sample(out, right)
    }
    self.cursor += 1
  }
  out.to_bytes()
}

///|
pub fn wav(
  table : Array[Double?],
  notes : Array[Note],
  config : Config,
  duration_seconds~ : Double = 0.0,
) -> Bytes raise RenderError {
  let (data, _) = wav_with_stats(table, notes, config, duration_seconds~)
  data
}

///|
/// Return the PCM16 file and the statistics of this exact pass.
pub fn wav_with_stats(
  table : Array[Double?],
  notes : Array[Note],
  config : Config,
  duration_seconds~ : Double = 0.0,
) -> (Bytes, Stats) raise RenderError {
  let r = prepare(table, notes, config, duration_seconds~)
  guard r.frames <= (64 * 1024 * 1024 - 44) / (config.channels * 2) else {
    raise BadRender("WAV exceeds 64 MiB; use streaming prepare and read_pcm")
  }
  let out = Buffer(capacity=44 + r.frames * config.channels * 2)
  out.write_bytesview(r.header())
  while r.remaining() > 0 {
    out.write_bytesview(r.read_pcm(4096))
  }
  (out.to_bytes(), r.statistics())
}
