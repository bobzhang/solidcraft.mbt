// A copy of a design to try a change on.

///|
/// A model of its own with the same design, everything worked out taken over: what is changed in
/// it, followed by `update`, leaves this one as it is.
pub fn Model::trial(self : Model) -> Model raise @design.DesignError {
  {
    design: self.design.copy(),
    run: self.run,
    results: self.results,
    marker: self.marker,
    undriven: self.undriven.copy(),
  }
}

///|
/// Why the constraints of the sketch of feature `id` can't be met as it is now; None when they
/// are, or when there is no such sketch.
pub fn Model::sketch_trouble(self : Model, id : UInt64) -> String? {
  match self.run.sketches.get(id) {
    Some(Ok(solved)) => solved.trouble
    _ => None
  }
}
