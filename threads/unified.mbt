// Unified threads: sizes in ten-thousandths of an inch, threads per inch in hundredths.

///|
let unc_numbers : ReadOnlyArray[(Int32, Int32)] = [
  (1, 64),
  (2, 56),
  (3, 48),
  (4, 40),
  (5, 40),
  (6, 32),
  (8, 32),
  (10, 24),
  (12, 24),
]

///|
let unf_numbers : ReadOnlyArray[(Int32, Int32)] = [
  (0, 80),
  (1, 72),
  (2, 64),
  (3, 56),
  (4, 48),
  (5, 44),
  (6, 40),
  (8, 36),
  (10, 32),
  (12, 28),
]

///|
/// The sizes of UNC in sixteenths of an inch.
let unc_sizes : ReadOnlyArray[Int32] = [
  4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 44, 48, 52, 56,
  60, 64,
]

///|
let unf_sizes : ReadOnlyArray[Int32] = [
  4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 22, 24,
]

///|
/// Hundredths of a thread per inch from a size in sixteenths up.
let unc_steps : ReadOnlyArray[(Int32, Int32)] = [
  (4, 2000),
  (5, 1800),
  (6, 1600),
  (7, 1400),
  (8, 1300),
  (9, 1200),
  (10, 1100),
  (12, 1000),
  (14, 900),
  (16, 800),
  (18, 700),
  (22, 600),
  (28, 500),
  (32, 450),
  (40, 400),
]

///|
let unf_steps : ReadOnlyArray[(Int32, Int32)] = [
  (4, 2800),
  (5, 2400),
  (7, 2000),
  (9, 1800),
  (12, 1600),
  (14, 1400),
  (16, 1200),
]

///|
/// From a size in ten-thousandths up.
let unef_steps : ReadOnlyArray[(Int32, Int32)] = [
  (2160, 3200),
  (4375, 2800),
  (5625, 2400),
  (7500, 2000),
  (10625, 1800),
]

///|
/// The threads per inch of the constant pitch series with their sizes, from and to.
let un_ranges : ReadOnlyArray[(Int32, Int32, Int32)] = [
  (400, 25000, 60000),
  (600, 13750, 60000),
  (800, 10000, 60000),
  (1200, 5625, 60000),
  (1600, 3750, 60000),
  (2000, 2500, 30000),
  (2800, 2160, 15000),
  (3200, 1380, 10000),
]

///|
fn number_size(units : Int32) -> Int32? {
  let n = (units - 600) / 130
  if units >= 600 && (units - 600) % 130 == 0 && n <= 12 {
    Some(n)
  } else {
    None
  }
}

///|
/// The hundredths of threads per inch a graded series has at a size.
fn graded(series : Series, units : Int32) -> Int32? {
  let of = (
    numbers : ReadOnlyArray[(Int32, Int32)],
    sizes : ReadOnlyArray[Int32],
    steps : ReadOnlyArray[(Int32, Int32)],
  ) => {
    if number_size(units) is Some(n) {
      for row in numbers {
        if row.0 == n {
          return Some(row.1 * 100)
        }
      }
      return None
    }
    if units % 625 == 0 && sizes.contains(units / 625) {
      step(steps, units / 625)
    } else {
      None
    }
  }
  match series {
    Unc => of(unc_numbers, unc_sizes, unc_steps)
    Unf => of(unf_numbers, unf_sizes, unf_steps)
    Unef =>
      if units == 2160 ||
        (units % 625 == 0 && units / 625 >= 4 && units / 625 <= 27) {
        step(unef_steps, units)
      } else {
        None
      }
    _ => None
  }
}

///|
fn is_constant_pitch(units : Int32, tpi : Int32) -> Bool {
  let k = units / 625
  let in_grid = [1380, 1640, 1900, 2160].contains(units) ||
    (
      units % 625 == 0 &&
      ((k >= 4 && k <= 32) || (k >= 34 && k <= 96 && k % 2 == 0))
    )
  in_grid && un_ranges.any(r => r.0 == tpi && units >= r.1 && units <= r.2)
}

///|
fn unified(series : Series, units : Int32, tpi : Int32) -> Thread {
  let symbol = match series {
    Unc => "UNC"
    Unf => "UNF"
    Unef => "UNEF"
    Un => "UN"
    _ => "UNS"
  }
  let per_inch = if tpi % 100 == 50 {
    "\{tpi / 100} 1/2"
  } else {
    decimal(tpi.to_int64(), 2)
  }
  {
    series,
    designation: "\{size_label(units)}-\{per_inch} \{symbol}",
    class: None,
    left_hand: false,
    major: units.to_double() / 10000.0 * MM_PER_INCH,
    pitch: 100.0 / tpi.to_double() * MM_PER_INCH,
    starts: 1,
  }
}

///|
/// `#10`, `5/8`, `1 1/8`, `0.390`.
fn size_label(units : Int32) -> String {
  if number_size(units) is Some(n) {
    return "#\{n}"
  }
  if units % 625 != 0 {
    let text = decimal(units.to_int64(), 4)
    let places = match text.find(".") {
      Some(i) => text.length() - i - 1
      None => return text + ".000"
    }
    return if places < 3 { text + "0".repeat(3 - places) } else { text }
  }
  let whole = units / 10000
  let mut a = units / 625 % 16
  let mut b = 16
  while a > 0 && a % 2 == 0 {
    a /= 2
    b /= 2
  }
  if a == 0 {
    whole.to_string()
  } else if whole == 0 {
    "\{a}/\{b}"
  } else {
    "\{whole} \{a}/\{b}"
  }
}

///|
/// The sizes of a graded series, from the smallest; not those of the constant pitches.
fn unified_sizes(series : Series) -> Array[Thread]? {
  if !(series is (Unc | Unf | Unef)) {
    return None
  }
  let sizes = Array::makei(13, n => 600 + 130 * n)
  for k in 4..<=64 {
    sizes.push(625 * k)
  }
  let out = []
  for units in sizes {
    if graded(series, units) is Some(tpi) {
      out.push(unified(series, units, tpi))
    }
  }
  Some(out)
}
