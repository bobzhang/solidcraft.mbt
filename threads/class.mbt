// Tolerance classes: which a thread takes, and the limits of size ISO 965-1 gives a metric one
// (`metric.rs`, `metric/iso965.rs`): its tables follow a rule, with the cells it prints
// otherwise listed here as there.

///|
/// A class of ISO 965-1: a position (`e` to `h` for shafts, `G` and `H` for holes) and the
/// grades of the pitch diameter and of the crest diameter.
priv struct Class {
  position : Char
  pitch_grade : Int32
  crest_grade : Int32
}

///|
fn Class::is_internal(self : Class) -> Bool {
  self.position is ('G' | 'H')
}

///|
/// A class by its name; `6g6g` is read as `6g`.
fn Class::from_name(name : StringView) -> Class? {
  let chars = name.to_array()
  let (g2, l2, g1, l1) = match chars {
    [g, l] => (g, l, g, l)
    [g2, l2, g1, l1] => (g2, l2, g1, l1)
    _ => return None
  }
  guard l1 == l2 && g1.is_ascii_digit() && g2.is_ascii_digit() else {
    return None
  }
  let pitch_grade = g2.to_int() - '0'
  let crest_grade = g1.to_int() - '0'
  let good = match l1 {
    'G' | 'H' =>
      pitch_grade >= 4 &&
      pitch_grade <= 8 &&
      crest_grade >= 4 &&
      crest_grade <= 8
    'e' | 'f' | 'g' | 'h' =>
      pitch_grade >= 3 && pitch_grade <= 9 && crest_grade is (4 | 6 | 8)
    _ => false
  }
  if good {
    Some({ position: l1, pitch_grade, crest_grade, })
  } else {
    None
  }
}

///|
fn Class::name(self : Class) -> String {
  if self.pitch_grade == self.crest_grade {
    "\{self.pitch_grade}\{self.position}"
  } else {
    "\{self.pitch_grade}\{self.position}\{self.crest_grade}\{self.position}"
  }
}

///|
/// A grade and a letter, once or twice.
fn has_class_shape(text : String) -> Bool {
  match text.to_array() {
    [a, b] => a.is_ascii_digit() && b.is_ascii_alphabetic()
    [a, b, c, d] =>
      a.is_ascii_digit() &&
      b.is_ascii_alphabetic() &&
      c.is_ascii_digit() &&
      d.is_ascii_alphabetic()
    _ => false
  }
}

///|
fn not_a_class(class : String) -> String {
  "`\{class}` is not an ISO 965-1 tolerance class: a shaft takes e, f, g or h, such as 6g, 4h or 5g6g (pitch diameter grade 3 to 9, then major diameter grade 4, 6 or 8); a hole takes G or H, such as 6H or 5H6H (grades 4 to 8); a class the same for both diameters is written once (6g, not 6g6g)"
}

///|
/// The pitches of the tables of ISO 965-1, hundredths.
let table_pitches : ReadOnlyArray[Int32] = [
  20, 25, 30, 35, 40, 45, 50, 60, 70, 75, 80, 100, 125, 150, 175, 200, 250, 300,
  350, 400, 450, 500, 550, 600, 800,
]

///|
/// The ranges of diameters, over and up to, with the pitches each has a row for.
let ranges : ReadOnlyArray[(Int32, Int32, ReadOnlyArray[Int32])] = [
  (99, 140, [20, 25, 30]),
  (140, 280, [20, 25, 35, 40, 45]),
  (280, 560, [35, 50, 60, 70, 75, 80]),
  (560, 1120, [75, 100, 125, 150]),
  (1120, 2240, [100, 125, 150, 175, 200, 250]),
  (2240, 4500, [100, 150, 200, 300, 350, 400, 450]),
  (4500, 9000, [150, 200, 300, 400, 500, 550, 600]),
  (9000, 18000, [200, 300, 400, 600, 800]),
  (18000, 35500, [300, 400, 600, 800]),
]

///|
/// The deviations printed other than the rule has them, micrometres.
let printed_deviations : ReadOnlyArray[(Int32, Char, Double)] = [
  (45, 'f', -35.0),
  (50, 'e', -50.0),
  (60, 'e', -53.0),
  (60, 'f', -36.0),
  (75, 'G', 22.0),
  (75, 'e', -56.0),
  (75, 'g', -22.0),
  (80, 'f', -38.0),
  (125, 'f', -42.0),
  (150, 'f', -45.0),
  (175, 'f', -48.0),
  (200, 'f', -52.0),
  (250, 'f', -58.0),
  (350, 'f', -70.0),
  (800, 'G', 100.0),
  (800, 'g', -100.0),
]

///|
/// The preferred numbers R40 of ISO 3, from 100.
let r40 : ReadOnlyArray[Int32] = [
  100, 106, 112, 118, 125, 132, 140, 150, 160, 170, 180, 190, 200, 212, 224, 236,
  250, 265, 280, 300, 315, 335, 355, 375, 400, 425, 450, 475, 500, 530, 560, 600,
  630, 670, 710, 750, 800, 850, 900, 950,
]

///|
/// The numbers below 100 as the tables print them, with two digits.
let two_digits : ReadOnlyArray[(Int32, Int32)] = [
  (106, 105),
  (112, 110),
  (118, 120),
  (132, 130),
  (212, 210),
  (224, 220),
  (236, 240),
  (265, 260),
  (315, 320),
  (335, 340),
  (355, 360),
  (375, 380),
  (425, 420),
  (475, 480),
]

///|
/// Ten to the `n` times a whole number of at most four digits, rounded once.
fn scaled(digits : Int32, n : Int32) -> Double {
  let mut ten = 1.0
  for _ in 0..<n.abs() {
    ten *= 10.0
  }
  if n < 0 {
    digits.to_double() / ten
  } else {
    digits.to_double() * ten
  }
}

///|
/// Step `k` of the numbers: step 0 is 1, step 40 is 10. Only steps from 0 up are met here.
fn r40_value(k : Int32) -> Double {
  scaled(r40[k % 40], k / 40 - 2)
}

///|
/// The step nearest by ratio; `x` is from 1 up.
fn r40_step(x : Double) -> Int32? {
  guard x >= 1.0 && x < 1.0e6 else { return None }
  let mut k = 0
  while r40_value(k + 1) <= x {
    k += 1
  }
  if x >= (r40_value(k) * r40_value(k + 1)).sqrt() {
    Some(k + 1)
  } else {
    Some(k)
  }
}

///|
fn r40_printed(k : Int32) -> Double? {
  guard k >= 0 else { return None }
  let mut digits = r40[k % 40]
  if k < 80 {
    for row in two_digits {
      if row.0 == digits {
        digits = row.1
        break
      }
    }
  }
  Some(scaled(digits, k / 40 - 2))
}

///|
/// The deviation, the tolerance of the crest and that of the pitch diameter, micrometres:
/// `None` where the standard gives none, or only the original's rule for pitches of no table.
fn Class::tolerances(
  self : Class,
  major : Double,
  pitch : Double,
) -> (Double, Double, Double)? {
  let q = (pitch * 100.0).round().to_int()
  guard (q.to_double() / 100.0 - pitch).abs() < 1.0e-9 &&
    table_pitches.contains(q) else {
    return None
  }
  let p = q.to_double() / 100.0
  let internal = self.is_internal()
  let printed = {
    let mut found = None
    for row in printed_deviations {
      if row.0 == q && row.1 == self.position {
        found = Some(row.2)
      }
    }
    found
  }
  let deviation = match (printed, self.position) {
    (Some(d), _) => d
    (None, 'h' | 'H') => 0.0
    (None, letter) => {
      let (a, from) = match letter {
        'e' => (50.0, 50)
        'f' => (30.0, 35)
        _ => (15.0, 0)
      }
      guard q >= from &&
        r40_step(a + 11.0 * p) is Some(k) &&
        r40_printed(k) is Some(v) else {
        return None
      }
      if letter == 'G' {
        v
      } else {
        -v
      }
    }
  }
  // The finest pitch a grade is given at.
  let from = (grade : Int32, of_pitch : Bool) => {
    match (internal, grade) {
      (true, 5) => 25
      (true, 6) => 30
      (true, 7) => 50
      (false, 7) if of_pitch => 35
      (_, 8 | 9) => 80
      _ => 0
    }
  }
  guard q >= from(self.crest_grade, false) && q >= from(self.pitch_grade, true) else {
    return None
  }
  let crest = if !internal {
    180.0 * @det.powf(p, 2.0 / 3.0) - 3.15 / p.sqrt()
  } else if p < 1.0 {
    433.0 * p - 190.0 * @det.powf(p, 1.22)
  } else {
    230.0 * @det.powf(p, 0.7)
  }
  let shift = match (internal, q) {
    (true, 25) | (false, 75) => -1
    (true, 50 | 250) | (false, 400) => 1
    (false, 800) if self.crest_grade == 8 => 1
    _ => 0
  }
  guard r40_step(crest) is Some(k) &&
    r40_printed(k + 4 * (self.crest_grade - 6) + shift) is Some(crest) else {
    return None
  }
  let mut range = None
  for row in ranges {
    if row.0.to_double() / 100.0 < major && major <= row.1.to_double() / 100.0 {
      range = Some(row)
      break
    }
  }
  guard range is Some((over, up_to, pitches)) else { return None }
  if (over, q, internal, self.pitch_grade) == (2240, 100, true, 8) {
    return None
  }
  let middle = (over.to_double() / 100.0 * (up_to.to_double() / 100.0)).sqrt()
  let raw = 90.0 * @det.powf(p, 0.4) * @det.powf(middle, 0.1)
  let shift = if !pitches.contains(q) {
    0
  } else {
    match (over, q) {
      (280, 50) | (4500, 500) => -1
      (18000, 300) => 1
      _ => 0
    }
  }
  guard r40_step(raw) is Some(k) &&
    r40_printed(
      k + 4 * (self.pitch_grade - 6) + (if internal { 5 } else { 0 }) + shift,
    )
    is Some(pitch_tolerance) else {
    return None
  }
  Some((deviation, crest, pitch_tolerance))
}

///|
/// `x` to three decimals as its exact value rounds, a tie to the even one.
fn to_micrometre(x : Double) -> Double {
  let n = (x * 1000.0).floor()
  // The exact sign of 1000 x - (n + 1/2).
  let past = @det.fma(x, 1000.0, -(n + 0.5))
  let n = if past > 0.0 || (past == 0.0 && n % 2.0 != 0.0) {
    n + 1.0
  } else {
    n
  }
  n / 1000.0
}

///|
/// The limits of the crest and of the pitch diameter, least and most, and the one limit of the
/// root, millimetres.
priv struct Limits {
  crest : (Double, Double)
  pitch : (Double, Double)
  root : Double
}

///|
fn Class::limits(self : Class, d : Double, p : Double) -> Limits? {
  guard self.tolerances(d, p) is Some((deviation, crest, pitch)) else {
    return None
  }
  let d2 = d - 0.649519 * p
  let d1 = d - PITCH_DEPTH * p
  let at = (x : Double, um : Double) => to_micrometre(x + um / 1000.0)
  Some(
    if self.is_internal() {
      {
        crest: (at(d1, deviation), at(d1, deviation + crest)),
        pitch: (at(d2, deviation), at(d2, deviation + pitch)),
        root: at(d, deviation),
      }
    } else {
      {
        crest: (at(d, deviation - crest), at(d, deviation)),
        pitch: (at(d2, deviation - pitch), at(d2, deviation)),
        root: at(d1, deviation),
      }
    },
  )
}

///|
/// The classes a thread takes on a side, as messages list them.
fn Thread::offered(self : Thread, internal : Bool) -> Array[String] {
  let names = if self.series.is_metric() {
    if internal {
      ["4H", "5G", "5H", "6G", "6H", "7G", "7H", "8G", "8H"]
    } else {
      [
        "3h4h", "4g", "4h", "5g4g", "5g6g", "5h4h", "5h6h", "6e", "6f", "6g", "6h",
        "7e6e", "7g6g", "7h6h", "8e", "8g", "9e8e", "9g8g",
      ]
    }
  } else if internal {
    ["1B", "2B", "3B"]
  } else {
    ["1A", "2A", "3A"]
  }
  if self.series.is_metric() {
    names.filter(name => {
      Class::from_name(name) is Some(c) &&
      c.limits(self.major, self.pitch) is Some(_)
    })
  } else if self.series is (Unc | Unf) {
    names
  } else {
    names.filter(name => !name.has_prefix("1"))
  }
}

///|
/// Refuses a class the thread does not take on this side.
pub fn Thread::check_class(
  self : Thread,
  class : String,
  internal~ : Bool,
) -> Unit raise Unread {
  if self.series is (Un | Uns) ||
    (
      self.series.is_metric() &&
      self.offered(internal).is_empty() &&
      self.offered(!internal).is_empty()
    ) {
    raise NotCovered("the classes of the thread `\{self.designation}`")
  }
  let offered = self.offered(internal)
  if offered.contains(class) {
    return
  }
  if self.series.is_metric() &&
    Class::from_name(class) is Some(c) &&
    c.name() == class &&
    c.is_internal() == internal {
    if c.limits(self.major, self.pitch) is Some(_) {
      return
    }
    raise NotCovered("the class \{class} of the thread `\{self.designation}`")
  }
  let place = if internal { "in a hole" } else { "on a shaft" }
  let list = if offered.length() > 1 {
    let last = offered.length() - 1
    "\{offered[:last].to_owned().join(", ")} or \{offered[last]}"
  } else {
    offered.join("")
  }
  let mut why = if offered.is_empty() {
    "`\{self.designation}` \{place} takes no tolerance class"
  } else {
    "`\{self.designation}` \{place} takes class \{list}, not \{shown(class)}"
  }
  if self.offered(!internal).contains(class) {
    let (other, this) = if internal {
      ("external", "hole")
    } else {
      ("internal", "shaft")
    }
    why = if self.series.is_metric() {
      let needs = if internal {
        "G or H, such as 6H or 5H6H"
      } else {
        "e, f, g or h, such as 6g or 5g6g"
      }
      "\{why}; ISO 965-1 class \{class} is for an \{other} thread; this \{this} needs \{needs} (uppercase for a hole, lowercase for a shaft)"
    } else {
      "\{why}; Unified class \{class} is for an \{other} thread; this \{this} needs \{list} (ASME B1.1)"
    }
  }
  raise Refused(why)
}
