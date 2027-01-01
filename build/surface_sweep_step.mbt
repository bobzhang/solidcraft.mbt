// Ported from the SurfaceSweep arm of `crates/doc/src/eval_surface.rs`: its curves,
// path and options; the walls are swept_chains.mbt's.

///|
let surface_sweep_fields : Array[String] = [
  "id", "name", "type", "suppressed", "component", "body_names", "requested_body_names",
  "param_names", "name_kept_by", "sketch", "profiles", "curves", "path_sketch", "path",
  "path_body", "path_edges", "orientation", "twist", "scale", "rails", "rail_fit",
  "stays_surface", "whole_curves", "spline_as_samples",
]

///|
fn Run::surface_sweep_step(self : Run, f : Feature) -> Unit raise Failure {
  for name, value in f.fields {
    if !surface_sweep_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a surface sweep with `\{name}`")
    }
  }
  let profile = whole(f.fields.get("sketch")).unwrap_or(0)
  let ss = self.sketch_for(f, profile, live=true)
  let chains = self.sheet_chains(f, ss)
  // the path runs on from the end nearest the middle of the curves
  let mut middle = @values.vec2_zero
  let mut count = 0
  for chain in chains {
    for seg in chain {
      for p in @geom.seg_polyline(seg, 1.0e-2) {
        middle = { x: middle.x + p.x, y: middle.y + p.y, }
        count = count + 1
      }
    }
  }
  let share = 1.0 / count.max(1).to_double()
  let start = ss.plane.to_world({ x: middle.x * share, y: middle.y * share, })
  let route = match text_in(f.fields, "path_body") {
    Some(name) => self.edge_route(f, name, start, profile=ss.plane)
    None => {
      let own = whole(f.fields.get("path_sketch"))
      let entries = list_in(f.fields, "path").map(e => path_entry(e, own))
      route_of(
        self.read_curves(f, entries, Live),
        start,
        "a surface sweep:",
        profile=ss.plane,
      )
    }
  }
  if is_on(f.fields, "spline_as_samples") &&
    !route.spans().all(s => s is Line(..)) {
    raise NotCovered("a surface swept along a 3D curve by an older design")
  }
  self.mark_straight_spline(f, route)
  let control = self.sweep_control(f, route, start)
  self.sweep_chains(f, ss, chains, route, control)
}

///|
/// Whether the curves keep the direction they are drawn in and do nothing else on their way.
fn only_moves(control : @loft.SweepControl) -> Bool {
  control is { orientation: Parallel, twist: 0.0, scale: 1.0, rails: [], .. }
}

///|
/// Whether the path's direction jumps between two of its pieces.
fn Route::has_corner(self : Route) -> Bool {
  let spans = self.spans()
  for i in 1..<spans.length() {
    guard spans[i - 1].tangents() is Some((_, a)) &&
      spans[i].tangents() is Some((b, _)) &&
      a.normalized() is Some(a) &&
      b.normalized() is Some(b) &&
      a.dot(b) >= @det.cos(1.0e-3) else {
      return true
    }
  }
  false
}
