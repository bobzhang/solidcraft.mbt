// The solid sweep: everything a body passes through as it is slid, turned or carried along a
// path (`crates/doc/src/eval_solid_sweep.rs`, `solidcore-ops/src/swept_volume.rs`). Built
// exactly from what the body is, not from its envelope in general: a prism moved in the plane of
// its ends or along its sides, a ball, a cone or a ring slid along or across its axis, an
// upright cylinder along a path, and any solid of flat faces that slides.

///|
extend @values.Loop2 with @profile.Loop2Geom::{signed_area}

///|
priv enum SolidMotion {
  Slide(@values.Vec3)
  /// A point of the axis, its unit direction and the angle.
  Turn(@values.Vec3, @values.Vec3, Double)
  Follow(Array[@dress.PathPiece])
}

///|
fn SolidMotion::key(self : SolidMotion) -> String {
  match self {
    Slide(by) => "slide \{vec_key(by)}"
    Turn(at, axis, angle) =>
      "turn \{vec_key(at)} \{vec_key(axis)} \{bits(angle)}"
    Follow(path) => "path \{Route::Drawn(path).key()}"
  }
}

///|
/// The step where `solid_sweep_step` refuses: turns, paths that bend and the solids of
/// revolution, each by what it is.
fn Run::solid_sweep_by_shape(self : Run, f : Feature) -> Unit raise Failure {
  let operation = f.text("operation", "new_body")
  let named = self.tool_targets(f, operation)
  let name = f.text("tool", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let tool = self.bodies[i]
  if !tool.not_final.is_empty() || tool.name_note is Some(_) {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  guard tool.shape.brep is Some(brep) else {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  if tool.is_surface() {
    raise Invalid(
      "swept volume: the body is not one closed solid (as where a face of it is missing)",
    )
  }
  let motion = self.solid_motion(f)
  let by = self.seen_from(f, tool)
  let key = "solid_sweep_by_shape|\{f.id}|\{tool.shape.revision}|\{by.key()}|\{motion.key()}"
  guard self.keep(key, () => {
      let brep = if by.is_identity() { brep } else { moved_brep(brep, by) }
      let made = swept_volume(brep, motion)
      Tools([{ brep: made, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply_solid_sweep(f, key, tools, operation, named, i)
}

///|
/// Does with a swept volume what the step is for; the body swept, `i`, stays as it is.
fn Run::apply_solid_sweep(
  self : Run,
  f : Feature,
  key : String,
  tools : Array[Tool],
  operation : String,
  named : Array[String],
  i : Int32,
) -> Unit raise Failure {
  let name = self.bodies[i].name
  if operation == "new_body" {
    self.apply(f, key, tools, operation, named)
    return
  }
  // The tool stays as it is.
  let targets = self.targets(f, named)
  if targets.contains(i) && !(named is ([] | ["*"])) {
    raise Invalid(
      "solid sweep: `\{name}` is the tool, which stays as it is; pick the other bodies the sweep works on",
    )
  }
  let rest = targets.filter(k => k != i && !self.bodies[k].is_surface())
  if rest.is_empty() && operation == "join" {
    self.apply(f, key, tools, "new_body", [])
  } else if rest.is_empty() {
    raise Invalid("there is no body to cut or intersect")
  } else {
    self.apply(f, key, tools, operation, rest.map(k => self.bodies[k].name))
  }
}

///|
fn Run::solid_motion(self : Run, f : Feature) -> SolidMotion raise Failure {
  let need = (name : String, what : String, kind : _) => {
    if field(f.fields, name) is None {
      raise Failure::Invalid("solid sweep: give the \{what}")
    }
    let v = self.value_of(f.fields, name, kind)
    if !@values.is_finite(v) {
      raise Failure::Invalid("solid sweep: the \{what} is not a number")
    }
    v
  }
  let direction = (what : String) => {
    let v = match f.fields.get("axis") {
      None => @values.vec3_z
      json => self.triple(json, Unitless)
    }
    guard v.normalized() is Some(v) else {
      raise Failure::Invalid("the \{what} must not be zero")
    }
    v
  }
  match f.text("motion", "path") {
    "path" => {
      let entries = f.names("path")
      guard whole(f.fields.get("path_sketch")) is Some(sketch) else {
        raise Invalid("solid sweep: pick the path's sketch")
      }
      if entries.is_empty() {
        raise Invalid("solid sweep: pick the path's curves")
      }
      let nan = @double.not_a_number
      let route = route_of(
        self.read_curves(
          f,
          entries.map(id => (sketch, id)),
          AsMade([self.document.owner_of(sketch)]),
        ),
        @values.vec3(nan, nan, nan),
        "a solid sweep:",
      )
      guard route is Drawn(path) else {
        raise NotCovered("a solid sweep along a curve in space")
      }
      if path is [{ plane, seg: Line(a~, b~), }] {
        Slide(plane.dir_to_world(b - a))
      } else {
        Follow(path)
      }
    }
    "slide" => {
      let d = direction("direction")
      let by = need("distance", "distance", Length)
      if by == 0.0 {
        raise Invalid("solid sweep: the distance must not be zero")
      }
      Slide(d.scale(by))
    }
    "turn" => {
      let axis = direction("axis")
      let at = match f.fields.get("origin") {
        None => @values.vec3_zero
        json => self.triple(json, Length)
      }
      let angle = need("angle", "angle", Angle)
      if angle == 0.0 {
        raise Kernel("swept volume: the motion moves nothing")
      }
      if angle.abs() >= @values.TAU - 1.0e-9 {
        raise Kernel(
          "swept volume: a turn of a whole revolution or more is not built yet",
        )
      }
      if angle < 0.0 {
        Turn(at, -axis, -angle)
      } else {
        Turn(at, axis, angle)
      }
    }
    "screw" => raise NotCovered("a solid screwed along an axis")
    other => raise NotCovered("the motion `\{other}`")
  }
}

///|
fn swept_volume(
  brep : @brep.Brep,
  motion : SolidMotion,
) -> @brep.Brep raise Failure {
  if @boolean.material_regions(brep).length() != 1 {
    raise NotCovered("a solid sweep of a body in several pieces")
  }
  let kinds = brep.faces.map(face => analytic_of(face.surface))
  match kinds {
    [Some(Ball(center, radius)), ..] if kinds.all(k => {
        k is Some(Ball(c, r)) &&
        (c - center).len() <= 1.0e-9 &&
        (r - radius).abs() <= 1.0e-9
      }) => return swept_ball(center, radius, motion)
    _ => ()
  }
  let prism = Upright::of(brep, kinds)
  for upright in prism {
    if upright.swept(motion) is Some(made) {
      return made
    }
  }
  if motion is Slide(by) {
    if turned_solid(kinds) is Some(solid) {
      return solid.slid(by)
    }
    if kinds.all(k => k is Some(Flat(_))) {
      return slid_flat_solid(brep, by)
    }
  }
  if motion is Follow(_) && turned_solid(kinds) is None {
    raise Kernel(
      "swept volume along a curve: only a ball or a solid of revolution is carried along a curve yet; another solid needs its envelope, not built yet",
    )
  }
  raise NotCovered("the volume this body sweeps so")
}

///|
/// A body between two flat ends whose sides run square to them.
priv struct Upright {
  plane : @values.Plane
  region : @values.Region2
  height : Double
}

///|
/// The ways the body is such a prism.
fn Upright::of(brep : @brep.Brep, kinds : Array[Analytic?]) -> Array[Upright] {
  let found = []
  let tried : Array[@values.Vec3] = []
  for i, kind in kinds {
    guard kind is Some(Flat(origin, axis)) else { continue }
    if tried.any(a => a.cross(axis).len() <= 1.0e-9) {
      continue
    }
    tried.push(axis)
    let ends = []
    let mut upright = true
    for k, other in kinds {
      match other {
        Some(Flat(at, n)) =>
          if n.cross(axis).len() <= 1.0e-9 {
            ends.push((k, (at - origin).dot(axis)))
          } else if n.dot(axis).abs() > 1.0e-9 {
            upright = false
          }
        Some(Round(_, along, _)) =>
          if along.cross(axis).len() > 1.0e-9 {
            upright = false
          }
        _ => upright = false
      }
    }
    guard upright && ends is [(first, _), (_, other)] && first == i else {
      continue
    }
    if other.abs() <= 1.0e-9 {
      continue
    }
    let up = if other > 0.0 { axis } else { -axis }
    let plane = plane_from_normal(origin, up)
    guard plane is Some(plane) else { continue }
    let region = flat_region(brep, i, plane) catch { _ => continue }
    found.push({ plane, region, height: other.abs(), })
  }
  found
}

///|
/// The volume swept where the motion keeps the ends in their planes or moves the body along
/// its sides, else `None`.
fn Upright::swept(
  self : Upright,
  motion : SolidMotion,
) -> @brep.Brep? raise Failure {
  let up = self.plane.normal()
  let prism = (region : @values.Region2, lo : Double, hi : Double) => {
    let (region, _) = whole_arcs(region)
    let made = @extrude.extrude_region(self.plane, region, lo, hi) catch {
      e => raise extrude_failure(e)
    }
    Some(made.brep)
  }
  let over = (motion : PlaneMotion) => {
    guard passed_over(self.region, motion) is Some(region) else {
      raise Failure::NotCovered(
        "a solid sweep whose outline can't be told where parts of it all but touch",
      )
    }
    prism(region, 0.0, self.height)
  }
  match motion {
    Slide(by) => {
      let rise = by.dot(up)
      let across = by - up.scale(rise)
      let size = by.len()
      if across.len() <= 1.0e-9 * size {
        prism(self.region, fmin(rise, 0.0), self.height + fmax(rise, 0.0))
      } else if rise.abs() <= 1.0e-9 * size {
        over(Slide(self.plane.to_local(self.plane.origin + by)))
      } else {
        None
      }
    }
    Turn(at, axis, angle) => {
      if axis.cross(up).len() > 1.0e-9 {
        return None
      }
      let angle = if axis.dot(up) > 0.0 { angle } else { -angle }
      over(Turn(self.plane.to_local(at), angle))
    }
    Follow(path) => {
      // Only a round one is the same whichever way it is carried.
      guard self.region.holes.is_empty() &&
        self.region.outer.segs is [Arc(center~, radius~, ..), ..] &&
        self.region.outer.segs.all(s => {
          s is Arc(center=c, radius=r, ..) &&
          c.dist(center) <= 1.0e-9 &&
          (r - radius).abs() <= 1.0e-9
        }) else {
        return None
      }
      let chain = []
      for piece in path {
        guard onto_plane(piece, self.plane) is Some(seg) else {
          raise Failure::NotCovered("a solid sweep up or down a path")
        }
        chain.push(seg)
      }
      check_path(chain, radius)
      let start = chain[0].start()
      let chain = chain.map(s => (moved_seg(s, center - start), 0))
      let (band, _) = curve_band(chain, [""], radius) catch {
        NotCovered(_) =>
          raise Failure::NotCovered("a solid sweep along this path")
        e => raise e
      }
      let ends = [chain[chain.length() - 1].0.end(), chain[0].0.start()]
      let mut at = 0
      let segs = band.segs.mapi((i, s) => {
        // The square ends are after the right side and at the end.
        if i == chain.length() || i == band.segs.length() - 1 {
          let c = ends[at]
          at += 1
          let d = s.start() - c
          @values.Seg2::Arc(
            center=c,
            radius~,
            start=@det.atan2(d.y, d.x),
            sweep=HALF_TURN,
          )
        } else {
          s
        }
      })
      prism({ outer: { segs, }, holes: [], }, 0.0, self.height)
    }
  }
}

///|
/// The piece of a path on another plane, `None` where it isn't level with it.
fn onto_plane(piece : @dress.PathPiece, plane : @values.Plane) -> @values.Seg2? {
  let level = piece.plane.normal().dot(plane.normal())
  let there = (p : @values.Vec2) => plane.to_local(piece.plane.to_world(p))
  match piece.seg {
    Line(a~, b~) => {
      let along = piece.plane.dir_to_world(b - a)
      if along.dot(plane.normal()).abs() > 1.0e-9 * along.len() {
        return None
      }
      Some(Line(a=there(a), b=there(b)))
    }
    Arc(center~, radius~, start~, sweep~) => {
      if level.abs() < 1.0 - 1.0e-12 {
        return None
      }
      let c = there(center)
      let from = there(
          center + @values.vec2(@det.cos(start), @det.sin(start)).scale(radius),
        ) -
        c
      Some(
        Arc(
          center=c,
          radius~,
          start=@det.atan2(from.y, from.x),
          sweep=if level > 0.0 { sweep } else { -sweep },
        ),
      )
    }
    _ => None
  }
}

///|
/// A path the tool can be carried along: its pieces tangent, its arcs wider than the tool, and
/// no part of it back within the tool of another.
fn check_path(
  chain : Array[@values.Seg2],
  radius : Double,
) -> Unit raise Failure {
  let points = []
  let mut far = 0.0
  for i, s in chain {
    if s is Arc(radius=r, ..) && r <= radius * (1.0 + 1.0e-9) {
      raise NotCovered(
        "a solid sweep along a path that bends tighter than its tool",
      )
    }
    if !(s is (Line(_) | Arc(_))) {
      raise NotCovered("a solid sweep along a free-form path")
    }
    if i > 0 {
      let before = chain[i - 1]
      let a = before.end() - before.point_at(1.0 - 1.0e-6)
      let b = s.point_at(1.0e-6) - s.start()
      if before.end().dist(s.start()) > 1.0e-5 ||
        a.cross(b).abs() > 1.0e-4 * a.len() * b.len() ||
        a.dot(b) < 0.0 {
        raise Kernel(
          "swept volume along a curve: the path's pieces do not meet end to end and tangent (a corner, between curves or inside one), so its canal would fold there",
        )
      }
    }
    let length = match s {
      Line(a~, b~) => a.dist(b)
      Arc(radius=r, sweep~, ..) => r * sweep.abs()
      _ => 0.0
    }
    let steps = clamped((length / radius * 8.0).ceil(), 1, 2000)
    for k in 0..<steps {
      let t = k.to_double() / steps.to_double()
      points.push((s.point_at(t), far + length * t))
    }
    far += length
  }
  points.push((chain[chain.length() - 1].end(), far))
  if points.length() > 6000 {
    raise NotCovered("a solid sweep along a path this long")
  }
  for i, p in points {
    for q in points[i + 1:] {
      if q.1 - p.1 > HALF_TURN * radius && q.0.dist(p.0) < 2.3 * radius {
        raise NotCovered(
          "a solid sweep along a path that comes back near itself",
        )
      }
    }
  }
}

///|
fn joined_solid(parts : Array[@brep.Brep]) -> @brep.Brep raise Failure {
  let mut whole = parts[0]
  for part in parts[1:] {
    guard boolean_brep(whole, part, Join) is Some((made, _)) else {
      raise NotCovered("the volume this body sweeps so")
    }
    whole = made
  }
  if @boolean.material_regions(whole).length() != 1 {
    raise NotCovered("the volume this body sweeps so")
  }
  whole
}

///|
/// Parts that meet in whole flat faces on the planes `meets` as one solid, without those.
fn sewn(
  parts : Array[@brep.Brep],
  meets : Array[(@values.Vec3, @values.Vec3)],
) -> @brep.Brep raise Failure {
  let sheets = parts.map(part => {
    let made = @surfaces.open_sheet(part, k => {
      if flat_side(part.faces[k].surface) is Some((at, n)) &&
        meets.any(m => {
          m.1.cross(n).len() <= 1.0e-9 && (at - m.0).dot(m.1).abs() <= 1.0e-7
        }) {
        None
      } else {
        Some({ origins: [Face(operand=0, face=k)], change: Kept, })
      }
    }) catch {
      e => raise sheet_failure(e, "joining what a body sweeps")
    }
    made.body
  })
  let made = @surfaces.stitch(sheets, 1.0e-5) catch {
    e => raise sheet_failure(e, "joining what a body sweeps")
  }
  if @surfaces.boundary_edges(made.body) > 0 ||
    @boolean.material_regions(made.body).length() != 1 {
    raise NotCovered("the volume this body sweeps so")
  }
  made.body
}

///|
/// The solid of `region` turned about the plane's y axis.
fn turned_region(
  plane : @values.Plane,
  region : @values.Region2,
  angle : Double,
) -> @brep.Brep raise Failure {
  let made = @primitives.revolve_region(
    plane,
    region,
    @values.vec2_zero,
    @values.vec2(0.0, 1.0),
    angle,
    join_arcs=true,
  ) catch {
    e => raise primitive_failure(e)
  }
  made.brep
}

///|
/// What a ball passes through.
fn swept_ball(
  center : @values.Vec3,
  radius : Double,
  motion : SolidMotion,
) -> @brep.Brep raise Failure {
  let quarter = HALF_TURN / 2.0
  let half = (p : @values.Vec3, ahead : @values.Vec3) => {
    let plane = plastic_plane(
      "solid sweep",
      p,
      @geom.Vec3Geom::any_perp(ahead),
      ahead,
    )
    let o = @values.vec2_zero
    turned_region(
      plane,
      {
        outer: {
          segs: [
            Line(a=o, b=@values.vec2(radius, 0.0)),
            Arc(center=o, radius~, start=0.0, sweep=quarter),
            Line(a=@values.vec2(0.0, radius), b=o),
          ],
        },
        holes: [],
      },
      @values.TAU,
    )
  }
  let along = (path : Array[@dress.PathPiece]) => {
    let plane = path[0].plane
    let chain = []
    for piece in path {
      guard onto_plane(piece, plane) is Some(seg) else {
        raise Failure::NotCovered(
          "a ball carried along a path that leaves its plane",
        )
      }
      chain.push(seg)
    }
    check_path(chain, radius)
    let start = plane.to_world(chain[0].start())
    let here = { ..plane, origin: plane.origin + (center - start), }
    let path = chain.map(seg => ({ plane: here, seg, } : @dress.PathPiece))
    let pipe = @loft.pipe(path, 2.0 * radius) catch {
      e => raise loft_failure(e, "a solid sweep:")
    }
    let first = chain[0]
    let last = chain[chain.length() - 1]
    let out = here.dir_to_world(first.start() - first.point_at(1.0e-3))
    let on = here.dir_to_world(last.end() - last.point_at(1.0 - 1.0e-3))
    // The exact ways the path leaves its ends.
    let way = (s : @values.Seg2, t : Double, near : @values.Vec3) => {
      let d = match s {
        Line(a~, b~) => b - a
        Arc(start~, sweep~, ..) => {
          let a = start + sweep * t
          @values.vec2(-@det.sin(a), @det.cos(a))
        }
        _ => @values.vec2(1.0, 0.0)
      }
      let d = here.dir_to_world(d)
      let d = d.normalized().unwrap_or(near)
      if d.dot(near) < 0.0 {
        -d
      } else {
        d
      }
    }
    let from = (here.to_world(first.start()), way(first, 0.0, out))
    let to = (here.to_world(last.end()), way(last, 1.0, on))
    sewn([pipe.brep, half(from.0, from.1), half(to.0, to.1)], [from, to])
  }
  match motion {
    Slide(by) => {
      let l = by.len()
      let plane = plastic_plane(
        "solid sweep",
        center,
        @geom.Vec3Geom::any_perp(by),
        by.scale(1.0 / l),
      )
      turned_region(
        plane,
        {
          outer: {
            segs: [
              Line(
                a=@values.vec2(0.0, l + radius),
                b=@values.vec2(0.0, -radius),
              ),
              Arc(
                center=@values.vec2_zero,
                radius~,
                start=-quarter,
                sweep=quarter,
              ),
              Line(a=@values.vec2(radius, 0.0), b=@values.vec2(radius, l)),
              Arc(
                center=@values.vec2(0.0, l),
                radius~,
                start=0.0,
                sweep=quarter,
              ),
            ],
          },
          holes: [],
        },
        @values.TAU,
      )
    }
    Turn(at, axis, angle) => {
      let level = at + axis.scale((center - at).dot(axis))
      let out = center - level
      if out.len() <= radius * (1.0 + 1.0e-9) {
        raise NotCovered("a ball turned about an axis through it")
      }
      let plane = plastic_plane("solid sweep", level, out, axis.cross(out))
      along([
        {
          plane,
          seg: Arc(
            center=@values.vec2_zero,
            radius=out.len(),
            start=0.0,
            sweep=angle,
          ),
        },
      ])
    }
    Follow(path) => along(path)
  }
}

///|
/// A cone, cut off or not, or a ring: `half` runs from its axis round one side of its section
/// and back to the axis, or is a ring's whole circle.
priv struct TurnedSolid {
  at : @values.Vec3
  axis : @values.Vec3
  half : TurnedHalf
}

///|
priv enum TurnedHalf {
  /// Its outline from bottom to top, as (out, up).
  Filled(Array[@values.Vec2])
  Hollow(Double, Double)
}

///|
fn turned_solid(kinds : Array[Analytic?]) -> TurnedSolid? {
  guard kinds.iter().find_first(k => k is Some(Pointed(_) | Ring(_)))
    is Some(Some(first)) else {
    return None
  }
  match first {
    Ring(center, axis, major, minor) => {
      let same = kinds.all(k => {
        k is Some(Ring(c, a, r, s)) &&
        (c - center).len() <= 1.0e-9 &&
        a.cross(axis).len() <= 1.0e-9 &&
        (r - major).abs() <= 1.0e-9 &&
        (s - minor).abs() <= 1.0e-9
      })
      if same && major > minor {
        Some({ at: center, axis, half: Hollow(major, minor), })
      } else {
        None
      }
    }
    Pointed(apex, axis, half) => {
      let ends = []
      for k in kinds {
        match k {
          Some(Pointed(p, a, h)) =>
            if (p - apex).len() > 1.0e-9 ||
              (a - axis).len() > 1.0e-9 ||
              (h - half).abs() > 1.0e-12 {
              return None
            }
          Some(Flat(p, n)) => {
            if n.cross(axis).len() > 1.0e-9 {
              return None
            }
            ends.push((p - apex).dot(axis))
          }
          _ => return None
        }
      }
      ends.sort()
      let wide = @det.tan(half)
      let points = match ends {
        [z] if z > 0.0 =>
          [
            @values.vec2(0.0, 0.0),
            @values.vec2(z * wide, z),
            @values.vec2(0.0, z),
          ]
        [y, z] if y > 0.0 && z > y =>
          [
            @values.vec2(0.0, y),
            @values.vec2(y * wide, y),
            @values.vec2(z * wide, z),
            @values.vec2(0.0, z),
          ]
        _ => return None
      }
      Some({ at: apex, axis, half: Filled(points), })
    }
    _ => None
  }
}

///|
fn TurnedSolid::slid(
  self : TurnedSolid,
  by : @values.Vec3,
) -> @brep.Brep raise Failure {
  let l = by.len()
  let rise = by.dot(self.axis)
  let across = by - self.axis.scale(rise)
  if across.len() <= 1.0e-9 * l {
    let region : @values.Region2 = {
      outer: match self.half {
        Filled(points) => @values.Loop2::polygon(points)
        Hollow(major, minor) =>
          @values.Loop2::circle(@values.vec2(major, 0.0), minor)
      },
      holes: [],
    }
    guard passed_over(region, Slide(@values.vec2(0.0, rise))) is Some(region) else {
      raise NotCovered("the volume this body sweeps so")
    }
    let plane = plastic_plane(
      "solid sweep",
      self.at,
      @geom.Vec3Geom::any_perp(self.axis),
      self.axis,
    )
    return turned_region(plane, region, @values.TAU)
  }
  if rise.abs() > 1.0e-9 * l {
    raise NotCovered("a solid slid aslant to its axis")
  }
  let quarter = HALF_TURN / 2.0
  let side : Array[@values.Seg2] = match self.half {
    Filled(points) =>
      Array::makei(points.length() - 1, i => {
        @values.Seg2::Line(a=points[i], b=points[i + 1])
      }).filter(s => s.start().dist(s.end()) > 1.0e-9)
    Hollow(major, minor) => {
      if l < 2.0 * major {
        raise NotCovered("a ring slid less than its hole is wide")
      }
      [
        Line(a=@values.vec2(0.0, -minor), b=@values.vec2(major, -minor)),
        Arc(
          center=@values.vec2(major, 0.0),
          radius=minor,
          start=-quarter,
          sweep=HALF_TURN,
        ),
        Line(a=@values.vec2(major, minor), b=@values.vec2(0.0, minor)),
      ]
    }
  }
  let ahead = across.scale(1.0 / across.len())
  let wide = ahead.cross(self.axis)
  let half : @values.Region2 = {
    outer: {
      segs: [..side, Line(a=side[side.length() - 1].end(), b=side[0].start())],
    },
    holes: [],
  }
  let other = side
    .map(s => {
      let flip = (p : @values.Vec2) => @values.vec2(-p.x, p.y)
      match s {
        Line(a~, b~) => @values.Seg2::Line(a=flip(b), b=flip(a))
        Arc(center~, radius~, ..) =>
          Arc(center=flip(center), radius~, start=quarter, sweep=HALF_TURN)
        s => s
      }
    })
    .rev()
  let section : @values.Region2 = {
    outer: { segs: [..side, ..other], },
    holes: [],
  }
  let front = turned_region(
    plastic_plane("solid sweep", self.at + by, -wide, self.axis),
    half,
    HALF_TURN,
  )
  let rear = turned_region(
    plastic_plane("solid sweep", self.at, wide, self.axis),
    half,
    HALF_TURN,
  )
  let plane = plastic_plane("solid sweep", self.at, -wide, self.axis)
  let middle = @extrude.extrude_region(plane, section, 0.0, l) catch {
    e => raise extrude_failure(e)
  }
  if self.half is Filled(_) {
    joined_solid([middle.brep, front, rear])
  } else {
    // The ring touches the bar between along whole circles.
    sewn([middle.brep, front, rear], [(self.at, ahead), (self.at + by, ahead)])
  }
}

///|
/// A flat face of lines and arcs as a region of the plane, which is its own or beside it. Its other
/// edges are read too where `curved` allows them.
fn flat_region(
  brep : @brep.Brep,
  face : Int32,
  plane : @values.Plane,
  curved~ : Bool = false,
) -> @values.Region2 raise Failure {
  let loops = []
  for l in brep.faces[face].loops {
    guard l is Edges(edges=uses) &&
      FlatHole::of(brep, uses.map(u => u.edge)) is Some(ring) else {
      raise NotCovered("a flat face with an edge like this")
    }
    loops.push(ring.region_loop(brep, plane, curved~))
  }
  loops.sort_by((a, b) => b.signed_area().abs().compare(a.signed_area().abs()))
  guard loops is [outer, .. holes] else {
    raise NotCovered("a flat face with an edge like this")
  }
  { outer, holes: holes.to_owned(), }
}

///|
/// The way out of the solid at a flat face with the normal `n`, either way.
fn way_out(
  brep : @brep.Brep,
  face : Int32,
  n : @values.Vec3,
) -> @values.Vec3 raise Failure {
  let failed = (why : String) => {
    Failure::NotCovered("a solid sweep of this body (\{why})")
  }
  let p = @faces.point_inside(brep, face) catch {
    e => raise failed(e.to_string())
  }
  let near = n.scale(1.0e-4)
  let held = @boolean.contains(brep, [p + near, p - near]) catch {
    e => raise failed(e.message())
  }
  match held {
    [false, true] => n
    [true, false] => -n
    _ => raise failed("a wall too thin")
  }
}

///|
/// The solid with its points moved by `lean` for each unit they stand along `up` over `at`.
fn leaned(
  brep : @brep.Brep,
  at : @values.Vec3,
  up : @values.Vec3,
  lean : @values.Vec3,
) -> @brep.Brep raise Failure {
  let column = (e : @values.Vec3) => {
    let v = e + lean.scale(e.dot(up))
    [v.x, v.y, v.z, 0.0]
  }
  let shift = lean.scale(-at.dot(up))
  let by : Placement = {
    columns: [
      column(@values.vec3(1.0, 0.0, 0.0)),
      column(@values.vec3(0.0, 1.0, 0.0)),
      column(@values.vec3(0.0, 0.0, 1.0)),
      [shift.x, shift.y, shift.z, 1.0],
    ],
  }
  moved_brep(brep, by)
}

///|
/// What a solid of flat faces passes through as it slides: itself and the prism over each face
/// that leads.
fn slid_flat_solid(
  brep : @brep.Brep,
  by : @values.Vec3,
) -> @brep.Brep raise Failure {
  let parts = [brep]
  for i, face in brep.faces {
    guard flat_side(face.surface) is Some((origin, n)) else {
      raise NotCovered("the volume this body sweeps so")
    }
    let out = way_out(brep, i, n)
    let lead = by.dot(out)
    if lead <= 1.0e-9 * by.len() {
      continue
    }
    guard plane_from_normal(origin, out) is Some(plane) else { continue }
    let region = flat_region(brep, i, plane)
    let made = @extrude.extrude_region(plane, region, 0.0, lead) catch {
      e => raise extrude_failure(e)
    }
    // Leaned from along the face's normal to along the way.
    let lean = by - out.scale(lead)
    parts.push(leaned(made.brep, origin, out, lean.scale(1.0 / lead)))
  }
  joined_solid(parts)
}
