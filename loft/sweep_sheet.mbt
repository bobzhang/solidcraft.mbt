// Surfaces swept from chains of curves. After `sweep_sheet_with`, `sweep_sheet_whole_curves` and
// `cornered` of crates/kernel-solidcore/src/surfaces.rs. New in this port: the walls along each
// line and arc of the path are the extrusion's and the revolution's, built to end in the mitre
// planes of the path's corners, and those along a spline are the solid sweep's.

///|
/// A swept surface, and for each of its faces the segments it runs over, counted on through the
/// chains; none where the original finds no segment, past the first piece of a smooth stretch.
pub(all) struct Walls {
  brep : @brep.Brep
  segments : Array[Array[Int32]]
}

///|
fn sheet_trouble(e : @surfaces.SurfacesError) -> LoftError {
  match e {
    Refused(why) | Unfit(why) | NotCovered(why) =>
      Unsupported("a stretch of the path: \{why}")
    Broken(why) => Failed(why)
  }
}

///|
/// The walls facing the other way.
fn Walls::turned_over(self : Walls) -> Walls raise LoftError {
  let made = @surfaces.reverse_faces(self.brep, false, _ => true) catch {
    e => raise sheet_trouble(e)
  }
  {
    brep: made.body,
    segments: made.faces.map(f => {
      match f.origins {
        [Face(face~, ..)] if self.segments.get(face) is Some(own) => own
        _ => []
      }
    }),
  }
}

///|
/// Two lines of the path that run on from each other are one.
fn joined_legs(legs : Array[Leg]) -> Array[Leg] {
  let out : Array[Leg] = []
  for g in legs {
    if out.last() is Some(last) &&
      last.arc is None &&
      g.arc is None &&
      last.leaving.cross(g.leaving).len() <= 1.0e-12 &&
      last.leaving.dot(g.leaving) > 0.0 &&
      distance(last.finish, g.start) <= 1.0e-7 {
      ignore(out.pop())
      out.push({
        ..last,
        finish: g.finish,
        length: distance(last.start, g.finish),
      })
    } else {
      out.push(g)
    }
  }
  // and arcs about one axis, when the path has nothing else
  guard out is [{ arc: Some((o, axis, r, _)), .. } as head, .. rest] &&
    !rest.is_empty() else {
    return out
  }
  let mut last = head
  let mut turn = 0.0
  let mut length = 0.0
  for g in out {
    guard g.arc is Some((c, k, _, angle)) &&
      distance(c, o) <= 1.0e-7 &&
      k.cross(axis).len() <= 1.0e-9 &&
      k.dot(axis) > 0.0 else {
      return out
    }
    turn = turn + angle
    length = length + g.length
    last = g
  }
  if turn > 2.0 * PI {
    return out
  }
  [
    {
      ..head,
      finish: last.finish,
      arriving: last.arriving,
      length,
      arc: Some((o, axis, r, turn)),
    },
  ]
}

///|
/// The way the face `f` faces somewhere inside it.
fn wall_facing(body : @brep.Brep, f : Int32) -> @values.Vec3 raise LoftError {
  @surfaces.facing_inside(body, f).1 catch {
    e => raise sheet_trouble(e)
  }
}

///|
/// Whether the original takes a net for the wall `f` of a bend whose centre lies off the profile's plane by a
/// rounding: it knows a ring or a cone only up to 1e-9 of that angle times the wall's extent off the axis
/// over its distance (measured between 1.02 and 1.05). A ring stays a net; of a cone only the side is
/// the net's when the walls are sewn.
fn Leg::known_as_net(
  self : Leg,
  plane : @values.Plane,
  walls : Walls,
  chain : Array[@values.Seg2],
  f : Int32,
) -> Bool raise LoftError {
  guard self.arc is Some((o, axis, radius, _)) else { return false }
  let off = (o - plane.origin).dot(plane.normal()).abs()
  let share = match at(walls.brep.faces, f).surface {
    Torus(major_radius~, minor_radius~, ..) => minor_radius / major_radius
    Cone(..) => {
      guard walls.ran(plane, chain, f) is Some((start, _, end)) else {
        return false
      }
      let from_axis = (p : @values.Vec3) => {
        let q = p - o
        (q - axis.scale(q.dot(axis) / axis.dot(axis))).len()
      }
      let (a, b) = (from_axis(start), from_axis(end))
      (a - b).abs() / fmax(a, b)
    }
    _ => return false
  }
  let miss = off / radius * share
  if miss > 1.01e-9 && miss < 1.1e-9 {
    raise Unsupported("a bend a rounding off the profile's plane")
  }
  miss >= 1.1e-9
}

///|
fn has_net(f : @brep.Face) -> Bool {
  f.surface is (Spline(_) | RationalSpline(_))
}

///|
/// The edges of an aslant sweep's walls, those that are a line of the profile as lines: the original moves the
/// profile as it is (`create_linear_sweep`), where a loft has them at the degree of its other sides.
fn with_lines(
  brep : @brep.Brep,
  chain : Array[@values.Seg2],
  segments : Array[Array[Int32]],
) -> Array[@brep.Edge] {
  brep.edges.map(e => {
    guard e.uses.any(u => {
        segments.get(u.face) is Some([k, ..]) && chain.get(k) is Some(Line(..))
      }) &&
      e.curve is Spline(points=[start, .., end] as points, knots~) &&
      e.interval == (0.0, 1.0) &&
      knots.length() == 2 * points.length() else {
      return e
    }
    let n = (points.length() - 1).to_double()
    let near = 1.0e-12 * (1.0 + start.len() + end.len())
    for i, p in points {
      if distance(p, start + (end - start).scale(i.to_double() / n)) > near {
        return e
      }
    }
    { ..e, curve: Line(start~, end~), }
  })
}

///|
/// The walls of `chain` along the leg, from the plane where it starts.
fn Leg::sheet(
  self : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  own_sides~ : Bool = false,
) -> Walls raise LoftError {
  let normal = plane.normal()
  let along = normal.dot(self.leaving)
  let tilt = normal.cross(self.leaving).len() / normal.len()
  let square = tilt <= 1.0e-9
  if self.arc is None && !square && tilt <= 1.0e-6 {
    // after a bend whose ends are given to a millionth: moved as square to the profile
    let up = self.leaving.scale(if along < 0.0 { -1.0 } else { 1.0 })
    let x = unit_or_z(plane.x - up.scale(plane.x.dot(up)))
    return self.sheet(
      { ..plane, x, y: up.cross(x), },
      chain,
      one_curve,
      own_sides~,
    )
  }
  if self.arc is None && !square {
    // leaning on the path: the profile moved along it as it is
    if along.abs() < 1.0e-6 && (chain.length() > 1 || chain_closes(chain)) {
      raise Unsupported("a profile whose plane the path runs in")
    }
    let joins = chain.mapi((i, s) => i > 0 && one_curve(chain[i - 1], s))
    let end = {
      ..plane,
      origin: plane.origin + self.leaving.scale(self.length),
    }
    let made = loft_sheet([
      Planar(plane~, segs=chain, joins~),
      Planar(plane=end, segs=chain, joins~),
    ])
    let segments = made.segments.map(s => {
      match s {
        [a, b] if a == b => a
        _ => []
      }
    })
    if segments.iter().any(s => s.is_empty()) {
      raise Unsupported(
        "an aslant sweep whose walls don't follow the profile's sides",
      )
    }
    return {
      brep: { ..made.brep, edges: with_lines(made.brep, chain, segments), },
      segments,
    }
  }
  let turned = (own_sides : Bool) => {
    try {
      match self.arc {
        None => {
          let (from, to) = if along > 0.0 {
            (0.0, self.length)
          } else {
            (-self.length, 0.0)
          }
          @surfaces.extrude_sheet(plane, [chain], from, to, one_curve~)
        }
        Some((o, axis, _, turn)) => {
          // The centre of a bend whose ends are given to a millionth is taken in the profile's
          // plane; of a ring turned about an axis farther off the original makes no torus.
          let near = 1.0e-6
          guard axis.dot(normal).abs() <= 1.0e-9 &&
            (o - plane.origin).dot(normal).abs() <=
            fmax(near, 1.0e-9 * (1.0 + distance(o, plane.origin))) else {
            raise @surfaces.SurfacesError::NotCovered(
              "a bend aslant to the profile",
            )
          }
          let c = o - plane.origin
          @surfaces.revolve_sheet(
            plane,
            [chain],
            v2(c.dot(plane.x), c.dot(plane.y)),
            v2(axis.dot(plane.x), axis.dot(plane.y)),
            0.0,
            // a positive angle turns towards the plane's normal
            if along > 0.0 {
              turn
            } else {
              -turn
            },
            one_curve~,
            own_sides~,
          )
        }
      }
    } catch {
      e => raise sheet_trouble(e)
    }
  }
  let made = turned(own_sides)
  // an arc's ring too where the original holds a net of it
  let segments = made.faces.map(f => {
    let own = []
    for origin in f.origins {
      if origin is Profile(segment~) {
        own.push(segment)
      }
    }
    own
  })
  let nets = made.body.faces.map(f => has_net(f))
  if own_sides {
    for i in 0..<nets.length() {
      nets[i] = nets[i] ||
        self.known_as_net(plane, { brep: made.body, segments, }, chain, i)
    }
  }
  let brep = if own_sides && nets.contains(true) {
    // a spline wall faces the way of the path crossed with its curve
    let faced = turned(false).body
    let over : Array[Bool] = []
    for f in 0..<nets.length() {
      if nets[f] {
        let own = wall_facing(made.body, f)
        over.push((own.dot(wall_facing(faced, f)) > 0.0) == (along > 0.0))
      } else {
        over.push(false)
      }
    }
    if over.contains(true) {
      @surfaces.reverse_faces(made.body, false, f => over[f]).body catch {
        e => raise sheet_trouble(e)
      }
    } else {
      made.body
    }
  } else {
    made.body
  }
  { brep, segments, }
}

///|
/// Where the curve of wall `f` starts, which way it leaves, and where it ends, with `chain` on `plane`.
fn Walls::ran(
  self : Walls,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  f : Int32,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  match self.segments.get(f) {
    Some([k, .. ks]) if chain.get(k) is Some(s) &&
      chain.get(ks.last().unwrap_or(k)) is Some(t) => {
      let leaving = @geom.seg_start_tangent(s)
      Some(
        (
          plane.to_world(seg_start(s)),
          plane.x.scale(leaving.x) + plane.y.scale(leaving.y),
          plane.to_world(seg_end(t)),
        ),
      )
    }
    _ => None
  }
}

///|
/// The walls of `chain` along the leg `g` on the nets that the original has them on.
fn Walls::on_own_nets(
  self : Walls,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  g : Leg,
) -> Walls raise LoftError {
  let ran = (f : Int32) => self.ran(plane, chain, f)
  let chosen = []
  for f, wall in self.brep.faces {
    chosen.push(
      wall.surface is Torus(..) && g.known_as_net(plane, self, chain, f),
    )
  }
  let brep = try {
    match g.arc {
      None => @surfaces.moved_on_own_nets(self.brep, g.leaving, ran)
      Some((o, axis, _, turn)) => {
        let made = if chosen.contains(true) {
          @surfaces.rings_as_nets(self.brep, f => chosen[f], ran)
        } else {
          self.brep
        }
        let n = unit_or_z(plane.normal())
        let off = (o - plane.origin).dot(n)
        if off.abs() <= 1.0e-12 * (1.0 + distance(o, plane.origin)) {
          made
        } else {
          let by = n.scale(off)
          @surfaces.turned_off_plane(made, o - by, axis, turn, by)
        }
      }
    }
  } catch {
    e => raise sheet_trouble(e)
  }
  { ..self, brep, }
}

///|
/// Whether the walls of `chain` along `route` face the other way than `sheet` has them. The
/// kernel's walls along a line face the way their curve runs crossed with the path, and those
/// round an arc along their surfaces' own normals; sewn, all face as most of them, or as the
/// first where they are as many: the last of a closed chain, of an open one the first. At a corner of the path the walls carried on past it count too,
/// and after it all face as before it. `lines` is how many lines the path had up to there.
fn Route::turns_over(
  self : Route,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  lines : Int32,
) -> Bool raise LoftError {
  let mut same = 0
  let mut other = 0
  let mut first : Bool? = None
  let mut walls = 0
  let mut straight = false
  let deciding = if chain_closes(chain) { chain.length() - 1 } else { 0 }
  for i, g in self.legs {
    if i > 0 && self.joints[i] is Some({ corner: true, .. }) {
      break
    }
    let plane = self.planes[i]
    if g.arc is None {
      straight = plane.normal().dot(g.leaving) < 0.0
      if first is None {
        first = Some(straight)
      }
      continue
    }
    // whether the plane's normal goes with the path is the same all along it
    straight = plane.normal().dot(g.leaving) < 0.0
    let own = g.sheet(plane, chain, one_curve, own_sides=true)
    let faced = g.sheet(plane, chain, one_curve).brep
    let own_of = own.segments
    let own = own.brep
    walls = own.faces.length()
    for f in 0..<walls {
      let turned = wall_facing(own, f).dot(wall_facing(faced, f)) < 0.0
      if i == 0 && own_of[f].contains(deciding) {
        first = Some(turned)
      }
      if turned {
        other = other + 1
      } else {
        same = same + 1
      }
    }
  }
  if walls == 0 {
    return straight
  }
  if straight {
    other = other + lines * walls
  } else {
    same = same + lines * walls
  }
  if same == other {
    first is Some(true)
  } else {
    other > same
  }
}

///|
/// The bodies sewn into one, each face with the segments it had.
fn sewn_walls(parts : Array[Walls]) -> Walls raise LoftError {
  if parts is [only] {
    return only
  }
  let made = @surfaces.stitch(parts.map(p => p.brep), 1.0e-6) catch {
    e => raise sheet_trouble(e)
  }
  let segments = []
  for f in made.faces {
    guard f.origins is [Face(operand~, face~)] &&
      parts.get(operand) is Some(part) &&
      part.segments.get(face) is Some(own) else {
      raise Failed("a wall without an origin")
    }
    segments.push(own)
  }
  { brep: made.body, segments, }
}

///|
/// The walls of one chain along the legs of `route`, sewn at every joint.
fn sewn_along(parts : Array[Walls], route : Route) -> Walls raise LoftError {
  let made = sewn_walls(parts)
  let mut due = 0
  for p in parts {
    due = due + p.brep.edges.length()
  }
  let joints = parts.length() -
    (if route.closed && parts.length() > 1 { 0 } else { 1 })
  // at each joint every wall's end is one edge with the next one's
  guard made.brep.edges.length() ==
    due - joints * at(parts, 0).brep.faces.length() else {
    raise Failed("walls that don't meet at the joints of the path")
  }
  made
}

///|
/// How far along the leg from its start the profile on `plane` is.
fn Leg::apart(self : Leg, plane : @values.Plane) -> Double {
  let n = plane.normal()
  (plane.origin - self.start).dot(n) / self.leaving.dot(n)
}

///|
/// Refuses a profile so far ahead of its path or behind it that the original's stretches of wall,
/// carried on past each corner by a share of the profile's reach, would not all get to its mitre.
fn Route::refuse_apart(
  self : Route,
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
) -> Unit raise LoftError {
  let head = at(self.legs, 0)
  let off = (head.start - plane.origin).dot(plane.normal()).abs()
  let apart = off > 1.0e-7
  let leans = (i : Int32) => {
    let (n, d) = (self.planes[i].normal(), at(self.legs, i).leaving)
    n.cross(d).len() > 1.0e-6 * n.len() * d.len()
  }
  if !apart && !Array::makei(self.legs.length(), i => i).iter().any(leans) {
    return
  }
  let points = []
  for chain in chains {
    points.append(hull_of({ outer: { segs: chain, }, holes: [], }))
  }
  let mut reach = 0.0
  for q in points {
    reach = fmax(reach, distance(plane.to_world(q), head.start))
  }
  let past = (a : @values.Vec3, b : @values.Vec3) => {
    reach * (a.cross(b).len() / (1.0 + a.dot(b))) * 1.1 +
    reach * 1.0e-3 +
    1.0e-6
  }
  let mut held = !(apart && self.closed)
  let mut short = false
  for i in 1..<self.legs.length() {
    if self.joints[i] is Some({ corner: true, .. }) && (apart || leans(i)) {
      let (g, h) = (at(self.legs, i - 1), at(self.legs, i))
      let over = past(g.arriving, h.leaving)
      for q in points {
        let p = self.planes[i - 1].to_world(q) + g.leaving.scale(g.length)
        if g.arc is Some(_) ||
          h.arc is Some(_) ||
          ahead(self.joints[i], p, g.leaving) > over ||
          ahead(self.joints[i], self.planes[i].to_world(q), h.leaving) < -over {
          if leans(i) {
            short = true
          } else {
            held = false
          }
        }
      }
    }
  }
  if short {
    raise Unsupported("a profile leaning on a path with a corner")
  }
  if !held {
    raise Unsupported("a profile drawn ahead of its path or behind it")
  }
}

///|
/// Refuses a line of the path too short for the mitres at its ends.
fn refuse_short(
  g : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  before : Passing?,
  after : Passing?,
) -> Unit raise LoftError {
  if g.arc is Some(_) {
    return
  }
  let d = g.leaving
  for q in hull_of({ outer: { segs: chain, }, holes: [], }) {
    let p = plane.to_world(q)
    let left = g.length +
      ahead(after, p + d.scale(g.length), d) -
      ahead(before, p, d)
    if !(left > 2.0 * BODY_TOL) {
      raise Unsupported(
        "a line of the path too short for the mitres at its ends",
      )
    }
  }
}

///|
/// Thin outlines with the open `chain` along one side, and for each of their segments the
/// chain's it is, and whether the chain runs the other way round it.
fn beside(
  chain : Array[@values.Seg2],
) -> Array[(@values.Loop2, Array[Int32?], Bool)] {
  let mut length = 0.0
  for s in chain {
    length = length + seg_length(s)
  }
  let out = []
  for part in [0.02, 0.002] {
    for left in [true, false] {
      let t = part * length
      let regions = @thin.thin_wall_regions(
        [chain],
        if left {
          t
        } else {
          0.0
        },
        if left {
          0.0
        } else {
          t
        },
      ) catch {
        _ => continue
      }
      guard regions is [{ region: { outer, holes: [], }, .. }] else { continue }
      let near = (a : @values.Vec2, b : @values.Vec2) => {
        (a.x - b.x).abs() <= 1.0e-9 && (a.y - b.y).abs() <= 1.0e-9
      }
      let own = outer.segs.map(s => {
        chain.search_by(c => {
          let (a, b) = (seg_start(c), seg_end(c))
          let (p, q) = (seg_start(s), seg_end(s))
          ((near(a, p) && near(b, q)) || (near(a, q) && near(b, p))) &&
          near(seg_point(c, 0.5), seg_point(s, 0.5))
        })
      })
      if own.filter(k => k is Some(_)).length() == chain.length() {
        let backwards = own.search_by(k => k is Some(0)) is Some(at) &&
          !near(seg_start(outer.segs[at]), seg_start(chain[0]))
        out.push((outer, own, backwards))
      }
    }
  }
  out
}

///|
/// About which way a piece of a path sets out.
fn piece_leaves(p : @dress.PathPiece) -> @values.Vec3? {
  let points = @geom.seg_polyline(p.seg, 1.0e-3)
  guard points.get(0) is Some(a) else { return None }
  for q in points {
    let d = p.plane.to_world(q) - p.plane.to_world(a)
    if d.len() > 1.0e-9 {
      return Some(d)
    }
  }
  None
}

///|
/// The walls of the solid sweep of `outline` along a path with a spline over the segments that
/// `own` numbers, `backwards` when they run the other way round it.
fn solid_walls(
  plane : @values.Plane,
  outline : @values.Loop2,
  path : Array[@dress.PathPiece],
  own : Array[Int32?],
  backwards : Bool,
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Walls raise LoftError {
  let on = runs_on([outline]).mapi((i, runs) => {
    let one = (outline.segs.get(i), outline.segs.get(i + 1))
      is (Some(a), Some(b)) &&
      one_curve(a, b)
    // the pieces that only close the outline have no walls
    (runs || one) &&
    own.get(i) is Some(Some(_)) &&
    own.get(i + 1) is Some(Some(_))
  })
  let made = @dress.sweep(
    plane,
    { outer: outline, holes: [], },
    path,
    folding=false,
    parted=k => !on.get(k).unwrap_or(false),
  ) catch {
    Refused(m) | NotCovered(m) => raise Unsupported(m)
    Broken(m) => raise Failed(m)
  }
  let segments = []
  let open = @surfaces.open_sheet(made.body, i => {
    match made.faces.get(i) {
      Some(Side(segment~, piece~)) if own.get(segment) is Some(Some(k)) => {
        let names = []
        if piece == 0 {
          names.push(k)
          for i = segment; on.get(i).unwrap_or(false); i = i + 1 {
            if own.get(i + 1) is Some(Some(k)) {
              names.push(k)
            }
          }
        }
        segments.push(names)
        Some({
          origins: [Profile(segment=segments.length() - 1)],
          change: Generated,
        })
      }
      _ => None
    }
  }) catch {
    e => raise sheet_trouble(e)
  }
  let walls : Walls = {
    brep: open.body,
    segments: open.faces.map(f => {
      match f.origins {
        [Profile(segment=k)] => segments[k]
        _ => []
      }
    }),
  }
  // The kernel's walls face the way the path runs crossed with their curve; these face out of the
  // outline.
  guard path.get(0) is Some(head) && piece_leaves(head) is Some(leaving) else {
    raise Failed("a path without a start")
  }
  let out = (loop_area(outline.segs) > 0.0) != backwards
  if out == (plane.normal().dot(leaving) > 0.0) {
    walls.turned_over()
  } else {
    walls
  }
}

///|
/// The walls of a chain along a path with a spline.
fn spline_walls(
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  path : Array[@dress.PathPiece],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Walls raise LoftError {
  let n = chain.length()
  if chain_closes(chain) {
    return if loop_area(chain) > 0.0 {
      solid_walls(
        plane,
        { segs: chain, },
        path,
        Array::makei(n, k => Some(k)),
        false,
        one_curve,
      )
    } else {
      solid_walls(
        plane,
        { segs: chain.rev().map(seg_reversed), },
        path,
        Array::makei(n, k => Some(n - 1 - k)),
        true,
        one_curve,
      )
    }
  }
  let mut why = LoftError::Unsupported(
    "an open chain without room beside it, along a spline path",
  )
  for one in beside(chain) {
    return solid_walls(plane, one.0, path, one.1, one.2, one_curve) catch {
      e => {
        why = e
        continue
      }
    }
  }
  raise why
}

///|
/// The surface swept from `chains` of segments on `plane`, each open or closed, along `path`
/// (segments end to end, as `@dress.chain_path` gives them), turning with it: a wall for each
/// segment along each line and arc, with no caps; at a corner of the path they meet in its
/// mitre. The path only gives the motion: a profile that isn't drawn at its start is moved and
/// turned from where it is, not taken there as a solid sweep's. `one_curve(s, t)`
/// says that `t` carries on the free-form curve of `s`: they make one wall.
pub fn sweep_sheet(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@dress.PathPiece],
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
) -> Walls raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  guard !chains.is_empty() &&
    chains.length() <= 10_000 &&
    chains.iter().all(c => c.length() >= 1 && c.length() <= 4096) else {
    raise Invalid("pick the curves or profiles to sweep")
  }
  let bodies = []
  let mut first = 0
  let counted = (w : Walls, first : Int32) => {
    ..w,
    segments: w.segments.map(s => s.map(k => k + first)),
  }
  guard legs_of(path) is Some(legs) else {
    // the solid sweep, whose walls these are, would take the profile to the path's start
    let start = at(path, 0).plane.to_world(seg_start(at(path, 0).seg))
    if (start - plane.origin).dot(plane.normal()).abs() > 1.0e-7 {
      raise Unsupported("a profile drawn ahead of its path or behind it")
    }
    for chain in chains {
      bodies.push(counted(spline_walls(plane, chain, path, one_curve), first))
      first = first + chain.length()
    }
    return sewn_walls(bodies)
  }
  for i in 1..<legs.length() {
    ignore(joint_of(legs[i - 1], legs[i]))
  }
  // the lines up to the first corner, with the one the original carries the walls on along
  let mut lines = 0
  for i, g in legs {
    if i > 0 && joint_of(legs[i - 1], g).corner {
      lines = lines + 1
      break
    }
    if g.arc is None {
      lines = lines + 1
    }
  }
  let legs = joined_legs(legs)
  let route = route_of(plane, legs)
  route.refuse_apart(plane, chains)
  for chain in chains {
    let round = route.legs is [{ arc: Some(_), .. }]
    // on past a corner at the start of a closed path too
    let lines = if route.joints[0] is Some({ corner: true, .. }) {
      lines + 1
    } else {
      lines
    }
    let over = !round && route.turns_over(chain, one_curve, lines)
    let parts = []
    for i, g in route.legs {
      let (before, after) = (route.joints[i], route.joints[i + 1])
      let here = route.planes[i]
      refuse_short(g, here, chain, before, after)
      let made = g.sheet(here, chain, one_curve, own_sides=round)
      let made = if over { made.turned_over() } else { made }
      let made = made.on_own_nets(here, chain, g)
      let brep = match g.arc {
        None => {
          let part : Part = { brep: made.brep, origins: [], }
          part.mitred(
            { ..g, start: g.start + g.leaving.scale(g.apart(here)), },
            before,
            after,
          ).brep
        }
        Some(_) => made.brep
      }
      // the original finds the walls' segments where a smooth stretch starts
      let starts = match before {
        None => true
        Some(j) => j.corner || i == 0
      }
      parts.push(
        counted(
          {
            brep,
            segments: if starts {
              made.segments
            } else {
              made.segments.map(_ => [])
            },
          },
          first,
        ),
      )
    }
    first = first + chain.length()
    let made = sewn_along(parts, route)
    let brep = @surfaces.faced_by_nets(made.brep) catch {
      e => raise sheet_trouble(e)
    }
    // A free-form curve's wall round a bend is held no nearer than this even where it is one face: measured
    // by what the original makes of it thickened.
    let loose = route.legs.iter().any(g => g.arc is Some(_)) &&
      chain.iter().any(s => s is (Cubic(..) | Bezier(_)))
    bodies.push({
      ..made,
      brep: if loose {
        { ..brep, tolerance: fmax(brep.tolerance, BODY_TOL), }
      } else {
        brep
      },
    })
  }
  sewn_walls(bodies)
}

///|
/// `sweep_sheet` along curves in space, where each lies in a plane.
pub fn sweep_sheet_along(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@geom.PathSpan],
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
) -> Walls raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  guard all_drawn(path) is Some(pieces) else {
    raise Unsupported("a surface swept along a spline in space")
  }
  sweep_sheet(plane, chains, pieces, one_curve~)
}
