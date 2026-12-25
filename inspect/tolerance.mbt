// Ported from crates/engine/src/cmd/tolerance_stack.rs (`inspect.tolerance_stack`): how far a row
// of sizes with their tolerances, and the coats on them, may add up. By their limits, by the root
// of the sum of squares, and by drawing them at random (the same for the same seed everywhere).
// After Chase and Greenwood, Design Issues in Mechanical Tolerance Analysis (1988), and Fischer,
// Mechanical Tolerance Stackup and Analysis (2nd ed., 2011); the error function is formula 7.1.26
// of Abramowitz and Stegun, Handbook of Mathematical Functions (1964).

///|
const MOST_SIZES : Int32 = 256

///|
const MOST_TRIALS : Int32 = 500000

///|
/// How many standard deviations a tolerance may stand for.
const MOST_SIGMA : Double = 12.0

///|
const MOST_COATS : Int32 = 16

///|
/// How a size is spread over its tolerance.
#derive(Eq, @debug.Debug)
pub(all) enum Spread {
  Normal
  Uniform
  Triangular
}

///|
/// A coat on some of the surfaces that make a size.
pub(all) struct Coat {
  thickness : Double
  tolerance : Double
  surfaces : Int32
  /// Whether the size grows by it; else it takes from the gap.
  adds : Bool
}

///|
/// One size of the row, in mm.
pub(all) struct StackedSize {
  name : String
  nominal : Double
  /// How far it may be over and, below 0, under.
  plus : Double
  minus : Double
  /// 1 for a size that opens the gap, -1 for one that closes it, or another factor.
  sign : Double
  coat : Coat?
  spread : Spread
  /// How many standard deviations the tolerance stands for where the spread is normal.
  sigmas : Double
}

///|
/// A size that opens the gap, normally spread, its tolerance three standard deviations.
pub fn StackedSize::plain(name : String, nominal : Double) -> StackedSize {
  {
    name,
    nominal,
    plus: 0.0,
    minus: 0.0,
    sign: 1.0,
    coat: None,
    spread: Normal,
    sigmas: 3.0,
  }
}

///|
/// What one size does to the gap.
pub struct SizeShare {
  /// The middle of what it adds, with its coat.
  mean : Double
  /// Half of what it may be off, and the standard deviation.
  half : Double
  deviation : Double
  coat : Double
  /// Its part of the variance, from 0 to 1.
  share : Double
}

///|
/// Drawn at random.
pub struct Drawn {
  trials : Int32
  seed : UInt64
  mean : Double
  deviation : Double
  least : Double
  most : Double
  /// The sizes under which 1, 5, 50, 95 and 99 of 100 lie.
  parts : (Double, Double, Double, Double, Double)
  /// How many were under the smallest gap.
  bound : Int32
}

///|
pub struct ToleranceStack {
  /// The gap by the sizes as named, without the coats and with them.
  bare : Double
  nominal : Double
  /// What the coats add to it.
  coats : Double
  least_gap : Double
  /// The gap in the middle of all the tolerances.
  mean : Double
  /// The furthest it may be from there.
  half : Double
  deviation : Double
  /// The standard deviations `limits` is out by.
  sigmas : Double
  /// How probable a gap under the smallest is, for a normal spread.
  binding : Double
  drawn : Drawn
  /// In the order of the sizes.
  shares : Array[SizeShare]
}

///|
/// The least and the greatest gap there can be.
pub fn ToleranceStack::worst(self : ToleranceStack) -> (Double, Double) {
  (self.mean - self.half, self.mean + self.half)
}

///|
/// The gap within `sigmas` standard deviations.
pub fn ToleranceStack::limits(self : ToleranceStack) -> (Double, Double) {
  let by = self.sigmas * self.deviation
  (self.mean - by, self.mean + by)
}

///|
priv struct Drawing {
  mut state : UInt64
}

///|
/// SplitMix64.
fn Drawing::next(self : Drawing) -> UInt64 {
  self.state = self.state + 0x9E3779B97F4A7C15UL
  let z = self.state
  let z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  let z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
/// Evenly between 0 and 1, neither of them.
fn Drawing::even(self : Drawing) -> Double {
  ((self.next() >> 11).to_double() + 0.5) / 9007199254740992.0
}

///|
fn Drawing::off(
  self : Drawing,
  spread : Spread,
  half : Double,
  deviation : Double,
) -> Double {
  if half == 0.0 {
    return 0.0
  }
  match spread {
    Normal => {
      let a = self.even()
      let b = self.even()
      (-2.0 * @det.ln(a)).sqrt() * @det.cos(TAU * b) * deviation
    }
    Uniform => (2.0 * self.even() - 1.0) * half
    Triangular => {
      let a = self.even()
      let b = self.even()
      (a + b - 1.0) * half
    }
  }
}

///|
/// How probable it is that a normally spread size is under `z` standard deviations.
fn under(z : Double) -> Double {
  let x = -z / 2.0.sqrt()
  let far = x.abs()
  let t = 1.0 / (1.0 + 0.3275911 * far)
  let sum = t *
    (
      0.254829592 +
      t *
      (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429)))
    )
  let tail = sum * @det.exp(-far * far)
  let both = if x >= 0.0 { tail } else { 2.0 - tail }
  let p = 0.5 * both
  if p > 1.0 {
    1.0
  } else {
    p.fmax(0.0)
  }
}

///|
/// The size under which this part of the sorted ones lies.
fn part_of(sorted : Array[Double], q : Double) -> Double {
  let at = q * (sorted.length() - 1).to_double()
  let i = at.to_int()
  let a = sorted[i]
  if i + 1 < sorted.length() {
    a + (at - i.to_double()) * (sorted[i + 1] - a)
  } else {
    a
  }
}

///|
/// The gap that is left by a row of sizes, and whether it falls under `least_gap`.
pub fn tolerance_stack(
  sizes : Array[StackedSize],
  least_gap~ : Double = 0.0,
  sigmas~ : Double = 3.0,
  trials~ : Int32 = 10000,
  seed~ : UInt64 = 42UL,
) -> ToleranceStack raise Refused {
  if sizes.is_empty() || sizes.length() > MOST_SIZES {
    raise Refused("Give 1 to \{MOST_SIZES} sizes.")
  }
  if !least_gap.is_finite() {
    raise Refused("The smallest gap must be a number.")
  }
  let sound_sigmas = (x : Double) => x > 0.0 && x <= MOST_SIGMA
  if !sound_sigmas(sigmas) {
    raise Refused("The standard deviations must be above 0 and at most 12.")
  }
  if trials < 1 || trials > MOST_TRIALS {
    raise Refused("Draw 1 to \{MOST_TRIALS} times.")
  }
  let mut bare = 0.0
  let mut coats = 0.0
  let mut mean = 0.0
  let mut half = 0.0
  let mut variance = 0.0
  // For each size: half its own tolerance and half its coat's, and their deviations.
  let bands = []
  let shares = []
  for size in sizes {
    let wrong = (why : String) => raise Refused("\{size.name}: \{why}")
    let coat = size.coat.unwrap_or({
      thickness: 0.0,
      tolerance: 0.0,
      surfaces: 0,
      adds: false,
    })
    if size.name.trim().is_empty() {
      raise Refused("A size needs a name.")
    }
    if !size.nominal.is_finite() {
      wrong("the size must be a number.")
    }
    if !size.plus.is_finite() ||
      !size.minus.is_finite() ||
      size.minus > size.plus {
      wrong("the lower limit must be no more than the upper one.")
    }
    if !size.sign.is_finite() || size.sign == 0.0 {
      wrong("the factor must be a number other than 0.")
    }
    if !sound_sigmas(size.sigmas) {
      wrong("the standard deviations must be above 0 and at most 12.")
    }
    if !coat.thickness.is_finite() ||
      !(coat.tolerance >= 0.0 && coat.tolerance <= coat.thickness) {
      wrong("the coat's tolerance must be from 0 to its thickness.")
    }
    if coat.surfaces < 0 || coat.surfaces > MOST_COATS {
      wrong("a coat is on 0 to \{MOST_COATS} surfaces.")
    }
    let deviation = (half : Double) => {
      match size.spread {
        Normal => half / size.sigmas
        Uniform => half / 3.0.sqrt()
        Triangular => half / 6.0.sqrt()
      }
    }
    let n = coat.surfaces.to_double()
    // With 0 added, no part is a negative nought.
    let shift = (if coat.adds { size.sign } else { -size.sign.abs() }) *
      (n * coat.thickness) +
      0.0
    let own_half = 0.5 * (size.plus - size.minus)
    let coat_half = size.sign.abs() * n * coat.tolerance
    let (own, coated) = (deviation(own_half), deviation(coat_half))
    let middle = size.sign * (size.nominal + 0.5 * (size.plus + size.minus)) +
      shift +
      0.0
    let most = size.sign.abs() * own_half + coat_half
    let v = size.sign * own * (size.sign * own) + coated * coated
    bare += size.sign * size.nominal
    coats += shift
    mean += middle
    half += most
    variance += v
    bands.push((own_half, own, coat_half, coated))
    shares.push({
      mean: middle,
      half: most,
      deviation: v.sqrt(),
      coat: shift,
      share: v,
    })
  }
  let nominal = bare + coats
  if ![nominal, mean, half, variance].iter().all(x => x.is_finite()) {
    raise Refused("The sizes are too large.")
  }
  let deviation = variance.sqrt()
  let draw = Drawing::{ state: seed, }
  let drawn = []
  let mut sum = 0.0
  let mut bound = 0
  for _ in 0..<trials {
    let mut gap = mean
    for i, size in sizes {
      let (own_half, own, coat_half, coated) = bands[i]
      let a = draw.off(size.spread, own_half, own)
      let b = draw.off(size.spread, coat_half, coated)
      gap += size.sign * a + b
    }
    if gap < least_gap {
      bound += 1
    }
    sum += gap
    drawn.push(gap)
  }
  let n = trials.to_double()
  let middle = sum / n
  let squares = drawn.fold(init=0.0, (s, x) => s + (x - middle) * (x - middle))
  drawn.sort()
  {
    bare,
    nominal,
    coats,
    least_gap,
    mean,
    half,
    deviation,
    sigmas,
    binding: if deviation > 0.0 {
      under((least_gap - mean) / deviation)
    } else if mean < least_gap {
      1.0
    } else {
      0.0
    },
    drawn: {
      trials,
      seed,
      mean: middle,
      deviation: if trials > 1 {
        (squares / (n - 1.0)).sqrt()
      } else {
        0.0
      },
      least: drawn[0],
      most: drawn[drawn.length() - 1],
      parts: (
        part_of(drawn, 0.01),
        part_of(drawn, 0.05),
        part_of(drawn, 0.5),
        part_of(drawn, 0.95),
        part_of(drawn, 0.99),
      ),
      bound,
    },
    shares: shares.map(s => {
      ..s,
      share: if variance > 0.0 {
        s.share / variance
      } else {
        0.0
      },
    }),
  }
}
