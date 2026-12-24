// Ported from the SurfaceSweep arm of `crates/doc/src/eval_surface.rs`: one closed outline
// swept to a surface, the walls of the solid sweep without its ends. Open chains of curves,
// and several, are swept_chains.mbt's.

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
  let control = self.sweep_control(f, route, start)
  guard control is Some(control) &&
    chains is [chain] &&
    @loft.chain_closes(chain) &&
    !sides_in_pieces(ss, { outer: { segs: chain, }, holes: [], }) else {
    self.sweep_chains(f, ss, chains, route, control)
    return
  }
  if control.orientation is Parallel && route.has_corner() {
    raise NotCovered("a surface sweep kept parallel round a corner")
  }
  let region : @values.Region2 = { outer: { segs: chain, }, holes: [], }
  let key = [
    "sheet_swept",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picks_key(f),
    route.key(),
    control_key(Some(control)),
  ].join("|")
  guard self.keep(key, () => {
      let made = try {
        let solid = @loft.sweep_controlled(
          ss.plane,
          region,
          route.spans(),
          control,
        )
        @loft.uncapped(solid)
      } catch {
        e => raise loft_failure(e, "a surface sweep:")
      }
      Tools([
        {
          brep: made.brep,
          roles: swept_roles(ss, region, made.origins),
          prism: None,
        },
      ])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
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
