// The drawn curves of a path. Ported from `path_curves` and `path_segments_at` of
// `crates/doc/src/eval.rs`; `sweep_steps.mbt` has the steps.

///|
/// A curve of a path: its sketch and its id.
fn path_entry(json : Json, own : UInt64?) -> (UInt64, String) raise Failure {
  match json {
    String(id) =>
      match own {
        Some(sketch) => (sketch, id)
        None => raise Invalid("damaged design: `path_sketch` is not a sketch")
      }
    Object(entry) =>
      match (whole(entry.get("sketch")), entry.get("curve")) {
        (Some(sketch), Some(String(id))) => (sketch, id)
        _ => raise Invalid("damaged design: `path` is not a list of curves")
      }
    _ => raise Invalid("damaged design: `path` is not a list of curves")
  }
}

///|
/// The exact pieces of the curve `id` of a sketch, on the sketch's plane. A whole circle is
/// taken only with `round`: a sweep starts one where its profile is.
fn path_curve(
  ss : Solved,
  id : String,
  round~ : Bool = false,
) -> (@values.Plane, Array[@values.Seg2]) raise Failure {
  guard ss.sketch.curve_index(id) is Some(i) &&
    ss.sketch.curves.get(i) is Some(curve) else {
    if ss.sketch.wires.is_empty() {
      raise Unknown("path curve `\{id}`")
    }
    raise NotCovered("a sweep along a 3D curve")
  }
  let pieces = match curve.kind {
    Line(..) | Arc(..) =>
      match @sketch.line_or_arc_seg(ss.sketch, i) {
        Some(seg) => [seg]
        None => []
      }
    Circle(..) if !round => raise NotCovered("a sweep round a closed path")
    _ => ss.sketch.exact_pieces(i)
  }
  (ss.plane, pieces)
}

///|
/// Whether a side of the region is drawn in pieces that a wall may run on over.
fn sides_in_pieces(ss : Solved, region : @values.Region2) -> Bool {
  if curve_in_pieces(ss, region) {
    return true
  }
  for l in [region.outer, ..region.holes] {
    let n = l.segs.length()
    for i in 0..<n {
      let (s, t) = (l.segs[i], l.segs[(i + 1) % n])
      if n > 1 && arcs_go_on(s, t) {
        return true
      }
      if (s, t) is (Line(a~, b~), Line(a=c, b=d)) {
        let (u, v) = (b - a, d - c)
        if u.dot(v) > 0.0 && u.cross(v).abs() <= 1.0e-9 * u.len() * v.len() {
          return true
        }
      }
    }
  }
  false
}

///|
/// Tells a segment from any other.
fn seg_key(seg : @values.Seg2) -> String {
  let at = (p : @values.Vec2) => "\{bits(p.x)},\{bits(p.y)}"
  match seg {
    Line(a~, b~) => "l\{at(a)},\{at(b)}"
    Arc(center~, radius~, start~, sweep~) =>
      "a\{at(center)},\{bits(radius)},\{bits(start)},\{bits(sweep)}"
    Cubic(p0~, p1~, p2~, p3~) => "c\{at(p0)},\{at(p1)},\{at(p2)},\{at(p3)}"
    Conic(a~, apex~, b~, w~) => "k\{at(a)},\{at(apex)},\{at(b)},\{bits(w)}"
    Bezier(points) => "b\{points.map(at).join(",")}"
  }
}
