///|
/// In-place radix-two transform. Positive inverse scaling is applied once.
/// Used to compute a linear autocorrelation via zero-padding to >= 2*N.
fn fft(
  re : FixedArray[Double],
  im : FixedArray[Double],
  inverse : Bool,
) -> Unit {
  let n = re.length()
  let mut j = 0
  for i = 1; i < n; i = i + 1 {
    let mut bit = n >> 1
    while (j & bit) != 0 {
      j = j ^ bit
      bit = bit >> 1
    }
    j = j ^ bit
    if i < j {
      let tr = re[i]
      re[i] = re[j]
      re[j] = tr
      let ti = im[i]
      im[i] = im[j]
      im[j] = ti
    }
  }
  let mut width = 2
  while width <= n {
    let angle = (if inverse { 6.283185307179586 } else { -6.283185307179586 }) /
      width.to_double()
    let cr = @math.cos(angle)
    let ci = @math.sin(angle)
    let half = width >> 1
    for start = 0; start < n; start = start + width {
      let mut wr = 1.0
      let mut wi = 0.0
      for k = 0; k < half; k = k + 1 {
        let a = start + k
        let b = a + half
        let old_r = re[a]
        let old_i = im[a]
        let pr = wr * re[b] - wi * im[b]
        let pi = wr * im[b] + wi * re[b]
        re[a] = old_r + pr
        im[a] = old_i + pi
        re[b] = old_r - pr
        im[b] = old_i - pi
        let next_r = wr * cr - wi * ci
        wi = wr * ci + wi * cr
        wr = next_r
      }
    }
    width = width << 1
  }
  if inverse {
    for i in 0..<n {
      re[i] /= n.to_double()
      im[i] /= n.to_double()
    }
  }
}

///|
pub(all) struct Tone {
  status : String
  hz : Double?
  periodicity : Double
  first_used : Int32
  frames_used : Int32
  rms_ac : Double
}

///|
/// Single sustained tone estimate. Reject near silence and windows with less
/// than three periods of the requested lowest pitch. The FFT produces every
/// overlap correlation; prefix squares give each lag's exact difference sum.
/// The cumulative-mean normalized difference reduces short-lag bias.
pub fn Pcm::tone(
  self : Pcm,
  first : Int32,
  count : Int32,
  channel : Int32,
  low : Double,
  high : Double,
) -> Tone raise RenderError {
  let requested = self.window(first, count)
  guard channel >= 0 && channel < self.channels else {
    raise BadRender("unknown PCM channel")
  }
  guard finite(low) &&
    finite(high) &&
    low >= 10.0 &&
    low < high &&
    high <= self.sample_rate.to_double() * 0.25 else {
    raise BadRender("require 10 Hz <= low < high <= sample_rate / 4")
  }
  let sr = self.sample_rate.to_double()
  let maxlag = @math.ceil(sr / low).to_int() + 1
  let n = requested.min(65536)
  let begin = first + (requested - n) / 2
  let base : Tone = {
    status: "insufficient-context",
    hz: None,
    periodicity: 0.0,
    first_used: begin,
    frames_used: n,
    rms_ac: 0.0,
  }
  if n < 3 * maxlag {
    return base
  }
  let levels = self.levels(begin, n, channel)
  if levels.dc_removed_rms < 0.0001 {
    return { ..base, status: "silence", rms_ac: levels.dc_removed_rms, }
  }
  let mut size = 1
  while size < 2 * n {
    size = size << 1
  }
  let re = FixedArray::make(size, 0.0)
  let im = FixedArray::make(size, 0.0)
  let sums = FixedArray::make(n + 1, 0.0)
  for i in 0..<n {
    let x = self.sample_unchecked(begin + i, channel).to_double() / 32768.0 -
      levels.mean
    re[i] = x
    sums[i + 1] = sums[i] + x * x
  }
  fft(re, im, false)
  for i in 0..<size {
    re[i] = re[i] * re[i] + im[i] * im[i]
    im[i] = 0.0
  }
  fft(re, im, true)
  let curve = FixedArray::make(maxlag + 1, 1.0)
  let mut running = 0.0
  for lag = 1; lag <= maxlag; lag = lag + 1 {
    let squared = (sums[n - lag] + sums[n] - sums[lag] - 2.0 * re[lag]).max(0.0)
    let difference = squared / (n - lag).to_double()
    running += difference
    curve[lag] = if running > 0.0 {
      difference * lag.to_double() / running
    } else {
      1.0
    }
  }
  let mut best = 1.0
  for k = 2; k < maxlag; k = k + 1 {
    let val = curve[k]
    let left = curve[k - 1]
    let right = curve[k + 1]
    if val < best {
      best = val
    }
    if val < 0.16 && val <= left && val < right {
      let denom = left + right - 2.0 * val
      let offset = if denom > 0.0 {
        ((left - right) / (2.0 * denom)).clamp(min=-0.5, max=0.5)
      } else {
        0.0
      }
      let f = sr / (k.to_double() + offset)
      if f > high {
        break
      }
      if f >= low {
        return {
          ..base,
          status: "pitched",
          hz: Some(f),
          periodicity: 1.0 - val,
          rms_ac: levels.dc_removed_rms,
        }
      }
    }
  }
  {
    ..base,
    status: "unpitched",
    periodicity: (1.0 - best).max(0.0),
    rms_ac: levels.dc_removed_rms,
  }
}
