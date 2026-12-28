// Whether an assembly stands on its contacts with the ground: their convex hull, the centre of mass
// over it, how far that is from the nearest edge, and the tilt that tips it, now or along a study
// (`assembly.stability`). Ported from `crates/engine/src/cmd/assembly_stability.rs`.

///|
/// The most contacts of one check.
const MOST_CONTACTS : Int32 = 16

///|
/// The tilt from vertical about an edge that puts the centre of mass over it.
#derive(Eq, Debug)
pub(all) struct Tip {
  about : ((Double, Double), (Double, Double))
  /// In degrees.
  angle : Double
}

///|
pub(all) struct StabilitySample {
  step : Double
  centre : @values.Vec3
  margin : Double
  stable : Bool
}

///|
/// Lengths in mm, masses in kg; the ground is z.
pub(all) struct Stability {
  /// With the payload.
  mass : Double
  centre : @values.Vec3
  /// The convex hull of the contacts, counter-clockwise.
  polygon : Array[(Double, Double)]
  /// From the centre of mass to the nearest edge, negative outside.
  margin : Double
  stable : Bool
  /// None outside, and when the centre of mass isn't above the contacts.
  tip : Tip?
  /// With a study.
  samples : Array[StabilitySample]
  /// What was taken as nearly right.
  warnings : Array[String]
  /// The bodies that add no mass, with why.
  skipped : Array[(String, String)]
}

///|
/// A point of a part, moving with it, or of the world.
priv struct Anchor {
  occurrence : UInt64?
  point : @values.Vec3
}

///|
priv struct Weight {
  mass : Double
  at : Anchor
}

///|
fn point_in(value : Json?) -> @values.Vec3? {
  match value {
    Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) =>
      Some(@values.vec3(x, y, z))
    _ => None
  }
}

///|
fn anchor_part(
  setting : @joints.Setting,
  asked : Map[String, Json],
) -> UInt64? raise @joints.JointError {
  match asked.get("occurrence") {
    None | Some(Null) => None
    Some(which) => Some(occurrence_of(setting, which))
  }
}

///|
/// `asked` has `contacts`, 2 to 16 of `{occurrence?, point}`, and may have `payload`,
/// `{mass_kg, occurrence?, point}`, `study` and with it `samples` (3 to 1000). A point is in the
/// frame of its occurrence, or in the world without one. The design doesn't move.
pub fn stability(
  model : @build.Model,
  asked : Map[String, Json],
) -> Stability raise @joints.JointError {
  let setting = model.joint_setting()
  guard asked.get("contacts") is Some(Array(list)) &&
    list.length() >= 2 &&
    list.length() <= MOST_CONTACTS else {
    raise Invalid("`contacts` must list 2 to \{MOST_CONTACTS} of them")
  }
  let contacts = list.map(contact => {
    guard contact is Object(contact) &&
      point_in(contact.get("point")) is Some(point) else {
      raise @joints.JointError::Invalid("a contact's `point` must be [x, y, z]")
    }
    { occurrence: anchor_part(setting, contact), point, }
  })
  let payload = match asked.get("payload") {
    None | Some(Null) => None
    Some(Object(payload)) => {
      guard payload.get("mass_kg") is Some(Number(mass, ..)) &&
        mass > 0.0 &&
        !mass.is_inf() else {
        raise Invalid("`payload.mass_kg` must be a positive number of kg")
      }
      if mass >= 1.0e12 {
        raise Invalid(
          "`payload.mass_kg` must be a number of kg above 0 and below 1e12",
        )
      }
      let occurrence = anchor_part(setting, payload)
      let point = point_in(payload.get("point"))
      if occurrence is None && point is None {
        raise Invalid(
          "a payload without an occurrence needs its `point` in the world",
        )
      }
      let point = point.unwrap_or(@values.vec3(0.0, 0.0, 0.0))
      Some({ mass, at: { occurrence, point, }, })
    }
    _ => raise Invalid("`payload` must be {mass_kg, occurrence?, point}")
  }
  let weighed = weights(model)
  let worlds = setting.worlds()
  let (centre, mass) = balance(weighed.0, payload, worlds)
  let points = contacts.map(c => world_of(c, worlds))
  let flat = flattened(points)
  if flat.length() < 2 {
    raise Invalid("the contacts must be two different points on the ground")
  }
  let stand = Stand::of(points, centre)
  let warnings = repeated(model, setting)
  warnings.append(stand.shape_warnings(points))
  let tip = stand.tip(points, centre, warnings)
  let samples = []
  match asked.get("study") {
    None | Some(Null) =>
      if !(asked.get("samples") is (None | Some(Null))) {
        raise Invalid("`samples` needs a `study`")
      }
    Some(which) => {
      let assembly = model.joints()
      let studies = studies_of(assembly)
      let study = studies[find(studies, Some(which))]
      study.check(model, setting, assembly)
      let n = sample_count(asked, study.steps, 3, 1000)
      let stopped = study.sampled(model, n, (copy, k, _) => {
        // Only a study that changes the parts changes what they weigh.
        let parts = if study.changes_model() {
          weights(copy).0
        } else {
          weighed.0
        }
        let worlds = copy.joint_setting().worlds()
        let (centre, _) = balance(parts, payload, worlds)
        let stand = Stand::of(contacts.map(c => world_of(c, worlds)), centre)
        samples.push({
          step: study.sample_step(k, n),
          centre,
          margin: stand.margin,
          stable: stand.stable,
        })
      })
      if stopped.at is Some(at) {
        warnings.push(
          "the study stopped at sample \{at}: a loop could not close",
        )
      }
    }
  }
  {
    mass,
    centre,
    polygon: stand.polygon,
    margin: stand.margin,
    stable: stand.stable,
    tip,
    samples,
    warnings,
    skipped: weighed.1,
  }
}

///|
/// Every part's mass in kg, with its centre in the part's frame, and the bodies left out.
fn weights(
  model : @build.Model,
) -> (Array[Weight], Array[(String, String)]) raise @joints.JointError {
  let all = @inspect.assembly_masses(model) catch {
    @inspect.Refused(why) => raise Invalid(why)
  }
  let out = []
  for part in all.parts {
    if (part.mass, part.local_centre) is (Some(m), Some(at)) && m.mass > 0.0 {
      out.push({
        // From grams.
        mass: m.mass / 1000.0,
        at: { occurrence: Some(part.occurrence), point: at, },
      })
    }
  }
  (out, all.skipped)
}

///|
/// The components that hold others and are placed several times: what is inside them counts once.
fn repeated(model : @build.Model, setting : @joints.Setting) -> Array[String] {
  let out = []
  for c in model.components() {
    let copies = setting.parts.filter(p => p.component == c.id).length()
    if copies > 1 && setting.parts.any(p => p.parent == c.id) {
      out.push(
        "`\{c.name}` is placed \{copies} times: the occurrences inside it are listed at its first placement only, where joints place them",
      )
    }
  }
  out
}

///|
fn world_of(
  at : Anchor,
  worlds : Map[UInt64, @joints.Mat],
) -> @values.Vec3 raise @joints.JointError {
  match at.occurrence {
    None | Some(0) => at.point
    Some(id) =>
      match worlds.get(id) {
        Some(world) => world.point(at.point)
        None =>
          raise Invalid(
            "an occurrence the contacts name is not in the assembly",
          )
      }
  }
}

///|
/// The centre of mass and the mass of all of it.
fn balance(
  parts : Array[Weight],
  payload : Weight?,
  worlds : Map[UInt64, @joints.Mat],
) -> (@values.Vec3, Double) raise @joints.JointError {
  let mut total = 0.0
  let mut sum = @values.vec3(0.0, 0.0, 0.0)
  let add = (w : Weight) => {
    total += w.mass
    sum = sum + world_of(w.at, worlds).scale(w.mass)
  }
  parts.each(add)
  if payload is Some(payload) {
    add(payload)
  }
  if !(total > 0.0) {
    raise Invalid("nothing has mass: give a body a closed solid")
  }
  (@values.vec3(sum.x / total, sum.y / total, sum.z / total), total)
}

///|
/// The hull of the contacts and the centre of mass over it.
priv struct Stand {
  polygon : Array[(Double, Double)]
  margin : Double
  stable : Bool
  /// The nearest edge, by its first corner.
  nearest : Int32?
}

///|
/// The different points on the ground, from left to right.
fn flattened(points : Array[@values.Vec3]) -> Array[(Double, Double)] {
  let flat = points.map(p => (p.x, p.y))
  flat.sort_by((a, b) => {
    if a.0 == b.0 {
      a.1.compare(b.1)
    } else {
      a.0.compare(b.0)
    }
  })
  let out = []
  for p in flat {
    if !(out.last() is Some(last) && last == p) {
      out.push(p)
    }
  }
  out
}

///|
fn Stand::of(points : Array[@values.Vec3], centre : @values.Vec3) -> Stand {
  let polygon = hull(flattened(points))
  let c = (centre.x, centre.y)
  let edge = i => (polygon[i], polygon[(i + 1) % polygon.length()])
  match polygon.length() {
    0 | 1 => { polygon, margin: 0.0, stable: false, nearest: None, }
    2 => {
      // On a line it stands only where the centre of mass is on the line itself.
      let d = to_segment(c, edge(0))
      let on = d <= 1.0e-9
      {
        polygon,
        margin: if on {
          0.0
        } else {
          -d
        },
        stable: on,
        nearest: Some(0),
      }
    }
    n => {
      let mut inside = true
      let mut best = @double.infinity
      let mut nearest = 0
      for i in 0..<n {
        let (a, b) = edge(i)
        inside = inside && side(a, b, c) >= 0.0
        let d = to_segment(c, (a, b))
        if d < best {
          best = d
          nearest = i
        }
      }
      {
        polygon,
        margin: if inside {
          best
        } else {
          -best
        },
        stable: inside,
        nearest: Some(nearest),
      }
    }
  }
}

///|
/// The convex hull of different points from left to right, counter-clockwise, without the points
/// along its edges.
fn hull(points : Array[(Double, Double)]) -> Array[(Double, Double)] {
  if points.length() < 3 {
    return points
  }
  let half = (points : Array[(Double, Double)]) => {
    let out : Array[(Double, Double)] = []
    for p in points {
      while out.length() >= 2 &&
            side(out[out.length() - 2], out[out.length() - 1], p) <= 0.0 {
        out.pop() |> ignore
      }
      out.push(p)
    }
    out.pop() |> ignore
    out
  }
  [..half(points), ..half(points.rev())]
}

///|
/// Above 0 when `c` is left of the way from `a` to `b`.
fn side(
  a : (Double, Double),
  b : (Double, Double),
  c : (Double, Double),
) -> Double {
  (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
}

///|
fn to_segment(
  p : (Double, Double),
  edge : ((Double, Double), (Double, Double)),
) -> Double {
  let (a, b) = edge
  let (abx, aby) = (b.0 - a.0, b.1 - a.1)
  let (apx, apy) = (p.0 - a.0, p.1 - a.1)
  let square = abx * abx + aby * aby
  if square <= 0.0 {
    return (apx * apx + apy * apy).sqrt()
  }
  let t = ((apx * abx + apy * aby) / square).clamp(min=0.0, max=1.0)
  let (dx, dy) = (p.0 - (a.0 + abx * t), p.1 - (a.1 + aby * t))
  (dx * dx + dy * dy).sqrt()
}

///|
fn Stand::tip(
  self : Stand,
  points : Array[@values.Vec3],
  centre : @values.Vec3,
  warnings : Array[String],
) -> Tip? {
  guard self.stable && self.margin > 0.0 && self.nearest is Some(i) else {
    return None
  }
  let mut ground = 0.0
  for p in points {
    ground += p.z
  }
  let height = centre.z - ground / points.length().to_double()
  if height <= 0.0 {
    warnings.push(
      "the centre of mass is not above the contacts: no tilt tips it",
    )
    return None
  }
  Some({
    about: (self.polygon[i], self.polygon[(i + 1) % self.polygon.length()]),
    angle: @det.atan(self.margin / height) * 57.29577951308232,
  })
}

///|
fn Stand::shape_warnings(
  self : Stand,
  points : Array[@values.Vec3],
) -> Array[String] {
  let out = []
  if self.polygon.length() == 2 {
    out.push(
      "the contacts stand on a line: the assembly tips sideways without limit",
    )
  }
  let extent = (of : (@values.Vec3) -> Double) => {
    let mut low = @double.infinity
    let mut high = -@double.infinity
    for p in points {
      low = Double::min(low, of(p))
      high = Double::max(high, of(p))
    }
    high - low
  }
  let across = Double::max(Double::max(extent(p => p.x), extent(p => p.y)), 1.0)
  let spread = extent(p => p.z)
  if spread > 1.0e-6 * across {
    let n = (spread * 1000.0).round().to_int64()
    out.push(
      "the contacts are not level (a spread of \{n / 1000}.\{(n % 1000).to_string().pad_start(3, '0')} mm): the answer takes the ground as level",
    )
  }
  out
}
