// What a body has at and past the ends of a round face, read off it with probes; moving that face;
// and cutting a spline into it. Ported from `crates/feature-shaft-spline/src/ops/round_face.rs`
// and `cut_shaft`, `cut_bore` of `crates/doc/src/eval_shaft_spline.rs`.

///|
/// A body looked at from a seat.
priv struct SeatView {
  shape : Shape
  brep : @brep.Brep
  seat : @shaftspline.Seat
  /// The way into the seat's frame.
  back : Placement
  extent : @shaftspline.Extent?
}

///|
fn SeatView::of(
  shape : Shape,
  seat : @shaftspline.Seat,
) -> SeatView raise Failure {
  guard shape.brep is Some(brep) else {
    raise NotCovered("a body that isn't exact")
  }
  let { origin, x, y, } = seat.plane
  let z = x.cross(y)
  let frame : Placement = {
    columns: [
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [z.x, z.y, z.z, 0.0],
      [origin.x, origin.y, origin.z, 1.0],
    ],
  }
  guard frame.inverse() is Some(back) else {
    raise Invalid("no plane square to the axis")
  }
  let box = exact_box(moved_brep(brep, back))
  { shape, brep, seat, back, extent: seat.extent(box.lo, box.hi), }
}

///|
/// What the body has in a round tool.
fn SeatView::met(
  self : SeatView,
  work : SplineWork,
  probe : @shaftspline.Probe,
) -> @shaftspline.Met raise Failure {
  let holes = match probe.inner {
    Some(r) => [circle_loop(r)]
    None => []
  }
  let inner = match probe.inner {
    Some(r) => bits(r)
    None => ""
  }
  let key = "probe|\{self.shape.revision}|\{plane_key(self.seat.plane)}|\{inner}|\{bits(probe.outer)}|\{bits(probe.from)}|\{bits(probe.to)}"
  let part = work.run.one(key, () => {
    let tool = @extrude.extrude_region(
      self.seat.plane,
      { outer: circle_loop(probe.outer), holes, },
      probe.from,
      probe.to,
    ) catch {
      e => raise extrude_failure(e)
    }
    match boolean_brep(self.brep, tool.brep, Intersect) {
      Some((brep, _)) =>
        Shape::new(Some(brep), made_names(brep.faces.map(_ => []), 0UL))
      None => nothing
    }
  })
  guard part.brep is Some(part) else { return Nothing }
  let box = exact_box(moved_brep(part, self.back))
  match self.seat.extent(box.lo, box.hi) {
    Some(extent) => Part(extent)
    None => Unread
  }
}

///|
/// A reading that asks probes. One this port can't make stops the step, where the original reads
/// it as unread.
fn[T] SeatView::reading(
  self : SeatView,
  work : SplineWork,
  read : ((@shaftspline.Probe) -> @shaftspline.Met) -> T,
) -> T raise Failure {
  let mut failed : Failure? = None
  let read = read(probe => {
    if failed is Some(_) {
      return Unread
    }
    self.met(work, probe) catch {
      e => {
        failed = Some(e)
        Unread
      }
    }
  })
  match failed {
    Some(NotCovered(_) as e) => raise e
    _ => read
  }
}

///|
/// What is past the end of the seat (`past_end`).
fn SplineWork::past_end(
  self : SplineWork,
  shape : Shape,
  seat : @shaftspline.Seat,
  radius : Double,
  reach : Double,
  bore~ : Bool,
) -> @shaftspline.End raise Failure {
  let view = SeatView::of(shape, seat)
  view.reading(self, probe => {
    seat.past_end(radius, reach, view.extent, probe, bore~)
  })
}

///|
fn SplineWork::stands_over(
  self : SplineWork,
  shape : Shape,
  seat : @shaftspline.Seat,
  radius : Double,
  above : Double,
  from : Double,
  to : Double,
) -> Double? raise Failure {
  let view = SeatView::of(shape, seat)
  guard view.extent is Some(extent) else { return None }
  view.reading(self, probe => {
    seat.stands_over(radius, extent, above, from, to, probe)
  })
}

///|
fn SplineWork::beside_clear(
  self : SplineWork,
  shape : Shape,
  seat : @shaftspline.Seat,
  radius : Double,
  within : Double,
) -> Bool raise Failure {
  let view = SeatView::of(shape, seat)
  view.reading(self, probe => seat.beside_clear(radius, within, probe))
}

///|
/// Points looked at along an edge that is no circle or line.
const BAND_POINTS : Int32 = 24

///|
/// Whether the round face goes all round with nothing opening in it: only circles about its axis
/// and lines along it bound it (`whole_band`).
fn whole_band(
  brep : @brep.Brep,
  seat : @shaftspline.Seat,
  radius : Double,
) -> Bool {
  let o = seat.plane.origin
  guard seat.plane.x.cross(seat.plane.y).normalized() is Some(k) else {
    return false
  }
  let near = 1.0e-6 * (1.0 + radius)
  let across = (p : @values.Vec3) => {
    let d = p - o
    (d - k.scale(d.dot(k))).len()
  }
  let about = (frame : @brep.Frame, r : Double, lean : Double) => {
    frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
    (r - radius).abs() <= near &&
    axis.cross(k).len() <= lean &&
    across(frame.origin) <= near
  }
  let mut found = false
  for face in brep.faces {
    guard face.surface is Cylinder(frame~, radius=r) && about(frame, r, 1.0e-9) else {
      continue
    }
    found = true
    for l in face.loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        let edge = brep.edges[u.edge]
        if edge.curve is Circle(frame~, radius=r) {
          if !about(frame, r, 1.0e-6) {
            return false
          }
          continue
        }
        let (t0, t1) = edge.interval
        let count = BAND_POINTS + 1
        let points = Array::makei(count + 1, i => {
          curve_point(
            edge,
            t0 + (t1 - t0) * (i.to_double() / count.to_double()),
          )
        })
        let (a, b) = (points[0], points[count])
        let chord = b - a
        let long = chord.len()
        let seam = long > near && chord.cross(k).len() <= 1.0e-6 * long
        if edge.curve is Line(..) {
          if !seam {
            return false
          }
          continue
        }
        let straight = seam &&
          points.all(p => {
            let along = chord.over(long)
            let d = p - a
            (d - along.scale(d.dot(along))).len() <= near
          })
        let level = (a - o).dot(k)
        let rim = points.all(p => {
          (across(p) - radius).abs() <= near &&
          ((p - o).dot(k) - level).abs() <= near
        })
        if !straight && !rim {
          return false
        }
      }
    }
  }
  found
}

///|
/// The face of the body that was face `face` before the step.
fn Shape::still_face(self : Shape, f : UInt64, face : Int32) -> Int32? {
  let now = self.start(f)
  now.paths.search_by(from => from.contains((0, face)))
}

///|
/// The body with its round face moved out by `by` (`move_round_face`). The face moved is the one at
/// the point of the seat: where something opens there (a set screw's hole), there is none to move.
fn SplineWork::face_moved(
  self : SplineWork,
  name : String,
  shape : Shape,
  seat : SplineSeat,
  by : Double,
) -> Shape raise Failure {
  let { run, f, .. } = self
  guard shape.brep is Some(brep) &&
    shape.still_face(f.id, seat.face) is Some(face) else {
    raise NotCovered("finding the round face again")
  }
  let far = face_distances(brep, seat.at.at)
  let near = far.fold(init=@double.infinity, fmin)
  guard near <= kernel_reach(shape.span()) else {
    raise Kernel("no face at \{seat.at.at}")
  }
  guard far.get(face) is Some(d) && d <= near + 1.0e-9 else {
    raise NotCovered("moving a round face picked beside an opening in it")
  }
  let key = "spline_move|\{f.id}|\{shape.revision}|\{face}|\{bits(by)}\{run.naming_key(name)}"
  run.one(key, () => {
    let apart = divided_faces(shape.faces)
    let made = @faces.offset_faces(brep, [face], by, apart~) catch {
      e => raise faces_failure(e, "moving the round face:")
    }
    let before = shape.start(f.id)
    let paths = made.faces.map(from => {
      let all = []
      for i in from {
        for path in before.paths.get(i).unwrap_or([]) {
          if !all.contains(path) {
            all.push(path)
          }
        }
      }
      all
    })
    let trace : Trace = { step: f.id, sources: before.sources, paths, }
    Shape::new(
      Some(made.body),
      run.names_in(name, run.names_of(trace, made.body, f)),
      trace~,
    )
  })
}

///|
/// The names of a body's faces from what they came from.
fn Run::names_of(
  self : Run,
  trace : Trace,
  brep : @brep.Brep,
  f : Feature,
) -> Array[FaceName] {
  derived_names(
    trace.paths,
    trace.sources,
    adjacent_faces(brep),
    () => face_middles(brep),
    self.document.format >= 29,
    f.id,
  )
}

///|
/// The faces that a tool's face called `role` left are the body's own face `face` as well, and
/// have its name (`also_from`).
fn SplineWork::also_from(
  self : SplineWork,
  name : String,
  shape : Shape,
  role : String,
  face : Int32,
) -> Shape raise Failure {
  let { run, f, .. } = self
  guard shape.brep is Some(brep) && shape.trace is Some(was) else {
    return shape
  }
  let role = "F\{f.id}:\{role}"
  let mut changed = false
  let paths = was.paths.map(from => {
    let of_role = from.any(p => {
      p.0 > 0 &&
      was.sources.get(p.0) is Some(names) &&
      names.get(p.1) is Some(n) &&
      n.name == role
    })
    if of_role && !from.contains((0, face)) {
      changed = true
      [(0, face), ..from]
    } else {
      from
    }
  })
  if !changed {
    return shape
  }
  run.one(
    "also|\{f.id}|\{shape.revision}|\{role}|\{face}\{run.naming_key(name)}",
    () => {
      let trace : Trace = { ..was, paths, }
      Shape::new(
        Some(brep),
        run.names_in(name, run.names_of(trace, brep, f)),
        trace~,
      )
    },
  )
}

///|
/// A shaft's face built up on its own stretch of the body, where something larger stands beside it
/// (`grow_stretch`).
fn SplineWork::grown(
  self : SplineWork,
  name : String,
  shape : Shape,
  seat : SplineSeat,
  by : Double,
  before : Double,
  after : Double,
) -> Shape raise Failure {
  let { run, f, .. } = self
  let view = SeatView::of(shape, seat.at)
  guard view.extent is Some(extent) &&
    seat.at.grow_block(seat.radius, extent, by, before, after)
    is Some((radius, from, to)) else {
    raise Invalid("the shaft's size could not be read")
  }
  let block = self.ring(seat.at.plane, (radius, "outside"), None, (from, to))
  let part = run.after_boolean(f, name, shape, block, Intersect)
  if part.brep is None {
    raise Invalid("nothing of the shaft lies along its round face")
  }
  let moved = self.face_moved(name, part, seat, by)
  let rest = run.after_boolean(f, name, shape, block, Cut)
  if rest.brep is None {
    return moved
  }
  guard moved.brep is Some(brep) else { return rest }
  let own : Operand = {
    brep,
    names: moved.faces,
    key: "part|\{moved.revision}",
    trace: moved.trace,
  }
  self.after(
    name,
    rest,
    own,
    Join,
    "joining the shaft's round stretch on again left nothing",
  )
}

///|
/// The spline's own chamfer at an end of a face of this radius, where one can be cut
/// (`own_chamfer`).
fn own_chamfer(
  e : @shaftspline.End,
  radius : Double,
  size : @shaftspline.Chamfer,
  outside~ : Bool,
) -> @shaftspline.EndChamfer? {
  if !e.open {
    return None
  }
  let plain : @shaftspline.EndChamfer = {
    radius,
    radial: size.radial,
    axial: size.axial,
    past: 0.0,
    flush: None,
  }
  if e.free || e.end > 0.0 {
    Some({ ..plain, past: e.end, })
  } else if !e.step {
    None
  } else if !outside {
    Some({ ..plain, flush: Some(@double.infinity), })
  } else if e.neck < radius - 1.0e-6 * (1.0 + radius) {
    Some({ ..plain, flush: Some(e.neck), })
  } else {
    None
  }
}

///|
fn SplineWork::check_room(
  self : SplineWork,
  seat : SplineSeat,
  what : String,
) -> Unit raise Failure {
  if self.asked.length > seat.at.room + @shaftspline.same_size(seat.radius) {
    raise Invalid(
      "`length` is longer than the \{what}'s round face (\{show_mm(seat.at.room)} mm): make it at most that",
    )
  }
}

///|
/// Cuts the shaft's teeth into its round face, which goes to the major diameter first.
fn SplineWork::cut_shaft(
  self : SplineWork,
  seat : SplineSeat,
) -> Unit raise Failure {
  let { run, asked: n, plan, .. } = self
  let name = run.bodies[seat.body].name
  let mut shape = run.bodies[seat.body].shape
  let (root, top) = plan.pair.shaft.radii
  let length = n.length
  self.check_room(seat, "shaft")
  let old = seat.radius
  let tol = @shaftspline.same_size(old)
  let depth = fmax(top - root, 0.0)
  let margin = @shaftspline.tool_margin(depth)
  let resized = (top - old).abs() > tol
  let to_end = length >= seat.at.room - tol
  let at = seat.at
  let beyond = at.far_end()
  let near = self.past_end(shape, at, old, root, bore=false)
  let far = if resized || to_end {
    self.past_end(shape, beyond, old, root, bore=false)
  } else {
    @shaftspline.End::shut(old)
  }
  let seam = plan.shaft_seam
  if resized && top > old {
    let reach = top - old + margin
    let mut passes = false
    for end in [(near, at), (far, beyond)] {
      if !end.0.open &&
        self.stands_over(shape, end.1, old, old, -reach, 0.0) is Some(r) &&
        r > old + tol &&
        r < top + tol {
        passes = true
        break
      }
    }
    shape = try {
      if passes {
        self.grown(
          name,
          shape,
          seat,
          top - old,
          near.run_past(margin),
          far.run_past(margin),
        )
      } else {
        self.face_moved(name, shape, seat, top - old)
      }
    } catch {
      NotCovered(_) as e => raise e
      e => {
        let size = if n.kind is Involute { "module" } else { "major_diameter" }
        raise Invalid(
          "`\{size}` makes the spline \{show_mm(2.0 * top)} mm across, larger than the shaft's \{show_mm(2.0 * old)} mm, and the shaft's round face could not be moved out to it (\{e.message()}): give the shaft that diameter where it is made, or tick Fixed diameter (leave `\{size}` out, so the spline takes the shaft's own diameter)",
        )
      }
    }
    for end in [(near, at), (far, beyond)] {
      let (e, at) = end
      // A chamfer went with the face along its cone: the end is made square again first.
      if !(e.end > 0.0 && e.cone && old > e.rim) {
        continue
      }
      let inner = e.rim - margin
      let ring = self.ring(
        at.plane,
        (top, "side"),
        if inner > 0.0 {
          Some((inner, "inner"))
        } else {
          None
        },
        at.span(-e.end, e.carried(old, top)),
      )
      shape = self.after(
        name,
        shape,
        ring,
        Join,
        "building the shaft's end up removed everything",
      )
    }
  } else if resized {
    let ring = self.ring(
      at.plane,
      (old + depth + margin, "outside"),
      Some((top, "side")),
      at.span(-near.run_past(margin), at.room + far.run_past(margin)),
    )
    shape = self.after(
      name,
      shape,
      ring,
      Cut,
      "turning the shaft down removed everything",
    )
  }
  if resized {
    shape = self.also_from(name, shape, "side", seat.face)
  }
  let at = if resized { at.moved_out(top - old) } else { at }
  let radius = if resized { top } else { old }
  let beyond = at.far_end()
  if resized {
    shape = self.blank_chamfers(
      name,
      shape,
      [(near, at), (far, beyond)],
      old,
      top,
      margin,
      seam,
      outside=true,
    )
  }
  if plan.end_chamfer is Some(size) {
    let keys = ChamferKeys::of(n, end=true)
    let mut cut = false
    for
      end in [(near, at, "chamfer", true), (far, beyond, "chamfer:far", to_end)] {
      let (e, at, role, there) = end
      guard there && own_chamfer(e, top, size, outside=true) is Some(chamfer) else {
        continue
      }
      guard chamfer.section(margin, outside=true) is Some(section) else {
        raise keys.reaches_axis(size, top - margin)
      }
      shape = self.after(
        name,
        shape,
        self.chamfer_tool(at, section, seam, role),
        Cut,
        "the chamfer on the end of the teeth removed everything",
      )
      cut = true
    }
    if !cut {
      run.notes.push(
        "the end chamfer was not cut: the teeth run out at no open end of the shaft (a shoulder stands at the end they start from)",
      )
    }
  }
  let before = if near.open { -(near.run_out() + margin) } else { 0.0 }
  let through = to_end && far.out
  let stop = if through { at.room + far.run_out() + margin } else { length }
  let above = fmax(top, radius)
  if n.cutter_diameter is Some(diameter) {
    ignore(@shaftspline.cutter_radius(diameter, root, above + margin, margin)) catch {
      e => raise spline_failure(e)
    }
  }
  if n.cutter_diameter is Some(diameter) && !through {
    guard self.stands_over(
        shape,
        at,
        radius,
        above,
        length,
        length + diameter / 2.0,
      )
      is Some(over) else {
      raise Invalid(
        "`cutter_diameter`: what stands past the end of the teeth, where the cutter runs out, could not be read from the shaft: end the teeth further from the step, or leave `cutter_diameter` out (the spaces then end square)",
      )
    }
    let out_to = over + margin
    let least = out_to - root + margin
    if over > above && !(diameter / 2.0 > least) {
      raise Invalid(
        "`cutter_diameter` must be more than \{show_mm(2.0 * least)} mm to run out through the step past the end of the teeth, which stands \{show_mm(over - top)} mm above them: use a larger cutter, end the teeth further from the step, or leave `cutter_diameter` out (the spaces then end square)",
      )
    }
    let tools = self.space_tools(
      at,
      diameter,
      margin,
      out_to,
      at.span(before, length),
    )
    for tool in tools {
      shape = self.after(
        name,
        shape,
        tool,
        Cut,
        "the rounded ends of the tooth spaces removed everything",
      )
    }
    run.change(seat.body, shape)
    return
  }
  let (outline, names) = self.outline(hub=false)
  let ring = self.prism(
    at.plane,
    {
      outer: circle_loop(above + depth + margin),
      holes: [{ segs: outline.segs, }],
    },
    [["outside"], names],
    at.span(before, stop),
    ("start", "end"),
    "spaces",
    joints=outline.joints,
  )
  shape = self.after(name, shape, ring, Cut, "the spline removed everything")
  run.change(seat.body, shape)
}

///|
/// The chamfers a part had on its ends, cut again at their size once the face is at `radius`.
fn SplineWork::blank_chamfers(
  self : SplineWork,
  name : String,
  shape : Shape,
  ends : Array[(@shaftspline.End, @shaftspline.Seat)],
  old : Double,
  radius : Double,
  margin : Double,
  seam : Double,
  outside~ : Bool,
) -> Shape raise Failure {
  let mut shape = shape
  for k, end in ends {
    let (e, at) = end
    if !(e.end > 0.0 && e.cone) {
      continue
    }
    let chamfer : @shaftspline.EndChamfer = {
      radius,
      radial: if outside {
        old - e.rim
      } else {
        e.rim - old
      },
      axial: e.end,
      past: e.end,
      flush: None,
    }
    guard chamfer.section(margin, outside~) is Some(section) else { continue }
    let role = if k == 0 { "blank:chamfer" } else { "blank:chamfer:far" }
    shape = self.after(
      name,
      shape,
      self.chamfer_tool(at, section, seam, role),
      Cut,
      if outside {
        "the chamfer the shaft had on its end removed everything"
      } else {
        "the chamfer the bore had at its entry removed everything"
      },
    )
  }
  shape
}

///|
/// The tools of the spaces that end in the cutter's curve (`end_tools`).
fn SplineWork::space_tools(
  self : SplineWork,
  at : @shaftspline.Seat,
  diameter : Double,
  margin : Double,
  out_to : Double,
  straight : (Double, Double),
) -> Array[Operand] raise Failure {
  let { run, plan, f, asked: n, .. } = self
  let outline = plan.pair.shaft
  let (root, top) = outline.radii
  let radius = @shaftspline.cutter_radius(diameter, root, out_to, margin) catch {
    e => raise spline_failure(e)
  }
  let spaces = plan.spaced_teeth.map(spaced => {
    let space = outline.space_after(spaced.angle, out_to) catch {
      e =>
        raise Failure::Invalid("the rounded end of a tooth space: \{e.words()}")
    }
    let section = space.cutter(root, radius, out_to) catch {
      e => raise spline_failure(e)
    }
    (spaced.tooth, space, section)
  })
  let square = spaces.filter(s => s.2 is None).length()
  let count = spaces.length()
  if square > 0 {
    let ends = if square == 1 { "ends" } else { "end" }
    run.notes.push(
      "\{square} of the \{count} tooth spaces \{ends} square, not in the cutter's curve: a space this wide is more than one cutter's curve reaches round",
    )
  }
  if count == 0 {
    raise Invalid("`teeth` must be more than 0")
  }
  if count > MOST_ROUNDED_SPACES {
    raise Invalid(
      "the spline has \{count} tooth spaces to end in the cutter's curve, more than the \{MOST_ROUNDED_SPACES} a Shaft Spline rounds: leave out `cutter_diameter` (the spaces then end square) or use fewer teeth",
    )
  }
  let end_plane = at.plane.offset(at.inward * n.length)
  let same = 1.0e-9 * (1.0 + top)
  let near = (a : @values.Vec2, b : @values.Vec2) => a.dist(b) <= same
  // Equal spaces are made once and turned to their places.
  let made : Array[(@shaftspline.CutterSection, Operand)] = []
  spaces.map(one => {
    let (tooth, space, section) = one
    guard section is Some(cut) else {
      let region = space.region(out_to) catch { e => raise spline_failure(e) }
      let tool = self.space_prism(at.plane, region, straight, "square|\{tooth}")
      return of_space(tool, f.id, tooth)
    }
    let like = made
      .iter()
      .find_first(m => {
        m.0.section.segs.length() == cut.section.segs.length() &&
        near(m.0.from, cut.from) &&
        near(m.0.to, cut.to)
      })
    if like is Some((first, tool)) {
      let by = Placement::rigid(
        @values.vec3_zero,
        end_plane.origin,
        at.plane.x.cross(at.plane.y),
        cut.middle - first.middle,
      )
      return of_space(tool.at(by), f.id, tooth)
    }
    let prism = self.space_prism(
      at.plane,
      cut.section,
      straight,
      "straight|\{tooth}",
    )
    let end = self.space_end(end_plane, cut, at.inward, "curve|\{tooth}")
    let tool = run.united(f, [prism, end])
    made.push((cut, tool))
    of_space(tool, f.id, tooth)
  })
}

///|
fn SplineWork::space_prism(
  self : SplineWork,
  plane : @values.Plane,
  section : @shaftspline.ToolSection,
  span : (Double, Double),
  key : String,
) -> Operand raise Failure {
  self.prism(
    plane,
    { outer: { segs: section.segs, }, holes: [], },
    [section.names.map(name => "space:\{name}")],
    span,
    ("space:start", "space:stop"),
    key,
    joints=section.joints,
  )
}

///|
/// The section turned a quarter about the cutter's axis, into the shaft.
fn SplineWork::space_end(
  self : SplineWork,
  plane : @values.Plane,
  cut : @shaftspline.CutterSection,
  inward : Double,
  key : String,
) -> Operand raise Failure {
  let region : @values.Region2 = {
    outer: { segs: cut.section.segs, },
    holes: [],
  }
  let turn = inward * (HALF_TURN / 2.0)
  let turned = (one_curve : (@values.Seg2, @values.Seg2) -> Bool) => {
    @primitives.revolve_region(
      plane,
      region,
      cut.axis_at,
      cut.axis_dir,
      turn,
      one_curve~,
    )
  }
  let made = turned(@shaftspline.one_curve(cut.section.joints)) catch {
    _ => turned((_, _) => false) catch { e => raise primitive_failure(e) }
  }
  let names = cut.section.names
  let roles = made.origins.map(from => {
    match from {
      StartCap => ["space:end:start"]
      EndCap => ["space:end:stop"]
      Segment(segments~, ..) => {
        let roles = []
        for k in segments {
          guard names.get(k) is Some(name) else { return [] }
          let role = "space:end:\{name}"
          if !roles.contains(role) {
            roles.push(role)
          }
        }
        roles.sort()
        roles
      }
      Named(_) => []
    }
  })
  self.tool(
    made.brep,
    roles,
    "\{key}|\{plane_key(plane)}|\{bits(cut.axis_at.x)}|\{bits(cut.axis_at.y)}|\{bits(turn)}",
  )
}

///|
/// The tool of one space as that of the space after tooth `k`, which its faces' names say
/// (`for_space`).
fn of_space(tool : Operand, feature : UInt64, k : Int32) -> Operand {
  let own = "F\{feature}:space:"
  let named = (name : String) => {
    match name.strip_prefix(own) {
      Some(rest) => "F\{feature}:space\{k}:\{rest}"
      None => name
    }
  }
  let all = (names : Array[FaceName]) => {
    names.map(n => {
      ..n,
      name: named(n.name),
      synonyms: n.synonyms.map(named),
      aliases: n.aliases.map(named),
    })
  }
  {
    ..tool,
    names: all(tool.names),
    key: "\{tool.key}#\{k}",
    trace: tool.trace.map(t => { ..t, sources: t.sources.map(all), }),
  }
}

///|
/// Cuts the hub's teeth into a bore, which is filled in to their tips first where it is wider.
fn SplineWork::cut_bore(
  self : SplineWork,
  seat : SplineSeat,
) -> Unit raise Failure {
  let { run, asked: n, plan, .. } = self
  let name = run.bodies[seat.body].name
  let mut shape = run.bodies[seat.body].shape
  let (minor, major) = plan.pair.hub.radii
  let length = n.length
  self.check_room(seat, "bore")
  let old = seat.radius
  let tol = @shaftspline.same_size(old)
  let margin = @shaftspline.tool_margin(major - minor)
  let resized = (old - minor).abs() > tol
  let to_end = length >= seat.at.room - tol
  let at = seat.at
  let beyond = at.far_end()
  let near = self.past_end(shape, at, old, major, bore=true)
  let far = if to_end {
    self.past_end(shape, beyond, old, major, bore=true)
  } else {
    @shaftspline.End::shut(old)
  }
  let seam = plan.hub_seam
  let fill = (shape, ring, what : String) => {
    self.after(name, shape, ring, Join, "\{what} removed everything")
  }
  if old > minor + tol {
    guard shape.brep is Some(brep) else {
      raise NotCovered("`\{name}`, which this step works on,")
    }
    // Where something opens in the bore its face is moved, which leaves that open.
    let moved = !whole_band(brep, at, old)
    let rest = if moved && !to_end {
      Some(self.past_end(shape, beyond, old, major, bore=true))
    } else {
      None
    }
    if moved {
      shape = self.face_moved(name, shape, seat, old - minor) catch {
        NotCovered(_) as e => raise e
        e =>
          raise Invalid(
            "the hub's teeth reach in to \{show_mm(2.0 * minor)} mm across, less than the bore's \{show_mm(2.0 * old)} mm, and the bore's face, which has something opening in it (a set screw's hole, a keyway), could not be moved in that far (\{e.message()}): give the bore that diameter where it is made",
          )
      }
    } else {
      let sleeve = self.ring(
        at.plane,
        (old + margin, "outside"),
        Some((minor, "bore")),
        at.span(0.0, length),
      )
      shape = fill(shape, sleeve, "filling the bore")
    }
    for end in [(near, at), (far, beyond)] {
      let (e, at) = end
      if !(e.end > 0.0 && e.cone) {
        continue
      }
      let carried = if moved && e.rim > old {
        e.carried(old, minor)
      } else {
        0.0
      }
      let ring = self.ring(
        at.plane,
        (e.rim + margin, "outside"),
        Some((minor, "bore")),
        at.span(-e.end, carried),
      )
      shape = fill(shape, ring, "filling the bore's entry")
    }
    if rest is Some(e) {
      let past = if e.open { margin } else { 0.0 }
      let plug = self.ring(
        at.plane,
        (old, "bore"),
        None,
        at.span(length, at.room + past),
      )
      shape = self.after(
        name,
        shape,
        plug,
        Cut,
        "keeping the rest of the bore removed everything",
      )
    }
    shape = self.also_from(name, shape, "bore", seat.face)
  }
  if resized {
    shape = self.blank_chamfers(
      name,
      shape,
      [(near, at), (far, beyond)],
      old,
      minor,
      margin,
      seam,
      outside=false,
    )
  }
  if plan.entry_chamfer is Some(size) {
    let keys = ChamferKeys::of(n, end=false)
    let mut cut = false
    for
      end in [(near, at, "chamfer", true), (far, beyond, "chamfer:far", to_end)] {
      let (e, at, role, there) = end
      guard there && own_chamfer(e, minor, size, outside=false) is Some(chamfer) else {
        continue
      }
      // Wider than the ledge of a counterbore, it would cut in under the wall.
      if chamfer.flush is Some(_) &&
        !self.beside_clear(shape, at, old, minor + size.radial) {
        continue
      }
      guard chamfer.section(margin, outside=false) is Some(section) else {
        raise keys.not_in_bore(minor)
      }
      shape = self.after(
        name,
        shape,
        self.chamfer_tool(at, section, seam, role),
        Cut,
        "the chamfer at the bore's entry removed everything",
      )
      cut = true
    }
    if !cut {
      run.notes.push(
        "the entry chamfer was not cut: the teeth run out at no open end of the bore, or the chamfer is wider than the ledge there",
      )
    }
  }
  let (outline, names) = self.outline(hub=true)
  let stop = if to_end && far.out {
    at.room + far.run_out() + margin
  } else {
    length
  }
  let before = if near.open { -(near.run_out() + margin) } else { 0.0 }
  let plug = self.prism(
    at.plane,
    { outer: { segs: outline.segs, }, holes: [], },
    [names],
    at.span(before, stop),
    ("start", "end"),
    "opening",
    joints=outline.joints,
  )
  shape = self.after(
    name,
    shape,
    plug,
    Cut,
    "the hub's spline removed everything",
  )
  run.change(seat.body, shape)
}
