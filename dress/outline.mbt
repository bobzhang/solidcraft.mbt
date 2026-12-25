// Hollowing a straight body whose outline is a spline: new in this port, since the original
// leaves it to SMLib. The walls are moved by surfaces/ (`offset_surface`, the original's nets of
// offsets), brought between the moved ends along the body's axis, closed with flat faces, and
// taken from the body.

///|
/// A body between two flat ends with walls square to them.
priv struct Straight {
  /// The ends: the one the axis leaves from, then the one it runs to.
  ends : (Int32, Int32)
  /// The curved walls.
  walls : Array[Int32]
  /// The flat ones, in the order the outline has them after the curved ones.
  flats : Array[Int32]
  /// The body's corners between the flat ones, at the first end.
  corners : Array[@values.Vec3]
  origin : @values.Vec3
  axis : @values.Vec3
  tall : Double
}

///|
/// How far from square to the ends a wall's net may be.
const STRAIGHT : Double = 1.0e-9

///|
fn Draft::straight(self : Draft) -> Straight? raise DressError {
  let flat = []
  let mut nets = 0
  for i, f in self.faces {
    match f.surface {
      Plane(..) => flat.push(i)
      Spline(..) | RationalSpline(..) => nets += 1
      Cylinder(..) => ()
      _ => return None
    }
  }
  guard nets > 0 else { return None }
  for i, a in flat {
    for b in flat[i + 1:] {
      if self.straight_between(a, b) is Some(form) {
        return Some(form)
      }
    }
  }
  None
}

///|
/// The body as one between its flat faces `a` and `b`.
fn Draft::straight_between(
  self : Draft,
  a : Int32,
  b : Int32,
) -> Straight? raise DressError {
  let (o, n) = self.flat_face(a)
  let (p, m) = self.flat_face(b)
  guard (n + m).len() < STRAIGHT else { return None }
  let tall = (p - o).dot(m)
  guard tall > 1.0e-6 else { return None }
  for v in self.vertices {
    let h = (v.point - o).dot(m)
    guard h.abs() < 1.0e-6 || (h - tall).abs() < 1.0e-6 else { return None }
  }
  let walls = []
  let plain = []
  for i, f in self.faces {
    if i == a || i == b {
      continue
    }
    let square = match f.surface {
      Plane(..) => {
        plain.push(i)
        self.flat_face(i).1.dot(m).abs() < STRAIGHT
      }
      Spline(points~, ..) => straight_net(points, m, tall)
      RationalSpline(homogeneous~, ..) =>
        straight_net(
          homogeneous.map(r => r.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w))),
          m,
          tall,
        )
      Cylinder(frame~, ..) =>
        frame.x_axis.dot(m).abs() < STRAIGHT &&
        frame.y_axis.dot(m).abs() < STRAIGHT
      _ => false
    }
    guard square else { return None }
    if !(f.surface is Plane(..)) {
      walls.push(i)
    }
  }
  // round the first end, as the walls run along it
  let steps : Array[(Int32, Int32, Int32)] = []
  for i, f in self.faces {
    if i == a || i == b {
      continue
    }
    for l in f.loops {
      for q in l {
        let s = q.start(self)
        let e = q.end(self)
        let low = (v : Int32) => {
          (at(self.vertices, v).point - o).dot(m) < 0.5 * tall
        }
        if low(s) && low(e) {
          steps.push(if f.forward { (i, s, e) } else { (i, e, s) })
        }
      }
    }
  }
  let flats = []
  let corners = []
  if !plain.is_empty() {
    let ends = steps.filter(s => walls.contains(s.0)).map(s => s.2)
    guard steps.filter(s => plain.contains(s.0) && ends.contains(s.1))
      is [first] else {
      raise NotCovered("a spline outline with flat walls in several places")
    }
    let mut now = first
    while flats.length() < plain.length() {
      flats.push(now.0)
      let next = steps.filter(s => s.1 == now.2)
      guard next is [next] else {
        raise NotCovered("a spline outline with flat walls in several places")
      }
      if !plain.contains(next.0) {
        break
      }
      corners.push(at(self.vertices, now.2).point)
      now = next
    }
    guard flats.length() == plain.length() else {
      raise NotCovered("a spline outline with flat walls in several places")
    }
  }
  Some({ ends: (a, b), walls, flats, corners, origin: o, axis: m, tall, })
}

///|
/// Refuses flat walls that the rest of the body reaches past, or that curved ones run into
/// smoothly: what the flat walls cut from the moved curved ones is the space only without them.
fn Draft::flats_bound(self : Draft, form : Straight) -> Unit raise DressError {
  for i in form.flats {
    let (o, n) = self.flat_face(i)
    for k, e in self.edges {
      let curve = e.nurbs.unwrap_or(e.curve)
      for j in 0..<=128 {
        let t = e.interval.0 +
          (e.interval.1 - e.interval.0) * (j.to_double() / 128.0)
        guard (curve_at(curve, t).0 - o).dot(n) < 1.0e-6 else {
          raise NotCovered("a spline outline that turns in at a flat wall")
        }
      }
      let (a, b) = self.sides_of(k)
      guard a == b || (a != i && b != i) || !self.is_smooth(a, b, k) else {
        raise NotCovered("a spline wall that runs smoothly into a flat one")
      }
    }
  }
}

///|
/// Whether a net is a row of points and the same row `tall` along `axis`.
fn straight_net(
  points : Array[Array[@values.Vec3]],
  axis : @values.Vec3,
  tall : Double,
) -> Bool {
  let same = (p : @values.Vec3, q : @values.Vec3) => {
    let w = q - p
    (w - axis.scale(w.dot(axis))).len() < 1.0e-9 &&
    (w.dot(axis).abs() - tall).abs() < 1.0e-9
  }
  if points is [a, b] && a.length() > 2 {
    return a.length() == b.length() &&
      Array::makei(a.length(), i => i).all(i => same(a[i], b[i]))
  }
  points.iter().all(r => r is [p, q] && same(p, q))
}

///|
/// The body with its walls moved `by` along their normals and its ends brought to `lo` and `hi`
/// along the axis. The second list has the face of `self` that each of its faces comes from.
fn Draft::straight_moved(
  self : Draft,
  body : @brep.Brep,
  form : Straight,
  by : Double,
  lo : Double,
  hi : Double,
) -> (@brep.Brep, Array[Int32]) raise DressError {
  let sheet = @surfaces.offset_surface(body, form.walls, by) catch {
    e => raise NotCovered("a spline wall (\{e.to_string()})")
  }
  guard sheet.notes.is_empty() else {
    raise NotCovered("spline walls that don't join")
  }
  let made = sheet.body
  guard made.shells is [Faces(faces=sides, wires=[])] &&
    sides.length() == made.faces.length() else {
    raise NotCovered("spline walls that come apart")
  }
  // along the axis: h → lo + h·(hi − lo)/tall
  let scale = (hi - lo) / form.tall
  let shift = (q : @values.Vec3) => {
    let h = (q - form.origin).dot(form.axis)
    q + form.axis.scale(lo + h * scale - h)
  }
  let shift_h = (q : @geom.HPoint) => {
    let p = shift(v3(q.x / q.w, q.y / q.w, q.z / q.w))
    let r : @geom.HPoint = { x: p.x * q.w, y: p.y * q.w, z: p.z * q.w, w: q.w, }
    r
  }
  let draft = Draft::new(made.tolerance)
  for v in made.vertices {
    ignore(draft.vertex(shift(v.point), v.tolerance))
  }
  let moved_curve = (c : @brep.Curve) => {
    match c {
      Line(start~, end~) =>
        @brep.Curve::Line(start=shift(start), end=shift(end))
      Spline(knots~, points~) => Spline(knots~, points=points.map(shift))
      RationalSpline(knots~, homogeneous~) =>
        RationalSpline(knots~, homogeneous=homogeneous.map(shift_h))
      Circle(frame~, radius~) =>
        Circle(frame={ ..frame, origin: shift(frame.origin), }, radius~)
      _ => raise NotCovered("an outline of other than lines, arcs and splines")
    }
  }
  for e in made.edges {
    // an edge's interval runs with its curve's own length where it is a line along the axis
    let curve = moved_curve(e.curve)
    let nurbs = match e.nurbs {
      Some(c) => Some(moved_curve(c))
      None => None
    }
    ignore(
      draft.edge({
        curve,
        nurbs,
        interval: e.interval,
        ends: e.vertices,
        tolerance: e.tolerance,
      }),
    )
  }
  let from = []
  // the walls' uses of each edge at an end: which way they run, as the shell sees it
  // the sides left open where the flat walls were, and whether the wall runs up them
  let free : Array[(Int32, Bool)] = []
  let rims : (Array[(Int32, Bool)], Array[(Int32, Bool)]) = ([], [])
  for side in sides {
    let f = at(made.faces, side.face)
    guard at(sheet.faces, side.face).origins is [Offset(face~, ..)] else {
      raise Broken("faces of no origin")
    }
    let (surface, across) = match f.surface {
      Spline(u_knots~, v_knots~, points~) =>
        (
          @brep.Surface::Spline(
            u_knots~,
            v_knots~,
            points=points.map(r => r.map(shift)),
          ),
          None,
        )
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        (
          RationalSpline(
            u_knots~,
            v_knots~,
            homogeneous=homogeneous.map(r => r.map(shift_h)),
          ),
          None,
        )
      Cylinder(frame~, radius~) => {
        // its second parameter is the height itself
        let up = frame.x_axis.cross(frame.y_axis).dot(form.axis)
        let foot = (frame.origin - form.origin).dot(form.axis)
        (
          Cylinder(frame={ ..frame, origin: shift(frame.origin), }, radius~),
          Some((v : Double) => {
            let h = foot + up * v
            up * (h * scale - foot * scale)
          }),
        )
      }
      _ => raise NotCovered("a wall that changes its kind")
    }
    let loops = []
    for l in f.loops {
      guard l is Edges(edges~) && !edges.is_empty() else {
        raise NotCovered("a face with a point loop")
      }
      loops.push(
        edges.map(q => {
          let pcurve : @brep.Curve2 = match (across, q.pcurve) {
            (None, c) => c
            (Some(g), Spline(knots~, points~)) =>
              Spline(knots~, points=points.map(p => v2(p.x, g(p.y))))
            (Some(g), RationalSpline(knots~, homogeneous~)) =>
              RationalSpline(
                knots~,
                homogeneous=homogeneous.map(h => {
                  v3(h.x, g(h.y / h.z) * h.z, h.z)
                }),
              )
          }
          let use_ : DUse = { edge: q.edge, forward: q.forward, pcurve, }
          use_
        }),
      )
      for q in edges {
        let e = at(made.edges, q.edge)
        guard e.uses.length() == 1 else { continue }
        let height = (v : Int32) => {
          (at(made.vertices, v).point - form.origin).dot(form.axis)
        }
        let h = height(e.vertices.0)
        let rim = (q.edge, q.forward == side.forward)
        if (h - height(e.vertices.1)).abs() > 0.5 * form.tall {
          free.push((q.edge, (height(e.vertices.1) > h) == rim.1))
          continue
        }
        if h.abs() < 1.0e-5 {
          rims.0.push(rim)
        } else {
          rims.1.push(rim)
        }
      }
    }
    draft.faces.push({
      surface,
      nurbs: None,
      domain: match across {
        None => f.domain
        Some(_) => around(loops)
      },
      loops,
      forward: side.forward,
      from: Operand(face),
    })
    from.push(face)
  }
  if !form.flats.is_empty() {
    self.close_outline(form, draft, from, free, rims, by.abs() + 1.0)
  }
  for end in [(form.ends.0, rims.0), (form.ends.1, rims.1)] {
    let (i, rim) = end
    let f = at(self.faces, i)
    guard f.surface is Plane(origin~, u_axis~, v_axis~) else {
      raise Broken("an end that isn't flat")
    }
    let surface : @brep.Surface = Plane(origin=shift(origin), u_axis~, v_axis~)
    let loops : Array[Array[DUse]] = []
    let left = rim.copy()
    while left.pop() is Some((first, along)) {
      let uses : Array[DUse] = []
      let mut next = Some((first, along))
      while next is Some((edge, along)) {
        let use_ : DUse = {
          edge,
          forward: along != f.forward,
          pcurve: plane_pcurve(surface, at(draft.edges, edge)),
        }
        uses.push(use_)
        let stop = use_.end(draft)
        if stop == at(uses, 0).start(draft) {
          break
        }
        next = None
        for k, r in left {
          let there : DUse = { ..use_, edge: r.0, forward: r.1 != f.forward, }
          if there.start(draft) == stop {
            next = Some(r)
            ignore(left.remove(k))
            break
          }
        }
        guard next is Some(_) else {
          raise NotCovered("spline walls that don't close")
        }
      }
      loops.push(uses)
    }
    guard loops.length() == f.loops.length() else {
      raise NotCovered("spline walls that don't close")
    }
    // the outline before its holes
    let spread = (l : Array[DUse]) => {
      let ((a, b), (c, d)) = around([l])
      b - a + (d - c)
    }
    let mut first = 0
    for k, l in loops {
      if spread(l) > spread(loops[first]) {
        first = k
      }
    }
    let loops = [
      loops[first],
      ..loops[:first].to_owned(),
      ..loops[first + 1:].to_owned(),
    ]
    draft.faces.push({
      surface,
      nurbs: None,
      domain: around(loops),
      loops,
      forward: f.forward,
      from: Operand(i),
    })
    from.push(i)
  }
  let done = draft.finish()
  done.body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  (
    done.body,
    done.faces.map(f => {
      match f {
        Operand(i) => i
        _ => -1
      }
    }),
  )
}

///|
/// Closes the moved curved walls with flat ones, outside the places of the body's own: from the
/// open side the walls end at, by way of the corners, to the one they start from.
fn Draft::close_outline(
  self : Draft,
  form : Straight,
  draft : Draft,
  from : Array[Int32],
  free : Array[(Int32, Bool)],
  rims : (Array[(Int32, Bool)], Array[(Int32, Bool)]),
  past : Double,
) -> Unit raise DressError {
  guard free is [a, b] && a.1 != b.1 else {
    raise NotCovered("spline walls that don't close")
  }
  let (start, stop) = if a.1 { (a.0, b.0) } else { (b.0, a.0) }
  let height = (v : Int32) => {
    (at(draft.vertices, v).point - form.origin).dot(form.axis)
  }
  // an upright's lower end, its upper one, and whether its edge runs up
  let post = (e : Int32) => {
    let (p, q) = at(draft.edges, e).ends
    if height(p) < height(q) {
      (e, p, q, true)
    } else {
      (e, q, p, false)
    }
  }
  let line = (p : Int32, q : Int32) => {
    let (a, b) = (at(draft.vertices, p).point, at(draft.vertices, q).point)
    draft.edge({
      curve: Line(start=a, end=b),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (p, q),
      tolerance: draft.tolerance,
    })
  }
  let first = post(start)
  let posts = [first]
  let (lo, hi) = (height(first.1), height(first.2))
  for k, c in form.corners {
    let out = self.flat_face(at(form.flats, k)).1 +
      self.flat_face(at(form.flats, k + 1)).1
    let c = c + out.scale(past)
    let c = c - form.axis.scale((c - form.origin).dot(form.axis))
    let p = draft.vertex(c + form.axis.scale(lo), draft.tolerance)
    let q = draft.vertex(c + form.axis.scale(hi), draft.tolerance)
    posts.push((line(p, q), p, q, true))
  }
  posts.push(post(stop))
  for k in 1..<posts.length() {
    let (a, b) = (posts[k - 1], posts[k])
    let p = at(draft.vertices, a.1).point
    let along = at(draft.vertices, b.1).point - p
    guard along.len() > 1.0e-6 else {
      raise NotCovered("spline walls that meet once moved")
    }
    let surface : @brep.Surface = Plane(
      origin=p,
      u_axis=unit_of(along),
      v_axis=form.axis,
    )
    let low = line(a.1, b.1)
    let high = line(a.2, b.2)
    rims.0.push((low, true))
    rims.1.push((high, false))
    let use_ = (edge : Int32, forward : Bool) => {
      let u : DUse = {
        edge,
        forward,
        pcurve: plane_pcurve(surface, at(draft.edges, edge)),
      }
      u
    }
    let loops = [
      [use_(low, true), use_(b.0, b.3), use_(high, false), use_(a.0, !a.3)],
    ]
    draft.faces.push({
      surface,
      nurbs: None,
      domain: around(loops),
      loops,
      forward: true,
      from: Inner(0),
    })
    from.push(-1)
  }
}

///|
/// The space a straight body leaves inside walls `into` thick, between `lo` and `hi`.
fn Draft::straight_space(
  self : Draft,
  body : @brep.Brep,
  form : Straight,
  into : Double,
  lo : Double,
  hi : Double,
) -> (@brep.Brep, Array[Int32]) raise DressError {
  let (space, from) = self.straight_moved(body, form, -into, lo, hi)
  guard !form.flats.is_empty() else { return (space, from) }
  self.flats_bound(form)
  let mut size = hi - lo
  for v in space.vertices {
    size = fmax(size, (v.point - form.origin).len())
  }
  let mut made = space
  let mut from = from
  for i in form.flats {
    let (o, n) = self.flat_face(i)
    let block = Below(o, n).whole(-into, form.origin, 8.0 * size) catch {
      e => raise NotCovered("\{e}")
    }
    let (next, origins) = combined(made, block, Difference)
    let old = from
    from = origins.map(o => {
      match o {
        [(0, k), ..] => at(old, k)
        [(_, _), ..] => i
        [] => raise Broken("faces of no origin")
      }
    })
    made = next
  }
  guard from.iter().all(k => k >= 0) else {
    raise NotCovered("spline walls that don't close")
  }
  let count = (b : @brep.Brep) => {
    @counts.merged(b) catch {
      e => raise NotCovered(e.message())
    }
  }
  guard count(made) == count(body) else {
    raise NotCovered("walls whose edges meet otherwise once moved")
  }
  (made, from)
}

///|
/// The shell of a straight body with spline walls, or `None` for any other.
fn Draft::hollowed_outline(
  self : Draft,
  body : @brep.Brep,
  opened : Array[Int32],
  out : Double,
  into : Double,
) -> Dressed? raise DressError {
  guard self.straight() is Some(form) else { return None }
  guard opened.iter().all(i => i == form.ends.0 || i == form.ends.1) else {
    raise NotCovered("a spline wall opened")
  }
  let open = (opened.contains(form.ends.0), opened.contains(form.ends.1))
  let far = 2.0 * (out + into) + 1.0
  let end = (o : Bool, closed : Double, past : Double) => {
    if o {
      past
    } else {
      closed
    }
  }
  let low = end(open.0, into, -far)
  let high = end(open.1, form.tall - into, form.tall + far)
  guard high - low > 1.0e-6 else {
    raise NotCovered("walls that leave no room for one of them")
  }
  guard out == 0.0 || form.flats.is_empty() else {
    raise NotCovered("a spline wall that has to be lengthened")
  }
  let (outer, outer_from) = if out > 0.0 {
    let (b, from) = self.straight_moved(
      body,
      form,
      out,
      end(open.0, -out, 0.0),
      end(open.1, form.tall + out, form.tall),
    )
    (
      b,
      from.map(i => {
        if opened.contains(i) {
          Operand(i)
        } else {
          FaceFrom::Outer(i)
        }
      }),
    )
  } else {
    (body, Array::makei(self.faces.length(), i => Operand(i)))
  }
  let (tool, tool_from) = self.straight_space(body, form, into, low, high)
  let (made, from) = combined(outer, tool, Difference)
  guard @boolean.material_regions(made).length() == 1 else {
    raise NotCovered("a shell that comes apart")
  }
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => at(outer_from, i)
      [(_, i), ..] => Inner(at(tool_from, i))
      [] => raise Broken("faces of no origin")
    }
  })
  guard faces.iter().all(x => !(x is Inner(i) && opened.contains(i))) else {
    raise NotCovered("a shell that doesn't open where it should")
  }
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  Some({ body: made, faces, warning: "", })
}
