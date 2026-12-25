// Ported from crates/engine/src/cmd/surface_analysis.rs: the thickness of the material behind a
// body's faces, straight through or as the largest ball that fits, at points all over them.

///|
/// How the thickness at a point of a face is taken.
#derive(Eq, @debug.Debug)
pub(all) enum Gauge {
  /// Straight into the material to where it ends.
  Ray
  /// The diameter of the largest ball in the material that touches the face there.
  Ball
}

///|
/// Most bodies measured at once.
const MOST_GAUGED : Int32 = 64

///|
/// Most points on one body: a body with more is left out.
const MOST_GAUGE_POINTS : Int32 = 400000

///|
/// A flat stretch gets points inside until there are this many on the body.
const MOST_INNER_POINTS : Int32 = 2400

///|
/// The work of one analysis over all its bodies, in triangles and outline pieces gone through.
const MOST_GAUGE_WORK : Int64 = 30000000L

///|
/// Most steps a ball takes to its size.
const MOST_BALL_STEPS : Int32 = 32

///|
/// Where the way in ends sooner, in mm, it starts from a knife edge.
const KNIFE_EDGE : Double = 1.0e-3

///|
/// How far the skin turns, in radians, at an edge the margin counts from.
const SHARP_TURN : Double = 0.08726646259971647

///|
/// How far it turns at an edge where no ball fits.
const CREASE_TURN : Double = 1.0e-3

///|
/// A place where the thickness was measured.
pub struct ThickPlace {
  thickness : Double
  at : @values.Vec3
  face : Int32
  /// The middle of the ball.
  centre : @values.Vec3?
}

///|
/// The thickness behind a body's faces at the corners of a mesh of it, which has points inside
/// flat faces too when balls are measured or a margin is kept.
pub struct Thickness {
  /// Each corner by the face it is on: two faces have their own at one place.
  places : Array[(@values.Vec3, Int32)]
  /// By corner, none where it wasn't measured.
  values : Array[Double?]
  centres : Array[@values.Vec3?]
  /// The mesh, by the corners above.
  triangles : Array[(Int32, Int32, Int32)]
  /// Corners within the margin of a sharp edge, which are not measured.
  near_edge : Array[Bool]
  /// How many could not be measured, and how many were left to keep the work bounded.
  untold : Int32
  left : Int32
}

///|
/// What was measured of one body, or why nothing was; both where the shape isn't all there.
pub struct BodyThickness {
  title : String
  found : Thickness?
  why : String?
}

///|
/// The thickness of each shown body, at the corners of its mesh. Points nearer than `margin` to
/// a sharp edge are left out. The titles past the first 64 bodies come second.
pub fn thicknesses(
  model : @build.Model,
  gauge~ : Gauge = Ray,
  margin~ : Double = 0.0,
) -> (Array[BodyThickness], Array[String]) raise Refused {
  sound_margin(margin)
  let shown = model.bodies().filter(b => b.visible && b.opacity > 0.0)
  let out = []
  let past = []
  let mut left = MOST_GAUGE_WORK
  for i, b in shown {
    if i >= MOST_GAUGED {
      past.push(b.title)
      continue
    }
    // What one body doesn't need is there for the ones after it.
    let bodies = Int32::min(shown.length(), MOST_GAUGED) - i
    let share = left / bodies.to_int64()
    guard b.brep is Some(brep) else {
      out.push({
        title: b.title,
        found: None,
        why: Some("its shape isn't known here"),
      })
      continue
    }
    let (found, why) = try {
      let (found, work) = thickness_within(brep, None, gauge, margin, share)
      left -= work
      if left < 0L {
        left = 0L
      }
      (Some(found), if b.holes is Some(_) { Some(PERFORATED) } else { None })
    } catch {
      Refused(why) => (None, Some(why))
    }
    out.push({ title: b.title, found, why, })
  }
  (out, past)
}

///|
fn sound_margin(margin : Double) -> Unit raise Refused {
  if !(margin >= 0.0 && margin < 1.0e6) {
    raise Refused("The margin must be 0 or more and less than 1000000 mm.")
  }
}

///|
/// The thickness of the material behind the faces of a closed body, at the corners of `mesh` or
/// of a mesh made here.
pub fn thickness(
  brep : @brep.Brep,
  mesh? : @tess.BodyMesh,
  gauge~ : Gauge = Ray,
  margin~ : Double = 0.0,
) -> Thickness raise Refused {
  sound_margin(margin)
  thickness_within(brep, mesh, gauge, margin, MOST_GAUGE_WORK).0
}

///|
fn thickness_within(
  brep : @brep.Brep,
  mesh : @tess.BodyMesh?,
  gauge : Gauge,
  margin : Double,
  most : Int64,
) -> (Thickness, Int64) raise Refused {
  if brep.edges.iter().any(e => e.uses.length() == 1) {
    raise Refused("a body that is not closed has no material behind its faces")
  }
  let mesh = match mesh {
    Some(mesh) => mesh
    None =>
      @tess.tessellate(brep, Display(Normal)) catch {
        _ => raise Refused("the body has no mesh to take points from")
      }
  }
  let grid = Grid::of(mesh)
  if gauge is Ball || margin > 0.0 {
    grid.fill(brep)
  }
  let count = grid.places.length()
  if count > MOST_GAUGE_POINTS {
    raise Refused("it has too many points to measure")
  }
  let fine = @tess.tessellate(brep, Display(Fine)) catch {
    _ => raise Refused("the body has no mesh to look from")
  }
  let skin = Skin::on(brep, fine, Display(Fine))
  let rays = Rays::of(skin)
  let near_edge = Array::make(count, false)
  let values : Array[Double?] = Array::make(count, None)
  let centres : Array[@values.Vec3?] = Array::make(count, None)
  let feet = grid.feet(skin)
  let sharp = if margin > 0.0 { rims(skin, SHARP_TURN) } else { [] }
  let creases = if gauge is Ball { rims(skin, CREASE_TURN) } else { [] }
  let mut untold = 0
  let mut left = 0
  for i in grid.order() {
    if rays.work > most {
      left += 1
      continue
    }
    rays.work += 10L + (sharp.length() + creases.length()).to_int64()
    let (at, _) = grid.places[i]
    if sharp.iter().any(r => r.within(at, margin, skin.size)) {
      near_edge[i] = true
      continue
    }
    // In a corner that opens outward no ball fits.
    if creases.iter().any(r => r.within(at, 2.0 * TOUCHING, skin.size)) {
      values[i] = Some(0.0)
      centres[i] = Some(at)
      continue
    }
    guard feet[i] is Some((p, n)) &&
      rays.through(p, -n) is Some(t) &&
      t > KNIFE_EDGE else {
      untold += 1
      continue
    }
    if gauge is Ray {
      values[i] = Some(t)
      continue
    }
    match rays.ball(p, -n, 0.5 * t) {
      Some(r) => {
        values[i] = Some(2.0 * r)
        centres[i] = Some(p - n.scale(r))
      }
      None => untold += 1
    }
  }
  (
    {
      places: grid.places,
      values,
      centres,
      triangles: grid.triangles,
      near_edge,
      untold,
      left,
    },
    rays.work,
  )
}

///|
/// The radius of the largest ball, up to `most`, that touches the skin at `p` with the material
/// along `d`: made smaller to pass through the nearest point of the skin inside it, until there
/// is none.
fn Rays::ball(
  self : Rays,
  p : @values.Vec3,
  d : @values.Vec3,
  most : Double,
) -> Double? {
  let mut r = most
  for _ in 0..<MOST_BALL_STEPS {
    self.work += 200L
    guard self.skin.nearest(p + d.scale(r)) is Some((gap, q, _, _, _)) else {
      return None
    }
    if gap >= r - (1.0e-7 * r).fmax(1.0e-6) {
      return Some(r)
    }
    let to = q - p
    let along = to.dot(d)
    if !(along > 0.0) {
      return None
    }
    let next = to.dot(to) / (2.0 * along)
    if !(next > 0.0 && next < r) {
      return None
    }
    r = next
  }
  None
}

///|
/// The points to measure at: the corners of a mesh, by face.
priv struct Grid {
  places : Array[(@values.Vec3, Int32)]
  mut triangles : Array[(Int32, Int32, Int32)]
}

///|
fn Grid::of(mesh : @tess.BodyMesh) -> Grid {
  let places = []
  let triangles = []
  let known : Map[(Int32, Int32), Int32] = Map([])
  for i, t in mesh.triangles {
    let face = mesh.face_of_triangle[i]
    let corner = (v : Int32) => {
      known.get_or_init((v, face), () => {
        places.push((mesh.positions[v], face))
        places.length() - 1
      })
    }
    let a = corner(t.0)
    let b = corner(t.1)
    let c = corner(t.2)
    triangles.push((a, b, c))
  }
  { places, triangles, }
}

///|
/// Cuts the triangles of flat faces, and those along the straight lines of round ones, at the
/// middle of their long sides, the longest first.
fn Grid::fill(self : Grid, brep : @brep.Brep) -> Unit {
  let least = (@tess.body_size(brep) / 14.0).fmax(0.5).fmin(3.0)
  let forms : Array[Surf?] = brep.faces.map(f => {
    let form = Some(Surf::of({ ..f, nurbs: None, })) catch { _ => None }
    match form {
      Some(Flat(_, _, _) | Turned(outline=Straight(..), ..)) => form
      _ => None
    }
  })
  let length = (a : Int32, b : Int32) => {
    (self.places[a].0 - self.places[b].0).len()
  }
  let mut over = 0.0
  for t in self.triangles {
    over = over
      .fmax(length(t.0, t.1))
      .fmax(length(t.1, t.2))
      .fmax(length(t.2, t.0))
  }
  while over > least && self.places.length() < MOST_INNER_POINTS {
    over = (0.7 * over).fmax(least)
    let middles : Map[(Int32, Int32), Int32?] = Map([])
    let middle = (a : Int32, b : Int32) => {
      if length(a, b) <= over {
        return None
      }
      middles.get_or_init(if a < b { (a, b) } else { (b, a) }, () => {
        let (p, face) = self.places[a]
        let q = self.places[b].0
        let m = (p + q).scale(0.5)
        guard forms[face] is Some(form) &&
          form.nearest(m, (0.0, 0.0)) is Some(uv) &&
          form.partials(uv.0, uv.1, 0) is Some(e) &&
          (e[0][0] - m).len() <= 1.0e-6 * (p - q).len() else {
          return None
        }
        self.places.push((m, face))
        Some(self.places.length() - 1)
      })
    }
    let next = []
    for t in self.triangles {
      let (a, b, c) = t
      match (middle(a, b), middle(b, c), middle(c, a)) {
        (Some(ab), Some(bc), Some(ca)) => {
          next.push((a, ab, ca))
          next.push((ab, b, bc))
          next.push((ca, bc, c))
          next.push((ab, bc, ca))
        }
        (Some(ab), Some(bc), None) => {
          next.push((a, ab, c))
          next.push((ab, b, bc))
          next.push((ab, bc, c))
        }
        (Some(ab), None, Some(ca)) => {
          next.push((a, ab, ca))
          next.push((ab, b, c))
          next.push((ab, c, ca))
        }
        (None, Some(bc), Some(ca)) => {
          next.push((a, b, bc))
          next.push((a, bc, ca))
          next.push((ca, bc, c))
        }
        (Some(ab), None, None) => {
          next.push((a, ab, c))
          next.push((ab, b, c))
        }
        (None, Some(bc), None) => {
          next.push((a, b, bc))
          next.push((a, bc, c))
        }
        (None, None, Some(ca)) => {
          next.push((a, b, ca))
          next.push((ca, b, c))
        }
        (None, None, None) => next.push(t)
      }
    }
    self.triangles = next
  }
}

///|
/// The points in an order that goes round all faces, and on each halves the gaps between those
/// taken.
fn Grid::order(self : Grid) -> Array[Int32] {
  let by_face : Map[Int32, Array[Int32]] = Map([])
  for i, p in self.places {
    match by_face.get(p.1) {
      Some(list) => list.push(i)
      None => by_face[p.1] = [i]
    }
  }
  let lists = by_face.values().map(spread).to_array()
  let out = []
  for round = 0; out.length() < self.places.length(); round = round + 1 {
    for list in lists {
      if round < list.length() {
        out.push(list[round])
      }
    }
  }
  out
}

///|
/// The list in the order of its places' bits read backwards.
fn spread(list : Array[Int32]) -> Array[Int32] {
  let n = list.length()
  let mut bits = 0
  while 1 << bits < n {
    bits += 1
  }
  let out = []
  for i in 0..<(1 << bits) {
    let mut at = 0
    for b in 0..<bits {
      if (i & (1 << b)) != 0 {
        at = at | (1 << (bits - 1 - b))
      }
    }
    if at < n {
      out.push(list[at])
    }
  }
  out
}

///|
/// Each point on its face's own surface, and which way is out there.
fn Grid::feet(self : Grid, skin : Skin) -> Array[(@values.Vec3, @values.Vec3)?] {
  let count = self.places.length()
  let out : Array[(@values.Vec3, @values.Vec3)?] = Array::make(count, None)
  let found : Array[(Double, Double)?] = Array::make(count, None)
  for t in self.triangles {
    let corners = [t.0, t.1, t.2]
    let face = self.places[t.0].1
    guard skin.kit(face) is Some(kit) else { continue }
    for i in corners {
      if found[i] is Some(_) {
        continue
      }
      let p = self.places[i].0
      let gap = (uv : (Double, Double)?) => {
        match uv {
          Some(uv) =>
            match kit.surf.partials(uv.0, uv.1, 0) {
              Some(d) => (d[0][0] - p).len()
              None => 1.0 / 0.0
            }
          None => 1.0 / 0.0
        }
      }
      // From a corner already found, else from the nearest of the places all over the face.
      let mut best : (Double, Double)? = None
      for j in corners {
        if best is None && found[j] is Some(near) {
          best = kit.surf.nearest(p, near)
        }
      }
      if !(gap(best) <= TOUCHING) {
        let mut start = kit.seeds[0]
        for s in kit.seeds {
          if (s.1 - p).len() < (start.1 - p).len() {
            start = s
          }
        }
        let again = kit.surf.nearest(p, start.0)
        if best is None || gap(again) < gap(best) {
          best = again
        }
      }
      // A corner on an edge is as far off as the edge is.
      if best is Some(uv) && gap(best) <= 1.0e-2 {
        found[i] = Some(uv)
        if kit.surf.partials(uv.0, uv.1, 0) is Some(d) &&
          kit.surf.square(uv, kit.trims.domain) is Some(n) {
          out[i] = Some((d[0][0], n.scale(skin.outward[face])))
        }
      }
    }
  }
  out
}

///|
/// The stretches of an edge along which the skin turns outward sharply.
priv struct Rim {
  kit : EdgeKit
  spans : Array[(Double, Double)]
  box : Box3
  /// The longest way between two of the places along it.
  step : Double
}

///|
/// The edges at which the skin turns outward by more than `turn`.
fn rims(skin : Skin, turn : Double) -> Array[Rim] {
  let out = []
  let steps = 16
  for i, edge in skin.brep.edges {
    guard sides(edge) is Some((a, b)) &&
      edge.uses.iter().find_first(u => u.face == a) is Some(used) &&
      EdgeKit::of(edge) is Some(kit) else {
      continue
    }
    let side = (f : Int32) => {
      Some(Side::of(skin.brep, i, f, skin.outward[f] > 0.0)) catch {
        _ => None
      }
    }
    guard (side(a), side(b)) is (Some(first), Some(second)) else { continue }
    let (t0, t1) = edge.interval
    let sharp = Array::makei(steps + 1, k => {
      // Clear of the corners, where a face may have no side.
      let f = (k.to_double() / steps.to_double()).fmax(1.0e-3).fmin(0.999)
      let jet = curve_jet(kit.curve, t0 + (t1 - t0) * f) catch { _ => None }
      guard jet is Some((at, d, _)) &&
        first.foot(at) is Some((_, na, _)) &&
        second.foot(at) is Some((_, nb, _)) else {
        return false
      }
      // Into the first face, which lies to the left of its loop.
      let along = if used.upper { -d } else { d }
      let into = na.scale(first.out).cross(along)
      into.dot(nb) < 0.0 && @det.atan2(na.cross(nb).len(), na.dot(nb)) > turn
    })
    let at = (x : Double) => t0 + (t1 - t0) * x / steps.to_double()
    let spans = []
    let mut from = -1
    for k in 0..<=(steps + 1) {
      if k <= steps && sharp[k] {
        if from < 0 {
          from = k
        }
      } else if from >= 0 {
        let lo = if from == 0 { t0 } else { at(from.to_double() - 0.5) }
        let hi = if k > steps { t1 } else { at(k.to_double() - 0.5) }
        spans.push((lo, hi))
        from = -1
      }
    }
    if spans.is_empty() {
      continue
    }
    let mut box = no_box
    let mut step = 0.0
    for k, s in kit.seeds {
      box = box.join(s.1, s.1)
      if k > 0 {
        step = step.fmax((s.1 - kit.seeds[k - 1].1).len())
      }
    }
    out.push({ kit, spans, box: box.grown(step), step, })
  }
  out
}

///|
/// Whether the point is no further than `reach` from the rim.
fn Rim::within(
  self : Rim,
  p : @values.Vec3,
  reach : Double,
  size : Double,
) -> Bool {
  if self.box.away(p) > reach * reach {
    return false
  }
  for span in self.spans {
    let mut start = 0.5 * (span.0 + span.1)
    let mut best = 1.0 / 0.0
    for s in self.kit.seeds {
      let d = (s.1 - p).len()
      if s.0 >= span.0 && s.0 <= span.1 && d < best {
        best = d
        start = s.0
      }
    }
    if best <= reach {
      return true
    }
    if best.is_finite() && best > reach + self.step {
      continue
    }
    if settle(Fixed(p), OnEdge(self.kit.curve, span, start), size)
      is Some((d, _, _)) &&
      d <= reach {
      return true
    }
  }
  false
}

///|
fn Thickness::place(self : Thickness, i : Int32, t : Double) -> ThickPlace {
  let (at, face) = self.places[i]
  { thickness: t, at, face, centre: self.centres[i], }
}

///|
/// How many points were measured.
pub fn Thickness::measured(self : Thickness) -> Int32 {
  self.values.filter(v => v is Some(_)).length()
}

///|
/// The thinnest place, or the thickest.
fn Thickness::extreme(self : Thickness, thickest : Bool) -> ThickPlace? {
  let mut best : ThickPlace? = None
  for i, v in self.values {
    guard v is Some(t) else { continue }
    let past = match best {
      Some(b) => if thickest { t > b.thickness } else { t < b.thickness }
      None => true
    }
    if past {
      best = Some(self.place(i, t))
    }
  }
  best
}

///|
pub fn Thickness::thinnest(self : Thickness) -> ThickPlace? {
  self.extreme(false)
}

///|
pub fn Thickness::thickest(self : Thickness) -> ThickPlace? {
  self.extreme(true)
}

///|
/// How many of the measured points are thinner than `least`.
pub fn Thickness::below(self : Thickness, least : Double) -> Int32 {
  self.values.filter(v => v is Some(t) && t < least).length()
}

///|
/// How many of the measured points are thicker than `most`.
pub fn Thickness::above(self : Thickness, most : Double) -> Int32 {
  self.values.filter(v => v is Some(t) && t > most).length()
}

///|
/// The thinnest point of each face with points thinner than `least` and how many it has, the
/// thinnest first.
pub fn Thickness::thin_faces(
  self : Thickness,
  least : Double,
) -> Array[(ThickPlace, Int32)] {
  let faces : Map[Int32, (ThickPlace, Int32)] = Map([])
  for i, v in self.values {
    guard v is Some(t) && t < least else { continue }
    let place = self.place(i, t)
    faces[place.face] = match faces.get(place.face) {
      Some((old, n)) => (if t < old.thickness { place } else { old }, n + 1)
      None => (place, 1)
    }
  }
  let out = faces.values().to_array()
  out.sort_by((a, b) => {
    match a.0.thickness.compare(b.0.thickness) {
      0 => a.0.face.compare(b.0.face)
      c => c
    }
  })
  out
}

///|
/// The thickness to colour each corner by: where it wasn't measured that of the nearest measured
/// corner of the same face along the mesh; none within the margin.
pub fn Thickness::shades(self : Thickness) -> Array[Double?] {
  let out = self.values.copy()
  let beside : Array[Array[Int32]] = Array::makei(out.length(), _ => [])
  for t in self.triangles {
    let (a, b, c) = t
    for pair in [(a, b), (b, c), (c, a)] {
      beside[pair.0].push(pair.1)
      beside[pair.1].push(pair.0)
    }
  }
  let line = []
  for i, v in out {
    if v is Some(_) {
      line.push(i)
    }
  }
  for k = 0; k < line.length(); k = k + 1 {
    for i in beside[line[k]] {
      if out[i] is None && !self.near_edge[i] {
        out[i] = out[line[k]]
        line.push(i)
      }
    }
  }
  out
}

///|
/// Why some points were not measured, in words.
pub fn Thickness::not_measured(self : Thickness) -> String? {
  let said = []
  if self.left > 0 {
    said.push(
      if self.measured() > 0 {
        "\{self.left} points were left out to keep the work bounded; the measured ones are spread over every face"
      } else {
        "\{self.left} points were left out to keep the work bounded, and none was measured"
      },
    )
  }
  if self.untold > 0 {
    said.push(
      "at \{self.untold} points the thickness could not be told, as on a knife edge where the way in leaves the body at once",
    )
  }
  if said.is_empty() {
    None
  } else {
    Some(said.join("; "))
  }
}
