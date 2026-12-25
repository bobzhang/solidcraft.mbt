// New in this port, not ported: the rounds beside a moved face go with it, rolled again with
// their own radius. The original takes them off, moves the sharp faces and rolls the rounds
// again (solidcore-offset, offset_faces.rs); a round between a moved face and one that keeps
// its place is the same surface shifted along the one that keeps its place, so here it is
// shifted.

///|
/// Whether the two faces run into each other smoothly along edge `e`.
fn Model::smooth(
  self : Model,
  e : Int32,
  f : Int32,
  g : Int32,
) -> Bool raise FacesError {
  if f == g {
    return false
  }
  let path = self.edge(e).path
  for t in [0.25, 0.5, 0.75] {
    let p = path.at(t).0
    let a = self.normal_at(f, e, t, p)
    let b = self.normal_at(g, e, t, p)
    if a.cross(b).len() > 1.0e-4 || a.dot(b) < 0.0 {
      return false
    }
  }
  true
}

///|
/// The outward normal of face `f` at a point of its edge `e`.
fn Model::normal_at(
  self : Model,
  f : Int32,
  e : Int32,
  t : Double,
  p : @values.Vec3,
) -> @values.Vec3 raise FacesError {
  let face = self.face(f)
  if !(face.sup is Other(_)) {
    return face.sup.grad(p).scale(face.outward())
  }
  for l in face.loops {
    for u in l {
      if u.edge == e && u.pcurve is Some(c) {
        let (t0, t1) = self.edge(e).path.interval
        let q = pcurve_at(c, t0 + (t1 - t0) * t).0
        let (_, du, dv) = surface_at(
          face.nurbs.unwrap_or(face.surface),
          q.x,
          q.y,
        )
        let n = unit_or(du.cross(dv))
        return if face.out { n } else { -n }
      }
    }
  }
  raise Broken("an edge that isn't the face's")
}

///|
/// Two surfaces that touch along a line or circle, as one of them and a surface across it
/// there.
fn touching(a : Sup, b : Sup) -> (Sup, Sup)? {
  let lined = (
    o : @values.Vec3,
    z : @values.Vec3,
    p : @values.Vec3,
    y : @values.Vec3,
  ) => z.cross(y).len() <= 1.0e-7 && across(p - o, z).len() <= 1.0e-6
  match (a, b) {
    (Plane(_, n), Cyl(p, z, _))
    | (Cyl(p, z, _), Plane(_, n))
    | (Plane(_, n), Cone(p, z, _))
    | (Cone(p, z, _), Plane(_, n)) => {
      let flat = if a is Plane(_, _) { a } else { b }
      Some((flat, Plane(p, unit_or(z.cross(n)))))
    }
    (Plane(_, _), Ring(p, z, major, _)) => Some((a, Cyl(p, z, major)))
    (Ring(p, z, major, _), Plane(_, _)) => Some((b, Cyl(p, z, major)))
    (Cyl(o, z, _), Cyl(p, _, _)) => {
      let v = across(p - o, z)
      if v.len() > 1.0e-9 {
        Some((a, Plane(p, unit_or(z.cross(v)))))
      } else {
        None
      }
    }
    (Cyl(o, z, _), Ring(p, y, _, _)) =>
      if lined(o, z, p, y) {
        Some((a, Plane(p, y)))
      } else {
        Some((a, Plane(o + z.scale((p - o).dot(z)), z)))
      }
    (Cone(o, z, k), Ring(p, y, major, _)) =>
      if lined(o, z, p, y) {
        let h = ((p - o).dot(z) + k * major) / (1.0 + k * k)
        Some((a, Plane(o + z.scale(h), z)))
      } else {
        None
      }
    // along a line both were swept from: it lies in one plane with both axes
    (Cone(o, z, _), Cone(p, y, _)) =>
      level_with(o, z, p, y).map(n => (a, Plane(p, n)))
    (Ring(o, z, major, minor), Ring(p, y, other, small)) =>
      if lined(o, z, p, y) {
        touching_rings(o, z, (major, minor), ((p - o).dot(z), other, small)).map(x => {
            (a, x)
          },
        )
      } else {
        level_with(o, z, p, y).map(n => (a, Plane(p, n)))
      }
    (Cyl(_, z, _), Ball(c, _)) => Some((a, Plane(c, z)))
    (Ring(p, z, _, _), Ball(c, _)) =>
      Some((a, Plane(c, unit_or(z.cross(c - p)))))
    (Ring(_, _, _, _), Cyl(_, _, _))
    | (Ring(_, _, _, _), Cone(_, _, _))
    | (Ball(_, _), Cyl(_, _, _))
    | (Ball(_, _), Ring(_, _, _, _)) => touching(b, a)
    _ => None
  }
}

///|
/// The normal of the plane two different axes lie in; `None` where they lie in none.
fn level_with(
  o : @values.Vec3,
  z : @values.Vec3,
  p : @values.Vec3,
  y : @values.Vec3,
) -> @values.Vec3? {
  let off = across(p - o, z)
  let n = if z.cross(y).len() > 1.0e-7 {
    unit_or(z.cross(y))
  } else if off.len() > 1.0e-9 {
    unit_or(z.cross(off))
  } else {
    return None
  }
  if (p - o).dot(n).abs() <= 1.0e-6 && y.dot(n).abs() <= 1.0e-7 {
    Some(n)
  } else {
    None
  }
}

///|
/// Two tori about one axis `z` through `o`, given by their major and minor radii and the second
/// by its height over `o` before them: what crosses them where they touch.
fn touching_rings(
  o : @values.Vec3,
  z : @values.Vec3,
  a : (Double, Double),
  b : (Double, Double, Double),
) -> Sup? {
  let (up, out) = (b.0, b.1 - a.0)
  let far = @det.hypot(up, out)
  guard far > 1.0e-9 else { return None }
  let way = if (far - a.1 - b.2).abs() <= 1.0e-6 ||
    (far - a.1 + b.2).abs() <= 1.0e-6 {
    1.0
  } else if (far + a.1 - b.2).abs() <= 1.0e-6 {
    -1.0
  } else {
    return None
  }
  let (rise, wide) = (way * a.1 * up / far, a.0 + way * a.1 * out / far)
  // the surface that crosses them more squarely
  if out.abs() >= up.abs() {
    Some(Plane(o + z.scale(rise), z))
  } else {
    Some(Cyl(o, z, wide.abs()))
  }
}

///|
/// The least shift with each `(direction, amount)` along it; `None` where they disagree.
fn shift_with(wanted : Array[(@values.Vec3, Double)]) -> @values.Vec3? {
  let q : Array[(@values.Vec3, Double)] = []
  let mut t = v3(0.0, 0.0, 0.0)
  for w in wanted {
    let mut v = w.0
    let mut r = w.1
    for e in q {
      let a = w.0.dot(e.0)
      v = v - e.0.scale(a)
      r = r - a * e.1
    }
    let l = v.len()
    if l > 1.0e-6 {
      let u = v.scale(1.0 / l)
      q.push((u, r / l))
      t = t + u.scale(r / l)
    }
  }
  for w in wanted {
    if (t.dot(w.0) - w.1).abs() > 1.0e-9 * (1.0 + t.len()) {
      return None
    }
  }
  Some(t)
}

///|
fn Mover::shifted(f : MFace, t : @values.Vec3) -> Mover {
  let m : Motion = {
    pivot: v3(0.0, 0.0, 0.0),
    axis: v3(0.0, 0.0, 1.0),
    angle: 0.0,
    shift: t,
  }
  let base = Mover::motion(f, m)
  if f.sup is Other(_) {
    let form = f.nurbs.unwrap_or(f.surface)
    {
      ..base,
      rigid: Some(t),
      surface: _ => shifted_net(form, t),
      slides: Some(t),
    }
  } else {
    { ..base, slides: Some(t), }
  }
}

///|
fn shifted_net(s : @brep.Surface, t : @values.Vec3) -> @brep.Surface {
  match s {
    Spline(u_knots~, v_knots~, points~) =>
      Spline(u_knots~, v_knots~, points=points.map(row => row.map(p => p + t)))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous=homogeneous.map(row => {
          row.map(h => {
            (
              {
                x: h.x + t.x * h.w,
                y: h.y + t.y * h.w,
                z: h.z + t.z * h.w,
                w: h.w,
              } : @geom.HPoint)
          })
        }),
      )
    _ => s
  }
}

///|
fn Curved::shifted(self : Curved, t : @values.Vec3) -> Curved {
  let point = (h : @geom.HPoint) => {
    (
      { x: h.x + t.x * h.w, y: h.y + t.y * h.w, z: h.z + t.z * h.w, w: h.w, } :
      @geom.HPoint)
  }
  letrec go = (c : @brep.Curve) => {
    match c {
      Line(start~, end~) => @brep.Curve::Line(start=start + t, end=end + t)
      Circle(frame~, radius~) =>
        Circle(frame={ ..frame, origin: frame.origin + t, }, radius~)
      Ellipse(frame~, radii~) =>
        Ellipse(frame={ ..frame, origin: frame.origin + t, }, radii~)
      Polyline(points~) => Polyline(points=points.map(p => p + t))
      Spline(knots~, points~) => Spline(knots~, points=points.map(p => p + t))
      RationalSpline(knots~, homogeneous~) =>
        RationalSpline(knots~, homogeneous=homogeneous.map(point))
      SurfaceIntersection(leader~, ..) => go(leader)
    }
  }
  {
    curve: go(self.curve),
    nurbs: self.nurbs.map(go),
    interval: self.interval,
    shape: match self.shape {
      Line(a, b) => Line(a + t, b + t)
      Arc(c, t0, t1) => Arc({ ..c, o: c.o + t, }, t0, t1)
      Free => Free
    },
  }
}

///|
const CONTACT_IN_PIECES = "not supported yet: SMLib offset faces: a blend on a moved face has its contact line in pieces: it cannot be taken off and put back"

///|
/// Whether the round `g` touches the face `h` along one line: one edge, or some that join where
/// nothing else meets but the round's own seam (`one_line_rail` of offset_faces.rs).
fn Model::in_one_line(
  self : Model,
  g : Int32,
  h : Int32,
  users : Array[Array[Int32]],
) -> Bool raise FacesError {
  let own : Array[Int32] = []
  for l in self.face(g).loops {
    for u in l {
      if !own.contains(u.edge) {
        own.push(u.edge)
      }
    }
  }
  let pieces = own.filter(e => at(users, e).contains(h))
  if pieces.length() < 2 {
    return true
  }
  let seams = own.filter(e => at(users, e).iter().all(k => k == g))
  let joined = Array::make(pieces.length(), false)
  joined[0] = true
  let mut grew = true
  while grew {
    grew = false
    for i, a in pieces {
      for j in (i + 1)..<pieces.length() {
        let b = at(pieces, j)
        let (p, q) = self.edge(a).ends
        for v in [p, q] {
          let ends = self.edge(b).ends
          guard ends.0 == v || ends.1 == v else { continue }
          for k, e in self.edges {
            if (e.ends.0 == v || e.ends.1 == v) &&
              !at(users, k).is_empty() &&
              k != a &&
              k != b &&
              !seams.contains(k) {
              return false
            }
          }
          if at(joined, i) != at(joined, j) {
            joined[i] = true
            joined[j] = true
            grew = true
          }
        }
      }
    }
  }
  joined.iter().all(j => j)
}

///|
/// The rounds that go along with the faces in `movers`, each moved `d` along its outward
/// normal.
fn Model::followers(
  self : Model,
  movers : Map[Int32, Mover],
  d : Double,
) -> Unit raise FacesError {
  let users = self.users()
  let moved = movers.keys().to_array()
  let next = (i : Int32) => {
    // the faces beside face i, with the edge between
    let out = []
    for l in self.face(i).loops {
      for u in l {
        for g in at(users, u.edge) {
          if g != i {
            out.push((g, u.edge))
          }
        }
      }
    }
    out
  }
  let shifts : Map[Int32, @values.Vec3] = Map([])
  let todo : Array[Int32] = []
  for i in moved {
    let f = self.face(i)
    for p in next(i) {
      let (g, e) = p
      if movers.contains(g) || !self.smooth(e, i, g) {
        continue
      }
      let round = self.face(g)
      if round.sup is (Cyl(_, _, _) | Ring(_, _, _, _)) &&
        !f.sup.same(round.sup, self.edge(e).path.at(0.5).0, self.size, 1.0e-6) {
        for p in next(g) {
          if self.smooth(p.1, g, p.0) && !self.in_one_line(g, p.0, users) {
            raise Refused(CONTACT_IN_PIECES)
          }
        }
      }
      match (f.sup, round.sup) {
        (Plane(_, _), Plane(_, _)) => continue
        // the rest of a round face divided on purpose
        (a, b) if a.same(b, self.edge(e).path.at(0.5).0, self.size, 1.0e-6) =>
          continue
        (Cyl(o, z, _), Ring(q, y, major, minor)) if z.cross(y).len() <= 1.0e-7 &&
          across(q - o, z).len() <= 1.0e-6 => {
          // a rim's round on a wall whose radius changes: its other face is square to the axis
          let beside = next(g).filter(p => {
            p.0 != i &&
            !(self.face(p.0).sup is Plane(_, n) && n.cross(z).len() <= 1.0e-7)
          })
          if !beside.is_empty() {
            raise Unsupported("the round beside the moved wall")
          }
          let by = d * f.outward()
          movers[g] = {
            sup: s => {
              if major + by * s > 1.0e-9 {
                Some(Ring(q, y, major + by * s, minor))
              } else {
                None
              }
            },
            carry: (x, _) => x,
            surface: old => old,
            rigid: None,
            slides: None,
          }
        }
        (Plane(_, n), _) => {
          // along the moved face's normal by the distance, along the others not at all
          let wanted = [(n.scale(f.outward()), d)]
          for p in next(g) {
            let h = self.face(p.0)
            if p.0 == i || (movers.contains(p.0) && !shifts.contains(p.0)) {
              if h.sup is Plane(_, m) && p.0 != i && self.smooth(p.1, g, p.0) {
                wanted.push((m.scale(h.outward()), d))
              }
              continue
            }
            if !self.smooth(p.1, g, p.0) {
              continue
            }
            match h.sup {
              Plane(_, m) => wanted.push((m, 0.0))
              Cyl(_, z, _) => {
                // one along the axis of the round itself, or a wall it is rolled on
                let x = square_to(z)
                wanted.push((x, 0.0))
                wanted.push((z.cross(x), 0.0))
              }
              _ => ()
            }
          }
          let t = match shift_with(wanted) {
            Some(t) => t
            None =>
              // a round run into by others: only what the moved face asks
              match
                shift_with(
                  wanted.filter(w => w.1 != 0.0) +
                  next(g).filter_map(p => {
                    match self.face(p.0).sup {
                      Plane(_, m) if !movers.contains(p.0) &&
                        self.smooth(p.1, g, p.0) => Some((m, 0.0))
                      _ => None
                    }
                  }),
                ) {
                Some(t) => t
                None =>
                  raise Unsupported(
                    "the round beside the moved face, which can't be rolled again there",
                  )
              }
          }
          shifts[g] = t
          movers[g] = Mover::shifted(round, t)
          todo.push(g)
        }
        _ => raise Unsupported("the round beside the moved face")
      }
    }
  }
  // the rounds run on round corners
  while todo.pop() is Some(g) {
    let t = shifts.get_or_default(g, v3(0.0, 0.0, 0.0))
    for p in next(g) {
      let (h, e) = p
      if movers.contains(h) || !self.smooth(e, g, h) {
        continue
      }
      let f = self.face(h)
      let still = match f.sup {
        Plane(_, n) => n.dot(t).abs() <= 1.0e-9 * (1.0 + t.len())
        Cyl(_, z, _) => across(t, z).len() <= 1.0e-9 * (1.0 + t.len())
        _ => false
      }
      if still {
        continue
      }
      if f.sup is Plane(_, _) {
        raise Unsupported(
          "the round beside the moved face, which runs on into another",
        )
      }
      shifts[h] = t
      movers[h] = Mover::shifted(f, t)
      todo.push(h)
    }
  }
}

///|
/// The move of a round itself: rolled again between the same faces, with a radius smaller or
/// larger by `d` (the original's result for a round given to Offset Face). `None` where the
/// face isn't a round: it doesn't run smoothly into two faces beside it.
fn Model::rerolled(
  self : Model,
  i : Int32,
  users : Array[Array[Int32]],
  d : Double,
) -> Mover? raise FacesError {
  let f = self.face(i)
  guard f.sup is (Cyl(_, _, _) | Ring(_, _, _, _)) else { return None }
  let beside = []
  for l in f.loops {
    for u in l {
      for g in at(users, u.edge) {
        if g != i && !beside.contains(g) && self.smooth(u.edge, i, g) {
          beside.push(g)
        }
      }
    }
  }
  if beside.length() < 2 {
    return None
  }
  let odd = "the radius of a round between faces of these kinds"
  let less = d * f.outward()
  match f.sup {
    Cyl(o, z, r) => {
      let wanted = []
      for g in beside {
        let h = self.face(g)
        guard h.sup is Plane(_, n) else { raise Unsupported(odd) }
        wanted.push((n.scale(h.outward()), d))
      }
      guard shift_with(wanted) is Some(t) else { raise Unsupported(odd) }
      Some({
        sup: s => {
          if r - less * s > 1.0e-9 {
            Some(Cyl(o + t.scale(s), z, r - less * s))
          } else {
            None
          }
        },
        carry: (g, s) => {
          match g {
            Plane(p, n) => Plane(p + t.scale(s), n)
            _ => g
          }
        },
        surface: old => old,
        rigid: None,
        slides: None,
      })
    }
    Ring(o, z, major, r) => {
      let mut up = 0.0
      let mut wide = 0.0
      for g in beside {
        let h = self.face(g)
        match h.sup {
          Plane(_, n) if n.cross(z).len() <= 1.0e-7 =>
            up = d * n.dot(z) * h.outward()
          Cyl(p, y, _) if y.cross(z).len() <= 1.0e-7 &&
            across(p - o, z).len() <= 1.0e-6 => wide = d * h.outward()
          _ => raise Unsupported(odd)
        }
      }
      Some({
        sup: s => {
          if r - less * s > 1.0e-9 && major + wide * s > 1.0e-9 {
            Some(Ring(o + z.scale(up * s), z, major + wide * s, r - less * s))
          } else {
            None
          }
        },
        carry: (g, _) => g,
        surface: old => old,
        rigid: None,
        slides: None,
      })
    }
    _ => None
  }
}

///|
/// The definition of a round rolled between two surfaces (`exact_round`, as dress/ writes it)
/// when it and they are shifted by `t`; `None` for any other blend's.
fn shifted_round(definition : Json, t : @values.Vec3) -> Json? {
  let moved = (p : Json, w : Double) => {
    match p {
      [Number(x, ..), Number(y, ..), Number(z, ..)] => {
        let at : Json = [
          Json::number(x + t.x * w),
          Json::number(y + t.y * w),
          Json::number(z + t.z * w),
        ]
        Some(at)
      }
      _ => None
    }
  }
  // `o` with its member `k` changed
  let put_in = (o : Json, k : String, v : Json) => {
    match o {
      Object(m) => {
        let m = m.copy()
        m[k] = v
        Json::object(m)
      }
      _ => o
    }
  }
  guard definition
    is {
      "exact_round": {
        "inputs": { "centre": centre, .. } as inputs,
        "supports": Array(supports),
        ..
      } as round,
      ..
    } &&
    moved(centre, 1.0) is Some(centre) else {
    return None
  }
  let sides : Array[Json] = []
  for s in supports {
    guard s
      is {
        "Nurbs": {
          "form": { "points": Array(points), "weights": weights, .. } as form,
          ..
        } as net,
        ..
      } else {
      return None
    }
    let out : Array[Json] = []
    for i, p in points {
      let w = match weights {
        Array(list) =>
          match list.get(i) {
            Some(Number(w, ..)) => w
            _ => return None
          }
        _ => 1.0
      }
      guard moved(p, w) is Some(p) else { return None }
      out.push(p)
    }
    let net = put_in(net, "form", put_in(form, "points", Json::array(out)))
    let net = match net {
      { "revolution": { "origin": o, .. } as r, .. } => {
        guard moved(o, 1.0) is Some(o) else { return None }
        put_in(net, "revolution", put_in(r, "origin", o))
      }
      _ => net
    }
    sides.push(put_in(s, "Nurbs", net))
  }
  let round = put_in(round, "inputs", put_in(inputs, "centre", centre))
  Some(
    put_in(
      definition,
      "exact_round",
      put_in(round, "supports", Json::array(sides)),
    ),
  )
}
