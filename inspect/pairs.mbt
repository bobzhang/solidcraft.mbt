// The bodies that `inspect.interference` and `inspect.clearance` compare two by two, and what two
// of them share. Ported from crates/engine/src/cmd/interference.rs and clearance.rs.

///|
/// Pairs that are not looked at.
pub(all) enum Within {
  /// Of bodies one occurrence places.
  Occurrence
  /// Inside one placed component of the design, with what is in it.
  Component
}

///|
/// The bodies to compare, by their titles.
pub(all) struct Among {
  /// None is every body, or with `against` those not in it.
  bodies : Array[String]
  /// With it, only pairs of one body of `bodies` and one of these.
  against : Array[String]?
  skip_within : Within?
}

///|
pub fn Among::all() -> Among {
  { bodies: [], against: None, skip_within: None, }
}

///|
/// Most pairs one call looks at.
const MAX_PAIRS : Int32 = 20_000

///|
/// A pair of bodies that could not be compared, or with no `b` one body.
pub struct Unchecked {
  a : String
  b : String?
  why : String
  /// How near the two come, where that is known, and whether exactly.
  distance : (Double, Bool)?
}

///|
/// What two bodies share.
pub struct Overlap {
  a : String
  b : String
  volume : Double
  area : Double
  /// The box around it.
  lo : @values.Vec3
  hi : @values.Vec3
  centre : @values.Vec3
}

///|
const OPEN : String = "it is a surface or an open shell, which encloses no volume, so an overlap can't be measured"

///|
const PERFORATED : String = "a body's perforations are not in the shape it has here"

///|
priv struct Part {
  title : String
  path : Array[UInt64]
  brep : @brep.Brep
  own : Own
  /// Around it for sure.
  lo : @values.Vec3
  hi : @values.Vec3
  size : Double
  sheet : Bool
  perforated : Bool
  mut volume : Double?
  /// What the nearest points are looked for on, by face.
  kits : Map[Int32, FaceKit?]
}

///|
fn Part::of(
  title : String,
  path : Array[UInt64],
  brep : @brep.Brep,
  sheet~ : Bool,
  perforated~ : Bool,
) -> Part raise @between.MeasureError {
  let solid = @between.Solid::of(brep)
  let (lo, hi) = solid.box()
  let grown = solid.slack(solid)
  let by = @values.vec3(grown, grown, grown)
  {
    title,
    path,
    brep,
    own: Kept(solid),
    lo: lo - by,
    hi: hi + by,
    size: @tess.body_size(brep),
    sheet,
    perforated,
    volume: None,
    kits: Map([]),
  }
}

///|
priv struct Scene {
  parts : Array[Part]
  /// Whether each part is of the bodies asked for, and whether of those to compare them with.
  roles : Array[(Bool, Bool)]
  asked : Among
  envelopes : Envelopes
  intended : Array[Json]
  unchecked : Array[Unchecked]
}

///|
/// The design as it is written.
fn written(model : @build.Model) -> Map[String, Json] raise Refused {
  model.design.root() catch {
    e => raise Refused(e.to_string())
  }
}

///|
fn Scene::of(
  model : @build.Model,
  asked : Among,
  standing~ : Bool = false,
) -> Scene raise Refused {
  let shown = model.bodies()
  let envelopes = Envelopes::of(model, shown)
  for list in [asked.bodies, asked.against.unwrap_or([])] {
    chosen(shown, list) |> ignore
  }
  let asked = if standing {
    {
      ..asked,
      bodies: envelopes.standing_in(asked.bodies),
      against: asked.against.map(list => envelopes.standing_in(list)),
    }
  } else {
    asked
  }
  let readings = Readings::new()
  let parts : Array[Part] = []
  let roles = []
  let unchecked = []
  let taken = (b : @build.Shown) => {
    let against = asked.against is Some(list) && list.contains(b.title)
    let subject = if asked.bodies.is_empty() {
      !against && envelopes.usual(b.title, standing)
    } else {
      asked.bodies.contains(b.title)
    }
    (subject, against)
  }
  let count = shown
    .iter()
    .filter(b => taken(b) is ((true, _) | (_, true)))
    .count()
  for b in shown {
    let (subject, against) = taken(b)
    if !subject && !against {
      continue
    }
    let skip = (why : String) => {
      unchecked.push({ a: b.title, b: None, why, distance: None, })
    }
    guard b.brep is Some(brep) else {
      skip("its shape isn't known here")
      continue
    }
    let part = readings.part(b, brep) catch {
      MeasureError(why) => {
        skip(why)
        continue
      }
    }
    parts.push(part)
    roles.push((subject, against))
    if readings.full(parts.length(), count) is Some(why) {
      raise Refused(why)
    }
  }
  let intended = match written(model).get("assembly") {
    Some(Object({ "intended_contacts": Array(list), .. })) => list
    _ => []
  }
  { parts, roles, asked, envelopes, intended, unchecked, }
}

///|
/// Whether the pair is one to look at.
fn Scene::takes(self : Scene, i : Int32, j : Int32) -> Bool {
  let (a, b) = (self.roles[i], self.roles[j])
  if self.asked.against is Some(_) && !((a.0 && b.1) || (b.0 && a.1)) {
    return false
  }
  if self.envelopes.encloses(self.parts[i].title, self.parts[j].title) {
    return false
  }
  let (p, q) = (self.parts[i].path, self.parts[j].path)
  match self.asked.skip_within {
    None => true
    Some(Occurrence) => p.is_empty() || p != q
    Some(Component) => p.is_empty() || p.get(0) != q.get(0)
  }
}

///|
/// How many pairs there are to look at, and those whose boxes come within `gap`, in order; no
/// more than `MAX_PAIRS`, and how many are left out.
fn Scene::pairs(
  self : Scene,
  gap : Double,
) -> (Int32, Array[(Int32, Int32)], Int32) {
  let mut all = 0
  let mut more = 0
  let close = []
  for i in 0..<self.parts.length() {
    for j in (i + 1)..<self.parts.length() {
      if !self.takes(i, j) {
        continue
      }
      all += 1
      if box_gap(self.parts[i], self.parts[j]) > gap {
        continue
      }
      if close.length() < MAX_PAIRS {
        close.push((i, j))
      } else {
        more += 1
      }
    }
  }
  (all, close, more)
}

///|
fn box_gap(a : Part, b : Part) -> Double {
  let apart = (alo : Double, ahi : Double, blo : Double, bhi : Double) => {
    (blo - ahi).fmax(alo - bhi).fmax(0.0)
  }
  @values.vec3(
    apart(a.lo.x, a.hi.x, b.lo.x, b.hi.x),
    apart(a.lo.y, a.hi.y, b.lo.y, b.hi.y),
    apart(a.lo.z, a.hi.z, b.lo.z, b.hi.z),
  ).len()
}

///|
/// Why the design says that the two are meant to meet (`assembly.intended_contacts`).
fn Scene::meant(self : Scene, a : Part, b : Part) -> String? {
  let means = (side : Json?, part : Part) => {
    match side {
      Some({ "body": String(name), .. }) => name == part.title
      Some({ "occurrence": Number(id, ..), .. }) =>
        part.path.iter().any(o => o.to_double() == id)
      _ => false
    }
  }
  for contact in self.intended {
    guard contact is Object(c) else { continue }
    let (x, y) = (c.get("a"), c.get("b"))
    if (means(x, a) && means(y, b)) || (means(y, a) && means(x, b)) {
      return Some(
        if c.get("reason") is Some(String(reason)) {
          reason
        } else {
          ""
        },
      )
    }
  }
  None
}

///|
/// Whether the two can overlap: their surfaces come within what the meshes may be off, or one
/// holds the other.
fn may_overlap(a : Part, b : Part) -> Bool {
  a.solid().mesh_gap(b.solid(), a.solid().slack(b.solid())) is Some(_) ||
  (!a.sheet && a.solid().holds(b.solid())) ||
  (!b.sheet && b.solid().holds(a.solid()))
}

///|
fn Part::own_volume(self : Part) -> Double? {
  if self.volume is None {
    self.volume = Some(@tess.measure(self.brep).volume) catch {
      _ => return None
    }
  }
  self.volume
}

///|
/// How many points `likely` looks at.
const POINTS : Int32 = 512

///|
/// `count` points spread over where the boxes of the two overlap, and the sides of that.
fn common_points(
  a : Part,
  b : Part,
  count : Int32,
) -> (Array[@values.Vec3], @values.Vec3) {
  let lo = @values.vec3(
    a.lo.x.fmax(b.lo.x),
    a.lo.y.fmax(b.lo.y),
    a.lo.z.fmax(b.lo.z),
  )
  let hi = @values.vec3(
    -(-a.hi.x).fmax(-b.hi.x),
    -(-a.hi.y).fmax(-b.hi.y),
    -(-a.hi.z).fmax(-b.hi.z),
  )
  let side = hi - lo
  // The digits of `k` to a base, behind the point (Halton's points).
  let spread = (k : Int32, base : Int32) => {
    let mut k = k
    let mut part = 1.0
    let mut out = 0.0
    while k > 0 {
      part /= base.to_double()
      out += part * (k % base).to_double()
      k /= base
    }
    out
  }
  let points = Array::makei(count, i => {
    let k = i + 1
    @values.vec3(
      lo.x + side.x * spread(k, 2),
      lo.y + side.y * spread(k, 3),
      lo.z + side.z * spread(k, 5),
    )
  })
  (points, side)
}

///|
/// Whether the two can share this volume, from points spread over where their boxes overlap: a
/// boolean that took a wrong piece is far off.
fn likely(a : Part, b : Part, volume : Double) -> Bool {
  let (points, side) = common_points(a, b, POINTS)
  let whole = side.x * side.y * side.z
  let mut both = 0
  for p in points {
    if a.solid().has(p) && b.solid().has(p) {
      both += 1
    }
  }
  let n = POINTS.to_double()
  let want = volume / whole * n
  let got = both.to_double()
  // Six times what chance leaves, and the points between the meshes and the bodies.
  let chance = 6.0 * want.fmax(got).fmax(1.0).sqrt()
  let slack = a.solid().slack(b.solid())
  let near = (slack / side.x + slack / side.y + slack / side.z) * n
  (want - got).abs() <= chance + near
}

///|
/// What two solids share: nothing, a volume, or why that can't be told.
fn shared(a : Part, b : Part) -> Result[Overlap?, String] {
  let both = (x : Part, y : Part) => {
    Ok(@boolean.boolean(x.brep, y.brep, Intersection).body) catch {
      e => Err(e.message())
    }
  }
  let made = match both(a, b) {
    Ok(made) => made
    Err(why) =>
      match both(b, a) {
        Ok(made) => made
        Err(_) => return Err(why)
      }
  }
  let doubtful = "the shape they share came out wrong"
  guard made is Some(brep) else {
    return if likely(a, b, 0.0) { Ok(None) } else { Err(doubtful) }
  }
  let (m, box) = (@tess.measure(brep), @between.Solid::of(brep).box()) catch {
    _ => return Err("what they share could not be measured")
  }
  if a.perforated || b.perforated {
    return Err(PERFORATED)
  }
  let (lo, hi) = box
  // Parts shared by two bodies are no bigger than either, and inside the boxes of both.
  let size = a.size.fmax(b.size).fmax(1.0)
  let smaller = match (a.own_volume(), b.own_volume()) {
    (Some(p), Some(q)) => if p < q { p } else { q }
    _ => return Err("the volume of a body could not be measured")
  }
  let tol = 1.0e-6 * size
  let inside = (p : Part) => {
    lo.x >= p.lo.x - tol &&
    lo.y >= p.lo.y - tol &&
    lo.z >= p.lo.z - tol &&
    hi.x <= p.hi.x + tol &&
    hi.y <= p.hi.y + tol &&
    hi.z <= p.hi.z + tol
  }
  if m.volume > smaller * (1.0 + 1.0e-6) + 1.0e-9 * size * size * size ||
    !inside(a) ||
    !inside(b) {
    return Err("what they share came out larger than one of the bodies")
  }
  if !likely(a, b, m.volume) {
    return Err(doubtful)
  }
  Ok(
    Some({
      a: a.title,
      b: b.title,
      volume: m.volume,
      area: m.area,
      lo,
      hi,
      centre: m.centre,
    }),
  )
}
