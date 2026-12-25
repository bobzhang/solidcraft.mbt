// Whether the curves and points a sketch holds of another sketch lie where they are in it now
// (`LinkSource::SketchCurve` and `SketchPoint` of `refresh_links`, `crates/doc/src/project.rs`, which
// takes them anew; here they are only compared).

///|
/// What a sketch holds of another sketch's curve or point, beside what that is now.
fn Run::drawn_now(
  self : Run,
  solved : Solved,
  link : Map[String, Json],
  source : Map[String, Json],
  id : String,
) -> Outline {
  guard field(link, "placement") is None else { return AsSaved }
  guard whole(source.get("sketch")) is Some(feature) &&
    self.sketches.get(feature) is Some(Ok(from)) else {
    return AsSaved
  }
  if self.stale.contains(feature) {
    return Changed
  }
  guard from.trouble is None else { return AsSaved }
  if text_in(link, "kind") is Some("project" | "include") {
    if text_in(source, "type") is Some("sketch_point") {
      guard text_in(source, "point").bind(p => from.sketch.resolve_point(p))
        is Some(i) &&
        from.sketch.point(i) is Some(p) else {
        return AsSaved
      }
      let spot = solved.plane.to_local(from.plane.to_world(p))
      let own = solved.sketch.points.filter(p => p.link == Some(id))
      return if own.all(p => (p.pos - spot).len() <= OUTLINE_FIT) {
        AsSaved
      } else {
        Changed
      }
    }
    if text_in(source, "curve").bind(c => from.sketch.curve_index(c)) is Some(i) &&
      !solved.sketch.wires.any(w => w.link == Some(id)) {
      let seen = drawn_lines(from.sketch, i).map(line => {
        line.map(p => solved.plane.to_local(from.plane.to_world(p)))
      })
      let own = []
      for k, curve in solved.sketch.curves {
        if curve.link == Some(id) {
          own.append(drawn_lines(solved.sketch, k))
        }
      }
      if seen.is_empty() || own.is_empty() {
        return AsSaved
      }
      let covers = (
        lines : Array[Array[@values.Vec2]],
        by : Array[Array[@values.Vec2]],
      ) => {
        lines.all(line => {
          [0, 32, 64, 96, 128].all(k => by.any(l => on_trace(line[k], l)))
        })
      }
      return if covers(seen, own) && covers(own, seen) {
        AsSaved
      } else {
        Changed
      }
    }
  }
  AsSaved
}

///|
/// 129 points along each piece of a curve.
fn drawn_lines(
  sketch : @sketch.Sketch,
  i : Int32,
) -> Array[Array[@values.Vec2]] {
  drawn_pieces(sketch, i).map(seg => {
    Array::makei(129, k => @geom.seg_point_at(seg, k.to_double() / 128.0))
  })
}
