// What draws, moves, joins and removes the 3D curves of a sketch, and what holds them. Ported from
// `add_drawn_wire_in`, `add_drawn_arc_in`, `add_drawn_control_in`, `move_drawn_points` and
// `remove_wires` of `crates/sketch/src/wire.rs`, and `add_wire_constraint`, `join_drawn_ends` and
// `prune_wire_constraints` of `crates/sketch/src/wire_solve.rs`.

///|
/// What a 3D curve is drawn as.
#derive(Eq, Debug)
pub(all) enum WireShape {
  /// A point, a line, or a smooth curve through more points.
  Through
  /// The arc from the first point through the second to the third.
  Arc
  /// A spline with these control points, on the curve only at its ends.
  Control(Int32)
}

///|
/// Two ends nearer than this are one place.
const WIRE_MEET : Double = 1.0e-9

///|
fn wire_pieces(
  fit : Array[@values.Vec3],
  shape : WireShape,
) -> (WireArc?, Array[@values.Vec3]) raise SketchError {
  match shape {
    Through => (None, drawn_polyline(fit))
    Control(degree) => (None, drawn_control(fit, degree))
    Arc => {
      guard fit is [start, through, end] else {
        raise Invalid("a 3D arc needs exactly three points")
      }
      if !fit.all(in_range3) {
        raise Invalid("3D point out of range")
      }
      guard arc_from_3_points(start, through, end) is Some(arc) else {
        raise Invalid(
          "the three points of a 3D arc must differ and not be collinear",
        )
      }
      (Some(arc), arc.polyline(WIRE_ARC_TOL))
    }
  }
}

///|
/// Draw a 3D curve in the space of the sketch's component, and say its id.
pub fn Sketch::draw_wire(
  self : Sketch,
  fit : Array[@values.Vec3],
  shape : WireShape,
) -> String raise SketchError {
  let (arc, pts) = wire_pieces(fit, shape)
  let next = self.copy()
  let id = next.fresh(if fit.length() == 1 { "q" } else { "w" })
  let saved : Map[String, Json] = {
    "id": Json::string(id),
    "space": Json::string("component"),
  }
  if shape is Control(degree) {
    saved["control"] = { "degree": Json::number(degree.to_double()) }
  }
  let bare : WireRecord = { id, link: None, saved: Json::object(saved), }
  next.wires = [..next.wires, bare.redrawn(fit, arc, pts)]
  next.space_curves() |> ignore
  self.become(next)
  id
}

///|
/// The 3D curves drawn in the sketch, each with what it is drawn as and its points. Those taken from
/// the model aren't among them.
pub fn Sketch::drawn_wires(
  self : Sketch,
) -> Array[(String, WireShape, Array[@values.Vec3])] raise SketchError {
  let out = []
  for w in self.space_curves() {
    if w.is_drawn() {
      let shape = if w.arc is Some(_) {
        WireShape::Arc
      } else if w.control is Some(degree) {
        Control(degree)
      } else {
        Through
      }
      out.push((w.id, shape, w.fit))
    }
  }
  out
}

///|
/// Move one of the points a 3D curve is drawn through, and every drawn point at the same place, so that
/// curves drawn end to end stay together. Solve the sketch's 3D constraints afterwards.
pub fn Sketch::move_wire_point(
  self : Sketch,
  at : WirePoint,
  to : @values.Vec3,
) -> Unit raise SketchError {
  if !in_range3(to) {
    raise Invalid("3D point out of range")
  }
  let curves = self.space_curves()
  guard curves.iter().find_first(w => w.id == at.wire) is Some(own) else {
    raise Unknown(at.wire)
  }
  if own.link is Some(_) {
    raise Invalid("linked 3D geometry cannot be moved")
  }
  guard own.fit.get(at.index) is Some(from) else {
    raise Unknown("\{at.wire} point \{at.index}")
  }
  let wires = self.wires.copy()
  for i, w in curves {
    if !w.is_drawn() ||
      w.in_world != own.in_world ||
      !w.fit.any(p => dist3(p, from) < WIRE_MEET) {
      continue
    }
    let fit = w.fit.map(p => if dist3(p, from) < WIRE_MEET { to } else { p })
    let (arc, pts) = if w.arc is Some(_) {
      wire_pieces(fit, WireShape::Arc)
    } else {
      (None, w.samples_of(fit))
    }
    wires[i] = wires[i].redrawn(fit, arc, pts)
  }
  self.wires = wires
}

///|
/// Take drawn 3D curves out, with the constraints on them. One taken from the model stays: its link has to be
/// broken first.
pub fn Sketch::remove_wires(
  self : Sketch,
  ids : Array[String],
) -> Unit raise SketchError {
  let next = self.copy()
  if next.wires.any(w => w.link is Some(_) && ids.contains(w.id)) {
    raise Invalid("linked 3D geometry cannot be removed by itself")
  }
  next.wires = next.wires.filter(w => !ids.contains(w.id))
  next.equations = next.equations.filter(e => !ids.contains(e.curve))
  let space = next.in_space(WirePlaces::default())
  let kept = []
  for i, entry in space.laws {
    let holds = try {
      space.validate(entry)
      true
    } catch {
      _ => false
    }
    if holds {
      kept.push(next.wire_constraints[i])
    }
  }
  next.wire_constraints = kept
  self.become(next)
}

///|
/// Take 3D constraints out by id.
pub fn Sketch::remove_wire_constraints(
  self : Sketch,
  ids : Array[String],
) -> Unit {
  self.wire_constraints = self.wire_constraints.filter(c => !ids.contains(c.id))
}

///|
/// Add a 3D constraint as files have it, without its id: `{"type": "along_axis", "line": "w1",
/// "axis": "x"}`. Answers its id, or that of the same one the sketch has already.
pub fn Sketch::hold_wires(
  self : Sketch,
  law : Map[String, Json],
) -> String raise SketchError {
  for c in self.wire_constraints {
    if c.saved is Object(had) {
      let had = had.copy()
      had.remove("id")
      if had == law {
        return c.id
      }
    }
  }
  let next = self.copy()
  let id = next.fresh("k")
  let saved : Map[String, Json] = { "id": Json::string(id) }
  for name, value in law {
    saved[name] = value
  }
  let record : WireRecord = { id, link: None, saved: Json::object(saved), }
  next.wire_constraints = [..next.wire_constraints, record]
  next.in_space(WirePlaces::default()).validate_all()
  self.become(next)
  id
}

///|
/// The 3D constraints as files have them, with their ids.
pub fn Sketch::wire_laws(self : Sketch) -> Array[Json] {
  self.wire_constraints.map(c => c.saved)
}

///|
fn root_of(parent : Array[Int32], i : Int32) -> Int32 {
  let mut at = i
  while parent[at] != at {
    parent[at] = parent[parent[at]]
    at = parent[at]
  }
  at
}

///|
/// Join the ends of these curves to the drawn ends at the same places, and say the constraints that hold
/// them. The first time, every end of the sketch is joined, as curves of older files aren't.
pub fn Sketch::join_wire_ends(
  self : Sketch,
  ids : Array[String],
) -> Array[String] raise SketchError {
  let made = []
  if !self.wires_joined {
    self.wires_joined = true
    let all = self.drawn_wires().map(w => w.0)
    made.append(self.joined_ends(all))
  }
  made.append(self.joined_ends(ids))
  made
}

///|
fn Sketch::joined_ends(
  self : Sketch,
  ids : Array[String],
) -> Array[String] raise SketchError {
  let ends : Array[(WirePoint, @values.Vec3, Bool, Bool)] = []
  for i, w in self.space_curves() {
    if !w.is_drawn() {
      continue
    }
    let ink = self.wires[i].saved is { "ink_diameter": Number(_), .. }
    let last = w.fit.length() - 1
    ends.push(({ wire: w.id, index: 0, }, w.fit[0], w.in_world, ink))
    if last > 0 {
      ends.push(({ wire: w.id, index: last, }, w.fit[last], w.in_world, ink))
    }
  }
  let parent = Array::makei(ends.length(), i => i)
  for entry in self.in_space(WirePlaces::default()).laws {
    if entry.law is Coincident3(a, b) &&
      ends.search_by(e => e.0 == a) is Some(i) &&
      ends.search_by(e => e.0 == b) is Some(j) {
      parent[root_of(parent, i)] = root_of(parent, j)
    }
  }
  let pairs = []
  for i, end in ends {
    if end.3 || !ids.contains(end.0.wire) {
      continue
    }
    for j, other in ends {
      if !other.3 &&
        other.0.wire != end.0.wire &&
        other.2 == end.2 &&
        dist3(end.1, other.1) < WIRE_MEET &&
        root_of(parent, i) != root_of(parent, j) {
        parent[root_of(parent, i)] = root_of(parent, j)
        pairs.push((other.0, end.0))
      }
    }
  }
  let place = (p : WirePoint) => {
    Json::object({
      "wire": Json::string(p.wire),
      "index": Json::number(p.index.to_double()),
    })
  }
  pairs.map(pair => {
    self.hold_wires({
      "type": Json::string("coincident"),
      "a": place(pair.0),
      "b": place(pair.1),
    })
  })
}

///|
/// As `follow_wires`, but a sketch whose 3D curves have these values already, and lie on the planes of
/// the model they are held to, stays exactly as it is.
pub fn Sketch::follow_new_values(
  self : Sketch,
  values : Map[String, @expr.Value],
  places~ : WirePlaces = WirePlaces::default(),
) -> WireReport raise SketchError {
  let next = self.copy()
  let unplaced = next.apply_wire_values(values, places)
  if !unplaced.is_empty() {
    return { ..WireReport::new(), ok: false, unplaced, }
  }
  if next == self &&
    (places.planes.is_empty() || self.wire_constraints_hold(places~)) {
    return WireReport::new()
  }
  let report = next.solve_wires(places~, count=false)
  self.become(next)
  report
}

///|
/// Whether the 3D curves stay where they are although a value that holds them is another now:
/// one of their constraints is on something of the model whose place is not known here.
pub fn Sketch::wires_wait(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Bool raise SketchError {
  let space = self.in_space(WirePlaces::default())
  if space.unplaced().is_empty() {
    return false
  }
  let other = (a : Double, b : Double) => {
    (a - b).abs() > 1.0e-9 * (1.0 + a.abs())
  }
  for entry in space.laws {
    if entry.param is Some(name) &&
      !entry.driven &&
      values.get(name) is Some(value) &&
      entry.law.value() is Some(was) {
      let kind : @expr.Kind = if entry.law.is_angle() { Angle } else { Length }
      let now = value.to_kind(kind) catch { _ => continue }
      if other(now, was) {
        return true
      }
    }
    if entry.law is Fix3(at~, ..) && entry.exprs is [x, y, z] {
      for pair in [(x, at.x), (y, at.y), (z, at.z)] {
        guard pair.0 is Some(e) else { continue }
        let now = worked_out(values, e, Length, design_scale(values)) catch {
          _ => continue
        }
        if other(now, pair.1) {
          return true
        }
      }
    }
  }
  false
}
