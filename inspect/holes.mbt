// Ported from crates/engine/src/cmd/holes.rs (`inspect.holes`): the holes of the bodies as they
// are now, whatever made them, ready for a hole table.

///|
/// The most bores of a body that is read.
const MOST_BORES : Int32 = 50000

///|
/// Axes with a cosine this near to one run the same way.
const SAME_WAY : Double = 1.0 - 1.0e-7

///|
/// A point this near a face is on it, in mm.
const ON_FACE : Double = 1.0e-4

///|
/// A part of a hole is wider than another by more than this share of it.
const WIDER : Double = 1.0e-3

///|
/// How far, in degrees, a hole may lean from its face's normal and still be square to it.
pub const USUAL_LEAN : Double = 0.001

///|
pub struct Counterbore {
  diameter : Double
  depth : Double
}

///|
pub struct Countersink {
  diameter : Double
  /// From side to side, in degrees.
  angle : Double
}

///|
pub struct HoleThread {
  /// As it is written, or the size a parameter comes to.
  designation : String
  /// Which way it turns where it is: a mirror's copy turns the other way.
  hand : @build.Hand
  class : String?
  modeled : Bool
}

///|
/// One hole of a body.
pub struct Hole {
  body : String
  /// The middle of the hole where it starts, and the way into the material.
  center : @values.Vec3
  axis : @values.Vec3
  /// Where it is narrowest.
  diameter : Double
  /// With its counterbore and countersink, without a drill's point.
  depth : Double
  through : Bool
  thread : HoleThread?
  counterbore : Counterbore?
  countersink : Countersink?
  /// The step that made its wall, and the step's name.
  source : (UInt64, String)?
  /// How far it leans from the normal of the flat face it starts on, in degrees; none where it
  /// starts on no flat face.
  lean : Double?
}

///|
/// Holes that are the same but for their places.
pub struct HoleGroup {
  /// The first of them stands for all.
  like : Hole
  /// Their numbers in the list of holes.
  holes : Array[Int32]
}

///|
/// A round wall that isn't in the list, being open to the side or otherwise cut into: any that a
/// hole step left, and one of more than half a turn that other steps left.
pub struct BrokenHole {
  body : String
  /// The step, or the first of several, and its name.
  source : (UInt64, String)
  /// A point on its axis, and the axis.
  at : @values.Vec3
  axis : @values.Vec3
  diameter : Double
}

///|
/// A hole that isn't in the list because material is over both of its ends: a closed void, or one
/// that opens only part of the way, say on the floor of another hole.
pub struct ClosedHole {
  body : String
  /// The step that made its wall, and the step's name.
  source : (UInt64, String)?
  /// Where its wall ends on its axis, and the way to the other end.
  at : @values.Vec3
  axis : @values.Vec3
  /// Where it is narrowest.
  diameter : Double
}

///|
/// The holes of the bodies of a design.
pub struct HoleTable {
  /// Body by body, and in each by place.
  holes : Array[Hole]
  groups : Array[HoleGroup]
  /// How many holes start outside the box asked for.
  outside : Int32
  /// Round walls that are no whole hole and stand in no line.
  broken : Array[BrokenHole]
  /// Holes with material over both ends.
  closed : Array[ClosedHole]
  /// The bodies whose holes can't be read, and why.
  unchecked : Array[(String, String)]
  /// The bodies whose holes may have threads that aren't given, and why.
  unsure : Array[(String, String)]
}

///|
/// A round stretch of wall.
priv struct Stretch {
  at : @values.Vec3
  axis : @values.Vec3
  d : Double
  depth : Double
  faces : Array[Int32]
  /// From the crests of a cut thread.
  crest : Bool
}

///|
/// The faces and edges of a body, looked at when they are needed.
priv struct FaceBook {
  brep : @brep.Brep
  names : Array[@build.FaceName]
  /// The edges of each face, the ones it meets itself along left out.
  rims : Array[Array[Int32]]
  outward : Array[Double]
  kits : Map[Int32, FaceKit?]
  boxes : Map[Int32, Box3]
}

///|
fn FaceBook::of(brep : @brep.Brep, names : Array[@build.FaceName]) -> FaceBook {
  let rims = Array::makei(brep.faces.length(), _ => [])
  for e, edge in brep.edges {
    for used in edge.uses {
      if rims.get(used.face) is Some(own) &&
        edge.uses.iter().filter(other => other.face == used.face).count() == 1 {
        own.push(e)
      }
    }
  }
  let outward = Array::make(brep.faces.length(), 1.0)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if f.face >= 0 && f.face < outward.length() && !f.forward {
          outward[f.face] = -1.0
        }
      }
    }
  }
  { brep, names, rims, outward, kits: Map([]), boxes: Map([]), }
}

///|
fn FaceBook::kit(self : FaceBook, f : Int32) -> FaceKit? {
  self.kits.get_or_init(f, () => FaceKit::of(self.brep, f, among=self.rims[f]))
}

///|
/// Whether the point lies on the face; none where that can't be told.
fn FaceBook::on(self : FaceBook, f : Int32, p : @values.Vec3) -> Bool? {
  guard self.kit(f) is Some(kit) else { return None }
  let mut start = kit.seeds[0]
  for s in kit.seeds {
    if (s.1 - p).len() < (start.1 - p).len() {
      start = s
    }
  }
  if kit.surf.nearest(p, start.0) is Some(uv) &&
    kit.surf.partials(uv.0, uv.1, 0) is Some(d) {
    Some((d[0][0] - p).len() <= ON_FACE && kit.trims.covers(uv))
  } else {
    None
  }
}

///|
/// A box round a flat face, by the places looked at along its edges.
fn FaceBook::box(self : FaceBook, f : Int32) -> Box3? {
  if self.boxes.get(f) is Some(box) {
    return Some(box)
  }
  guard self.kit(f) is Some(kit) && !kit.edges.is_empty() else { return None }
  let mut box = no_box
  for edge in kit.edges {
    for s in edge.seeds {
      box = box.join(s.1, s.1)
    }
  }
  // An edge bends past the places looked at by little.
  let box = box.grown(0.01 * (box.hi - box.lo).len() + ON_FACE)
  self.boxes[f] = box
  Some(box)
}

///|
/// How far the point is from a flat face, whose normal is `normal`; none where that can't be told.
fn FaceBook::from_flat(
  self : FaceBook,
  f : Int32,
  p : @values.Vec3,
  height : Double,
  normal : @values.Vec3,
) -> Double? {
  guard self.kit(f) is Some(kit) else { return None }
  if self.on(f, p - normal.scale(height)) is Some(true) {
    return Some(height.abs())
  }
  let mut best : Double? = None
  for edge in kit.edges {
    let mut near = edge.seeds[0]
    for s in edge.seeds {
      if (s.1 - p).len() < (near.1 - p).len() {
        near = s
      }
    }
    let d = match
      settle(
        Fixed(p),
        OnEdge(edge.curve, edge.interval, near.0),
        (near.1 - p).len(),
      ) {
      Some((d, _, _)) => d.fmin((near.1 - p).len())
      None => (near.1 - p).len()
    }
    if !(best is Some(old) && old <= d) {
      best = Some(d)
    }
  }
  best
}

///|
/// The feature that made the face, by its name, or whose copy it is.
fn FaceBook::maker(self : FaceBook, f : Int32) -> UInt64? {
  guard self.names.get(f) is Some(name) &&
    name.name.strip_prefix("F") is Some(rest) &&
    rest.split_once(":") is Some((id, _)) else {
    return None
  }
  let mut n = 0UL
  for c in id {
    guard c is ('0'..<='9') && n < 1_000_000_000_000_000_000UL else {
      return None
    }
    n = n * 10 + (c.to_int() - 48).to_uint64()
  }
  Some(n)
}

///|
/// The walls that cut threads leave only strips of, whole: the crests beside each thread's flanks,
/// from the first of their rims to the last.
fn crests(
  book : FaceBook,
  threads : Array[@build.NotedThread],
) -> Array[Stretch] {
  let brep = book.brep
  let cut = threads.filter(t => t.modeled && t.internal)
  if cut.is_empty() {
    return []
  }
  let free = brep.faces.map(f => {
    f.surface is (Spline(..) | RationalSpline(..) | Blend(..) | Sweep(..)) &&
    cylinder_of(f) is None
  })
  let seen = Array::make(brep.faces.length(), false)
  let out = []
  for first in 0..<brep.faces.length() {
    guard free[first] && !seen[first] else { continue }
    seen[first] = true
    let pending = [first]
    let beside = []
    while pending.pop() is Some(f) {
      for e in book.rims[f] {
        for used in brep.edges[e].uses {
          let next = used.face
          guard seen.get(next) is Some(false) else { continue }
          if free[next] {
            seen[next] = true
            pending.push(next)
          } else if !beside.contains(next) {
            beside.push(next)
          }
        }
      }
    }
    for t in cut {
      if crest(book, beside, t) is Some(stretch) {
        out.push(stretch)
        break
      }
    }
  }
  out
}

///|
fn crest(
  book : FaceBook,
  beside : Array[Int32],
  t : @build.NotedThread,
) -> Stretch? {
  guard t.axis.normalized() is Some(axis) else { return None }
  let on_axis = (p : @values.Vec3, way : @values.Vec3) => {
    let off = p - t.origin
    axis.dot(way).abs() >= SAME_WAY &&
    (off - axis.scale(off.dot(axis))).len() <= COAXIAL
  }
  let strips = []
  let mut least = 1.0 / 0.0
  for f in beside {
    if cylinder_of(book.brep.faces[f]) is Some((frame, radius)) &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(way) &&
      on_axis(frame.origin, way) {
      strips.push((f, radius))
      least = least.fmin(radius)
    }
  }
  let mut low = 1.0 / 0.0
  let mut high = -1.0 / 0.0
  let faces = []
  for strip in strips {
    guard strip.1 - least <= ON_FACE else { continue }
    faces.push(strip.0)
    for e in book.rims[strip.0] {
      let edge = book.brep.edges[e]
      let (s0, s1) = edge.interval
      // What cuts slantwise through the wall leaves short pieces that look like rims.
      if edge.curve is (Line(..) | Ellipse(..) | SurfaceIntersection(..)) {
        continue
      }
      // A rim runs round the axis: all of it is at one height and one distance.
      let mut lo = 1.0 / 0.0
      let mut hi = -1.0 / 0.0
      let mut round = true
      for k in 0..<=8 {
        let s = s0 + (s1 - s0) * k.to_double() / 8.0
        match (curve_jet(edge.parameters(), s) catch { _ => None }) {
          Some((p, _, _)) => {
            let off = p - t.origin
            let h = off.dot(axis)
            lo = lo.fmin(h)
            hi = hi.fmax(h)
            round = round &&
              ((off - axis.scale(h)).len() - strip.1).abs() <= ON_FACE
          }
          None => round = false
        }
      }
      if round && hi - lo <= ON_FACE {
        low = low.fmin(lo)
        high = high.fmax(hi)
      }
    }
  }
  // What lies as far out as the grooves reach is their ground.
  if !(high - low > COAXIAL) ||
    high <= t.start ||
    low >= t.end ||
    (least - t.root).abs() <= ON_FACE {
    return None
  }
  let into = -@geom.canonical_axis_direction(axis)
  let start = if into.dot(axis) < 0.0 { high } else { low }
  Some({
    at: t.origin + axis.scale(start),
    axis: into,
    d: 2.0 * least,
    depth: high - low,
    faces,
    crest: true,
  })
}

///|
/// The round holes of a body with those that a cut thread broke into strips whole.
fn whole_bores(
  book : FaceBook,
  threads : Array[@build.NotedThread],
) -> Array[Bore] raise Refused {
  let mut own = bores(book.brep)
  for w in crests(book, threads) {
    let mut t = (0.0, w.depth)
    let faces = w.faces.copy()
    let kept = []
    for b in own {
      let off = b.point - w.at
      let up = off.dot(w.axis)
      let (lo, hi) = if b.axis.dot(w.axis) >= 0.0 {
        (up + b.t.0, up + b.t.1)
      } else {
        (up - b.t.1, up - b.t.0)
      }
      if b.slot is None &&
        (b.d - w.d).abs() <= NEAR &&
        b.axis.dot(w.axis).abs() >= PARALLEL &&
        (off - w.axis.scale(up)).len() <= COAXIAL &&
        hi >= t.0 - COAXIAL &&
        lo <= t.1 + COAXIAL {
        t = (t.0.fmin(lo), t.1.fmax(hi))
        for f in b.faces {
          if !faces.contains(f) {
            faces.push(f)
          }
        }
      } else {
        kept.push(b)
      }
    }
    kept.push({ point: w.at, axis: w.axis, d: w.d, t, slot: None, faces, })
    own = kept
  }
  own
}

///|
/// Where `b` runs along the axis of `a`, from its start.
fn Stretch::run(a : Stretch, b : Stretch) -> (Double, Double) {
  let start = (b.at - a.at).dot(a.axis)
  if a.axis.dot(b.axis) >= 0.0 {
    (start, start + b.depth)
  } else {
    (start - b.depth, start)
  }
}

///|
/// The stretches that make one hole each: those on one axis that meet end to end.
fn stretches_together(all : Array[Stretch]) -> Array[Array[Int32]] {
  let sets = Array::makei(all.length(), i => i)
  // By where the axis crosses the plane it is squarest to.
  let cells : Map[(Int32, Int64, Int64), Array[Int32]] = Map([])
  let cell = (s : Stretch) => {
    let a = (s.axis.x.abs(), s.axis.y.abs(), s.axis.z.abs())
    let k = if a.2 >= a.0 && a.2 >= a.1 {
      2
    } else if a.1 >= a.0 {
      1
    } else {
      0
    }
    let foot = s.at - s.axis.scale(part(s.at, k) / part(s.axis, k))
    (
      k,
      part(foot, (k + 1) % 3).floor().to_int64(),
      part(foot, (k + 2) % 3).floor().to_int64(),
    )
  }
  for i, s in all {
    cells.get_or_init(cell(s), () => []).push(i)
  }
  for i, a in all {
    let (k, u, v) = cell(a)
    for du in -1L..<=1 {
      for dv in -1L..<=1 {
        for j in cells.get((k, u + du, v + dv)).unwrap_or([]) {
          let b = all[j]
          guard j > i && a.axis.dot(b.axis).abs() >= SAME_WAY else { continue }
          let off = b.at - a.at
          let (lo, hi) = a.run(b)
          if (off - a.axis.scale(off.dot(a.axis))).len() <= COAXIAL &&
            lo <= a.depth + COAXIAL &&
            hi >= -COAXIAL {
            @union_find.union(sets, i, j)
          }
        }
      }
    }
  }
  let groups : Map[Int32, Array[Int32]] = Map([])
  for i in 0..<all.length() {
    groups.get_or_init(@union_find.find(sets, i), () => []).push(i)
  }
  groups.values().collect()
}

///|
/// The stretches of one hole laid along its axis.
priv struct Laid {
  at : @values.Vec3
  axis : @values.Vec3
  narrowest : Stretch
  /// Where each begins and ends, and its diameter.
  parts : Array[(Double, Double, Double)]
  lo : Double
  hi : Double
  /// The radius of the wall at each end.
  radii : (Double, Double)
}

///|
fn Laid::of(all : Array[Stretch], members : Array[Int32]) -> Laid {
  let first = all[members[0]]
  let mut narrowest = first
  let parts = []
  let mut lo = 1.0 / 0.0
  let mut hi = -1.0 / 0.0
  for i in members {
    let s = all[i]
    let (a, b) = first.run(s)
    parts.push((a, b, s.d))
    lo = lo.fmin(a)
    hi = hi.fmax(b)
    // Of two as wide the one with the thread.
    if s.d < narrowest.d - (if narrowest.crest { ON_FACE } else { 0.0 }) ||
      (s.crest && !narrowest.crest && s.d <= narrowest.d + ON_FACE) {
      narrowest = s
    }
  }
  let mut at_lo = 0.0
  let mut at_hi = 0.0
  for p in parts {
    if (p.0 - lo).abs() <= COAXIAL {
      at_lo = at_lo.fmax(0.5 * p.2)
    }
    if (p.1 - hi).abs() <= COAXIAL {
      at_hi = at_hi.fmax(0.5 * p.2)
    }
  }
  let radii = (at_lo, at_hi)
  { at: first.at, axis: first.axis, narrowest, parts, lo, hi, radii, }
}

///|
/// The low and the high end: where it is, the way out there and the wall's radius.
fn Laid::ends(self : Laid) -> Array[(@values.Vec3, @values.Vec3, Double)] {
  [
    (self.at + self.axis.scale(self.lo), -self.axis, self.radii.0),
    (self.at + self.axis.scale(self.hi), self.axis, self.radii.1),
  ]
}

///|
/// A cone face: its tip, its axis and the tangent of its angle with it.
priv struct Coned {
  face : Int32
  apex : @values.Vec3
  axis : @values.Vec3
  slope : Double
}

///|
/// Whether the tip of the cone lies on the line, and how far along it.
fn Coned::along(
  self : Coned,
  from : @values.Vec3,
  way : @values.Vec3,
) -> Double? {
  let off = self.apex - from
  let up = off.dot(way)
  if self.axis.dot(way).abs() >= SAME_WAY &&
    (off - way.scale(up)).len() <= COAXIAL {
    Some(up)
  } else {
    None
  }
}

///|
/// The cones of a body and its flat faces with their normals.
fn cones_and_flats(
  book : FaceBook,
) -> (Array[Coned], Array[(Int32, @values.Vec3, @values.Vec3)]) {
  let cones = []
  let flats = []
  for i, face in book.brep.faces {
    match face.surface {
      Cone(frame~, radius_at_origin~, half_angle~) => {
        let slope = @det.tan(half_angle)
        if frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
          slope.abs() > 1.0e-6 {
          cones.push({
            face: i,
            apex: frame.origin - axis.scale(radius_at_origin / slope),
            axis,
            slope: slope.abs(),
          })
        }
      }
      Plane(origin~, u_axis~, v_axis~) =>
        if u_axis.cross(v_axis).normalized() is Some(normal) {
          flats.push((i, origin, normal.scale(book.outward[i])))
        }
      PlaneThrough(origin~, u_point~, v_point~) =>
        if (u_point - origin).cross(v_point - origin).normalized()
          is Some(normal) {
          flats.push((i, origin, normal.scale(book.outward[i])))
        }
      _ => ()
    }
  }
  (cones, flats)
}

///|
/// Where to look past an end of a hole for a floor, on its axis and near its wall; none where a
/// drill's point closes it.
fn past_end(
  cones : Array[Coned],
  end : (@values.Vec3, @values.Vec3, Double),
) -> (@values.Vec3, @values.Vec3)? {
  let (at, out, radius) = end
  let pointed = cones
    .iter()
    .any(c => {
      c.along(at, out) is Some(up) &&
      up > 0.0 &&
      (up * c.slope - radius).abs() <= 0.02 * radius + 1.0e-6
    })
  if pointed {
    return None
  }
  let past = at + out.scale((radius * 0.05).clamp(min=1.0e-3, max=0.5))
  Some((past, past + square_to(out).scale(0.98 * radius)))
}

///|
/// A direction square to this one.
fn square_to(v : @values.Vec3) -> @values.Vec3 {
  let a = if v.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y }
  v.cross(a).normalized().unwrap_or(@values.vec3_z)
}

///|
/// Which of the points lie in the material. One on the skin doesn't.
fn in_material(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
) -> Array[Bool] raise Refused {
  if points.is_empty() {
    return []
  }
  @boolean.contains(brep, points) catch {
    Ambiguous(_) =>
      points.map(p => {
        @boolean.contains(brep, [p])[0] catch {
          Ambiguous(_) => false
          e => raise Refused(e.to_string())
        }
      })
    e => raise Refused(e.to_string())
  }
}

///|
/// The countersink or chamfer that a hole starts with at `at`, where its wall is `radius` wide.
/// With `rim` it must begin right there, not past another step.
fn sink_at(
  book : FaceBook,
  cones : Array[Coned],
  at : @values.Vec3,
  into : @values.Vec3,
  radius : Double,
  rim : Bool,
) -> Countersink? raise Refused {
  for c in cones {
    guard c.along(at, into) is Some(tip) && tip > 0.0 else { continue }
    let wide = tip * c.slope
    guard wide > radius * (1.0 + WIDER) else { continue }
    let length = (wide - radius) / c.slope
    let side = square_to(into)
    let on = (t : Double) => {
      let p = at +
        into.scale(length * t) +
        side.scale(wide - (wide - radius) * t)
      guard book.on(c.face, p) is Some(on) else {
        raise Refused("where the cone of a hole ends can't be told")
      }
      on
    }
    if on(0.5) && (!rim || on(0.02)) {
      return Some({
        diameter: 2.0 * wide,
        angle: 2.0 * @det.atan(c.slope) * 180.0 / PI,
      })
    }
  }
  None
}

///|
/// How far a hole leans from the normal of the flat face it starts on.
fn lean_of(
  book : FaceBook,
  flats : Array[(Int32, @values.Vec3, @values.Vec3)],
  at : @values.Vec3,
  into : @values.Vec3,
  radius : Double,
) -> Double? {
  let reach = radius * 1.001 + 1.0e-6
  let mut best : (Double, @values.Vec3)? = None
  for flat in flats {
    let (f, origin, normal) = flat
    let height = (at - origin).dot(normal)
    if into.dot(normal) < -1.0e-9 &&
      height.abs() <= reach &&
      !(book.box(f) is Some(box) && box.away(at).sqrt() > 2.0 * reach) &&
      book.from_flat(f, at, height, normal) is Some(d) &&
      d <= 2.0 * reach &&
      !(best is Some(old) && old.0 <= d) {
      best = Some((d, normal))
    }
  }
  guard best is Some((_, normal)) else { return None }
  let sine = into.cross(normal).len()
  Some(@det.atan2(sine, -into.dot(normal)) * 180.0 / PI)
}

///|
/// What the design's steps say of a hole: their names, and the thread a hole step was given.
priv struct Sources {
  names : Map[UInt64, String]
  tapped : Map[UInt64, String]
  /// The hole steps.
  drilled : Map[UInt64, Unit]
  /// The steps whose round walls wind up and are no holes.
  winding : Map[UInt64, Unit]
}

///|
fn Sources::of(model : @build.Model) -> Sources raise Refused {
  let names = Map([])
  for f in model.features() {
    names[f.id] = f.name
  }
  let tapped = Map([])
  let drilled = Map([])
  let winding = Map([])
  if written(model).get("features") is Some(Array(features)) {
    for f in features {
      if f is Object(fields) && fields.get("type") is Some(String("hole")) {
        let id = id_at(fields, "id")
        drilled[id] = ()
        if fields.get("thread") is Some(String(thread)) {
          tapped[id] = thread
        }
      } else if f is Object(fields) &&
        fields.get("type") is Some(String("coil" | "thread")) {
        winding[id_at(fields, "id")] = ()
      }
    }
  }
  { names, tapped, drilled, winding, }
}

///|
/// The thread along most of the hole, of the size `like` where that is given.
fn thread_in(
  threads : Array[@build.NotedThread],
  at : @values.Vec3,
  into : @values.Vec3,
  depth : Double,
  diameter : Double,
  like : @threads.Thread?,
) -> @build.NotedThread? {
  let mut best : (Double, @build.NotedThread)? = None
  for t in threads {
    // A wider drill can take a cut thread away and leave its record.
    guard t.internal && (!t.modeled || diameter < t.major) else { continue }
    if like is Some(size) &&
      (
        (t.major - size.major).abs() >= 1.0e-6 ||
        (t.pitch - size.pitch).abs() >= 1.0e-6
      ) {
      continue
    }
    guard t.axis.normalized() is Some(axis) else { continue }
    let off = t.origin - at
    if axis.cross(into).len() > 1.0e-3 ||
      (off - into.scale(off.dot(into))).len() > COAXIAL {
      continue
    }
    let a = off.dot(into) + t.start * axis.dot(into)
    let b = off.dot(into) + t.end * axis.dot(into)
    let shared = depth.fmin(a.fmax(b)) - 0.0.fmax(a.fmin(b))
    if shared > 1.0e-6 && !(best is Some(old) && old.0 > shared) {
      best = Some((shared, t))
    }
  }
  best.map(b => b.1)
}

///|
/// A length to a thousandth of a millimetre, as holes are told apart.
fn thousandths(x : Double) -> Int64 {
  (x * 1000.0).round().to_int64()
}

///|
/// Whether the two are one line of a hole table.
fn Hole::same(self : Hole, other : Hole) -> Bool {
  let thread = (h : Hole) => h.thread.map(t => (t.designation, t.hand, t.class))
  let bore = (h : Hole) => {
    h.counterbore.map(c => (thousandths(c.diameter), thousandths(c.depth)))
  }
  let sink = (h : Hole) => {
    h.countersink.map(c => (thousandths(c.diameter), thousandths(c.angle)))
  }
  thousandths(self.diameter) == thousandths(other.diameter) &&
  thousandths(self.depth) == thousandths(other.depth) &&
  self.through == other.through &&
  thread(self) == thread(other) &&
  bore(self) == bore(other) &&
  sink(self) == sink(other)
}

///|
/// Into how many parts a turn is divided to see how much of it a round wall takes.
const TURN_PARTS : Int32 = 36

///|
/// Round walls on one axis and of one size, and which parts of the turn they take at each of some
/// heights.
priv struct RoundWall {
  hole : BrokenHole
  /// A direction square to the axis.
  side : @values.Vec3
  taken : Map[Int32, Set[Int32]]
}

///|
/// Note what the face takes of the turn.
fn RoundWall::take(self : RoundWall, brep : @brep.Brep, f : Int32) -> Unit {
  let face = brep.faces[f]
  let axis = self.hole.axis
  let other = axis.cross(self.side)
  // Ten heights to a diameter.
  let layer = 0.1 * self.hole.diameter
  let surf = Surf::of(face) catch { _ => return }
  let trims = Trims::of(brep, f) catch { _ => return }
  let (u, v) = trims.extent()
  // Two to each part of a turn: what a cut thread leaves may wind round many times.
  let steps = (way : @values.Vec3, size : Double, least : Int32) => {
    let turns = way.len() * size / (0.5 * TAU * self.hole.diameter)
    if turns > 0.0 {
      least.max((turns.fmin(20.0) * 72.0).ceil().to_int())
    } else {
      least
    }
  }
  let middle = (0.5 * (u.0 + u.1), 0.5 * (v.0 + v.1))
  guard surf.partials(middle.0, middle.1, 1) is Some(ways) else { return }
  let across = steps(ways[1][0], u.1 - u.0, 72)
  let down = steps(ways[0][1], v.1 - v.0, 48)
  for i in 0..<across {
    for j in 0..<down {
      let at = (
        u.0 + (u.1 - u.0) * (i.to_double() + 0.5) / across.to_double(),
        v.0 + (v.1 - v.0) * (j.to_double() + 0.5) / down.to_double(),
      )
      guard trims.covers(at) && surf.partials(at.0, at.1, 0) is Some(p) else {
        continue
      }
      let off = p[0][0] - self.hole.at
      let turn = @det.atan2(off.dot(other), off.dot(self.side)) / TAU
      let part = ((turn - turn.floor()) * TURN_PARTS.to_double()).to_int()
      let height = (off.dot(axis) / layer).floor().to_int()
      self.taken.get_or_init(height, () => Set([])).insert(part)
    }
  }
}

///|
/// The round walls that are in none of the stretches `read`, each axis and size once: all of hole
/// steps, and those of other steps that go round by more than half a turn.
fn broken_holes(
  body : @build.Shown,
  book : FaceBook,
  sources : Sources,
  read : Array[Int32],
) -> Array[BrokenHole] {
  let known = Array::make(book.brep.faces.length(), false)
  for f in read {
    known[f] = true
  }
  let found : Array[RoundWall] = []
  for f, face in book.brep.faces {
    guard !known[f] &&
      book.maker(f) is Some(id) &&
      sources.names.get(id) is Some(name) &&
      cylinder_of(face) is Some((frame, radius)) &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
      (
        sources.drilled.contains(id) ||
        (
          !sources.winding.contains(id) &&
          hollow(face, book.outward[f] > 0.0, frame.origin, axis)
        )
      ) else {
      continue
    }
    let drilled = sources.drilled.contains(id)
    // What several cuts left of one wall counts together.
    let wall = match
      found
      .iter()
      .find_first(w => {
        let o = w.hole
        let off = frame.origin - o.at
        (o.source.0 == id || !(drilled || sources.drilled.contains(o.source.0))) &&
        (o.diameter - 2.0 * radius).abs() <= COAXIAL &&
        o.axis.dot(axis).abs() >= SAME_WAY &&
        (off - o.axis.scale(off.dot(o.axis))).len() <= COAXIAL
      }) {
      Some(w) => w
      None => {
        let w : RoundWall = {
          hole: {
            body: body.title,
            source: (id, name),
            at: frame.origin,
            axis,
            diameter: 2.0 * radius,
          },
          side: square_to(axis),
          taken: Map([]),
        }
        found.push(w)
        w
      }
    }
    if !drilled {
      wall.take(book.brep, f)
    }
  }
  found
  .filter(w => {
    sources.drilled.contains(w.hole.source.0) ||
    // Half a turn touches one part more than half of them.
    w.taken.values().any(parts => parts.length() > TURN_PARTS / 2 + 1)
  })
  .map(w => w.hole)
}

///|
/// The step that made a wall, and its name.
fn FaceBook::source_of(
  self : FaceBook,
  wall : Stretch,
  sources : Sources,
) -> (UInt64, String)? {
  let probe = wall.at +
    wall.axis.scale(0.5 * wall.depth) +
    square_to(wall.axis).scale(0.5 * wall.d)
  let round = wall.faces.filter(f => cylinder_of(self.brep.faces[f]) is Some(_))
  let face = round
    .iter()
    .find_first(f => self.on(f, probe) is Some(true))
    .unwrap_or(round.get(0).unwrap_or(-1))
  match self.maker(face) {
    Some(id) => sources.names.get(id).map(name => (id, name))
    None => None
  }
}

///|
/// The holes of one body, what is left of others, those closed at both ends, and why one of them may have a thread that isn't
/// given.
fn body_holes(
  body : @build.Shown,
  brep : @brep.Brep,
  sources : Sources,
) -> (Array[Hole], Array[BrokenHole], Array[ClosedHole], String?) raise Refused {
  let book = FaceBook::of(brep, body.faces)
  let all : Array[Stretch] = crests(book, body.threads)
  let read = all.iter().flat_map(s => s.faces.iter()).collect()
  for b in bores(brep) {
    read.append(b.faces)
    guard b.slot is None else { continue }
    let axis = downward(b.axis)
    let from = if axis.dot(b.axis) >= 0.0 { b.t.0 } else { b.t.1 }
    all.push({
      at: b.point + b.axis.scale(from),
      axis,
      d: b.d,
      depth: b.t.1 - b.t.0,
      faces: b.faces,
      crest: false,
    })
  }
  let broken = broken_holes(body, book, sources, read)
  if all.is_empty() {
    return ([], broken, [], None)
  }
  if all.length() > MOST_BORES {
    raise Refused("more than \{MOST_BORES} bores")
  }
  let (cones, flats) = cones_and_flats(book)
  let runs = stretches_together(all).map(members => Laid::of(all, members))
  let probes = []
  // For each end the number of its first point, or none for a drill's point.
  let ends = runs.map(run => {
    run
    .ends()
    .map(end => {
      past_end(cones, end).map(p => {
        probes.push(p.0)
        probes.push(p.1)
        probes.length() - 2
      })
    })
  })
  let inside = in_material(brep, probes)
  let shut = (first : Int32?) => {
    match first {
      Some(i) => inside[i] || inside[i + 1]
      None => true
    }
  }
  let out = []
  let closed : Array[ClosedHole] = []
  let mut unsure = body.threads_doubt
  for i, run in runs {
    let (shut_lo, shut_hi) = (shut(ends[i][0]), shut(ends[i][1]))
    let source = book.source_of(run.narrowest, sources)
    // A closed void has no way in.
    if shut_lo && shut_hi {
      let (at, out_way, _) = run.ends()[1]
      closed.push({
        body: body.title,
        source,
        at,
        axis: -out_way,
        diameter: run.narrowest.d,
      })
      continue
    }
    let through = !shut_lo && !shut_hi
    let least = run.narrowest.d
    let wider = (d : Double) => d > least * (1.0 + WIDER) + 1.0e-6
    let dressed = (end : (@values.Vec3, @values.Vec3, Double)) => {
      wider(2.0 * end.2) ||
      sink_at(book, cones, end.0, -end.1, end.2, false) is Some(_)
    }
    // In from the open end; through ones from the end with a counterbore or countersink.
    let two = run.ends()
    let (low, high) = (two[0], two[1])
    let turned = if through { dressed(high) && !dressed(low) } else { shut_lo }
    let (at, out_way, radius) = if turned { high } else { low }
    let into = -out_way
    let depth = run.hi - run.lo
    let from_start = (p : (Double, Double, Double)) => {
      if turned {
        (run.hi - p.1, run.hi - p.0)
      } else {
        (p.0 - run.lo, p.1 - run.lo)
      }
    }
    let mut counterbore : Counterbore? = None
    let floors = []
    for p in run.parts {
      guard wider(p.2) else { continue }
      let (a, b) = from_start(p)
      floors.push(b)
      if a.abs() <= COAXIAL && !(counterbore is Some(c) && c.diameter > p.2) {
        counterbore = Some({ diameter: p.2, depth: b, })
      }
    }
    floors.sort()
    let mut countersink = sink_at(book, cones, at, into, radius, false)
    for floor in floors {
      // One under its head's clearance starts at the floor of that.
      if countersink is None {
        countersink = sink_at(
          book,
          cones,
          at + into.scale(floor),
          into,
          0.5 * least,
          true,
        )
      }
    }
    let widest = radius
      .fmax(countersink.map_or(0.0, c => 0.5 * c.diameter))
      .fmax(counterbore.map_or(0.0, c => 0.5 * c.diameter))
    let lean = lean_of(book, flats, at, into, widest)
    let given = match source {
      Some((id, _)) => sources.tapped.get(id)
      None => None
    }
    let size = match given {
      Some(text) => Some(@threads.read(text)) catch { _ => None }
      None => None
    }
    let noted = thread_in(body.threads, at, into, depth, least, size)
    let thread : HoleThread? = noted.map(t => {
      let designation = match (size, given) {
        (Some(_), Some(text)) => text.trim().to_owned()
        _ => t.designation
      }
      { designation, hand: t.hand, class: t.class, modeled: t.modeled, }
    })
    if given is Some(text) &&
      source is Some((_, name)) &&
      thread is None &&
      unsure is None {
      unsure = Some(
        "the thread `\{text}` that `\{name}` was given isn't known where it is now",
      )
    }
    out.push({
      body: body.title,
      center: at,
      axis: into,
      diameter: least,
      depth,
      through,
      thread,
      counterbore,
      countersink,
      source,
      lean,
    })
  }
  out.sort_by((a, b) => {
    match a.center.x.compare(b.center.x) {
      0 =>
        match a.center.y.compare(b.center.y) {
          0 => a.center.z.compare(b.center.z)
          c => c
        }
      c => c
    }
  })
  (out, broken, closed, unsure)
}

///|
fn inside_box(p : @values.Vec3, lo : @values.Vec3, hi : @values.Vec3) -> Bool {
  lo.x <= p.x &&
  p.x <= hi.x &&
  lo.y <= p.y &&
  p.y <= hi.y &&
  lo.z <= p.z &&
  p.z <= hi.z
}

///|
/// The holes of the bodies with the titles `names`, or of all; `within` keeps those that start in
/// the box between two corners.
pub fn holes_of(
  model : @build.Model,
  names~ : Array[String] = [],
  within? : (@values.Vec3, @values.Vec3),
) -> HoleTable raise Refused {
  if within is Some((lo, hi)) &&
    !(lo.is_finite() &&
    hi.is_finite() &&
    lo.x <= hi.x &&
    lo.y <= hi.y &&
    lo.z <= hi.z) {
    raise Refused("the box must run from its smallest corner to its largest")
  }
  let shown = model.bodies()
  let sources = Sources::of(model)
  let holes : Array[Hole] = []
  let broken = []
  let closed : Array[ClosedHole] = []
  let unchecked = []
  let unsure = []
  let mut outside = 0
  for i in chosen(shown, names) {
    let b = shown[i]
    guard b.brep is Some(brep) else {
      unchecked.push((b.title, "its shape isn't known here"))
      continue
    }
    if b.holes is Some(_) {
      unchecked.push((b.title, PERFORATED))
      continue
    }
    let (own, left, shut, doubt) = body_holes(b, brep, sources) catch {
      Refused(why) => {
        unchecked.push((b.title, why))
        continue
      }
    }
    for h in left {
      if within is Some((lo, hi)) && !inside_box(h.at, lo, hi) {
        continue
      }
      broken.push(h)
    }
    for h in shut {
      if within is Some((lo, hi)) && !inside_box(h.at, lo, hi) {
        continue
      }
      closed.push(h)
    }
    if doubt is Some(why) {
      unsure.push((b.title, why))
    }
    for h in own {
      if within is Some((lo, hi)) && !inside_box(h.center, lo, hi) {
        outside += 1
      } else {
        holes.push(h)
      }
    }
  }
  let groups : Array[HoleGroup] = []
  let by_size : Map[(Int64, Int64), Array[Int32]] = Map([])
  for i, h in holes {
    let near = by_size.get_or_init(
      (thousandths(h.diameter), thousandths(h.depth)),
      () => [],
    )
    match near.iter().find_first(g => groups[g].like.same(h)) {
      Some(g) => groups[g].holes.push(i)
      None => {
        near.push(groups.length())
        groups.push({ like: h, holes: [i], })
      }
    }
  }
  { holes, groups, outside, broken, closed, unchecked, unsure, }
}
