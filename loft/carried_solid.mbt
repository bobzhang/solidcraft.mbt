// Ported from solidcore-ops/src/swept_volume.rs (`swept_volume` of a slide, `parts_from_cut`,
// `upright_along` of a torus) and solidcore-sweep/src/sweep/swept_volume.rs (`Motion::side`):
// what a solid passes through as it slides along a line. Only what needs no cut at a
// characteristic: bodies whose faces are flat or run along the slide, and a torus slid in its
// own plane by its width or more, a ball, and a round bar across its axis. The original unites the solid with a prism of every face that
// leads; the prisms are made here, and whoever has booleans unites them.

///|
/// The body's one torus, all of it: its frame, major and minor radius.
fn whole_torus(b : @brep.Brep) -> (@brep.Frame, Double, Double)? {
  guard b.faces
    is [{ surface: Torus(frame~, major_radius~, minor_radius~, ..), .. }] else {
    return None
  }
  guard major_radius > minor_radius && minor_radius > 0.0 else { return None }
  Some((frame, major_radius, minor_radius))
}

///|
/// What a torus passes through as it slides by `by` in its own plane, `None` for another body.
/// Slid by its width or more nothing is left of its hole: at each height it fills a stadium.
/// Slid less it keeps a hole where the hole meets itself moved on, which is `Unsupported`, as
/// is a slide out of its plane.
pub fn torus_slid(
  brep : @brep.Brep,
  by : @values.Vec3,
) -> Solid? raise LoftError {
  guard whole_torus(brep) is Some((frame, big, small)) else { return None }
  guard unit3(by) is Some(d) &&
    unit3(frame.x_axis.cross(frame.y_axis)) is Some(axis) else {
    raise Invalid("swept volume: the motion moves nothing or is not finite")
  }
  if axis.dot(d).abs() > 1.0e-9 {
    raise Unsupported("a torus slid out of its own plane")
  }
  let length = by.len()
  if length < 2.0 * big {
    raise Unsupported("a torus slid by less than its width")
  }
  let side = axis.cross(d)
  let c = frame.origin
  let a = c - side.scale(big)
  let b = c + side.scale(big)
  let round = (from : @values.Vec3, centre : @values.Vec3) => {
    @geom.PathSpan::Arc(a=from, center=centre, axis~, angle=PI)
  }
  let path : Array[@geom.PathSpan] = [
    Line(a~, b=a + by),
    round(a + by, c + by),
    Line(a=b + by, b~),
    round(b, c),
  ]
  // the outer half of the tube, closed by its chord, carried round the stadium
  let plane : @values.Plane = { origin: a, x: side.scale(-1.0), y: axis, }
  let half : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(0.0, small), b=v2(0.0, -small)),
        Arc(center=v2(0.0, 0.0), radius=small, start=-0.5 * PI, sweep=PI),
      ],
    },
    holes: [],
  }
  let ring = sweep_along(plane, half, path)
  let chord = (k : Int32) => {
    at(ring.origins, k) is Side(segments=[[0, ..], ..], ..)
  }
  guard ring.brep.shells is [Faces(faces=oriented, ..)] else {
    raise Failed("a torus's slide is not one ring")
  }
  // the walls the chord makes give way to the flat top and bottom between their rims
  let walls : Array[(@brep.Face, Bool, FaceOrigin)] = []
  let rims : Array[Array[(Int32, Bool)]] = [[], []]
  for o in oriented {
    if !chord(o.face) {
      walls.push(
        (at(ring.brep.faces, o.face), o.forward, at(ring.origins, o.face)),
      )
      continue
    }
    for l in at(ring.brep.faces, o.face).loops {
      guard l is Edges(edges=items) else {
        raise Failed("a torus's slide closes in a point")
      }
      for u in items {
        let e = at(ring.brep.edges, u.edge)
        let p = at(ring.brep.vertices, e.vertices.0).point
        let q = at(ring.brep.vertices, e.vertices.1).point
        let (h, g) = ((p - c).dot(axis), (q - c).dot(axis))
        if (h - g).abs() > small {
          // between two of the chord's own walls
          continue
        }
        // a flat face takes the place of the wall, so it uses the edge the same way
        rims[if h > 0.0 { 0 } else { 1 }].push((u.edge, u.forward == o.forward))
      }
    }
  }
  let flats : Array[(@brep.Face, Bool, FaceOrigin)] = []
  for i, rim in rims {
    let x = d
    let y = if i == 0 { side } else { side.scale(-1.0) }
    let origin = c + axis.scale(if i == 0 { small } else { -small })
    flats.push((ringed_flat(ring.brep, rim, origin, x, y), true, StartCap))
  }
  let made = numbered(ring.brep.vertices, ring.brep.edges, [..walls, ..flats])
  let solid : Solid = {
    brep: made.brep,
    origins: made.origins.map(_ => Side(loop_=0, segments=[])),
  }
  let volume = 4.0 * big * small * length +
    PI * small * small * length +
    PI *
    small *
    (2.0 * big * big + PI * big * small + 4.0 / 3.0 * small * small)
  check_volume(solid, volume, 1.0e-9)
  Some(solid)
}

///|
/// What a ball or a round bar passes through as it slides by `by`, the bar square to its axis:
/// a capsule, in two halves to join, and an upright stadium. `None` for another body or way.
pub fn round_slid(
  brep : @brep.Brep,
  by : @values.Vec3,
) -> Array[@brep.Brep]? raise LoftError {
  guard by.is_finite() && unit3(by) is Some(d) else {
    raise Invalid("swept volume: the motion moves nothing or is not finite")
  }
  let length = by.len()
  let mut ball : (@values.Vec3, Double)? = None
  let mut bar : (@values.Vec3, @values.Vec3, Double)? = None
  let ends : Array[@values.Vec3] = []
  for f in brep.faces {
    match f.surface {
      Sphere(frame~, radius~) if brep.faces.length() == 1 =>
        ball = Some((frame.origin, radius))
      Cylinder(frame~, radius~) if bar is None &&
        unit3(frame.x_axis.cross(frame.y_axis)) is Some(k) =>
        bar = Some((frame.origin, k, radius))
      Plane(origin~, ..) => ends.push(origin)
      _ => return None
    }
  }
  if ball is Some((c, r)) {
    // half its outline turned about the line its middle runs along
    let across = if d.x.abs() < 0.9 {
      v3(1.0, 0.0, 0.0)
    } else {
      v3(0.0, 1.0, 0.0)
    }
    guard unit3(across - d.scale(across.dot(d))) is Some(y) else {
      raise Failed("a ball's slide")
    }
    let half : @values.Region2 = {
      outer: {
        segs: [
          Line(a=v2(-r, 0.0), b=v2(length + r, 0.0)),
          Arc(center=v2(length, 0.0), radius=r, start=0.0, sweep=0.5 * PI),
          Line(a=v2(length, r), b=v2(0.0, r)),
          Arc(center=v2(0.0, 0.0), radius=r, start=0.5 * PI, sweep=0.5 * PI),
        ],
      },
      holes: [],
    }
    let halves = [y, y.scale(-1.0)].map(y => {
      let made = @primitives.revolve_region(
        { origin: c, x: d, y, },
        half,
        v2(0.0, 0.0),
        v2(1.0, 0.0),
        PI,
      ) catch {
        e => raise LoftError::Failed("a ball's slide: \{e}")
      }
      let due = 0.5 * PI * r * r * (length + 4.0 / 3.0 * r)
      check_volume({ brep: made.brep, origins: [], }, due, 1.0e-9)
      made.brep
    })
    return Some(halves)
  }
  guard bar is Some((c, k, r)) && ends is [p, q] && brep.faces.length() == 3 else {
    return None
  }
  // its ends square to it, and the slide too
  if k.dot(d).abs() > 1.0e-9 {
    return None
  }
  for f in brep.faces {
    if f.surface is Plane(u_axis~, v_axis~, ..) &&
      !(u_axis.cross(v_axis).cross(k).len() <= 1.0e-9) {
      return None
    }
  }
  let y = k.cross(d)
  let foot = c + k.scale((p - c).dot(k))
  let up = k.scale((q - p).dot(k))
  let stadium : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(0.0, -r), b=v2(length, -r)),
        Arc(center=v2(length, 0.0), radius=r, start=-0.5 * PI, sweep=PI),
        Line(a=v2(length, r), b=v2(0.0, r)),
        Arc(center=v2(0.0, 0.0), radius=r, start=0.5 * PI, sweep=PI),
      ],
    },
    holes: [],
  }
  Some([prism_of({ origin: foot, x: d, y, }, stadium, up)])
}

///|
/// The flat face inside one closed rim, its edges used as `rim` says, on the plane through
/// `origin` along `x` and `y`.
fn ringed_flat(
  b : @brep.Brep,
  rim : Array[(Int32, Bool)],
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @brep.Face raise LoftError {
  let left = rim.copy()
  let ends = (u : (Int32, Bool)) => {
    let (v, w) = at(b.edges, u.0).vertices
    if u.1 {
      (v, w)
    } else {
      (w, v)
    }
  }
  guard !left.is_empty() else { raise Failed("a flat face without a rim") }
  let first = left.remove(0)
  let row = [first]
  let mut to = ends(first).1
  while to != ends(first).0 {
    guard left.search_by(u => ends(u).0 == to) is Some(k) else {
      raise Failed("a flat face whose rim is open")
    }
    let u = left.remove(k)
    row.push(u)
    to = ends(u).1
  }
  guard left.is_empty() else { raise Failed("a flat face with two rims") }
  let curves = []
  let edges : Array[@brep.OrientedEdge] = []
  for u in row {
    let pcurve = dropped(at(b.edges, u.0), origin, x, y)
    curves.push(pcurve)
    edges.push({ edge: u.0, forward: u.1, pcurve, })
  }
  {
    surface: Plane(origin~, u_axis=x, v_axis=y),
    nurbs: None,
    domain: covered(curves),
    loops: [Edges(edges~)],
  }
}

///|
/// The prism each flat face of `brep` that leads the slide `by` sweeps: with the body they are
/// all it passes through. Every other face has to trail or run along the slide; a curved one
/// that does neither is `Unsupported`.
pub fn leading_prisms(
  brep : @brep.Brep,
  by : @values.Vec3,
) -> Array[@brep.Brep] raise LoftError {
  guard unit3(by) is Some(d) && by.is_finite() else {
    raise Invalid("swept volume: the motion moves nothing or is not finite")
  }
  guard brep.shells is [Faces(faces=oriented, ..)] else {
    raise Unsupported(
      "the swept volume of a body that isn't one solid without cavities",
    )
  }
  let out : Array[@brep.Brep] = []
  for o in oriented {
    let face = at(brep.faces, o.face)
    match face.surface {
      Plane(..) => {
        guard flat_frame(face) is Some((origin, x, _, n)) && unit3(x) is Some(x) else {
          raise Failed("a flat face without a plane")
        }
        let facing = n.dot(d) * (if o.forward { 1.0 } else { -1.0 })
        if facing <= 1.0e-9 {
          continue
        }
        let plane : @values.Plane = { origin, x, y: n.cross(x), }
        let region = face_region(brep, face, plane)
        out.push(prism_of(plane, region, by))
      }
      Cylinder(frame~, ..) if unit3(frame.x_axis.cross(frame.y_axis)) is Some(k) &&
        k.cross(d).len() <= 1.0e-9 => continue
      _ =>
        raise Unsupported("the swept volume of a body whose curved side leads")
    }
  }
  if out.is_empty() {
    raise Failed("a body no side of which leads its slide")
  }
  out
}

///|
/// The region slid by `by`: square to it as extruded, its round walls cylinders; aslant with
/// each wall the sum of its side and the slide.
fn prism_of(
  plane : @values.Plane,
  region : @values.Region2,
  by : @values.Vec3,
) -> @brep.Brep raise LoftError {
  let rise = by.dot(plane.normal())
  if by.cross(plane.normal()).len() <= 1.0e-12 * by.len() {
    let made = @extrude.extrude_region(plane, region, 0.0, rise) catch {
      Invalid(why) | Failed(why) => raise Unsupported("a face's slide: \{why}")
    }
    return made.brep
  }
  let from = plane.origin
  moved_along(plane, region, [Line(a=from, b=from + by)]).brep
}

///|
/// The arc of less than a turn a piece of a path is, seen by `flat`: through its ends and its
/// middle, with every point between on it.
fn arc_of_span(
  s : @geom.PathSpan,
  flat : (@values.Vec3) -> @values.Vec2,
) -> @values.Seg2? {
  guard s.along(0.0) is Some((a, _)) &&
    s.along(0.5) is Some((m, _)) &&
    s.along(1.0) is Some((b, _)) else {
    return None
  }
  let (a, m, b) = (flat(a), flat(m), flat(b))
  let (p, q) = (m - a, b - a)
  let twice = 2.0 * (p.x * q.y - p.y * q.x)
  let (pp, qq) = (p.x * p.x + p.y * p.y, q.x * q.x + q.y * q.y)
  if twice.abs() <= 1.0e-9 * pp.sqrt() * qq.sqrt() {
    return None
  }
  let c = v2(
    a.x + (q.y * pp - p.y * qq) / twice,
    a.y + (p.x * qq - q.x * pp) / twice,
  )
  let r = dist(a, c)
  for i in 1..<16 {
    guard s.along(i.to_double() / 16.0) is Some((x, _)) &&
      (dist(flat(x), c) - r).abs() <= 1.0e-9 * (1.0 + r) else {
      return None
    }
  }
  let angle = (x : @values.Vec2) => @det.atan2(x.y - c.y, x.x - c.x)
  let start = angle(a)
  let turn = (x : @values.Vec2, from : Double) => {
    let mut d = angle(x) - from
    if twice > 0.0 {
      while d < 0.0 {
        d = d + TAU
      }
    } else {
      while d > 0.0 {
        d = d - TAU
      }
    }
    d
  }
  Some(Arc(center=c, radius=r, start~, sweep=turn(b, start)))
}

///|
/// A flat face's outline and holes on `plane`, of lines and arcs.
fn face_region(
  brep : @brep.Brep,
  face : @brep.Face,
  plane : @values.Plane,
) -> @values.Region2 raise LoftError {
  let flat = (p : @values.Vec3) => {
    let r = p - plane.origin
    v2(r.dot(plane.x), r.dot(plane.y))
  }
  let loops : Array[@values.Loop2] = []
  for l in face.loops {
    guard l is Edges(edges=items) else {
      raise Unsupported("the swept volume of a face that closes in a point")
    }
    let segs : Array[@values.Seg2] = []
    for u in items {
      let e = at(brep.edges, u.edge)
      let path = curve_path(e.parameters(), e.interval)
      let path = if u.forward { path } else { turned_path(path) }
      for s in path {
        let seg = match s {
          Line(a~, b~) => @values.Seg2::Line(a=flat(a), b=flat(b))
          _ => {
            guard arc_of_span(s, flat) is Some(arc) else {
              raise Unsupported(
                "the swept volume of a face with a free-form edge",
              )
            }
            arc
          }
        }
        // the quarters of a circle as one arc
        if seg is Arc(center~, radius~, sweep~, ..) &&
          segs.last() is Some(Arc(center=c, radius=r, start=from, sweep=turn)) &&
          dist(c, center) <= 1.0e-9 * (1.0 + r) &&
          (r - radius).abs() <= 1.0e-9 * (1.0 + r) &&
          (sweep > 0.0) == (turn > 0.0) {
          let all = turn + sweep
          let all = if (all.abs() - TAU).abs() <= 1.0e-9 {
            if all > 0.0 {
              TAU
            } else {
              -TAU
            }
          } else {
            all
          }
          segs[segs.length() - 1] = Arc(
            center=c,
            radius=r,
            start=from,
            sweep=all,
          )
        } else {
          segs.push(seg)
        }
      }
    }
    loops.push({ segs, })
  }
  // the outline is the widest
  let mut widest = 0
  for i, l in loops {
    if loop_area(l.segs).abs() > loop_area(loops[widest].segs).abs() {
      widest = i
    }
  }
  guard loops.get(widest) is Some(outer) else {
    raise Unsupported("the swept volume of a face without an outline")
  }
  { outer, holes: loops.filter(l => !physical_equal(l, outer)), }
}

///|
/// The walls of `solid` without its start and end: the sheet its outline sweeps. A body without
/// ends is left closed.
pub fn uncapped(solid : Solid) -> Solid raise LoftError {
  let b = solid.brep
  if !solid.origins.iter().any(o => o is (StartCap | EndCap)) {
    return solid
  }
  guard b.shells is [Faces(faces=oriented, ..)] else {
    raise Unsupported("the sheet of an outline with holes round a closed path")
  }
  let walls : Array[(@brep.Face, Bool, FaceOrigin)] = []
  for o in oriented {
    let origin = at(solid.origins, o.face)
    if !(origin is (StartCap | EndCap)) {
      walls.push((at(b.faces, o.face), o.forward, origin))
    }
  }
  numbered(b.vertices, b.edges, walls, sheet=true)
}
