// Tangent handles of a fit spline and the control polygon of a control spline:
// construction lines the spline owns. Ported from `crates/sketch/src/model.rs`.
// The upgrade of sketches saved before control polygons had a name of their own is
// in `load.mbt`.

///|
/// The curve with other points and handles, if it is a spline.
fn Curve::set_spline(
  self : Curve,
  pts? : Array[Int32],
  handles? : Array[Int32],
) -> Unit {
  if self.kind is Spline(pts=p, control~, degree~, periodic~, nurbs~, handles=h) {
    self.kind = Spline(
      pts=pts.unwrap_or(p),
      control~,
      degree~,
      periodic~,
      nurbs~,
      handles=handles.unwrap_or(h),
    )
  }
}

///|
fn Curve::drop_handles(self : Curve) -> Unit {
  self.set_spline(handles=[])
}

///|
/// The sides of the polygon through a control spline's points.
fn control_polygon_sides(
  pts : Array[Int32],
  periodic : Bool,
) -> Array[(Int32, Int32)] {
  let out = []
  for i in 1..<pts.length() {
    out.push((pts[i - 1], pts[i]))
  }
  if periodic && pts is [first, .., last] && first != last {
    out.push((last, first))
  }
  out
}

///|
/// Give a fit spline a tangent handle for each of its points. They start on the
/// curve's own tangents, so the curve stays as it is.
pub fn Sketch::add_spline_handles(
  self : Sketch,
  curve : Int32,
) -> Unit raise SketchError {
  let candidate = self.copy()
  candidate.add_spline_handles_in_place(curve)
  candidate.validate_spline_handles()
  self.become(candidate)
}

///|
/// Is this a side of a control spline's polygon.
pub fn Sketch::is_control_polygon_segment(self : Sketch, index : Int32) -> Bool {
  self.curves.get(index) is Some({ spline_control_polygon_of: Some(_), .. })
}

///|
/// Add construction lines between a control spline's points; their indices.
pub fn Sketch::add_spline_control_polygon(
  self : Sketch,
  index : Int32,
) -> Array[Int32] raise SketchError {
  guard self.curves.get(index)
    is Some(
      { id, link: None, kind: Spline(pts~, control=true, periodic~, ..), .. },
    ) else {
    raise Invalid("a control polygon requires an editable control point spline")
  }
  let sides = control_polygon_sides(pts, periodic)
  self.spline_handles_allowed(id)
  if self.curves.any(c => c.spline_control_polygon_of == Some(id)) {
    raise Invalid("the spline already has a control polygon")
  }
  if self.curves.length() + sides.length() > max_curves() {
    raise TooLarge
  }
  let candidate = self.copy()
  let created = []
  for side in sides {
    created.push(candidate.add_polygon_side(id, side.0, side.1))
  }
  candidate.validate_spline_handles()
  self.become(candidate)
  created
}

///|
fn Sketch::add_polygon_side(
  self : Sketch,
  spline : String,
  a : Int32,
  b : Int32,
) -> Int32 raise SketchError {
  let line = self.add_line_pts(a, b, id=self.fresh("h"))
  self.curves[line].construction = true
  self.curves[line].spline_control_polygon_of = Some(spline)
  line
}

///|
fn Sketch::add_handle_line(
  self : Sketch,
  spline : String,
  a : Int32,
  b : Int32,
) -> Unit raise SketchError {
  let line = self.add_line_pts(a, b, id=self.fresh("h"))
  self.curves[line].construction = true
  self.curves[line].spline_handle_of = Some(spline)
}

///|
/// The fit splines whose handles are all where a new spline through their points
/// has them: nobody has turned one.
pub fn Sketch::natural_handle_splines(self : Sketch) -> Array[Int32] {
  let out = []
  for i in 0..<self.curves.length() {
    if self.natural_handles(i) is Some((ids, natural)) {
      let mut same = true
      for k, id in ids {
        let b = natural[k]
        guard self.point(id) is Some(a) && a.dist(b) <= 1.0e-6 * (1.0 + b.len()) else {
          same = false
          break
        }
      }
      if same {
        out.push(i)
      }
    }
  }
  out
}

///|
/// Put the handles of these splines where their points now have them, unless they
/// are held: a spline whose handles nobody turned stays the natural one when a
/// point of it moves.
pub fn Sketch::renew_natural_handles(
  self : Sketch,
  curves : Array[Int32],
) -> Unit {
  let locked = self.locked_points()
  for c in curves {
    guard self.natural_handles(c) is Some((ids, natural)) else { continue }
    for k, id in ids {
      if locked.get(id) == Some(false) {
        self.points[id].pos = natural[k]
      }
    }
  }
}

///|
/// The handles that moving the points `moved` takes along, each with its fit
/// point and its offset from it. Not the handles of the splines `natural`, which
/// `renew_natural_handles` places, nor one that moves itself or is held.
pub fn Sketch::carried_spline_handles(
  self : Sketch,
  moved : Array[Int32],
  natural : Array[Int32],
) -> Array[(Int32, Int32, @values.Vec2)] {
  let moving = Set(moved)
  let locked = self.locked_points()
  let out = []
  for index, c in self.curves {
    guard c.kind is Spline(pts~, control=false, periodic~, handles~, ..) else {
      continue
    }
    if handles.is_empty() || natural.contains(index) {
      continue
    }
    for k, handle in handles {
      // The last point of a closed spline is its first, with the same handle.
      let fit = match pts.get(k) {
        Some(p) if moving.contains(p) => p
        _ =>
          match pts.last() {
            Some(p) if periodic && k == 0 && moving.contains(p) => p
            _ => continue
          }
      }
      if moving.contains(handle) || locked.get(handle).unwrap_or(true) {
        continue
      }
      if (self.point(handle), self.point(fit)) is (Some(at), Some(from)) {
        out.push((handle, fit, at - from))
      }
    }
  }
  out
}

///|
/// Put each handle at its offset from where its fit point is now.
pub fn Sketch::carry_spline_handles(
  self : Sketch,
  carried : Array[(Int32, Int32, @values.Vec2)],
) -> Unit {
  for entry in carried {
    let (handle, fit, offset) = entry
    if self.point(fit) is Some(at) && self.points.get(handle) is Some(p) {
      p.pos = at + offset
    }
  }
}

///|
/// Where the points of a spline are; `None` when the sketch lacks one.
fn Sketch::all_places(
  self : Sketch,
  points : Array[Int32],
) -> Array[@values.Vec2]? {
  try self.places(points) catch {
    _ => None
  } noraise {
    p => Some(p)
  }
}

///|
fn natural_places(
  p : Array[@values.Vec2],
  periodic : Bool,
) -> Array[@values.Vec2]? {
  try fit_tangent_handles(p, periodic) catch {
    _ => None
  } noraise {
    p => Some(p)
  }
}

///|
/// A fit spline's handles, and where its points would have them.
fn Sketch::natural_handles(
  self : Sketch,
  curve : Int32,
) -> (Array[Int32], Array[@values.Vec2])? {
  guard self.curves.get(curve)
    is Some({ kind: Spline(pts~, control=false, periodic~, handles~, ..), .. }) &&
    !handles.is_empty() &&
    self.all_places(pts) is Some(fit) &&
    natural_places(fit, periodic) is Some(natural) &&
    natural.length() == handles.length() else {
    return None
  }
  Some((handles, natural))
}

///|
/// Give handles to every fit spline without them.
pub fn Sketch::add_missing_spline_handles(
  self : Sketch,
) -> Unit raise SketchError {
  let missing = []
  for i, c in self.curves {
    if c.kind is Spline(control=false, handles=[], ..) &&
      c.link is None &&
      !self.is_freeform_offset_output(c.id) {
      missing.push(i)
    }
  }
  if missing.is_empty() {
    return
  }
  let candidate = self.copy()
  for i in missing {
    candidate.add_spline_handles_in_place(i)
  }
  candidate.validate_spline_handles()
  self.become(candidate)
}

///|
/// Raise when the spline cannot take handles: a pattern moves the points of its
/// copies, and would leave them behind.
fn Sketch::spline_handles_allowed(
  self : Sketch,
  id : String,
) -> Unit raise SketchError {
  if self.equations.any(e => e.curve == id) {
    raise Invalid(
      "an equation curve's shape comes from its formula; it has no tangent handles",
    )
  }
  if self.patterns.any(p => {
      p.contains(id) || p.instances.any(i => i.curves.contains(id))
    }) {
    raise Invalid("a patterned spline has no tangent handles")
  }
  if self.is_offset_output(id) {
    raise Invalid(
      "an offset's spline follows its source; it has no tangent handles",
    )
  }
}

///|
/// Where the handles of a fit spline without any would start; `None` when it has
/// some or cannot take them.
pub fn Sketch::spline_handle_preview(
  self : Sketch,
  curve : Int32,
) -> Array[@values.Vec2]? {
  guard self.curves.get(curve)
    is Some(
      {
        id,
        link: None,
        kind: Spline(pts~, control=false, periodic~, handles=[], ..),
        ..
      },
    ) else {
    return None
  }
  let allowed = try self.spline_handles_allowed(id) catch {
    _ => false
  } noraise {
    _ => true
  }
  guard allowed && self.all_places(pts) is Some(fit) else { return None }
  natural_places(fit, periodic)
}

///|
fn Sketch::add_spline_handles_in_place(
  self : Sketch,
  curve : Int32,
) -> Unit raise SketchError {
  let (id, pts, periodic) = match self.curves.get(curve) {
    Some(
      {
        id,
        link: None,
        kind: Spline(pts~, control=false, periodic~, handles~, ..),
        ..
      },
    ) => {
      if !handles.is_empty() {
        return
      }
      (id, pts, periodic)
    }
    Some(_) => raise Invalid("tangent handles require a fit spline")
    None => raise Invalid("unknown spline")
  }
  self.spline_handles_allowed(id)
  let count = pts.length() - (if periodic { 1 } else { 0 })
  if self.points.length() + count > max_points() ||
    self.curves.length() + count > max_curves() {
    raise TooLarge
  }
  let handles = []
  for at in fit_tangent_handles(self.places(pts), periodic) {
    handles.push(self.add_point(at))
  }
  self.curves[curve].set_spline(handles~)
  for i, h in handles {
    if !periodic && i + 1 == pts.length() {
      self.add_handle_line(id, h, pts[i])
    } else {
      self.add_handle_line(id, pts[i], h)
    }
  }
}

///|
/// Take the handles off the spline with this id, for one read with broken ones.
/// The points stay.
pub fn Sketch::discard_spline_handles(self : Sketch, id : String) -> Unit {
  let lines = []
  for i, c in self.curves {
    if c.spline_handle_of == Some(id) {
      lines.push(i)
    }
  }
  self.drop_curves(lines)
  for c in self.curves {
    if c.id == id {
      c.drop_handles()
    }
  }
}

///|
/// Raise for a point beyond what a sketch holds.
pub fn Sketch::validate_point_positions(
  self : Sketch,
) -> Unit raise SketchError {
  for p in self.points {
    if !in_range(p.pos) {
      raise Invalid(
        "point \{p.id} is outside the range of a sketch (+-\{MAX_COORD} mm)",
      )
    }
  }
}

///|
/// Raise when a spline and its guide lines do not fit together.
pub fn Sketch::validate_spline_handles(self : Sketch) -> Unit raise SketchError {
  let guides : Map[String, Array[Curve]] = Map([])
  let is_control : Map[String, Bool] = Map([])
  for c in self.curves {
    if c.spline_guide_owner() is Some(owner) {
      match guides.get(owner) {
        Some(lines) => lines.push(c)
        None => guides[owner] = [c]
      }
    }
    if c.kind is Spline(control~, ..) {
      is_control[c.id] = control
    }
  }
  fn undirected(a : Int32, b : Int32) {
    if a <= b {
      (a, b)
    } else {
      (b, a)
    }
  }

  let mut work = 0
  for c in self.curves {
    guard c.kind is Spline(pts~, control~, periodic~, handles~, ..) else {
      continue
    }
    let lines = guides.get(c.id).unwrap_or([])
    if control && !lines.is_empty() {
      work += pts.length() + lines.length()
      if work > 1000000 || !handles.is_empty() {
        raise Invalid("invalid spline control polygon")
      }
      let expected = control_polygon_sides(pts, periodic).map(s => {
        undirected(s.0, s.1)
      })
      let actual = lines.filter_map(line => {
        match line {
          {
            kind: Line(a~, b~),
            construction: true,
            centerline: false,
            infinite: false,
            ..
          } if a != b => Some(undirected(a, b))
          _ => None
        }
      })
      expected.sort()
      actual.sort()
      if actual != expected || actual.length() != lines.length() {
        raise Invalid("invalid spline control polygon segments")
      }
      continue
    }
    if handles.is_empty() {
      if !lines.is_empty() {
        raise Invalid("spline has tangent lines without handle points")
      }
      continue
    }
    let count = pts.length() - (if periodic && !pts.is_empty() { 1 } else { 0 })
    work += count + pts.length()
    if work > 1000000 ||
      control ||
      handles.length() != count ||
      lines.length() != count {
      raise Invalid("invalid spline tangent handle count")
    }
    if !own_handles(pts, handles) {
      raise Invalid("invalid spline tangent handle points")
    }
    fit_beziers_with_handles(self.places(pts), self.places(handles), periodic)
    |> ignore
    let drawn = Set([])
    for line in lines {
      if line is { kind: Line(a~, b~), construction: true, .. } {
        drawn.insert(undirected(a, b))
      }
    }
    for i in 0..<count {
      if !drawn.contains(undirected(pts[i], handles[i])) {
        raise Invalid("missing spline tangent construction line")
      }
    }
  }
  for c in self.curves {
    if c.spline_guide_owner() is Some(owner) &&
      (
        is_control.get(owner) != Some(c.spline_control_polygon_of is Some(_)) ||
        (
          c.spline_handle_of is Some(_) &&
          c.spline_control_polygon_of is Some(_)
        ) ||
        !(c.kind is Line(..)) ||
        !c.construction
      ) {
      raise Invalid("invalid spline construction guide")
    }
  }
}
