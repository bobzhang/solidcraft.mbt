// Convert to Sheet Metal and Recognize, for flat plates: a planar face becomes the sheet's
// surface, with the rule's thickness of material behind it. Ported from the parts of
// `read_surfaces` and `SurfaceSheet::converted` of crates/doc/src/sheet_surface_convert.rs a plate
// goes through, and `sheet_role` of crates/doc/src/lineage.rs. The original also reads bent parts.

///|
/// A planar face of a body: where it lies, x and y along it and z into the material, and its
/// outline there with the face beyond each edge.
priv struct Flank {
  face : Int32
  place : @geom.Rigid3
  region : @values.Region2
  beyond : Array[(@values.Seg2, Int32)]
}

///|
/// Which way a body's faces' natural normals leave it: for each face, whether it is used forward.
fn facings(b : @brep.Brep) -> Array[Bool] {
  let out = b.faces.map(_ => true)
  for s in b.shells {
    if s is Faces(faces~, ..) {
      for f in faces {
        if f.face >= 0 && f.face < out.length() {
          out[f.face] = f.forward
        }
      }
    }
  }
  out
}

///|
fn vec_of(v : @values.Vec3) -> @values.Vec3 raise SheetError {
  guard v.normalized() is Some(u) else { raise Broken("a plane with no way") }
  u
}

///|
/// Face `f` where it is a plane bounded by lines and circles; none where it is no plane.
fn flank(b : @brep.Brep, f : Int32, forward : Bool) -> Flank? raise SheetError {
  let face = at(b.faces, f)
  let (origin, u, w) = match face.surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, u_point - origin, v_point - origin)
    _ => return None
  }
  let x = vec_of(u)
  let normal = vec_of(u.cross(w))
  let out = if forward { normal } else { -normal }
  let z = -out
  let y = z.cross(x)
  let place : @geom.Rigid3 = { x, y, z, shift: origin, }
  let back = place.inverse()
  let flat = (p : @values.Vec3) => {
    let q = back.point(p)
    v2(q.x, q.y)
  }
  let beyond = []
  let loops : Array[@values.Loop2] = []
  for l in face.loops {
    guard l is Edges(edges~) else {
      raise NotCovered("a face bounded by a point")
    }
    let segs : Array[@values.Seg2] = []
    for u in edges {
      let e = at(b.edges, u.edge)
      let (p, q) = if u.forward {
        (e.vertices.0, e.vertices.1)
      } else {
        (e.vertices.1, e.vertices.0)
      }
      let (p, q) = (
        flat(at(b.vertices, p).point),
        flat(at(b.vertices, q).point),
      )
      let seg : @values.Seg2 = match e.curve {
        Line(..) => Line(a=p, b=q)
        Circle(frame~, radius~) => {
          let c = flat(frame.origin)
          let turn = frame.x_axis.cross(frame.y_axis).dot(z)
          guard turn.abs() > 0.5 else {
            raise NotCovered("a circle that isn't in its face's plane")
          }
          let ccw = (turn > 0.0) == u.forward
          let a = @det.atan2(p.y - c.y, p.x - c.x)
          let b = @det.atan2(q.y - c.y, q.x - c.x)
          let by = if ccw { b - a } else { a - b }
          let by = by - TAU * (by / TAU).floor()
          let by = if by <= 1.0e-9 { TAU } else { by }
          Arc(center=c, radius~, start=a, sweep=if ccw { by } else { -by })
        }
        _ => raise NotCovered("a face with an edge that is no line or circle")
      }
      segs.push(seg)
      for other in e.uses {
        if other.face != f {
          beyond.push((seg, other.face))
        }
      }
    }
    loops.push({ segs, })
  }
  // the outline is the loop round the rest
  let mut outer = 0
  for i, l in loops {
    if l.signed_area().abs() > at(loops, outer).signed_area().abs() {
      outer = i
    }
  }
  let holes = []
  for i, l in loops {
    if i != outer {
      holes.push(l.ccw().run_back())
    }
  }
  guard loops.get(outer) is Some(l) else {
    raise NotCovered("a face with no edges")
  }
  Some({ face: f, place, region: { outer: l.ccw(), holes, }, beyond, })
}

///|
/// How deep the material behind each planar face is, where another faces back at it a sheet's
/// thickness away: the one it meets over the most of its area.
fn behind(
  flanks : Array[Flank?],
  f : Flank,
  tol : Double,
) -> Double? raise SheetError {
  let found : Array[(Double, @values.Region2)] = []
  for g in flanks {
    guard g is Some(g) &&
      g.face != f.face &&
      g.place.z.dot(f.place.z) < -1.0 + 1.0e-12 else {
      continue
    }
    let depth = (g.place.shift - f.place.shift).dot(f.place.z)
    if depth <= tol {
      continue
    }
    let back = f.place.inverse()
    let o = back.point(g.place.shift)
    let along = (d : @values.Vec3) => v2(d.dot(f.place.x), d.dot(f.place.y))
    let (x, y) = (along(g.place.x), along(g.place.y))
    let onto = (p : @values.Vec2) => v2(o.x, o.y) + x.scale(p.x) + y.scale(p.y)
    let turn = @det.atan2(x.y, x.x)
    let seg = (s : @values.Seg2) => {
      match s {
        Line(a~, b~) => (Line(a=onto(a), b=onto(b)) : @values.Seg2)
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center=onto(center), radius~, start=turn - start, sweep=-sweep)
        s => s
      }
    }
    let loop_of = (l : @values.Loop2) => {
      ({ segs: l.segs.map(seg), } : @values.Loop2).ccw()
    }
    found.push(
      (
        depth,
        {
          outer: loop_of(g.region.outer),
          holes: g.region.holes.map(h => loop_of(h).run_back()),
        },
      ),
    )
  }
  found.sort_by((a, b) => a.0.compare(b.0))
  let mut open = [f.region]
  let mut best = (0.0, 0.0)
  for g in found {
    let left = minus(open, [g.1])
    let met = area_of(open) - area_of(left)
    if met > best.0 && met > tol * tol {
      best = (met, g.0)
    }
    open = left
    if open.is_empty() || area_of(open) <= best.0 {
      break
    }
  }
  if best.0 > 0.0 {
    Some(best.1)
  } else {
    None
  }
}

///|
/// The body's flat panel at `f` as a sheet of the rule's thickness.
fn sheet_of(
  rule : Rule,
  f : Flank,
  names : Array[String],
  feature : String,
  notes : Array[String],
) -> Made raise SheetError {
  let name = (i : Int32) => {
    guard names.get(i) is Some(n) && n != "" else {
      raise Broken("a face of the body without a name")
    }
    n
  }
  let own = name(f.face)
  let drawn = []
  let known = [(Part::Face(0, true), own)]
  // a wall is named after its edge where its two faces meet at no other
  for x in f.beyond {
    if f.beyond.filter(y => y.1 == x.1).length() == 1 {
      let other = name(x.1)
      let edge = if before(own, other) {
        own + "|" + other
      } else {
        other + "|" + own
      }
      let role = "side(\{edge})"
      drawn.push((x.0, role))
      known.push((Edge(0, role), feature + ":" + role))
    }
  }
  let sheet : Sheet = {
    rule,
    place: f.place,
    panels: [
      {
        name: (feature + ":", ""),
        region: f.region,
        made: Drawn(drawn),
        placed: true,
      },
    ],
    joints: [],
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid: 0,
    flat_place: None,
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known,
  }
  sheet.built(feature, notes)
}

///|
/// The planar face of `b` at `p`, and its number.
fn face_at(b : @brep.Brep, flanks : Array[Flank?], p : @values.Vec3) -> Flank? {
  let reach = fmax(size_of_body(b) * 2.0e-3, 1.0e-3)
  let mut best : (Double, Flank)? = None
  for f in flanks {
    guard f is Some(f) else { continue }
    let q = f.place.inverse().point(p)
    let side = away_from(f.region, v2(q.x, q.y))
    let d = (q.z * q.z + side * side).sqrt()
    if d <= reach && (best is None || (best is Some((x, _)) && d < x)) {
      best = Some((d, f))
    }
  }
  match best {
    Some((_, f)) => Some(f)
    None => None
  }
}

///|
fn size_of_body(b : @brep.Brep) -> Double {
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  for v in b.vertices {
    let p = v.point
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  if lo.x <= hi.x {
    lo.dist(hi)
  } else {
    0.0
  }
}

///|
/// The planar face at `at` as the surface of a sheet of the rule's thickness, its material on the
/// body's side of the face. `names`: the names of the body's faces.
pub fn convert(
  rule : Rule,
  body : @brep.Brep,
  names : Array[String],
  at_ : @values.Vec3,
  feature~ : String,
) -> Made raise SheetError {
  rule.check()
  let ways = facings(body)
  let flanks = Array::makei(body.faces.length(), i => {
    flank(body, i, at(ways, i)) catch {
      _ => None
    }
  })
  guard face_at(body, flanks, at_) is Some(f) else {
    raise NotCovered(
      "converting a face that isn't flat with straight or round edges",
    )
  }
  sheet_of(rule, f, names, feature, [])
}

///|
/// A plate read as a sheet of the rule's thickness: `face` its surface, else the side the app
/// takes (the larger, then the one with more holes, then the one that faces most up).
pub fn recognize(
  rule : Rule,
  body : @brep.Brep,
  names : Array[String],
  face? : @values.Vec3,
  feature~ : String,
) -> Made raise SheetError {
  rule.check()
  let size = size_of_body(body)
  guard size.is_finite() && size > 0.0 else {
    raise Refused("the body has no size")
  }
  let tol = fmax(size * 1.0e-6, 1.0e-6)
  let ways = facings(body)
  let flanks = Array::makei(body.faces.length(), i => {
    flank(body, i, at(ways, i))
  })
  let thin = (f : Flank) => {
    let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
    let mut hi = -lo
    for s in edges_of(f.region) {
      let (a, b) = seg_box(s)
      for q in [a, b, v2(a.x, b.y), v2(b.x, a.y)] {
        let p = placed(f.place, q, 0.0)
        lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
        hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      }
    }
    match behind(flanks, f, tol) {
      Some(d) if d * 6.0 <= lo.dist(hi) => Some(d)
      _ => None
    }
  }
  let mut left : Array[(Flank, Double, Array[Double])] = []
  match face {
    Some(p) => {
      guard face_at(body, flanks, p) is Some(f) else {
        raise NotCovered("recognising a sheet from a face that isn't flat")
      }
      guard thin(f) is Some(d) else {
        raise Refused(
          "the face at \{spot(p)} has no face behind it a sheet's thickness away: Convert takes its surfaces",
        )
      }
      left.push((f, d, []))
    }
    None =>
      for f in flanks {
        guard f is Some(f) && thin(f) is Some(d) else { continue }
        let out = -f.place.z
        let p = placed(f.place, inside_point(f.region), 0.0)
        left.push(
          (
            f,
            d,
            [
              f.region.outer.signed_area().abs(),
              f.region.holes.length().to_double(),
              out.z,
              out.y,
              out.x,
              p.z,
              p.y,
              p.x,
            ],
          ),
        )
      }
  }
  guard !left.is_empty() else {
    if flanks.all(f => f is Some(_)) {
      raise Refused(
        "not sheet metal: no face of the body has another facing back at it a small, even distance behind; Convert takes its surfaces",
      )
    }
    raise NotCovered("recognising a body with no flat side")
  }
  for i in 0..<left[0].2.length() {
    let top = left.fold(init=@double.neg_infinity, (m, x) => fmax(m, x.2[i]))
    let slack = match i {
      0 => 1.0e-9 * top.abs()
      1 => 0.5
      2 | 3 | 4 => 1.0e-9
      _ => tol
    }
    left = left.filter(x => top - x.2[i] <= slack)
  }
  let (f, own, _) = left[left.length() - 1]
  // a plate through and through: the face's outline as deep as its other side lies
  let volume = volume_of(body)
  guard (f.region.area() * own - volume).abs() <= 1.0e-9 * volume &&
    f.beyond.length() + 2 == body.faces.length() else {
    raise NotCovered("recognising sheet metal that is more than a flat plate")
  }
  let notes = []
  if (own - rule.thickness).abs() > tol {
    notes.push(
      "the body is \{decimals(own, 3)} mm thick: the sheet is the rule's \{decimals(rule.thickness, 3)} mm",
    )
  }
  sheet_of(rule, f, names, feature, notes)
}
