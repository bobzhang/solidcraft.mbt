// Ported from `crates/sketch/src/model.rs` (`SketchBatch`).

///|
/// Adds many points, curves and constraints at once, for a dense drawing: with the ids of the
/// sketch at hand, a new one isn't looked for in all of it. What it adds is what `add_point`,
/// `add_curve` and `add_constraint` add. Nothing else may change the sketch meanwhile.
pub struct Batch {
  sketch : Sketch
  priv taken : Set[String]
  /// The first constraint of each kind on the same things, from the first one added on.
  priv mut same : Map[(Int32, Int32, Int32, Int32), String]?
}

///|
pub fn Sketch::batch(self : Sketch) -> Batch {
  { sketch: self, taken: self.ids_in_use(), same: None, }
}

///|
fn Batch::fresh(self : Batch, prefix : String) -> String raise SketchError {
  let id = self.sketch.next_id(prefix, taken=self.taken)
  self.taken.insert(id)
  id
}

///|
pub fn Batch::add_point(
  self : Batch,
  p : @values.Vec2,
) -> Int32 raise SketchError {
  check_pos(p)
  let points = self.sketch.points
  if points.length() >= max_points() {
    raise TooLarge
  }
  points.push(SPoint::at(self.fresh("p"), p))
  points.length() - 1
}

///|
pub fn Batch::add_curve(
  self : Batch,
  kind : CurveKind,
) -> Int32 raise SketchError {
  let (prefix, kind) = self.sketch.checked_curve(kind)
  if self.sketch.curves.length() >= max_curves() {
    raise TooLarge
  }
  self.sketch.push_curve(self.fresh(prefix), kind)
}

///|
/// Hold a point where it is.
pub fn Batch::fix(self : Batch, p : Int32) -> Unit raise SketchError {
  let sk = self.sketch
  let kind : ConstraintKind = Fix(p~)
  sk.validate(kind)
  let same = match self.same {
    Some(same) => same
    None => {
      let same = Map([])
      for c in sk.constraints {
        if same_key(c.kind) is Some(key) && !same.contains(key) {
          same[key] = c.id
        }
      }
      self.same = Some(same)
      same
    }
  }
  guard same_key(kind) is Some(key) && !same.contains(key) else { return }
  if sk.constraints.length() >= max_constraints() {
    raise TooLarge
  }
  let id = self.fresh("k")
  sk.constraints.push(Constraint::of(id, kind))
  same[key] = id
}
