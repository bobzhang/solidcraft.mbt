// Whether a thread size built from parameters would be a thread itself: `M8` is a size, not
// a parameter called `M8`. Ported from `is_literal_thread_size` in
// `crates/doc/src/params.rs`, which asks the thread catalogue
// (`solidcore/crates/solidcore-threads/src/threads/catalogue.rs`, `read_as_written`).
//
// The catalogue is not ported. It is only asked about words expressions that name a
// parameter, and of those only a single word can be a thread: no designation has a `+`
// before a letter, or quotes or brackets around names. So this knows the designations that
// are spelled as a parameter is, a letter first, then letters and digits: `M8`, `M8x1`,
// `MJ6x1`, `Tr40x7`, `S50x8`, `Sq40x7`, `Rd40`, `Pg21`, `G1A`, `BA6`, `M8x1STI`,
// `Custom20x2x60`, each with `LH` after it. All others have a point before a digit, a
// hyphen, a slash or a space, or start with a digit. A path (`M8.x1`) is read too, as the
// catalogue takes a point after a number.
//
// Left out: numbers written with ten digits or more by zeros before them (`M0000000008`),
// which the catalogue reads for some families.

///|
/// The longest designation, in characters.
const MAX_DESIGNATION : Int32 = 64

///|
/// Whether a words expression that names a parameter is a thread size all the same.
fn is_literal_thread_size(text : String) -> Bool {
  let text = trim(text)
  if text.length() > MAX_DESIGNATION || !@expr.parameter_path(text) {
    return false
  }
  // Letters beyond ASCII are in no designation.
  if !text
    .iter()
    .all(c => c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '.') {
    return false
  }
  let upper = text.to_owned().to_upper()
  // A left-hand thread.
  let upper = upper.strip_suffix("LH").unwrap_or(upper)
  is_metric(upper) ||
  is_metric_insert(upper) ||
  is_pipe(upper) ||
  is_trapezoidal(upper) ||
  is_buttress(upper) ||
  is_square(upper) ||
  is_knuckle(upper) ||
  is_conduit(upper) ||
  is_association(upper) ||
  is_custom(upper)
}

///|
/// The whole number a text of up to `most` digits is.
fn digits(text : StringView, most : Int32) -> Int32? {
  if text.is_empty() ||
    text.length() > most ||
    !text.iter().all(c => c.is_ascii_digit()) {
    return None
  }
  Some(@string.parse_int(text)) catch {
    _ => None
  }
}

///|
/// A length above zero in millimetres (`fixed` in `catalogue.rs`). It is whole here: a
/// point can only be the last character, as no name has a digit after a point.
fn length(text : StringView) -> Int32? {
  match digits(text.strip_suffix(".").unwrap_or(text), 9) {
    Some(0) => None
    found => found
  }
}

///|
/// The last value of a table of steps that has started at `x`.
fn[T] step(table : ReadOnlyArray[(Int32, T)], x : Int32) -> T? {
  let mut out = None
  for row in table {
    if x >= row.0 {
      out = Some(row.1)
    }
  }
  out
}

///|
/// The whole diameters in millimetres with an ISO coarse pitch
/// (`Series::Coarse` in `metric.rs`).
let coarse_diameters : ReadOnlyArray[Int32] = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20, 22, 24, 27, 30, 33, 36,
  39, 42, 45, 48, 52, 56, 60, 64, 68,
]

///|
/// `M8` with a coarse pitch, `M8x1` and `MJ8x1` with any that leaves a root, and `M8xPh2P1`
/// with several starts (`metric_spelled` in `catalogue.rs`, `basic` in `metric.rs`).
fn is_metric(text : StringView) -> Bool {
  let (rest, root) = if text.strip_prefix("MJ") is Some(rest) {
    (rest, 1.154701)
  } else if text.strip_prefix("M") is Some(rest) {
    (rest, 1.226869)
  } else {
    return false
  }
  guard rest.split_once("X") is Some((diameter, pitch)) else {
    return root == 1.226869 &&
      length(rest) is Some(d) &&
      coarse_diameters.contains(d)
  }
  let pitch = if pitch.strip_prefix("PH") is Some(starts) &&
    starts.split_once("P") is Some((lead, pitch)) {
    guard length(lead) is Some(lead) &&
      length(pitch) is Some(p) &&
      lead % p == 0 &&
      lead / p <= 8 else {
      return false
    }
    pitch
  } else {
    pitch
  }
  length(diameter) is Some(d) &&
  length(pitch) is Some(p) &&
  d <= 10000 &&
  d.to_double() - root * p.to_double() > 0
}

///|
/// The metric threads with a whole pitch that wire inserts are made for (`find_metric` in
/// `sti.rs`): diameter and pitch in millimetres.
let insert_sizes : ReadOnlyArray[(Double, Double)] = [
  (6, 1),
  (7, 1),
  (14, 2),
  (16, 2),
  (24, 3),
  (27, 3),
  (8, 1),
  (10, 1),
  (18, 2),
  (20, 2),
  (22, 2),
  (24, 2),
  (27, 2),
  (30, 2),
  (33, 2),
  (39, 2),
  (36, 3),
  (39, 3),
]

///|
/// `M8x1STI`.
fn is_metric_insert(text : StringView) -> Bool {
  guard text.strip_prefix("M") is Some(rest) &&
    rest.strip_suffix("STI") is Some(rest) &&
    rest.split_once("X") is Some((diameter, pitch)) &&
    float(diameter) is Some(d) &&
    float(pitch) is Some(p) else {
    return false
  }
  insert_sizes.contains((d, p))
}

///|
/// The number of a text such as `8` or `8E0`, which is read as a float there; of those a
/// name can hold only whole ones.
fn float(text : StringView) -> Double? {
  let (number, exponent) = text.split_once("E").unwrap_or((text, "0"))
  let number = number.strip_suffix(".").unwrap_or(number)
  guard !number.is_empty() &&
    number.iter().all(c => c.is_ascii_digit()) &&
    !exponent.is_empty() &&
    exponent.iter().all(c => c.is_ascii_digit()) else {
    return None
  }
  Some(@string.parse_double("\{number}e\{exponent}")) catch {
    _ => None
  }
}

///|
/// `G1`, `Rp2`, `BSPT1`, and `G1A` with a class: the whole inches that ISO 228-1 and ISO 7-1
/// have are 1 to 6 (`iso_pipe` in `catalogue.rs`).
fn is_pipe(text : StringView) -> Bool {
  for prefix in ["BSPP", "BSPT", "RP", "RC", "R", "G"] {
    if text.strip_prefix(prefix) is Some(size) {
      let size = if prefix is ("BSPP" | "G") {
        size.strip_suffix("A").unwrap_or(size.strip_suffix("B").unwrap_or(size))
      } else {
        size
      }
      return size is ['1'..<='6']
    }
  }
  false
}

///|
/// The diameters of the plan of ISO 2902 in millimetres: from, to and in steps of
/// (`PLAN_DIAMETERS` in `trapezoidal.rs`).
let plan_diameters : ReadOnlyArray[(Int32, Int32, Int32)] = [
  (8, 12, 1),
  (14, 52, 2),
  (55, 200, 5),
  (210, 300, 10),
]

///|
/// The middle one of the three pitches of a diameter from 22 mm (`PLAN_MIDDLE`).
let middle_pitches : ReadOnlyArray[(Int32, Int32)] = [
  (22, 5),
  (30, 6),
  (38, 7),
  (46, 8),
  (55, 9),
  (65, 10),
  (85, 12),
  (115, 14),
  (150, 16),
  (180, 18),
  (210, 20),
  (240, 22),
  (270, 24),
]

///|
/// The whole pitches of ISO 2902 (`PITCHES_UM`); it has one of 1.5 mm too.
let plan_pitches : ReadOnlyArray[Int32] = [
  2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 44,
]

///|
fn in_plan(diameter : Int32) -> Bool {
  plan_diameters.any(run => {
    let (from, to, by) = run
    diameter >= from && diameter <= to && (diameter - from) % by == 0
  })
}

///|
/// The clearance at the crest of a trapezoidal thread with a pitch, millimetres
/// (`CREST_CLEARANCE_UM`).
fn clearance(pitch : Int32) -> Double {
  if pitch <= 1 {
    0.15
  } else if pitch <= 5 {
    0.25
  } else if pitch <= 12 {
    0.5
  } else {
    1.0
  }
}

///|
/// `Tr40` with the pitch the plan prefers, and `Tr40x7` with any of the plan's pitches that
/// leaves a root (`plan_spelled` in `catalogue.rs`, `basic` in `trapezoidal.rs`).
fn is_trapezoidal(text : StringView) -> Bool {
  guard text.strip_prefix("TR") is Some(rest) else { return false }
  guard rest.split_once("X") is Some((diameter, pitch)) else {
    return length(rest) is Some(d) && in_plan(d)
  }
  length(diameter) is Some(d) &&
  length(pitch) is Some(p) &&
  d <= 355 &&
  plan_pitches.contains(p) &&
  d.to_double() > p.to_double() + 2.0 * clearance(p)
}

///|
/// What a metric buttress thread takes off its diameter for each millimetre of pitch, both
/// sides (`METRIC_ROOT_DEPTH` in `buttress.rs`).
const BUTTRESS_ROOT : Double = 1.73554

///|
/// `S50` with the pitch the plan prefers, where the series has it, and `S50x8` with any that
/// leaves a root (`plan_spelled` in `catalogue.rs`, `metric_basic` in `buttress.rs`).
fn is_buttress(text : StringView) -> Bool {
  guard text.strip_prefix("S") is Some(rest) else { return false }
  guard rest.split_once("X") is Some((diameter, pitch)) else {
    // 180 to 200 mm are held out of the series with the pitch of the plan, and 8 and 9 mm
    // are below it.
    return length(rest) is Some(d) &&
      in_plan(d) &&
      d >= 10 &&
      d != 11 &&
      !(d >= 180 && d <= 200)
  }
  length(diameter) is Some(d) &&
  length(pitch) is Some(p) &&
  d <= 10000 &&
  d.to_double() - BUTTRESS_ROOT * p.to_double() > 0
}

///|
/// `Sq40`, or `Sq40x7` with the one pitch each has (`from_designation` in `square.rs`).
fn is_square(text : StringView) -> Bool {
  guard text.strip_prefix("SQ") is Some(rest) else { return false }
  let (diameter, pitch) = match rest.split_once("X") {
    Some((diameter, pitch)) => (diameter, Some(pitch))
    None => (rest, None)
  }
  guard digits(diameter, 3) is Some(d) &&
    d >= 22 &&
    d <= 100 &&
    in_plan(d) &&
    !(d is (34 | 38 | 42 | 46)) else {
    return false
  }
  match pitch {
    None => true
    Some(pitch) =>
      digits(pitch, 3) is Some(p) && step(middle_pitches, d) == Some(p)
  }
}

///|
/// `Rd40`: a diameter of either series of DIN 405 that the catalogue does not hold out
/// (`series_of` and `in_catalogue` in `knuckle.rs`).
fn is_knuckle(text : StringView) -> Bool {
  guard text.strip_prefix("RD") is Some(rest) && digits(rest, 3) is Some(d) else {
    return false
  }
  let first = match d {
    8..<=12 => true
    14..<=32 => d % 2 == 0
    36..<=52 => d % 4 == 0
    55..<=100 => d % 5 == 0
    110..<=200 => d % 10 == 0
    _ => false
  }
  let second = match d {
    34..<=50 => (d - 34) % 4 == 0
    56..<=99 => (d % 10) is (2 | 8)
    105..<=195 => d % 10 == 5
    _ => false
  }
  (first || second) && d != 14 && d != 135
}

///|
/// `Pg21` (`SIZES` in `pg.rs`; that of 13.5 is no name).
fn is_conduit(text : StringView) -> Bool {
  text.strip_prefix("PG") is Some(rest) &&
  digits(rest, 2) is Some(7 | 9 | 11 | 16 | 21 | 29 | 36 | 42 | 48)
}

///|
/// `BA6`, which is 6 BA (`ba_number` in `whitworth.rs`).
fn is_association(text : StringView) -> Bool {
  text.strip_prefix("BA") is Some(rest) &&
  digits(rest, 3) is Some(number) &&
  number <= 25
}

///|
/// `Custom20x2x60`, the last number the angle of a V, and `CustomTr20x2` with another
/// profile (`from_designation` and `basic` in `custom.rs`).
fn is_custom(text : StringView) -> Bool {
  guard text.strip_prefix("CUSTOM") is Some(rest) else { return false }
  let mut size = 0
  while size < rest.length() && rest[size] >= 'A' && rest[size] <= 'Z' {
    size += 1
  }
  let profile = rest[:size].to_owned()
  let numbers = []
  for number in rest[size:].split("X") {
    guard custom_number(number) is Some(number) else { return false }
    numbers.push(number)
  }
  guard numbers is [d, p, .. angle] && d <= 10000 && p <= d else {
    return false
  }
  let d = d.to_double()
  let p = p.to_double()
  // The external and the internal minor diameter, which have to leave something.
  let (external, internal) = match (profile, angle) {
    ("", [angle]) => {
      guard angle >= 20 && angle <= 90 else { return false }
      let half = angle.to_double() * (@math.PI / 180.0) / 2.0
      let minor = d - 1.25 * (p / (2.0 * @det.tan(half)))
      (minor, minor)
    }
    ("TR", []) => (d - p - 2.0 * clearance(numbers[1]), d - p)
    ("ACME", []) => {
      let clearance = if 25.4 / p <= 10.0 { 0.020 } else { 0.010 }
      (d - p - clearance * 25.4, d - p)
    }
    ("S", []) => (d - BUTTRESS_ROOT * p, d - 1.5 * p)
    ("BUTT", []) => (d - 1.32542 * p, d - 1.2 * p)
    ("SQUARE", []) => (d - p, d - p)
    _ => return false
  }
  external > 0 && internal > 0
}

///|
/// A number above zero of a custom thread (`number` in `custom.rs`), which may have any
/// number of zeros before it. None when it is too large for any thread, too.
fn custom_number(text : StringView) -> Int32? {
  let text = text.strip_suffix(".").unwrap_or(text)
  let mut start = 0
  while start < text.length() && text[start] == '0' {
    start += 1
  }
  digits(text[start:], 9)
}
