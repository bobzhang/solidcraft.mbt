// The sizes of ISO metric (M) and Unified screw threads: what a designation names, which size
// fits a shaft or a hole, and the groove between its teeth. Ported from
// `solidcore/crates/solidcore-threads/src/threads/` (`catalogue.rs`, `metric.rs`,
// `unified.rs`, `tap_drills.rs`) and the messages of `crates/doc/src/thread_forms.rs`. The
// tables are those of ISO 261 and ASME B1.1 as that crate lists them.
//
// The other families (pipe, trapezoidal, Acme, MJ, Whitworth, custom, …) are `NotCovered`, as
// is choosing a Unified size for a hole, which takes a table of drills.

///|
pub(all) suberror Unread {
  /// The original refuses it with these words.
  Refused(String)
  /// The original may know it; this package does not.
  NotCovered(String)
}

///|
/// A series of threads.
#derive(Eq, @debug.Debug)
pub(all) enum Series {
  Coarse
  Fine
  Unc
  Unf
  Unef
  Un
  Uns
}

///|
/// A series by its key in a design, `None` for those of the other families.
pub fn Series::from_key(key : String) -> Series? {
  match key {
    "iso_metric_coarse" => Some(Coarse)
    "iso_metric_fine" => Some(Fine)
    "unc" => Some(Unc)
    "unf" => Some(Unf)
    "unef" => Some(Unef)
    "un_constant_pitch" => Some(Un)
    "uns" => Some(Uns)
    _ => None
  }
}

///|
/// The name messages give it.
pub fn Series::name(self : Series) -> String {
  match self {
    Coarse => "ISO metric coarse (M)"
    Fine => "ISO metric fine (M)"
    Unc => "UNC"
    Unf => "UNF"
    Unef => "UNEF"
    Un => "UN constant pitch"
    Uns => "UNS special sizes"
  }
}

///|
pub fn Series::is_metric(self : Series) -> Bool {
  self is (Coarse | Fine)
}

///|
/// A thread: its sizes in millimetres.
#derive(Eq, @debug.Debug)
pub(all) struct Thread {
  series : Series
  /// The size alone, as the catalogue writes it: `M8`, `M8x1`, `1/4-20 UNC`.
  designation : String
  /// The tolerance class written after the size.
  class : String?
  left_hand : Bool
  major : Double
  pitch : Double
  starts : Int32
}

///|
const PITCH_DEPTH : Double = 1.082532

///|
const ROOT_DEPTH : Double = 1.226869

///|
const MM_PER_INCH : Double = 25.4

///|
fn metric(series : Series, hundredths : Int32, pitch : Int32) -> Thread {
  let d = hundredths.to_int64() * 10000L
  let p = pitch.to_int64() * 10000L
  {
    series,
    designation: if series is Coarse {
      "M\{decimal(d, 6)}"
    } else {
      "M\{decimal(d, 6)}x\{decimal(p, 6)}"
    },
    class: None,
    left_hand: false,
    major: hundredths.to_double() / 100.0,
    pitch: pitch.to_double() / 100.0,
    starts: 1,
  }
}

///|
/// A number held as `units` of ten to the minus `places`, without zeros after its last digit.
fn decimal(units : Int64, places : Int32) -> String {
  let mut one = 1L
  for _ in 0..<places {
    one *= 10L
  }
  let part = units % one
  if part == 0L {
    return (units / one).to_string()
  }
  let mut digits = part.to_string()
  digits = "0".repeat(places - digits.length()) + digits
  while digits.has_suffix("0") {
    digits = digits[:digits.length() - 1].to_owned()
  }
  "\{units / one}.\{digits}"
}

///|
/// The diameters of ISO 261 below 85 mm, in hundredths; from there every 5 mm up to 300.
let small_diameters : ReadOnlyArray[Int32] = [
  100, 110, 120, 140, 160, 180, 200, 220, 250, 300, 350, 400, 450, 500, 550, 600,
  700, 800, 900, 1000, 1100, 1200, 1400, 1500, 1600, 1700, 1800, 2000, 2200, 2400,
  2500, 2600, 2700, 2800, 3000, 3200, 3300, 3500, 3600, 3800, 3900, 4000, 4200, 4500,
  4800, 5000, 5200, 5500, 5600, 5800, 6000, 6200, 6400, 6500, 6800, 7000, 7200, 7500,
  7600, 7800, 8000, 8200,
]

///|
/// The coarse pitch from a diameter up, hundredths.
let coarse_steps : ReadOnlyArray[(Int32, Int32)] = [
  (100, 25),
  (140, 30),
  (160, 35),
  (200, 40),
  (220, 45),
  (300, 50),
  (350, 60),
  (400, 70),
  (450, 75),
  (500, 80),
  (600, 100),
  (800, 125),
  (1000, 150),
  (1200, 175),
  (1400, 200),
  (1800, 250),
  (2400, 300),
  (3000, 350),
  (3600, 400),
  (4200, 450),
  (4800, 500),
  (5600, 550),
  (6400, 600),
]

///|
/// The diameters up to 68 mm without a coarse pitch.
let no_coarse : ReadOnlyArray[Int32] = [
  550, 1500, 1700, 2500, 2600, 2800, 3200, 3500, 3800, 4000, 5000, 5500, 5800, 6200,
  6500,
]

///|
/// Each fine pitch with the diameters it is on, from and to.
let fine_ranges : ReadOnlyArray[(Int32, Int32, Int32)] = [
  (20, 100, 180),
  (25, 200, 220),
  (35, 250, 350),
  (50, 400, 550),
  (75, 600, 1100),
  (100, 800, 3000),
  (125, 1000, 1400),
  (150, 1200, 8000),
  (200, 1800, 15000),
  (300, 3000, 25000),
  (400, 4200, 30000),
  (600, 7000, 30000),
  (800, 12500, 30000),
]

///|
/// Diameters with one fine pitch only.
let fine_alone : ReadOnlyArray[(Int32, Int32)] = [
  (2600, 150),
  (3500, 150),
  (3800, 150),
  (7800, 200),
  (8200, 200),
]

///|
/// Pairs the ranges have and the standard has not.
let fine_holes : ReadOnlyArray[(Int32, Int32)] = [
  (1100, 125),
  (3200, 300),
  (5000, 400),
  (7500, 600),
]

///|
fn step(table : ReadOnlyArray[(Int32, Int32)], at : Int32) -> Int32? {
  let mut out = None
  for row in table {
    if at >= row.0 {
      out = Some(row.1)
    }
  }
  out
}

///|
fn is_iso_diameter(d : Int32) -> Bool {
  small_diameters.contains(d) ||
  (d >= 8500 && d <= 30000 && (d - 8500) % 500 == 0)
}

///|
fn is_coarse(d : Int32, p : Int32) -> Bool {
  is_iso_diameter(d) &&
  d <= 6800 &&
  !no_coarse.contains(d) &&
  step(coarse_steps, d) == Some(p)
}

///|
fn is_fine(d : Int32, p : Int32) -> Bool {
  if !is_iso_diameter(d) {
    return false
  }
  for alone in fine_alone {
    if alone.0 == d {
      return alone.1 == p
    }
  }
  fine_ranges.any(r => r.0 == p && d >= r.1 && d <= r.2) &&
  !fine_holes.contains((d, p)) &&
  !(p == 800 && d % 1000 != 0 && d != 12500)
}

///|
/// The sizes of a metric series, by diameter and then from the coarsest pitch.
fn metric_sizes(series : Series) -> Array[Thread] {
  let diameters = small_diameters.iter().to_array()
  for d = 8500; d <= 30000; d = d + 500 {
    diameters.push(d)
  }
  let out = []
  for d in diameters {
    if series is Coarse {
      if step(coarse_steps, d) is Some(p) && is_coarse(d, p) {
        out.push(metric(Coarse, d, p))
      }
    } else {
      for i in 0..<fine_ranges.length() {
        let p = fine_ranges[fine_ranges.length() - 1 - i].0
        if is_fine(d, p) {
          out.push(metric(Fine, d, p))
        }
      }
    }
  }
  out
}

///|
/// The radii the thread spans on a shaft or in a hole, inner and outer.
pub fn Thread::span(self : Thread, internal : Bool) -> (Double, Double) {
  let depth = if internal { PITCH_DEPTH } else { ROOT_DEPTH }
  if self.series.is_metric() {
    return ((self.major - depth * self.pitch) / 2.0, self.major / 2.0)
  }
  // An inch thread's sizes are worked out in inches.
  let inch = self.major / MM_PER_INCH
  let pitch = self.pitch / MM_PER_INCH
  ((inch - depth * pitch) * MM_PER_INCH / 2.0, self.major / 2.0)
}

///|
/// The drill of an ISO metric hole by the rule of ISO 2306: the diameter less the pitch, which
/// is rounded to a tenth from half a millimetre up, a tie to the even one.
fn Thread::drill(self : Thread) -> Double {
  let d = (self.major * 100.0).round().to_int()
  let p = (self.pitch * 100.0).round().to_int()
  let p = if p < 50 {
    p
  } else {
    let tenths = p / 10
    let rest = p % 10
    if rest > 5 || (rest == 5 && tenths % 2 == 1) {
      (tenths + 1) * 10
    } else {
      tenths * 10
    }
  }
  (d - p).to_double() / 100.0
}

///|
/// The thread nearest to `d` by the number `of` gives, the first on a tie.
fn nearest(
  threads : Array[Thread],
  d : Double,
  of : (Thread) -> Double,
) -> Thread? {
  let mut best = None
  let mut away = @double.infinity
  for t in threads {
    let off = (of(t) - d).abs()
    if off < away {
      away = off
      best = Some(t)
    }
  }
  best
}

///|
/// The size of a series that a shaft or a hole of diameter `d` takes: a shaft the nearest
/// major diameter, a hole the size it is drawn at or else the nearest drill (`by_drill`: the
/// drill alone, as older designs have it). `None` outside the series' sizes.
pub fn fit(
  series : Series,
  d : Double,
  internal~ : Bool,
  by_drill~ : Bool,
) -> Thread? raise Unread {
  fit_among(series, d, internal, by_drill, None)
}

///|
fn fit_among(
  series : Series,
  d : Double,
  internal : Bool,
  by_drill : Bool,
  also : Thread?,
) -> Thread? raise Unread {
  if !(d > 0.0 && d < @double.infinity) {
    return None
  }
  let listed = if series.is_metric() {
    metric_sizes(series)
  } else {
    guard unified_sizes(series) is Some(listed) else {
      raise NotCovered("choosing a size of \{series.name()}")
    }
    listed
  }
  let mut largest = 0.0
  for t in listed {
    largest = fmax(largest, t.major)
  }
  if d > largest {
    if series is Coarse {
      // The sizes beyond, each with its coarsest pitch.
      let mut last = largest
      for t in metric_sizes(Fine) {
        if t.major > last {
          listed.push(t)
          last = t.major
        }
      }
    } else if !series.is_metric() {
      raise NotCovered("choosing a Unified size beyond the series")
    }
  }
  if also is Some(t) && !listed.contains(t) {
    listed.push(t)
  }
  let mut lo = @double.infinity
  let mut hi = 0.0
  for t in listed {
    let (a, b) = t.span(internal)
    lo = fmin(lo, 2.0 * a)
    hi = fmax(hi, 2.0 * b)
  }
  if !(d >= lo && d <= hi) {
    return None
  }
  if !internal {
    return nearest(listed, d, t => t.major)
  }
  if !by_drill {
    for t in listed {
      if (t.major - d).abs() <= 1.0e-6 {
        return Some(t)
      }
    }
  }
  if !series.is_metric() {
    raise NotCovered("choosing a Unified size for a hole by its drill")
  }
  nearest(listed, d, Thread::drill)
}

///|
/// Whether a shaft or a hole of diameter `d` takes the thread: within a pitch of its sizes, or
/// with no size of the series nearer.
pub fn Thread::fits(
  self : Thread,
  internal~ : Bool,
  d : Double,
) -> Bool raise Unread {
  if !(d > 0.0 && d < @double.infinity) {
    return false
  }
  let within = if internal {
    let (inner, outer) = self.span(true)
    d >= 2.0 * inner - self.pitch && d <= 2.0 * outer + self.pitch
  } else {
    (d - self.major).abs() <= self.pitch
  }
  within ||
  (match
    fit_among(
      self.series,
      d,
      internal,
      false,
      Some({ ..self, class: None, left_hand: false, starts: 1, }),
    ) {
    Some(t) => (t.major - self.major).abs() <= 1.0e-9
    None => false
  })
}

///|
fn fmin(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn fmax(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}
