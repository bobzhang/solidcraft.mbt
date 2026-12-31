// The symbol a weld's settings give.

///|
/// The symbol's tail: process, tack, quality, position, filler, procedure and note, in that order.
fn Settings::tail(self : Settings, tack : Bool) -> String? {
  let wps = match self.wps {
    Some(t) if trimmed(t) != "" => Some("WPS \{trimmed(t)}")
    _ => None
  }
  let parts = [
      self.process,
      if tack {
        Some(self.tack_note())
      } else {
        None
      },
      self.quality,
      self.position,
      self.filler,
      wps,
      self.tail_text,
    ]
    .filter_map(part => part.map(trimmed))
    .filter(part => part != "")
  if parts.is_empty() {
    return None
  }
  let tail = parts.join("/")
  if bytes(tail) <= LONGEST_TAIL {
    return Some(tail)
  }
  let cut = StringBuilder()
  let mut n = 0
  for c in tail {
    n += bytes(c.to_string())
    if n > LONGEST_TAIL {
      break
    }
    cut.write_char(c)
  }
  Some(cut.to_string())
}

///|
/// A tack weld's entry in the tail: its lengths as n × l (e), where e is the gap between them.
fn Settings::tack_note(self : Settings) -> String {
  let mm = (v : Double) => shown((v * 1000.0).round() / 1000.0)
  guard self.size.get("l") is Some(l) else { return "tack" }
  let count = match self.tack_mode {
    "count" => self.size.get("n").map(mm)
    "points" => self.picks.get("point").map(p => p.length().to_string())
    _ => None
  }
  let lengths = match count {
    Some(n) => "\{n}×\{mm(l)}"
    None => mm(l)
  }
  let gap = if self.tack_mode == "pitch" &&
    self.size.get("e") is Some(e) &&
    e - l > 0.0 {
    " (\{mm(e - l)})"
  } else {
    ""
  }
  "tack \{lengths}\{gap}"
}

///|
/// Spots that lie one after another at the same distance on one line: their count and that
/// distance.
pub fn Settings::spot_row(self : Settings) -> (UInt32, Double)? {
  // As even as sizes are typed.
  let even = 0.01
  guard self.picks.get("point") is Some(group) else { return None }
  let points = group.filter_map(p => p.point)
  let n = points.length()
  guard n >= 2 && n <= 65535 else { return None }
  let apart = (a : Point, b : Point) => {
    let (x, y, z) = (a.x - b.x, a.y - b.y, a.z - b.z)
    (x * x + y * y + z * z).sqrt()
  }
  let pitch = apart(points[0], points[1])
  for i in 1..<n {
    if (apart(points[i - 1], points[i]) - pitch).abs() > even {
      return None
    }
  }
  let whole = apart(points[0], points[n - 1])
  guard (whole - pitch * (n - 1).to_double()).abs() <= even && pitch > even else {
    return None
  }
  Some((n.reinterpret_as_uint(), pitch))
}

///|
/// Whether a fillet's two halves have faces of different shapes.
pub fn Settings::halves_differ(self : Settings) -> Bool {
  self.weld_type == "fillet" &&
  self.different_halves &&
  self.face2 is Some(face) &&
  face != self.face
}

///|
/// The elementary shape, and whether it is on both sides by itself.
fn Settings::kind(self : Settings) -> (Kind, Bool) raise Refused {
  // Without a process a spot or a seam is made by resistance, between the sheets.
  let resistance = match self.process {
    Some(p) => p.has_prefix("2")
    None => true
  }
  match (self.weld_type, self.groove) {
    ("fillet", _) => (Fillet, false)
    ("butt", "square") => (SquareButt, false)
    ("butt", "v") => (SingleVButt, false)
    ("butt", "bevel") => (SingleBevelButt, false)
    ("butt", "u") => (SingleUButt, false)
    ("butt", "j") => (SingleJButt, false)
    ("butt", "y") => (VBroadRootButt, false)
    ("butt", "hy") => (BevelBroadRootButt, false)
    ("butt", "x") => (SingleVButt, true)
    ("butt", "k") => (SingleBevelButt, true)
    ("butt", "uu") => (SingleUButt, true)
    ("butt", "jj") => (SingleJButt, true)
    ("butt", "flare_v") => (FlareVButt, false)
    ("butt", "flare_bevel") => (FlareBevelButt, false)
    ("edge", _) => (Edge, false)
    ("plug", _) => (Plug, false)
    ("spot", _) => (if resistance { ResistanceSpot } else { Spot }, false)
    ("seam", _) => (if resistance { ResistanceSeam } else { Seam }, false)
    ("stud", _) => (Stud, false)
    ("surfacing", _) => (Surfacing, false)
    _ => refuse("welding symbol: unsupported weld type or groove shape")
  }
}

///|
/// The one size the symbol writes.
fn Settings::symbol_size(self : Settings) -> Size? raise Refused {
  let size = self.size
  match self.weld_type {
    "fillet" => {
      let root2 = 1.4142135623730951
      let equal = size.get(if self.size_by_leg { "z" } else { "a" })
      if size.contains("z1") || size.contains("z2") {
        // A leg left out takes the equal size, as a leg.
        let leg = if self.size_by_leg {
          equal
        } else {
          equal.map(v => v * root2)
        }
        let of = (name : String) => {
          match (size.get(name), leg) {
            (Some(v), _) | (None, Some(v)) => v
            _ => refuse("welding symbol: missing fillet size")
          }
        }
        let first = of("z1")
        return Some(UnequalLegs(first~, second=of("z2")))
      }
      guard equal is Some(v) else {
        refuse("welding symbol: missing fillet size")
      }
      if size.get("s") is Some(total) {
        Some(
          DeepPenetrationThroat(
            total~,
            nominal=if self.size_by_leg { v / root2 } else { v },
          ),
        )
      } else if self.size_by_leg {
        Some(Leg(v))
      } else {
        Some(Throat(v))
      }
    }
    "butt" =>
      if self.penetration == "partial" {
        match size.get("s") {
          Some(s) => Some(ButtPenetration(s))
          None => refuse("welding symbol: partial penetration requires s")
        }
      } else {
        None
      }
    "spot" | "stud" => size.get("d").map(v => Nominal(v))
    "seam" | "edge" => size.get("w").map(v => Nominal(v))
    "surfacing" => size.get("t").map(v => Nominal(v))
    _ => None
  }
}

///|
fn Settings::contour(self : Settings, kind : Kind) -> Contour? {
  let groove = self.weld_type == "butt"
  if !(kind is (Fillet | Edge | Plug) || groove) || self.halves_differ() {
    return None
  }
  if self.blend_toes && (kind is Fillet || groove) {
    return Some(ToesBlended)
  }
  match self.face {
    "standard" => None
    "flat" => Some(Flush)
    "concave" => Some(Concave)
    _ => Some(Convex)
  }
}

///|
/// The symbol of a weld with these settings, its sizes evaluated.
pub fn Settings::symbol(self : Settings) -> Symbol raise Refused {
  if self.sides_apart() is Some((arrow, other)) {
    let symbol : Symbol = {
      arrow_side: arrow.symbol().arrow_side,
      other_side: other.symbol().other_side,
      all_round: self.all_around,
      field: self.field_weld,
      tail: self.tail(false),
    }
    symbol.check()
    return symbol
  }
  if self.weld_type == "tack" {
    // The basic symbol, with "tack" and its lengths in the tail.
    let symbol : Symbol = {
      arrow_side: None,
      other_side: None,
      all_round: self.all_around,
      field: self.field_weld,
      tail: self.tail(true),
    }
    symbol.check()
    return symbol
  }
  let (kind, double) = self.kind()
  let butt = self.weld_type == "butt"
  let spans = match self.spans {
    Some(s) if !(kind is (Spot | ResistanceSpot | Stud | Surfacing)) &&
      !self.staggered &&
      !self.all_around &&
      s.count is (2..<=10000) &&
      is_size(s.length_mm) &&
      is_size(s.pitch_mm) &&
      s.pitch_mm >= s.length_mm + LEAST_SIZE => Some(s)
    _ => None
  }
  let mut side : SymbolSide = {
    kind,
    size: self.symbol_size(),
    length_mm: spans.map(s => s.length_mm),
    intermittent: spans.map(s => { count: Some(s.count), pitch_mm: s.pitch_mm, }),
    contour: self.contour(kind),
    gap_mm: None,
    angle_deg: None,
  }
  if kind.is_spot() &&
    self.spots_grouped &&
    self.symbol_standard != "aws_a2_4_2020" &&
    self.spot_row() is Some((n, pitch_mm)) {
    side = { ..side, intermittent: Some({ count: Some(n), pitch_mm, }), }
  }
  // A groove welded from one side has its backing on the side away.
  let backing = if butt && !double && !self.both_sides {
    match self.root {
      "backing_run" => Some(SymbolSide::plain(BackingRun))
      "backing_permanent" | "backing_removable" =>
        Some(SymbolSide::plain(BackingStrip))
      _ => None
    }
  } else {
    None
  }
  let (arrow_side, other_side) = if self.both_sides ||
    (double && self.path is Some(_)) {
    (Some(side), Some(side))
  } else if self.side == "other" && self.path is None {
    (backing, Some(side))
  } else {
    (Some(side), backing)
  }
  let mut symbol : Symbol = {
    arrow_side,
    other_side,
    all_round: self.all_around,
    field: self.field_weld,
    tail: self.tail(false),
  }
  if self.float_groove() is Some((gap, included)) {
    symbol = symbol.marked(Some(gap), included, None)
  }
  symbol.check()
  symbol
}

///|
/// The root gap and included angle of a groove along a sketch: as asked, or the middle of what
/// ISO 9692-1 gives for its shape. `None` for another weld, or a groove that can't be cut so.
fn Settings::float_groove(self : Settings) -> (Double, Double?)? {
  guard self.path is Some(_) && self.weld_type == "butt" else { return None }
  let key = if self.penetration == "partial" { "s" } else { "t" }
  guard self.size.get(key) is Some(depth) else { return None }
  if flare_grooves.contains(self.groove) {
    return Some((self.root_gap.unwrap_or(0.0), None))
  }
  // The flank from square in degrees, the gap, the root face, the radius, whether both plates are
  // cut (`None`: neither).
  let (flank, gap, root_face, radius, both) : (
    Double,
    Double,
    Double,
    Double?,
    Bool?,
  ) = match self.groove {
    "square" => (0.0, if depth <= 4.0 { depth } else { 7.0 }, 0.0, None, None)
    "v" | "x" => (25.0, 2.0, 1.0, None, Some(true))
    "y" => (30.0, 2.5, 3.0, None, Some(true))
    "u" => (10.0, 2.0, 1.5, Some(6.0), Some(true))
    "bevel" => (47.5, 3.0, 1.5, None, Some(false))
    "hy" => (47.5, 3.0, 3.0, None, Some(false))
    "j" => (15.0, 3.0, 1.5, Some(6.0), Some(false))
    "k" => (47.5, 2.5, 1.0, None, Some(false))
    "uu" => (10.0, 1.5, 3.0, Some(6.0), Some(true))
    "jj" => (15.0, 1.5, 2.0, Some(6.0), Some(false))
    _ => return None
  }
  let opens = if both is Some(true) { 2.0 } else { 1.0 }
  let flank = match self.angle {
    Some(a) if both is Some(true) && radius is None => a / 2.0
    Some(a) => a
    None => flank
  }
  let gap = self.root_gap.unwrap_or(gap)
  let root_face = if both is Some(_) {
    self.root_face.unwrap_or(root_face)
  } else {
    root_face
  }
  guard depth > 0.0 &&
    gap >= 0.0 &&
    flank >= 0.0 &&
    flank < 90.0 &&
    !(both is Some(_) && depth <= root_face) &&
    !(both is None && gap <= 0.0) else {
    return None
  }
  Some((gap, both.map(_ => opens * flank)))
}
