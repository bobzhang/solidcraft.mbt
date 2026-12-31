// What a weld's settings may be, checked in the original's order and with its words.

///|
pub let types : ReadOnlyArray[String] = [
  "fillet", "butt", "edge", "plug", "spot", "seam", "stud", "surfacing", "tack",
]

///|
pub let grooves : ReadOnlyArray[String] = [
  "square", "v", "bevel", "u", "j", "y", "hy", "x", "k", "uu", "jj",
]

///|
/// Grooves that a round face makes beside a flat one, or beside another round one.
pub let flare_grooves : ReadOnlyArray[String] = ["flare_bevel", "flare_v"]

///|
pub let roots : ReadOnlyArray[String] = [
  "as_welded", "melt_through", "backing_run", "backing_permanent", "backing_removable",
]

///|
/// The roots that lie on a backing strip.
pub let backing_roots : ReadOnlyArray[String] = [
  "backing_permanent", "backing_removable",
]

///|
/// ISO 6947 main positions.
pub let positions : ReadOnlyArray[String] = [
  "PA", "PB", "PC", "PD", "PE", "PF", "PG", "PH", "PJ", "PK",
]

///|
/// Standards whose levels B, C and D a weld's quality names, as in `ISO 5817-C`.
pub let quality_standards : ReadOnlyArray[String] = [
  "ISO 5817", "ISO 10042", "ISO 13919-1", "ISO 13919-2",
]

///|
pub let ndt_methods : ReadOnlyArray[String] = ["VT", "PT", "MT", "UT", "RT"]

///|
pub let symbol_standards : ReadOnlyArray[String] = [
  "iso2553_2019_a", "iso2553_2019_b", "aws_a2_4_2020",
]

///|
/// The deviations a weld has a tolerance for.
pub let deviations : ReadOnlyArray[String] = [
  "gap", "overlap", "tilt", "drift", "toe", "misalignment", "convexity", "concavity",
]

///|
const LEAST_SIZE = 1.0e-6

///|
const MOST_SIZE = 100000.0

///|
/// The sizes a weld of a type takes.
pub fn size_keys(weld_type : String) -> ReadOnlyArray[String] {
  match weld_type {
    "fillet" => ["a", "z", "z1", "z2", "h", "h2", "s"]
    "butt" => ["h", "s", "t", "a", "z", "w"]
    "edge" => ["w", "h", "c", "s"]
    "seam" => ["w", "l", "s"]
    "plug" => ["h", "e"]
    "spot" => ["d", "e", "n", "o"]
    "stud" => ["d", "e"]
    "surfacing" => ["t", "w", "n"]
    "tack" => ["l", "e", "n"]
    _ => []
  }
}

///|
let known_sizes : ReadOnlyArray[String] = [
  "a", "z", "z1", "z2", "h", "h2", "s", "d", "w", "t", "l", "e", "n", "o",
]

///|
fn is_size(v : Double) -> Bool {
  v >= LEAST_SIZE && v <= MOST_SIZE
}

///|
fn is_whole(v : Double) -> Bool {
  v.trunc() == v
}

///|
/// One plain line of at most `most` bytes that isn't blank.
fn plain(name : String, text : String?, most : Int32) -> Unit raise Refused {
  if text is Some(text) &&
    (trimmed(text) == "" || bytes(text) > most || !is_plain_line(text)) {
    refuse("\{name} must be one plain line of at most \{most} bytes")
  }
}

///|
/// ISO 4063 numbers, each with a variant or not (131-D), joined by + for a hybrid.
pub fn is_process(process : String) -> Bool {
  let digits = (n : StringView) => {
    n.length() is (1..<=3) && n.iter().all(c => c is ('0'..<='9'))
  }
  bytes(process) <= 32 &&
  process
  .split("+")
  .all(part => {
    match part.split_once("-") {
      Some((n, variant)) =>
        digits(n) &&
        variant.length() is (1..<=3) &&
        variant.iter().all(c => c is ('A'..<='Z'))
      None => digits(part)
    }
  })
}

///|
/// The source ids its points have.
pub fn Settings::sources(self : Settings) -> Array[Source] {
  let sources = []
  for _, group in self.picks {
    for pick in group {
      if pick.source is Some(source) {
        sources.push(source)
      }
    }
  }
  sources
}

///|
/// Refuses settings no weld may be saved with.
pub fn Settings::check(self : Settings) -> Unit raise Refused {
  let s = self
  if !types.contains(s.weld_type) {
    refuse("unknown weld type")
  }
  if !["standard", "flat", "convex", "concave"].contains(s.face) {
    refuse("unknown weld face")
  }
  if (s.corners != "" && !corner_ways.contains(s.corners)) ||
    s.corners_at.length() > MOST_PICKS ||
    s.corners_at.any(c => !corner_ways.contains(c.corners) || !c.at.is_finite()) {
    refuse("unknown corner shape")
  }
  if s.face2 is Some(face) && !["flat", "convex", "concave"].contains(face) {
    refuse("unknown weld face")
  }
  if s.weld_type != "fillet" && (s.face2 is Some(_) || s.size.contains("h2")) {
    refuse("the second half's face belongs to a fillet weld")
  }
  s.check_sizes()
  s.check_picks()
  s.check_names()
  s.check_type()
  s.check_data()
  s.check_lengths()
  if s.other_settings() is Some(other) {
    other.check() catch {
      e => refuse("other side: \{e.message()}")
    }
  }
  if [s.density, s.overlap].any(v => v is Some(v) && !is_size(v)) {
    refuse("density and overlap must be finite and between 1e-6 and 100000")
  }
  for name, v in s.tolerances {
    if !deviations.contains(name) || !(v >= 0.0 && v <= MOST_SIZE) {
      refuse(
        "tolerances need known deviation keys and finite values between 0 and 100000",
      )
    }
  }
}

///|
fn Settings::check_sizes(self : Settings) -> Unit raise Refused {
  let keys = size_keys(self.weld_type)
  for name, _ in self.size {
    if !keys.contains(name) {
      refuse(
        "`size.\{name}` is not a size of a \{self.weld_type} weld: give \{keys.iter().join(", ")}",
      )
    }
  }
  if (self.size.is_empty() && self.weld_type != "edge") ||
    self.size.length() > known_sizes.length() ||
    self.size.values().any(v => !is_size(v)) {
    refuse(
      "size values must be between 1e-6 and 100000 mm with known size keys",
    )
  }
}

///|
fn Settings::check_picks(self : Settings) -> Unit raise Refused {
  let s = self
  let mut picked = 0
  for _, group in s.picks {
    picked += group.length()
  }
  if s.picks.keys().any(k => !pick_groups.contains(k)) || picked > MOST_PICKS {
    refuse("invalid weld pick groups or too many picks")
  }
  for _, group in s.picks {
    for pick in group {
      pick.check()
    }
  }
  if s.path is Some(path) {
    path.check()
    // A seam along a guide sketch keeps the picks that name its sheets.
    if s.weld_type != "seam" && picked > 0 {
      refuse(
        "a floating weld's path takes the place of its picks: give one or the other",
      )
    }
  } else if s.angle is Some(_) ||
    s.flip_up ||
    s.root_face is Some(_) ||
    s.root_radius is Some(_) ||
    (s.weld_type == "butt" && s.size.contains("t")) {
    refuse(
      "an angle, an up flip and a groove's thickness t, root face and radius belong to a floating weld (with a path)",
    )
  }
  if (s.root_face is Some(c) && c != 0.0 && !is_size(c)) ||
    (s.root_radius is Some(r) && !is_size(r)) {
    refuse(
      "a groove's root face must be 0 or more and its root radius over 0, at most 100000 mm",
    )
  }
  if s.angle is Some(a) && !(a > 0.0 && a < 180.0) {
    refuse("a floating weld's angle is over 0 and under 180 degrees")
  }
  if s.symbol_look is Some(look) {
    look.check()
  }
  for group, picks in s.picks {
    if (group != "point" || s.weld_type != "spot") &&
      picks.any(p => p.source is Some(_)) {
      refuse("a source id belongs to a spot weld's point")
    }
  }
  let seen : Set[Source] = Set([])
  for source in s.sources() {
    if seen.contains(source) {
      refuse("the source id \{source.shown()} is on two points")
    }
    seen.insert(source)
  }
}

///|
fn Settings::check_names(self : Settings) -> Unit raise Refused {
  let s = self
  let ends : ReadOnlyArray[String] = ["square", "tapered", "rounded"]
  let named : Array[(String, String, ReadOnlyArray[String])] = [
    ("symbol_standard", s.symbol_standard, symbol_standards),
    (
      "groove",
      s.groove,
      if flare_grooves.contains(s.groove) {
        flare_grooves
      } else {
        grooves
      },
    ),
    ("penetration", s.penetration, ["full", "partial"]),
    ("root", s.root, roots),
    ("tack_mode", s.tack_mode, ["pitch", "count", "points"]),
    ("side", s.side, ["arrow", "other"]),
    ("ends", s.ends, ends),
    ("last_end", s.last_end.unwrap_or("square"), ends),
    (
      "spot_look",
      s.spot_look,
      ["marks", "ball", "marks_ball", "marks_pin", "pin", "dent"],
    ),
    ("reference_plane", s.reference_plane, ["sketch"]),
  ]
  for item in named {
    let (name, value, allowed) = item
    if !allowed.contains(value) {
      refuse("unknown \{name}")
    }
  }
  let one_face = (group : Array[Pick]) => {
    group is [{ point: None, edge: None, index: Some(_), .. }]
  }
  if s.picks.get("backing") is Some(backing) &&
    (
      s.weld_type != "butt" ||
      !backing_roots.contains(s.root) ||
      !one_face(backing)
    ) {
    refuse(
      "a backing pick is one face of a butt weld with a backing strip root",
    )
  }
  if s.picks.get("start") is Some(start) && !one_face(start) {
    refuse("a start pick is one face")
  }
}

///|
/// What each type asks of its sizes and passes.
fn Settings::check_type(self : Settings) -> Unit raise Refused {
  let s = self
  let size = s.size
  if s.weld_type == "butt" && (s.penetration == "partial") != size.contains("s") {
    refuse("partial penetration requires s; full penetration omits s")
  }
  if s.weld_type == "spot" {
    // Without an inset the spots are where they were clicked.
    let fits = if size.contains("o") {
      s.picks.get("line") is Some([_, ..]) &&
      (match (size.get("e"), size.get("n")) {
        (Some(_), None) => true
        (None, Some(n)) => is_whole(n) && n >= 1.0 && n <= 10000.0
        _ => false
      })
    } else {
      !size.contains("n")
    }
    if !fits {
      refuse(
        "a row of spots needs its inset o, its edge in `line` and one of e or n (a whole number from 1 to 10000); spots without a row take no n",
      )
    }
  }
  if s.weld_type == "tack" {
    let fits = size.contains("l") &&
      (match s.tack_mode {
        "pitch" => size.contains("e") && !size.contains("n")
        "count" =>
          size.get("n") is Some(n) && is_whole(n) && !size.contains("e")
        "points" => size.length() == 1
        _ => false
      })
    if !fits {
      refuse("tack sizes must match its mode; n must be a positive integer")
    }
  }
  if !s.passes.is_empty() {
    if !["fillet", "butt", "edge", "plug", "surfacing"].contains(s.weld_type) {
      refuse(
        "pass layouts are for fillet, butt, edge, plug and surfacing welds",
      )
    }
    if s.passes.length() > 20 || s.passes.any(n => n == 0 || n > 20) {
      refuse(
        "a pass layout of no layers or too many, or a layer of no passes or too many",
      )
    }
  }
  if s.pass_height is Some(h) && !(h > 0.0 && h <= MOST_SIZE) {
    refuse("pass height must be finite, over 0 and at most 100000 mm")
  }
  if s.root_gap is Some(gap) && !(gap >= 0.0 && gap <= MOST_SIZE) {
    refuse("root gap must be finite and between 0 and 100000 mm")
  }
}

///|
/// The manufacturing data.
fn Settings::check_data(self : Settings) -> Unit raise Refused {
  let s = self
  if s.process is Some(p) && !is_process(p) {
    refuse(
      "process must be ISO 4063 numbers of 1-3 digits, each with an optional variant (131-D), joined by + for a hybrid",
    )
  }
  if s.position is Some(p) && !positions.contains(p) {
    refuse("unknown welding position")
  }
  if s.quality is Some(quality) &&
    !(quality.rev_split_once("-") is Some((standard, "B" | "C" | "D")) &&
    quality_standards.contains(standard.to_owned())) {
    refuse("quality must be a known standard and level, e.g. ISO 5817-C")
  }
  plain("wps", s.wps, 64)
  plain("tail_text", s.tail_text, 256)
  plain("filler", s.filler, 128)
  if s.treatment is Some(t) {
    plain("pre-heat", t.preheat, 64)
    plain("post-weld heat treatment", t.pwht, 128)
    if t is { preheat: None, pwht: None, low_hydrogen: false, } {
      refuse(
        "treatment needs a pre-heat, a post-weld heat treatment or low hydrogen",
      )
    }
  }
  if s.ndt is Some(ndt) {
    plain("ndt note", ndt.note, 256)
    let mut fits = !(ndt.methods.is_empty() && ndt.note is None)
    for name, extent in ndt.methods {
      if !ndt_methods.contains(name) || !(extent > 0.0 && extent <= 100.0) {
        fits = false
      }
    }
    if !fits {
      refuse(
        "ndt needs a method or a note; methods VT, PT, MT, UT, RT with an extent above 0 and at most 100 %",
      )
    }
  }
}

///|
/// Where along its joint it lies, and its lengths.
fn Settings::check_lengths(self : Settings) -> Unit raise Refused {
  let s = self
  if s.spans is Some(spans) {
    spans.check()
  }
  if s.stretch is Some((a, b)) && !(0.0 <= a && a < b && b <= 1.0) {
    refuse("a stretch is a start and an end, 0 <= start < end <= 1")
  }
  if s.nugget_depth is Some(f) &&
    (s.weld_type != "seam" || !(f > 0.0 && f < 1.0)) {
    refuse("a nugget depth is a seam weld's, over 0 and under 1")
  }
  if s.extent is Some((from, length)) &&
    !(from >= 0.0 && from <= MOST_SIZE && is_size(length)) {
    refuse(
      "a weld's From/To is a start of 0 or more and a positive length, finite",
    )
  }
  // A tack's or a spot's are the tacks or spots left out.
  if !s.sections.is_empty() &&
    s.spans is None &&
    !(s.weld_type is ("tack" | "spot")) {
    refuse("sections are lengths of an intermittent weld: give it spans")
  }
  for k, section in s.sections {
    let shape = (end : String?) => {
      end is (None | Some("square" | "tapered" | "rounded"))
    }
    if !(section.number is (1..<=10000)) ||
      (section.start is Some(v) && !(v >= 0.0 && v <= MOST_SIZE)) ||
      (section.length is Some(v) && !is_size(v)) ||
      !shape(section.ends) ||
      !shape(section.last_end) ||
      s.sections[:k].any(o => {
        o.number == section.number && o.other_side == section.other_side
      }) {
      refuse(
        "a section needs a number 1..=10000 named once per side, a start of 0 or more and a positive length, finite, and ends square, tapered or rounded",
      )
    }
  }
}

///|
/// The other side's weld as a weld of its own, on the arrow side's picks.
fn Settings::other_settings(self : Settings) -> Settings? {
  guard self.other_side is Some(o) else { return None }
  let picks = self.picks.copy()
  if o.weld_type != self.weld_type {
    // The arrow side's group names the joint of the other side too.
    for names in [("line", "groove"), ("groove", "line")] {
      if !picks.contains(names.1) && picks.get(names.0) is Some(group) {
        picks[names.1] = group
      }
    }
  }
  if o.weld_type != "butt" {
    picks.remove("backing")
  }
  let names = picks.keys().to_array()
  names.sort()
  let sorted : Map[String, Array[Pick]] = Map([])
  for name in names {
    sorted[name] = picks[name]
  }
  Some({
    ..self,
    weld_type: o.weld_type,
    groove: o.groove,
    penetration: o.penetration,
    face: o.face,
    size_by_leg: o.size_by_leg,
    size: o.size,
    face2: None,
    different_halves: false,
    both_sides: false,
    side: "other",
    other_side: None,
    picks: sorted,
  })
}

///|
/// A weld on both sides whose sides differ, as two welds: the arrow side's and the other's. The
/// all-around mark is the symbol's alone. `None`: both sides are the same weld.
pub fn Settings::sides_apart(self : Settings) -> (Settings, Settings)? {
  guard self.both_sides && self.other_settings() is Some(other) else {
    return None
  }
  Some(
    (
      {
        ..self,
        both_sides: false,
        side: "arrow",
        other_side: None,
        all_around: false,
      },
      { ..other, all_around: false, },
    ),
  )
}
