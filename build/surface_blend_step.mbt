// Blends between the edges of two bodies: `FeatureKind::SurfaceBlend` of
// crates/doc/src/eval_surface.rs.

///|
/// Two points a feature gives, or none.
fn two_points(
  f : Feature,
  name : String,
) -> (@values.Vec3, @values.Vec3)? raise Failure {
  if field(f.fields, name) is None {
    return None
  }
  match points_of(f, name) {
    [p, q] => Some((p, q))
    _ => raise Failure::Invalid("damaged design: `\{name}` is not two points")
  }
}

///|
fn Run::surface_blend_step(self : Run, f : Feature) -> Unit raise Failure {
  let sew = is_on(f.fields, "stitch")
  self.no_offsets()
  // Each rim is found where its body is shown from the feature's component.
  let end = (slot : String) => {
    guard f.fields.get(slot) is Some(Object(side)) &&
      text_in(side, "body") is Some(name) &&
      points_in(side.get("edges")) is Some(points) else {
      raise Failure::Invalid(
        "damaged design: `\{slot}` is not a chain of edges",
      )
    }
    let (_, body, _) = self.sheet_named(name)
    guard body.shape.at(self.seen_from(f, body)).brep is Some(brep) else {
      raise Failure::NotCovered("`\{name}`, which this step works on,")
    }
    (brep, points, body.missing())
  }
  let (a, from, missing_a) = end("from")
  let (b, to, missing_b) = end("to")
  if sew {
    raise Failure::NotCovered("sewing a blend to its bodies")
  }
  if from.is_empty() || to.is_empty() {
    raise Failure::Invalid("a blend needs a chain of edges at each end")
  }
  let conditions = (k : Int32) => {
    match f.fields.get("continuity") {
      Some(Array(words)) if words.get(k) is Some(String(word)) =>
        match word {
          "g0" => 1
          "g1" => 2
          "g2" => 3
          "g3" => 4
          _ => raise Failure::NotCovered("a blend of continuity `\{word}`")
        }
      None => 2
      _ =>
        raise Failure::Invalid("damaged design: `continuity` is not two words")
    }
  }
  let bulge = (k : Int32) => {
    match f.fields.get("bulge") {
      Some(Array(values)) if values.get(k) is Some(Number(x, ..)) => x
      None => 0.0
      _ => raise Failure::Invalid("damaged design: `bulge` is not two numbers")
    }
  }
  let spec : @surfaces.BlendSpec = {
    conditions: (conditions(0), conditions(1)),
    crown: (bulge(0), bulge(1)),
    align: two_points(f, "align"),
    seam: two_points(f, "seam"),
  }
  let made = @surfaces.blend_between(a, from, b, to, spec) catch {
    e => raise sheet_failure(e, "a blend")
  }
  let name = self.new_name(f, 0)
  let shape = self.remade(f, name, made, [])
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.add(f, name, shape, not_final=[..missing_a, ..missing_b])
}
