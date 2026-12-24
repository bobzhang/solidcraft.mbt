// New in this port, not ported: shells of bodies that are what several whole shapes have in
// common: one side each of planes, balls and cylinders. Their walls' inner sides are the same
// shapes moved, and the cavity is what those have in common.

///|
/// One side of a plane, a ball or a cylinder.
priv enum Within {
  Below(@values.Vec3, @values.Vec3)
  Ball(@brep.Frame, Double, inside~ : Bool)
  /// With how far a hole runs along the axis, beyond its ends.
  Tube(@brep.Frame, Double, inside~ : Bool, span~ : (Double, Double)?)
}

///|
/// The side of space that a face bounds, a hole's reaching `margin` past its ends.
fn Draft::side_at(
  self : Draft,
  i : Int32,
  margin : Double,
) -> Within? raise DressError {
  let f = at(self.faces, i)
  let side = match f.surface {
    Plane(..) => {
      let (o, n) = self.flat_face(i)
      Below(o, n)
    }
    Sphere(frame~, radius~) =>
      Ball(frame, radius, inside=self.bulges_from(i, frame.origin, None))
    Cylinder(frame~, radius~) => {
      let axis = unit_of(frame.x_axis.cross(frame.y_axis))
      let inside = self.bulges_from(i, frame.origin, Some(axis))
      let span = if inside {
        None
      } else {
        let mut lo = @double.infinity
        let mut hi = @double.neg_infinity
        for l in f.loops {
          for q in l {
            let e = at(self.edges, q.edge)
            for k in 0..<9 {
              let t = e.interval.0 +
                (e.interval.1 - e.interval.0) * (k.to_double() / 8.0)
              let p = curve_at(e.nurbs.unwrap_or(e.curve), t).0
              let h = (p - frame.origin).dot(axis)
              lo = fmin(lo, h)
              hi = fmax(hi, h)
            }
          }
        }
        Some((lo - margin, hi + margin))
      }
      Tube(frame, radius, inside~, span~)
    }
    _ => return None
  }
  Some(side)
}

///|
/// The sides of which the body is what they have in common, each with the faces on it, or None
/// where it has a face of another kind.
fn Draft::sides_met(
  self : Draft,
  margin : Double,
) -> Array[(Within, Array[Int32])]? raise DressError {
  let sides : Array[(Within, Array[Int32])] = []
  for i in 0..<self.faces.length() {
    guard self.side_at(i, margin) is Some(side) else { return None }
    match place_of(sides, s => s.0.same(side)) {
      Some(k) => {
        sides[k].1.push(i)
        sides[k] = (sides[k].0.spanning(side), sides[k].1)
      }
      None => sides.push((side, [i]))
    }
  }
  Some(sides)
}

///|
/// Whether a round face looks away from its centre, or from its axis.
fn Draft::bulges_from(
  self : Draft,
  i : Int32,
  center : @values.Vec3,
  axis : @values.Vec3?,
) -> Bool raise DressError {
  let f = at(self.faces, i)
  let (u, v) = f.domain
  let (p, su, sv) = surface_at(
    f.nurbs.unwrap_or(f.surface),
    0.5 * (u.0 + u.1),
    0.5 * (v.0 + v.1),
  )
  let n = su.cross(sv)
  let r = p - center
  let r = if axis is Some(a) { r - a.scale(r.dot(a)) } else { r }
  let along = unit_of(n).dot(unit_of(r))
  guard along.abs() > 0.999 else {
    raise NotCovered("a round face that isn't square to its radius")
  }
  (along > 0.0) == f.forward
}

///|
/// The side with what the other tells of how far it runs.
fn Within::spanning(self : Within, other : Within) -> Within {
  match (self, other) {
    (Tube(f, r, inside~, span=Some(a)), Tube(g, _, span=Some(b), ..)) => {
      let axis = f.x_axis.cross(f.y_axis)
      let by = (g.origin - f.origin).dot(axis)
      let (c, d) = if axis.dot(g.x_axis.cross(g.y_axis)) > 0.0 {
        (by + b.0, by + b.1)
      } else {
        (by - b.1, by - b.0)
      }
      Tube(f, r, inside~, span=Some((fmin(a.0, c), fmax(a.1, d))))
    }
    _ => self
  }
}

///|
fn Within::same(self : Within, other : Within) -> Bool {
  let near = 1.0e-9
  match (self, other) {
    (Below(o, n), Below(p, m)) =>
      (n - m).len() < near && (p - o).dot(n).abs() < near
    (Ball(f, r, inside~), Ball(g, s, inside=also)) =>
      inside == also &&
      (r - s).abs() < near &&
      (f.origin - g.origin).len() < near
    (Tube(f, r, inside~, ..), Tube(g, s, inside=also, ..)) => {
      let a = f.x_axis.cross(f.y_axis)
      let d = g.origin - f.origin
      inside == also &&
      (r - s).abs() < near &&
      a.cross(g.x_axis.cross(g.y_axis)).len() < near &&
      (d - a.scale(d.dot(a))).len() < near
    }
    _ => false
  }
}

///|
/// The body between the sides, each moved out by its delta, and each face's side. `about` and
/// `far` are a point of the body and more than its size. With `flat`, sides that are planes
/// alone may bound it too, and it need not close: its faces far out are of no side (-1).
fn common_to(
  sides : Array[(Within, Array[Int32])],
  delta : Array[Double],
  about : @values.Vec3,
  far : Double,
  flat~ : Bool = false,
) -> (@brep.Brep, Array[Int32]) raise DressError {
  let solid = (k : Int32) => {
    at(sides, k).0.whole(at(delta, k), about, far) catch {
      NotCovered(m) => raise NotCovered(m)
      e => raise NotCovered("\{e}")
    }
  }
  let holds = (k : Int32) => {
    match at(sides, k).0 {
      Below(_, _) => false
      Ball(_, _, inside~) | Tube(_, _, inside~, ..) => inside
    }
  }
  let order = Array::makei(sides.length(), k => k)
  let first = match place_of(sides, s => s.0 is Ball(_, _, inside=true)) {
    Some(k) => Some(k)
    None => place_of(sides, s => s.0 is Tube(_, _, inside=true, ..))
  }
  // faces that bound nothing (a cylinder's ends) are to be gone in the end
  let start : (@brep.Brep, Array[Int32]) = match first {
    Some(k) => {
      let body = solid(k)
      let from = body.faces.map(f => {
        if at(sides, k).0 is Tube(_, _, inside=_, ..) && f.surface is Plane(..) {
          -1
        } else {
          k
        }
      })
      (body, from)
    }
    None => {
      guard flat else {
        raise NotCovered("walls between flat faces and holes alone")
      }
      let block = @primitives.make_box(
        about - v3(far, far, far),
        v3(2.0 * far, 2.0 * far, 2.0 * far),
      ) catch {
        e => raise NotCovered(e.message())
      }
      (block.brep, block.brep.faces.map(_ => -1))
    }
  }
  let mut body = start.0
  let mut from = start.1
  for k in order {
    if first == Some(k) {
      continue
    }
    let tool = solid(k)
    let tool_from = tool.faces.map(f => {
      if at(sides, k).0 is Tube(_, _, inside=_, ..) && f.surface is Plane(..) {
        -1
      } else {
        k
      }
    })
    let (next, origins) = combined(
      body,
      tool,
      if holds(k) {
        Intersection
      } else {
        Difference
      },
    )
    let old = from
    from = origins.map(o => {
      match o {
        [(0, i), ..] => at(old, i)
        [(_, i), ..] => at(tool_from, i)
        [] => raise Broken("faces of no origin")
      }
    })
    body = next
  }
  guard flat || from.iter().all(k => k >= 0) else {
    raise NotCovered("walls between faces that don't close")
  }
  (body, from)
}

///|
/// The shell of a body that is what its faces' own sides have in common, or None where it isn't.
fn Draft::hollowed_between(
  self : Draft,
  body : @brep.Brep,
  opened : Array[Int32],
  out : Double,
  into : Double,
) -> Dressed? raise DressError {
  let up = 2.0 * (out + into) + 1.0
  guard self.sides_met(2.0 * up) is Some(sides) else { return None }
  let plain = sides.iter().all(s => s.0 is Below(_, _))
  // an opening that a wall runs into smoothly ends in a step
  guard self.smooth_openings(opened).is_empty() else { return None }
  let about = at(self.vertices, 0).point
  let mut size = 1.0
  for v in self.vertices {
    size = fmax(size, (v.point - about).len())
  }
  for s in sides {
    if s.0 is (Ball(_, r, inside=true) | Tube(_, r, inside=true, ..)) {
      size = fmax(size, r)
    }
  }
  let far = 8.0 * (size + up)
  let open = sides.map(s => {
    let n = s.1.filter(i => opened.contains(i)).length()
    guard n == 0 || n == s.1.length() else {
      raise NotCovered("an opened face beside another of the same surface")
    }
    n > 0
  })
  let (volume, area) = self.measure()
  let (same, same_from) = common_to(
    sides,
    sides.map(_ => 0.0),
    about,
    far,
    flat=plain,
  )
  let (v, a) = measure(same)
  guard (v - volume).abs() <= 1.0e-9 * volume &&
    (a - area).abs() <= 1.0e-9 * area else {
    return None
  }
  for i in opened {
    guard at(self.faces, i).surface is Plane(..) else {
      raise NotCovered("an opened face that is hollow or round both ways")
    }
  }
  if out > 0.0 {
    // the app moves the opened face on over the walls' inner sides, and refuses where it would
    // come past the ball or the cylinder it cuts along
    let balls = sides.iter().any(s => s.0 is Ball(_, _, inside=true))
    for i in opened {
      let (o, n) = self.flat_face(i)
      for s in sides {
        let past = match s.0 {
          Ball(frame, r, inside=true) => Some((frame.origin, r))
          Tube(frame, r, inside=true, ..) if n
            .dot(frame.x_axis.cross(frame.y_axis))
            .abs() <
            1.0e-9 => Some((frame.origin, r))
          _ => None
        }
        if past is Some((center, r)) &&
          up >= r - into - (o - center).dot(n) - 1.0e-9 {
          raise NotCovered("an opened face moved past the round face beside it")
        }
      }
      // most often refused by the app, for its own tolerances
      if balls {
        for l in at(self.faces, i).loops {
          for q in l {
            let (a, b) = self.sides_of(q.edge)
            let other = if a == i { b } else { a }
            guard !(at(self.faces, other).surface is Plane(..)) else {
              raise NotCovered(
                "walls outside a cut ball opened beside another flat face",
              )
            }
          }
        }
      }
    }
  }
  let (outer, outer_from) = if out > 0.0 {
    let (b, from) = common_to(
      sides,
      open.map(o => if o { 0.0 } else { out }),
      about,
      far,
      flat=plain,
    )
    if plain {
      pairs_kept((same, same_from), (b, from))
    }
    (
      b,
      from.map(k => {
        if open[k] {
          Operand(sides[k].1[0])
        } else {
          Outer(sides[k].1[0])
        }
      }),
    )
  } else {
    (body, Array::makei(self.faces.length(), i => Operand(i)))
  }
  let (tool, tool_from) = common_to(
    sides,
    open.map(o => if o { up } else { -into }),
    about,
    far,
    flat=plain,
  )
  // rounds that end outside the cavity of a closed shell leave flat walls alone
  let flat = opened.is_empty() &&
    out == 0.0 &&
    tool_from.iter().all(k => sides[k].0 is Below(_, _)) &&
    Array::makei(sides.length(), k => k).all(k => {
      tool_from.contains(k) || !(sides[k].0 is Below(_, _))
    })
  for k, o in open {
    guard flat || o || tool_from.contains(k) else {
      raise NotCovered("walls that leave no room for one of them")
    }
  }
  // where an edge or a seam comes to cross another once moved, the app's bodies are not what
  // the sides have in common, or have their seams elsewhere
  let (within, within_from) = common_to(
    sides,
    open.map(o => if o { 0.0 } else { -into }),
    about,
    far,
    flat=plain,
  )
  if plain {
    pairs_kept((same, same_from), (within, within_from))
  }
  let count = (b : @brep.Brep) => {
    @counts.merged(b) catch {
      e => raise NotCovered(e.message())
    }
  }
  let kept = count(body)
  // (flat sides alone come apart at a corner as they may)
  guard flat || plain || (count(outer) == kept && count(within) == kept) else {
    raise NotCovered("walls whose edges meet otherwise once moved")
  }
  let (made, from) = combined(outer, tool, Difference)
  guard @boolean.material_regions(made).length() == 1 else {
    raise NotCovered("a shell that comes apart")
  }
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => at(outer_from, i)
      [(_, i), ..] => Inner(sides[at(tool_from, i)].1[0])
      [] => raise Broken("faces of no origin")
    }
  })
  guard faces.iter().all(x => !(x is Inner(i) && opened.contains(i))) else {
    raise NotCovered("a shell that doesn't open where it should")
  }
  // every opening is cut into, and keeps a rim along each of its outlines, but where two
  // openings meet
  let left = Draft::reading(made)
  let whole = Draft::reading(outer)
  for i in opened {
    let mut before = 0.0
    let mut after = 0.0
    let mut loops = 0
    let mut rims = 0
    let mut pieces = 0
    for k, f in whole.faces {
      if outer_from[k] is Operand(j) && j == i {
        before += face_measure(f, whole, about, false).1
        loops += f.loops.length()
      }
    }
    for k, f in left.faces {
      if faces[k] is Operand(j) && j == i {
        after += face_measure(f, left, about, false).1
        rims += f.loops.length()
        pieces += 1
      }
    }
    guard after < before * (1.0 - 1.0e-6) else {
      raise NotCovered("an opening that a wall fills")
    }
    let alone = !at(self.faces, i).loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(q => {
          opened
          .iter()
          .any(j => {
            j != i &&
            self.faces[j].loops
            .iter()
            .any(m => m.iter().any(r => r.edge == q.edge))
          })
        })
      })
    guard !alone || (pieces == loops && rims == 2 * loops) else {
      raise NotCovered("walls that meet in the opening")
    }
  }
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  Some({ body: made, faces, warning: "", })
}

///|
/// The ball or cylinder moved out by `by`, or what is beyond the plane, as a body.
fn Within::whole(
  self : Within,
  by : Double,
  about : @values.Vec3,
  far : Double,
) -> @brep.Brep raise Error {
  let size = (r : Double) => {
    guard r > 1.0e-6 else {
      raise NotCovered("a wall as thick as a round it follows")
    }
    r
  }
  let zero = v3(0.0, 0.0, 0.0)
  let made = match self {
    Below(o, n) => {
      // the block on the far side
      let foot = about + n.scale((o - about).dot(n) + by)
      let aside = if n.x.abs() < 0.8 {
        v3(1.0, 0.0, 0.0)
      } else {
        v3(0.0, 1.0, 0.0)
      }
      let x = unit_of(aside - n.scale(aside.dot(n)))
      @primitives.transform(
        @primitives.make_box(
          v3(-3.0 * far, -3.0 * far, 0.0),
          v3(6.0 * far, 6.0 * far, 3.0 * far),
        ),
        @geom.Matrix::of_axes(x, n.cross(x), n, foot),
      )
    }
    Ball(frame, r, inside~) =>
      @primitives.transform(
        @primitives.make_sphere(
          zero,
          size(if inside { r + by } else { r - by }),
        ),
        @geom.Matrix::of_axes(
          frame.x_axis,
          frame.y_axis,
          frame.x_axis.cross(frame.y_axis),
          frame.origin,
        ),
      )
    Tube(frame, r, inside~, span~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let up = (about - frame.origin).dot(axis)
      let (lo, hi) = span.unwrap_or((up - far, up + far))
      @primitives.transform(
        @primitives.make_cylinder(
          v3(0.0, 0.0, lo),
          v3(0.0, 0.0, 1.0),
          size(if inside { r + by } else { r - by }),
          hi - lo,
        ),
        @geom.Matrix::of_axes(frame.x_axis, frame.y_axis, axis, frame.origin),
      )
    }
  }
  made.brep
}

///|
/// Refuses, as the app does, flat sides moved so that two of them that met at an edge no longer
/// do. (New edges, where a corner comes apart, are no trouble.)
fn pairs_kept(
  before : (@brep.Brep, Array[Int32]),
  after : (@brep.Brep, Array[Int32]),
) -> Unit raise DressError {
  let pairs = (made : (@brep.Brep, Array[Int32])) => {
    let out : Map[(Int32, Int32), Bool] = Map([])
    guard made.1.iter().all(k => k >= 0) else {
      raise NotCovered("walls between faces that don't close")
    }
    for e in made.0.edges {
      if e.uses is [a, b] {
        let i = at(made.1, a.face)
        let j = at(made.1, b.face)
        out[if i < j { (i, j) } else { (j, i) }] = true
      }
    }
    out
  }
  let now = pairs(after)
  for pair, _ in pairs(before) {
    guard now.contains(pair) else {
      raise NotCovered("walls that leave no room for an edge between them")
    }
  }
}
