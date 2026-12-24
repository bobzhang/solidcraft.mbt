// Extrusions whose sides lean (`extrude_tapered_between` of crates/kernel-solidcore/src/build.rs),
// for profiles whose walls stay planes and cones: lines and arcs that meet square corner to
// corner or run on smoothly. The body is the straight one with its walls leant over, so its faces
// come in the same order and from the same segments. Where SolidCraft's kernel would close a corner
// with a conic or a side would run out, nothing is made.

///|
/// How far a section may come to its own other side, and a side shrink.
const LEAST_SIDE : Double = 4.0e-5

///|
/// How a leaning extrusion closes the gap its sides open at a sharp corner (`DraftCorner`).
#derive(Eq, @debug.Debug)
pub(all) enum CornerRule {
  /// Each wall runs on as itself until it meets the other.
  PreserveCurvature
  /// Each wall runs on straight along its end.
  Tangent
  /// A round wall about the corner.
  Round
}

///|
/// The region extruded from `start` to `end` along the plane's normal, its section at height `z`
/// moved out by `slope * z`: the region itself lies at the plane. `None` where the walls would not
/// be planes and cones, or a side of a region with arcs or holes would run out.
pub fn extrude_tapered(
  plane : Plane,
  region : Region2,
  start : Double,
  end : Double,
  slope : Double,
  corners~ : CornerRule = PreserveCurvature,
  one_curve~ : (Seg2, Seg2) -> Bool = (_, _) => false,
) -> Extruded? raise ExtrudeError {
  let slope = finite(slope, "taper")
  let straight = extrude_region(
    @values.plane_xy,
    region,
    start,
    end,
    one_curve~,
  )
  match straight.leant(slope, corners) {
    Some(body) => return Some(body.placed(plane))
    None => ()
  }
  guard region.holes.is_empty() &&
    straight.outline(corners) is Some(outline) &&
    run_out(outline, start, end, slope) is Some(body) else {
    return None
  }
  Some(body.placed(plane))
}

///|
/// The outline of a straight body without holes whose sides are all flat, counter-clockwise from
/// above, each corner with the wall that starts there. `None` where a wall is round, or where a
/// corner that opens on the way would be closed by an arc.
fn Extruded::outline(
  self : Extruded,
  corners : CornerRule,
) -> Array[(Vec2, FaceOrigin)]? {
  guard corners is (PreserveCurvature | Tangent) else { return None }
  let out : Array[(Vec2, FaceOrigin)] = []
  guard self.origins.search(EndCap) is Some(cap) &&
    self.brep.faces.get(cap) is Some({ loops: [Edges(edges~)], .. }) else {
    return None
  }
  for one in edges {
    guard self.brep.edges.get(one.edge) is Some({ curve: Line(..), .. } as edge) &&
      edge.uses.iter().find_first(u => u.face != cap) is Some(wall) &&
      self.origins.get(wall.face) is Some(origin) else {
      return None
    }
    let v = if one.forward { edge.vertices.0 } else { edge.vertices.1 }
    guard self.brep.vertices.get(v) is Some({ point, .. }) else { return None }
    out.push(({ x: point.x, y: point.y, }, origin))
  }
  if area2(out.map(o => o.0)) < 0.0 {
    // The walk went the other way: each wall then starts where it ended.
    let n = out.length()
    return Some(Array::makei(n, i => (out[(n - i) % n].0, out[n - 1 - i].1)))
  }
  Some(out)
}

///|
/// A side of the straight body: which way is out, and what it turns about when it is round.
priv enum SideWall {
  Level(Vec3)
  Turned(axis~ : Vec3, sign~ : Double)
}

///|
fn level(v : Vec3) -> Vec3 {
  { x: v.x, y: v.y, z: 0.0, }
}

///|
/// Out of the material at `p` on the side.
fn SideWall::out(self : SideWall, p : Vec3) -> Vec3 {
  match self {
    Level(n) => n
    Turned(axis~, sign~) => unit_or_z(level(p - axis)).scale(sign)
  }
}

///|
/// The walls of the straight body, by face; `None` for the caps, and nothing when a wall is
/// neither flat nor round.
fn Extruded::side_walls(self : Extruded) -> Array[SideWall?]? {
  let out = []
  for i, face in self.brep.faces {
    guard self.origins.get(i) is Some(Side(..)) else {
      out.push(None)
      continue
    }
    match face.surface {
      Plane(u_axis~, v_axis~, ..) => {
        let n = unit_or_z(u_axis.cross(v_axis))
        guard n.z.abs() < 1.0e-9 else { return None }
        out.push(Some(Level(n)))
      }
      Cylinder(frame~, ..) => {
        // Its NURBS form runs along or against the turn: outward is du x dv.
        guard face.nurbs is Some(RationalSpline(homogeneous~, ..)) &&
          homogeneous is [[a, b, ..], [c, ..], ..] else {
          return None
        }
        let at = euclid(a, true)
        let normal = (euclid(c, true) - at).cross(euclid(b, true) - at)
        let sign = if normal.dot(level(at - frame.origin)) > 0.0 {
          1.0
        } else {
          -1.0
        }
        out.push(Some(Turned(axis=level(frame.origin), sign~)))
      }
      _ => return None
    }
  }
  Some(out)
}

///|
/// The body with its section at height z moved out by `slope * z`.
fn Extruded::leant(
  self : Extruded,
  slope : Double,
  corners : CornerRule,
) -> Extruded? {
  let old = self.brep
  guard self.side_walls() is Some(walls) else { return None }
  // Where each corner goes: the walls it stands between tell.
  let around : Array[Array[Int32]] = old.vertices.map(_ => [])
  for edge in old.edges {
    for one in edge.uses {
      if walls.get(one.face) is Some(Some(_)) {
        for v in [edge.vertices.0, edge.vertices.1] {
          guard around.get(v) is Some(row) else { return None }
          if !row.contains(one.face) {
            row.push(one.face)
          }
        }
      }
    }
  }
  let vertices : Array[@brep.Vertex] = []
  // The corners at which an arc meets something else than what it runs on into.
  let sharp = Array::make(old.vertices.length(), false)
  for i, v in old.vertices {
    let p = v.point
    let d = slope * p.z
    let sides = around[i].map(f => walls[f]).filter_map(w => w)
    let moved = match sides {
      [one] => p + one.out(p).scale(d)
      [a, b] => {
        let (na, nb) = (a.out(p), b.out(p))
        if @geom.vector_length(na - nb) * fmax(1.0, d.abs()) < 1.0e-6 {
          // They run on into one another.
          p + (if a is Turned(..) { na } else { nb }).scale(d)
        } else {
          let flat = (a, b) is (Level(_), Level(_))
          if d != 0.0 && !(corners is PreserveCurvature) {
            // Only a corner whose walls part takes the rule; one they run into is cut.
            guard self.juts_out(i, walls, p) is Some(juts) else { return None }
            if juts == (d > 0.0) && (corners is Round || !flat) {
              return None
            }
          }
          guard moved_corner(a, b, p, d) is Some(q) else { return None }
          sharp[i] = !flat
          q
        }
      }
      _ => return None
    }
    vertices.push({ ..v, point: moved, })
  }
  let edges : Array[@brep.Edge] = []
  for edge in old.edges {
    guard vertices.get(edge.vertices.0) is Some({ point: from, .. }) &&
      vertices.get(edge.vertices.1) is Some({ point: to, .. }) &&
      old.vertices.get(edge.vertices.0) is Some({ point: was_from, .. }) &&
      old.vertices.get(edge.vertices.1) is Some({ point: was_to, .. }) else {
      return None
    }
    match edge.curve {
      Line(..) => {
        let (a, b) = edge.interval
        guard b > a else { return None }
        if sharp[edge.vertices.0] && (was_to.z - was_from.z).abs() > 1.0e-9 {
          // Up a corner the walls cross in a conic.
          let met = edge.uses.filter_map(u => walls.get(u.face).unwrap_or(None))
          guard met is [one, two] &&
            crossing(one, two, level(was_from), slope, from, to, edge.interval)
            is Some(curve) else {
            return None
          }
          edges.push({ ..edge, curve, })
          continue
        }
        // The side is still there, and still runs its way.
        guard (to - from).dot(was_to - was_from) >
          LEAST_SIDE * @geom.vector_length(was_to - was_from) else {
          return None
        }
        let step = (to - from).scale(1.0 / (b - a))
        let start = from - step.scale(a)
        edges.push({ ..edge, curve: Line(start~, end=start + step), })
      }
      Circle(frame~, radius~) => {
        guard rim_wall(edge, walls) is Some(sign) else { return None }
        let wide = radius + sign * slope * frame.origin.z
        guard wide > LEAST_SIDE && edge.nurbs is Some(form) else { return None }
        if sharp[edge.vertices.0] || sharp[edge.vertices.1] {
          guard moved_rim(edge, frame.origin, wide, from, to) is Some(rim) else {
            return None
          }
          edges.push(rim)
          continue
        }
        guard widened_curve(form, frame.origin, wide / radius) is Some(form) else {
          return None
        }
        edges.push({
          ..edge,
          curve: Circle(frame~, radius=wide),
          nurbs: Some(form),
        })
      }
      _ => return None
    }
  }
  let faces : Array[@brep.Face] = []
  for i, face in old.faces {
    let made = match (walls[i], face.surface) {
      (Some(Level(n)), Plane(origin~, u_axis~, ..)) => {
        let up = unit_or_z({ x: n.x * slope, y: n.y * slope, z: 1.0, })
        flat_face(
          face,
          edges,
          vertices,
          origin + n.scale(slope * origin.z),
          u_axis,
          up,
          0.0,
        )
      }
      (Some(Turned(sign~, ..)), Cylinder(frame~, radius~)) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let rise = sign * slope * (if axis.z < 0.0 { -1.0 } else { 1.0 })
        let at_origin = radius + sign * slope * frame.origin.z
        let surface : @brep.Surface = Cone(
          frame~,
          radius_at_origin=at_origin,
          half_angle=@det.atan(rise),
        )
        let cornered = face.loops.any(l => {
          l is Edges(edges~) &&
          edges.any(u => {
            old.edges.get(u.edge) is Some({ vertices: (v, w), .. }) &&
            (sharp[v] || sharp[w])
          })
        })
        if cornered {
          let radius_at = z => radius + sign * slope * z
          guard cone_face(face, edges, frame.origin, sign, radius_at, surface)
            is Some(made) else {
            return None
          }
          faces.push(made)
          continue
        }
        guard face.nurbs is Some(form) else { return None }
        guard widened_wall(form, frame.origin, z => {
            (radius + sign * slope * z) / radius
          })
          is Some(form) else {
          return None
        }
        Some({ ..face, surface, nurbs: Some(form), })
      }
      (None, Plane(origin~, u_axis~, v_axis~)) =>
        flat_face(
          face,
          edges,
          vertices,
          origin,
          u_axis,
          v_axis,
          (slope * origin.z).abs(),
        )
      _ => None
    }
    guard made is Some(made) else { return None }
    faces.push(made)
  }
  let brep : @brep.Brep = { ..old, faces, edges, vertices, }
  let out = { ..self, brep, }
  // The sections must be simple halfway too.
  let ends = [StartCap, EndCap]
  for end in ends {
    guard self.origins.search(end) is Some(cap) else { return None }
    let whole = cap_polygons(brep, cap)
    let was = cap_polygons(old, cap)
    guard whole.length() == was.length() else { return None }
    for part in [0.5, 1.0] {
      let mid = whole.mapi((l, row) => {
        row.mapi((k, p) => {
          let q = was[l].get(k).unwrap_or(p)
          ({ x: q.x + (p.x - q.x) * part, y: q.y + (p.y - q.y) * part, } : Vec2)
        })
      })
      if sides_meet(mid) {
        return None
      }
    }
  }
  Some(out)
}

///|
/// Whether the material juts out at the corner `v`, which stands at `p`.
fn Extruded::juts_out(
  self : Extruded,
  v : Int32,
  walls : Array[SideWall?],
  p : Vec3,
) -> Bool? {
  // Along one of its rims, whether that leaves the other's wall behind it or in front.
  for edge in self.brep.edges {
    let (a, b) = edge.vertices
    guard (a == v || b == v) &&
      self.brep.vertices.get(a) is Some(from) &&
      self.brep.vertices.get(b) is Some(to) &&
      (from.point.z - to.point.z).abs() < 1.0e-9 &&
      read_curve(edge) is Some(on) else {
      continue
    }
    let (t0, t1) = edge.interval
    let near = if a == v {
      on(t0 + (t1 - t0) * 1.0e-6)
    } else {
      on(t1 - (t1 - t0) * 1.0e-6)
    }
    let own = edge.uses.map(u => u.face)
    for other in self.brep.edges {
      if physical_equal(other, edge) ||
        !(other.vertices.0 == v || other.vertices.1 == v) {
        continue
      }
      for use_ in other.uses {
        if !own.contains(use_.face) && walls.get(use_.face) is Some(Some(wall)) {
          return Some(wall.out(p).dot(near - p) < 0.0)
        }
      }
    }
  }
  None
}

///|
/// Whether material lies inside the round wall `edge` is a rim of: out is away from its axis.
fn rim_wall(edge : @brep.Edge, walls : Array[SideWall?]) -> Double? {
  for one in edge.uses {
    if walls.get(one.face) is Some(Some(Turned(sign~, ..))) {
      return Some(sign)
    }
  }
  None
}

///|
fn widened(q : HPoint, about : Vec3, by : Double) -> HPoint {
  let (cx, cy) = (q.w * about.x, q.w * about.y)
  { ..q, x: cx + (q.x - cx) * by, y: cy + (q.y - cy) * by, }
}

///|
fn widened_curve(form : @brep.Curve, about : Vec3, by : Double) -> @brep.Curve? {
  match form {
    RationalSpline(knots~, homogeneous~) =>
      Some(
        RationalSpline(
          knots~,
          homogeneous=homogeneous.map(q => widened(q, about, by)),
        ),
      )
    _ => None
  }
}

///|
fn widened_wall(
  form : @brep.Surface,
  about : Vec3,
  by : (Double) -> Double,
) -> @brep.Surface? {
  match form {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Some(
        RationalSpline(
          u_knots~,
          v_knots~,
          homogeneous=homogeneous.map(row => {
            row.map(q => widened(q, about, by(q.z / q.w)))
          }),
        ),
      )
    _ => None
  }
}

///|
/// The flat face over its edges as they now are, `margin` wider all round.
fn flat_face(
  face : @brep.Face,
  edges : Array[@brep.Edge],
  vertices : Array[@brep.Vertex],
  origin : Vec3,
  u_axis : Vec3,
  v_axis : Vec3,
  margin : Double,
) -> @brep.Face? {
  let put = (p : Vec3) => {
    let r = p - origin
    ({ x: r.dot(u_axis), y: r.dot(v_axis), } : Vec2)
  }
  let mut lo : Vec2 = { x: @double.infinity, y: @double.infinity, }
  let mut hi : Vec2 = { x: @double.neg_infinity, y: @double.neg_infinity, }
  let cover = (p : Vec2) => {
    lo = { x: fmin(lo.x, p.x), y: fmin(lo.y, p.y), }
    hi = { x: fmax(hi.x, p.x), y: fmax(hi.y, p.y), }
  }
  let loops = []
  for item in face.loops {
    guard item is Edges(edges=uses) else { return None }
    let out = []
    for one in uses {
      guard edges.get(one.edge) is Some(edge) &&
        vertices.get(edge.vertices.0) is Some(a) &&
        vertices.get(edge.vertices.1) is Some(b) else {
        return None
      }
      let (t0, t1) = edge.interval
      let pcurve : @brep.Curve2 = match (edge.curve, edge.nurbs) {
        (Line(..), _) => {
          let (p, q) = (put(a.point), put(b.point))
          cover(p)
          cover(q)
          Spline(knots=[t0, t0, t1, t1], points=[p, q])
        }
        (Circle(..), Some(RationalSpline(knots~, homogeneous~)))
        | (RationalSpline(knots~, homogeneous~), _) =>
          RationalSpline(
            knots=knots.copy(),
            homogeneous=homogeneous.map(q => {
              let p = put(euclid(q, true))
              cover(p)
              ({ x: q.w * p.x, y: q.w * p.y, z: q.w, } : Vec3)
            }),
          )
        _ => return None
      }
      out.push({ ..one, pcurve, })
    }
    loops.push(out)
  }
  guard lo.x <= hi.x && lo.y <= hi.y else { return None }
  // A cap keeps the room it had round it.
  let ((_, wide), (_, high)) = face.domain
  let (lo, hi) = if margin > 0.0 {
    (
      ({ x: fmin(0.0, lo.x - margin), y: fmin(0.0, lo.y - margin), } : Vec2),
      ({ x: fmax(wide, hi.x + margin), y: fmax(high, hi.y + margin), } : Vec2),
    )
  } else {
    (lo, hi)
  }
  let shift = (p : Vec2) => ({ x: p.x - lo.x, y: p.y - lo.y, } : Vec2)
  let put_back = (c : @brep.Curve2) => {
    match c {
      Spline(knots~, points~) =>
        @brep.Curve2::Spline(knots~, points=points.map(shift))
      RationalSpline(knots~, homogeneous~) =>
        RationalSpline(
          knots~,
          homogeneous=homogeneous.map(q => {
            ..q,
            x: q.x - q.z * lo.x,
            y: q.y - q.z * lo.y,
          }),
        )
    }
  }
  Some({
    surface: Plane(
      origin=origin + u_axis.scale(lo.x) + v_axis.scale(lo.y),
      u_axis~,
      v_axis~,
    ),
    nurbs: None,
    domain: ((0.0, hi.x - lo.x), (0.0, hi.y - lo.y)),
    loops: loops.map(row => {
      @brep.Loop::Edges(
        edges=row.map(one => { ..one, pcurve: put_back(one.pcurve), }),
      )
    }),
  })
}

///|
/// The loops of a cap as polygons, its arcs in short chords.
fn cap_polygons(brep : @brep.Brep, cap : Int32) -> Array[Array[Vec2]] {
  let out = []
  guard brep.faces.get(cap) is Some(face) else { return out }
  for item in face.loops {
    guard item is Edges(edges~) else { continue }
    let row : Array[Vec2] = []
    for one in edges {
      guard brep.edges.get(one.edge) is Some(edge) else { continue }
      let points : Array[Vec2] = match edge.nurbs {
        Some(RationalSpline(knots~, homogeneous~)) => {
          let form = Nurb::{
            degree: 2,
            knots,
            points: homogeneous,
            rational: true,
          }
          Array::makei(17, k => {
            let p = form.eval(form.span().at(k.to_double() / 16.0))
            ({ x: p.x, y: p.y, } : Vec2)
          })
        }
        _ =>
          [edge.vertices.0, edge.vertices.1].map(v => {
            match brep.vertices.get(v) {
              Some({ point, .. }) => ({ x: point.x, y: point.y, } : Vec2)
              None => { x: 0.0, y: 0.0, }
            }
          })
      }
      if !one.forward {
        points.rev_in_place()
      }
      // Its last is the first of the next.
      row.append(points[:points.length() - 1])
    }
    out.push(row)
  }
  out
}

///|
/// Whether two sides of the polygons that aren't neighbours come together.
fn sides_meet(loops : Array[Array[Vec2]]) -> Bool {
  let sides : Array[(Vec2, Vec2, Int32, Int32, Int32)] = []
  for l, row in loops {
    let n = row.length()
    for i, a in row {
      let b = row[(i + 1) % n]
      sides.push((a, b, l, i, n))
    }
  }
  sides.sort_by((s, t) => fmin(s.0.x, s.1.x).compare(fmin(t.0.x, t.1.x)))
  for k, s in sides {
    let high = fmax(s.0.x, s.1.x)
    for j in (k + 1)..<sides.length() {
      let t = sides[j]
      if fmin(t.0.x, t.1.x) > high {
        break
      }
      if s.2 == t.2 && ((s.3 + 1) % s.4 == t.3 || (t.3 + 1) % t.4 == s.3) {
        continue
      }
      if fmax(s.0.y, s.1.y) < fmin(t.0.y, t.1.y) ||
        fmax(t.0.y, t.1.y) < fmin(s.0.y, s.1.y) {
        continue
      }
      let across = (a : Vec2, b : Vec2, p : Vec2) => {
        (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
      }
      let (a, b) = (across(s.0, s.1, t.0), across(s.0, s.1, t.1))
      let (c, d) = (across(t.0, t.1, s.0), across(t.0, t.1, s.1))
      if a * b <= 0.0 && c * d <= 0.0 {
        return true
      }
    }
  }
  false
}
