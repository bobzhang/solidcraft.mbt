// Finding things in a sketch by id. Ported from `crates/sketch/src/model.rs`.

///|
/// The next free id of a prefix.
pub fn Sketch::fresh(
  self : Sketch,
  prefix : String,
) -> String raise SketchError {
  self.next_id(prefix)
}

///|
/// The point with this id.
pub fn Sketch::point_index(self : Sketch, id : String) -> Int32? {
  self.points.search_by(p => p.id == id)
}

///|
/// The curve with this id.
pub fn Sketch::curve_index(self : Sketch, id : String) -> Int32? {
  self.curves.search_by(c => c.id == id)
}

///|
/// The point a reference names: a point's id, or `<curve>.<role>` with the role
/// `start`, `end`, `center`, `major` or `apex`.
pub fn Sketch::resolve_point(self : Sketch, r : String) -> Int32? {
  if self.point_index(r) is Some(i) {
    return Some(i)
  }
  guard curve_and_role(r) is Some((id, role)) else { return None }
  guard self.curve_index(id) is Some(c) else { return None }
  self.curves[c].point_at(role)
}

///|
/// `<curve>.<role>` taken apart at its last dot.
fn curve_and_role(r : String) -> (String, String)? {
  guard r.rev_find(".") is Some(dot) else { return None }
  Some((r[:dot].to_owned(), r[dot + 1:].to_owned()))
}

///|
/// The point a role names on the curve. The start and end are as it was drawn: a
/// reversed curve has them swapped.
fn Curve::point_at(self : Curve, role : String) -> Int32? {
  let role = match (role, self.reversed) {
    ("start", true) => "end"
    ("end", true) => "start"
    (r, _) => r
  }
  match (self.kind, role) {
    (Circle(c~, ..) | Arc(c~, ..) | Ellipse(c~, ..), "center") => Some(c)
    (Ellipse(m~, ..), "major") => Some(m)
    (Conic(apex~, ..), "apex") => Some(apex)
    (k, "start") => k.ends().map(e => e.0)
    (k, "end") => k.ends().map(e => e.1)
    _ => None
  }
}

///|
/// Is the point held in place: fixed, placed by a link, fixed by a constraint, pierced
/// or on a fixed curve.
pub fn Sketch::point_locked(self : Sketch, i : Int32) -> Bool {
  self.fixed_points().get(i) == Some(true)
}

///|
/// Is the curve held in place: fixed, linked, or a free-form offset, which follows its source.
pub fn Sketch::curve_locked(self : Sketch, c : Int32) -> Bool {
  match self.curves.get(c) {
    Some(c) =>
      c.fixed || c.link is Some(_) || self.is_freeform_offset_output(c.id)
    None => false
  }
}
