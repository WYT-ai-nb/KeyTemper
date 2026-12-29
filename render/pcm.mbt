///|
/// Little-endian PCM16 RIFF/WAVE header with an already known frame count.
pub fn pcm_header(
  frames : Int32,
  channels : Int32,
  rate : Int32,
) -> Bytes raise RenderError {
  guard channels == 1 || channels == 2 else {
    raise BadRender("invalid channel count")
  }
  guard rate >= 8000 && rate <= 192000 else {
    raise BadRender("invalid sample rate")
  }
  guard frames >= 0 && frames <= (2147483647 - 44) / (channels * 2) else {
    raise BadRender("PCM size exceeds supported RIFF limit")
  }
  let size = frames * channels * 2
  let b = Buffer(capacity=44)
  b.write_bytesview(b"RIFF")
  b.write_int_le(36 + size)
  b.write_bytesview(b"WAVEfmt ")
  b.write_int_le(16)
  b.write_uint16_le(1U.to_uint16())
  b.write_uint16_le(channels.to_uint16())
  b.write_int_le(rate)
  b.write_int_le(rate * channels * 2)
  b.write_uint16_le((channels * 2).to_uint16())
  b.write_uint16_le(16U.to_uint16())
  b.write_bytesview(b"data")
  b.write_int_le(size)
  b.to_bytes()
}

///|
fn clipped(x : Double) -> Bool {
  x < -1.0 || x > 1.0
}

///|
fn quantize(x : Double) -> UInt16 {
  if x <= -1.0 {
    (-32768).to_uint16()
  } else if x >= 1.0 {
    (32767).to_uint16()
  } else if x >= 0.0 {
    @math.floor(x * 32767.0 + 0.5).to_int().to_uint16()
  } else {
    (-@math.floor(-x * 32768.0 + 0.5).to_int()).to_uint16()
  }
}
