///|
/// A read-only view over interleaved signed 16-bit little-endian PCM. PCM
/// data is addressed in frames from the beginning of the data chunk.
pub struct Pcm {
  priv file : Bytes
  priv offset : Int32
  sample_rate : Int32
  channels : Int32
  frames : Int32
  extensible : Bool
  ancillary_chunks : Int32
}

///|
fn u16le(b : Bytes, i : Int32) -> Int32 {
  b[i].to_int() + (b[i + 1].to_int() << 8)
}

///|
/// This reader deliberately bounds file and chunk length to Int32. Check the
/// sign bit before shifting, rather than forming an overflowing chunk end.
fn chunk_size(b : Bytes, i : Int32) -> Int32 raise RenderError {
  guard b[i + 3].to_int() < 128 else { raise BadRender("RIFF chunk too large") }
  u16le(b, i) + (u16le(b, i + 2) << 16)
}

///|
fn tag(b : Bytes, i : Int32, x : Bytes) -> Bool {
  for j in 0..<x.length() {
    if b[i + j] != x[j] {
      return false
    }
  }
  true
}

///|
priv struct PcmFormat {
  channels : Int32
  rate : Int32
  extensible : Bool
}

///|
fn parse_format(b : Bytes, i : Int32, n : Int32) -> PcmFormat raise RenderError {
  guard n >= 16 else { raise BadRender("short WAVE fmt chunk") }
  let encoding = u16le(b, i)
  let channels = u16le(b, i + 2)
  let rate = chunk_size(b, i + 4)
  let byterate = chunk_size(b, i + 8)
  let stride = u16le(b, i + 12)
  let bits = u16le(b, i + 14)
  guard channels == 1 || channels == 2 else {
    raise BadRender("supports mono or stereo PCM")
  }
  guard rate >= 8000 && rate <= 192000 else {
    raise BadRender("sample rate outside 8000..192000")
  }
  guard bits == 16 && stride == channels * 2 && byterate == rate * stride else {
    raise BadRender("inconsistent PCM16 rate, alignment or bit depth")
  }
  if encoding == 1 {
    if n != 16 {
      guard n >= 18 && u16le(b, i + 16) == n - 18 else {
        raise BadRender("inconsistent PCM extension length")
      }
    }
    return { channels, rate, extensible: false, }
  }
  guard encoding == 65534 && n >= 40 else {
    raise BadRender("requires integer PCM or PCM WAVE_FORMAT_EXTENSIBLE")
  }
  guard u16le(b, i + 16) == n - 18 && u16le(b, i + 18) == 16 else {
    raise BadRender("unsupported WAVE extensible valid bits")
  }
  // KSDATAFORMAT_SUBTYPE_PCM uses little-endian GUID fields in a RIFF file.
  guard tag(
    b,
    i + 24,
    b"\x01\x00\x00\x00\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71",
  ) else {
    raise BadRender("WAVE extensible subformat is not PCM")
  }
  { channels, rate, extensible: true, }
}

///|
pub fn open_pcm(file : Bytes) -> Pcm raise RenderError {
  guard file.length() >= 12 && file.length() <= 268435456 else {
    raise BadRender("WAV input size outside 12 B..256 MiB")
  }
  guard tag(file, 0, b"RIFF") && tag(file, 8, b"WAVE") else {
    raise BadRender("not a little-endian RIFF WAVE file")
  }
  guard chunk_size(file, 4) == file.length() - 8 else {
    raise BadRender("RIFF declared size differs from file length")
  }
  let mut at = 12
  let mut fmt : PcmFormat? = None
  let mut data = -1
  let mut data_len = 0
  let mut unknown = 0
  while at < file.length() {
    guard file.length() - at >= 8 else {
      raise BadRender("partial RIFF chunk header")
    }
    let n = chunk_size(file, at + 4)
    let p = at + 8
    guard n <= file.length() - p else {
      raise BadRender("chunk outside RIFF body")
    }
    if tag(file, at, b"fmt ") {
      guard fmt is None else { raise BadRender("duplicate fmt chunk") }
      fmt = Some(parse_format(file, p, n))
    } else if tag(file, at, b"data") {
      guard data < 0 else {
        raise BadRender("multiple PCM data chunks not supported")
      }
      data = p
      data_len = n
    } else {
      unknown += 1
      guard unknown <= 65536 else {
        raise BadRender("too many auxiliary chunks")
      }
    }
    at = p + n
    if (n & 1) == 1 {
      guard at < file.length() else { raise BadRender("missing RIFF pad byte") }
      at += 1
    }
  }
  guard fmt is Some(f) else { raise BadRender("missing fmt chunk") }
  guard data >= 0 && data_len % (f.channels * 2) == 0 else {
    raise BadRender("missing or partial PCM frame data")
  }
  {
    file,
    offset: data,
    channels: f.channels,
    sample_rate: f.rate,
    frames: data_len / (f.channels * 2),
    extensible: f.extensible,
    ancillary_chunks: unknown,
  }
}

///|
fn Pcm::sample_unchecked(self : Pcm, frame : Int32, channel : Int32) -> Int32 {
  let u = u16le(self.file, self.offset + (frame * self.channels + channel) * 2)
  if u >= 32768 {
    u - 65536
  } else {
    u
  }
}

///|
pub fn Pcm::sample(
  self : Pcm,
  frame : Int32,
  channel : Int32,
) -> Int32 raise RenderError {
  guard frame >= 0 &&
    frame < self.frames &&
    channel >= 0 &&
    channel < self.channels else {
    raise BadRender("sample index outside PCM")
  }
  self.sample_unchecked(frame, channel)
}

///|
fn Pcm::window(
  self : Pcm,
  first : Int32,
  count : Int32,
) -> Int32 raise RenderError {
  guard first >= 0 && first <= self.frames else {
    raise BadRender("first frame outside recording")
  }
  if count == -1 {
    return self.frames - first
  }
  guard count >= 0 && count <= self.frames - first else {
    raise BadRender("window outside recording")
  }
  count
}

///|
/// Statistics in normalized full-scale units, one channel at a time. Endpoint
/// samples are rail hits, which alone do not prove upstream clipping.
pub(all) struct Levels {
  count : Int32
  minimum : Int32?
  maximum : Int32?
  peak_frame : Int32?
  mean : Double
  rms : Double
  peak : Double
  rail_hits : Int32
  dc_removed_rms : Double
}

///|
pub fn Pcm::levels(
  self : Pcm,
  first : Int32,
  count : Int32,
  channel : Int32,
) -> Levels raise RenderError {
  let n = self.window(first, count)
  guard channel >= 0 && channel < self.channels else {
    raise BadRender("unknown PCM channel")
  }
  if n == 0 {
    return {
      count: 0,
      minimum: None,
      maximum: None,
      peak_frame: None,
      mean: 0.0,
      rms: 0.0,
      peak: 0.0,
      rail_hits: 0,
      dc_removed_rms: 0.0,
    }
  }
  let mut low = 32767
  let mut high = -32768
  let mut largest = -1
  let mut peak_at = first
  let mut total = 0L
  let mut squares = 0L
  let mut rails = 0
  for i = 0; i < n; i = i + 1 {
    let x = self.sample_unchecked(first + i, channel)
    if x < low {
      low = x
    }
    if x > high {
      high = x
    }
    let mag = if x < 0 { -x } else { x }
    if mag > largest {
      largest = mag
      peak_at = first + i
    }
    total += x.to_int64()
    squares += (x * x).to_int64()
    if x == -32768 || x == 32767 {
      rails += 1
    }
  }
  let mean = total.to_double() / n.to_double() / 32768.0
  let power = squares.to_double() / n.to_double() / 1073741824.0
  {
    count: n,
    minimum: Some(low),
    maximum: Some(high),
    peak_frame: Some(peak_at),
    mean,
    rms: power.sqrt(),
    peak: largest.to_double() / 32768.0,
    rail_hits: rails,
    dc_removed_rms: (power - mean * mean).max(0.0).sqrt(),
  }
}
