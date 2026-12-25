// Ported from crates/engine/src/cmd/machinability.rs (`inspect.machinability`): whether bodies can
// be milled from some setups, and which cutters their inside corners ask for.

///|
/// The most bodies one check takes, and cutters.
const MOST_MILLED : Int32 = 64

///|
const MOST_CUTTERS : Int32 = 256

///|
/// How far a cutter may be over a size and still fit.
const CUTTER_FIT : Double = 1.0e-6

///|
pub(all) struct MillRules {
  /// The ways to the sides the cutter comes from.
  setups : Array[@values.Vec3]
  least_radius : Double
  /// The greatest depth of an inside corner over its diameter.
  most_ratio : Double
  least_wall : Double
  /// The diameters of the shop's cutters.
  cutters : Array[Double]
}

///|
/// From above, or from all six sides.
pub fn MillRules::usual(all_sides~ : Bool = false) -> MillRules {
  let z = @values.vec3_z
  {
    setups: if all_sides {
      let (x, y) = (@values.vec3_x, @values.vec3_y)
      [x, -x, y, -y, z, -z]
    } else {
      [z]
    },
    least_radius: 1.5,
    most_ratio: 5.0,
    least_wall: 1.5,
    cutters: [],
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum MillFault {
  SharpCorner
  SmallRadius
  DeepRadius
  Undercut
  ThinWall
  NarrowGap
  NoCutter
}

///|
pub struct MillFinding {
  fault : MillFault
  /// Else a warning.
  error : Bool
  body : String
  faces : Array[Int32]
  edge : Int32?
  at : @values.Vec3
  /// What was measured, and the limit it was held to.
  measured : Double?
  limit : Double?
  ratio : Double?
  /// By its number in `setups`.
  setup : Int32?
  text : String
}

///|
/// The inside corners of one radius, with the largest cutter that fits.
pub struct RadiusGroup {
  radius : Double
  mut count : Int32
  mut depth : Double
  mut cutter : Double?
  faces : Array[(String, Int32)]
}

///|
/// A radius that alone asks for the smallest cutter, with the next one and the radius that would
/// let it in.
pub struct LoneRadius {
  group : RadiusGroup
  cutter : Double
  next : Double
}

///|
pub struct Machinability {
  /// The setups as unit vectors.
  setups : Array[@values.Vec3]
  bodies : Array[String]
  /// Whether what is in the way of what, all walls and all gaps are known.
  shadows : Bool
  walls_checked : Bool
  gaps_checked : Bool
  findings : Array[MillFinding]
  /// The faces that aren't judged, by body, number, surface and a place.
  unjudged : Array[(String, Int32, String, @values.Vec3?)]
  radii : Array[RadiusGroup]
  /// The cutters the corners and gaps ask for.
  needed : Array[Double]
  lone : Array[LoneRadius]
}

///|
pub fn Machinability::count(self : Machinability, fault : MillFault) -> Int32 {
  self.findings.iter().filter(f => f.fault == fault).count()
}

///|
/// What to say about the faces that weren't judged.
pub fn Machinability::warning(self : Machinability) -> String? {
  if self.unjudged.is_empty() {
    return None
  }
  let kinds : Map[String, Int32] = Map([])
  for f in self.unjudged {
    kinds[f.2] = kinds.get_or_default(f.2, 0) + 1
  }
  let list = kinds.to_array()
  list.sort_by((a, b) => a.0.compare(b.0))
  let n = self.unjudged.length()
  let were = if n == 1 { "face was" } else { "faces were" }
  Some(
    "\{n} \{were} not judged for undercuts (\{list.map(k => "\{k.1} \{k.0}").join(", ")}): only planes and cylinders are.",
  )
}

///|
/// Whether these bodies of the model, or all that are shown, can be milled by the rules.
pub fn machinability(
  model : @build.Model,
  bodies~ : Array[String] = [],
  rules~ : MillRules = MillRules::usual(),
) -> Machinability raise Refused {
  let sound = (name : String, x : Double, least : Bool) => {
    if !(x >= 0.0 && x <= 1.0e6) || (least && x == 0.0) {
      let from = if least { "above" } else { "from" }
      raise Refused("\{name} must be a number \{from} 0 and at most 1000000.")
    }
  }
  sound("The smallest inside radius", rules.least_radius, false)
  sound("The greatest depth to diameter", rules.most_ratio, true)
  sound("The thinnest wall", rules.least_wall, false)
  if rules.cutters.length() > MOST_CUTTERS {
    raise Refused("Give at most \{MOST_CUTTERS} cutters.")
  }
  let cutters : Array[Double] = []
  let given = rules.cutters.copy()
  for d in given {
    sound("A cutter's diameter", d, true)
  }
  given.sort()
  for d in given {
    if !(cutters.last() is Some(last) && d - last <= CUTTER_FIT) {
      cutters.push(d)
    }
  }
  let picked = []
  if bodies.is_empty() {
    for b in model.bodies() {
      if b.visible && b.opacity > 0.0 && !b.sheet && b.brep is Some(brep) {
        picked.push((b.title, brep))
      }
    }
    if picked.length() > MOST_MILLED {
      raise Refused(
        "More than \{MOST_MILLED} solid bodies are shown: name those to check.",
      )
    }
  } else {
    let names = []
    for n in bodies {
      if !names.contains(n) {
        names.push(n)
      }
    }
    if names.length() > MOST_MILLED {
      raise Refused("At most \{MOST_MILLED} bodies are checked at once.")
    }
    for n in names {
      guard model.bodies().iter().find_first(b => b.title == n) is Some(b) else {
        raise Refused("There is no body \{n}.")
      }
      guard b.brep is Some(brep) else {
        raise Refused("The shape of \{n} isn't known here.")
      }
      picked.push((n, brep))
    }
  }
  if picked.is_empty() {
    raise Refused("There are no solid bodies shown to check.")
  }
  let found = MillCheck::{
    rules,
    cutters,
    findings: [],
    groups: Map([]),
    gap_cutters: [],
  }
  let unjudged = []
  let mut setups = []
  let mut shadows = true
  let mut walls_checked = true
  let mut gaps_checked = true
  for b in picked {
    let (title, brep) = b
    let m = milling(
      brep,
      rules.setups,
      least_wall=rules.least_wall,
      most_gap=if cutters.is_empty() { 2.0 * rules.least_radius } else { 2.0e6 },
    )
    setups = m.setups
    shadows = shadows && m.shadows
    walls_checked = walls_checked && m.walls_checked
    gaps_checked = gaps_checked && m.gaps_checked
    found.judge(title, m)
    for u in m.unjudged {
      unjudged.push((title, u.0, u.1, u.2))
    }
  }
  let radii = found.groups.to_array()
  radii.sort_by((a, b) => a.0.compare(b.0))
  let radii = radii.map(g => g.1)
  for g in radii {
    g.cutter = found.fitting(2.0 * g.radius)
  }
  let needed : Array[Double] = []
  for d in [..radii.filter_map(g => g.cutter), ..found.gap_cutters] {
    if !needed.contains(d) {
      needed.push(d)
    }
  }
  needed.sort()
  {
    setups,
    bodies: picked.map(b => b.0),
    shadows,
    walls_checked,
    gaps_checked,
    findings: found.findings,
    unjudged,
    radii,
    needed,
    lone: found.lone(radii, needed),
  }
}

///|
priv struct MillCheck {
  rules : MillRules
  cutters : Array[Double]
  findings : Array[MillFinding]
  /// By the radius in thousandths of a millimetre.
  groups : Map[Int64, RadiusGroup]
  gap_cutters : Array[Double]
}

///|
/// A length to a thousandth, without noughts at its end.
fn short(x : Double) -> String {
  "\{(x * 1000.0).round() / 1000.0}"
}

///|
/// The largest cutter for this width.
fn MillCheck::fitting(self : MillCheck, width : Double) -> Double? {
  self.cutters.filter(t => t <= width + CUTTER_FIT).last()
}

///|
fn MillCheck::judge(self : MillCheck, body : String, m : Milling) -> Unit {
  let { least_radius, most_ratio, least_wall, .. } = self.rules
  let say = (
    fault : MillFault,
    error : Bool,
    faces : Array[Int32],
    edge : Int32?,
    at : @values.Vec3,
    numbers : (Double?, Double?, Double?),
    setup : Int32?,
    text : String,
  ) => {
    let (measured, limit, ratio) = numbers
    self.findings.push({
      fault,
      error,
      body,
      faces,
      edge,
      at,
      measured,
      limit,
      ratio,
      setup,
      text,
    })
  }
  for c in m.corners {
    say(
      SharpCorner,
      true,
      [c.faces.0, c.faces.1],
      Some(c.edge),
      c.at,
      (Some(0.0), Some(least_radius), None),
      Some(c.setup),
      "A sharp inside corner, \{short(c.length)} mm long: a round cutter leaves a radius there.",
    )
  }
  for r in m.rounds {
    let ratio = r.depth / (2.0 * r.radius)
    let key = {
      let key = (r.radius * 1000.0).round().to_int64()
      if key < 1L {
        1L
      } else {
        key
      }
    }
    let group = self.groups.get_or_init(key, () => {
      radius: key.to_double() / 1000.0,
      count: 0,
      depth: 0.0,
      cutter: None,
      faces: [],
    })
    group.count += 1
    group.depth = group.depth.fmax(r.depth)
    group.faces.push((body, r.face))
    if r.radius + CUTTER_FIT < least_radius {
      say(
        SmallRadius,
        false,
        [r.face],
        None,
        r.at,
        (Some(r.radius), Some(least_radius), None),
        Some(r.setup),
        "Inside radius \{short(r.radius)} mm is under the \{short(least_radius)} mm limit: it needs a cutter of \{short(2.0 * r.radius)} mm or smaller.",
      )
    }
    if ratio > most_ratio + 1.0e-9 {
      say(
        DeepRadius,
        false,
        [r.face],
        None,
        r.at,
        (Some(r.depth), Some(most_ratio), Some(ratio)),
        Some(r.setup),
        "Inside radius \{short(r.radius)} mm is \{short(r.depth)} mm deep: \{short(ratio)} times its diameter, over the limit of \{short(most_ratio)}.",
      )
    }
    if self.cutters is [smallest, ..] && smallest > 2.0 * r.radius + CUTTER_FIT {
      say(
        NoCutter,
        true,
        [r.face],
        None,
        r.at,
        (Some(2.0 * r.radius), Some(smallest), None),
        Some(r.setup),
        "Inside radius \{short(r.radius)} mm needs a cutter of \{short(2.0 * r.radius)} mm or smaller: the smallest in the shop is \{short(smallest)} mm.",
      )
    }
  }
  for u in m.undercuts {
    let from = if m.setups.length() == 1 {
      "The setup doesn't reach this face."
    } else {
      "None of the \{m.setups.length()} setups reaches this face."
    }
    say(Undercut, true, [u.0], None, u.1, (None, None, None), None, from)
  }
  for w in m.walls {
    say(
      ThinWall,
      false,
      [w.faces.0, w.faces.1],
      None,
      w.at,
      (Some(w.apart), Some(least_wall), None),
      None,
      "The wall is \{short(w.apart)} mm thick, under the \{short(least_wall)} mm limit.",
    )
  }
  for g in m.gaps {
    let least = match self.cutters {
      [smallest, ..] => smallest
      [] => 2.0 * least_radius
    }
    if !(g.apart + CUTTER_FIT < least) {
      if self.fitting(g.apart) is Some(cutter) {
        self.gap_cutters.push(cutter)
      }
      continue
    }
    let why = if self.cutters.is_empty() {
      "under the \{short(least)} mm limit (twice the smallest inside radius)"
    } else {
      "and the smallest cutter in the shop is \{short(least)} mm"
    }
    say(
      NarrowGap,
      !self.cutters.is_empty(),
      [g.faces.0, g.faces.1],
      None,
      g.at,
      (Some(g.apart), Some(least), None),
      g.setup,
      "The gap is \{short(g.apart)} mm wide, \{why}.",
    )
  }
}

///|
/// The radii that alone ask for the smallest cutter: at most two corners, fewer than each other
/// cutter has, and no gap.
fn MillCheck::lone(
  self : MillCheck,
  radii : Array[RadiusGroup],
  needed : Array[Double],
) -> Array[LoneRadius] {
  guard needed is [smallest, .. others] && !others.is_empty() else { return [] }
  let gaps = (d : Double) => self.gap_cutters.filter(t => t == d).length()
  let corners = (d : Double) => {
    radii.fold(init=0, (n, g) => {
      if g.cutter == Some(d) {
        n + g.count
      } else {
        n
      }
    })
  }
  let asked = corners(smallest)
  guard gaps(smallest) == 0 &&
    asked > 0 &&
    asked <= 2 &&
    others.iter().all(d => asked < corners(d) + gaps(d)) &&
    self.cutters.iter().find_first(d => d > smallest + CUTTER_FIT) is Some(next) else {
    return []
  }
  radii
  .filter(g => g.cutter == Some(smallest))
  .map(group => { group, cutter: smallest, next, })
}
