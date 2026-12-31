// Ported from the SurfaceSweep arm of `crates/doc/src/eval_surface.rs`, `sheet_swept` there, and
// `ChainRoles` of `crates/doc/src/lineage.rs`: open chains of curves, and several of them,
// swept to a surface; the walls are `loft`'s.

///|
fn Run::sweep_chains(
  self : Run,
  f : Feature,
  ss : Solved,
  chains : Array[Array[@values.Seg2]],
  route : Route,
  control : @loft.SweepControl?,
) -> Unit raise Failure {
  if control is Some(c) && !only_moves(c) && route.has_corner() {
    raise Invalid(
      "not supported yet: SMLib sweep with a twist, an end scale, guide rails or an orientation direction along a path with corners",
    )
  }
  let whole = is_on(f.fields, "whole_curves")
  let key = [
    "chains_swept",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picks_key(f),
    whole.to_string(),
    route.key(),
    control_key(control),
  ].join("|")
  guard self.keep(key, () => {
      let one = if whole { one_curve_of(ss) } else { (_, _) => false }
      let made = try {
        match (route, control) {
          (_, Some(c)) =>
            if only_moves(c) {
              @loft.sweep_sheet_parallel(
                ss.plane,
                chains,
                route.spans(),
                one_curve=one,
              )
            } else {
              @loft.sweep_sheet_controlled(ss.plane, chains, route.spans(), c)
            }
          (Drawn(path), None) =>
            @loft.sweep_sheet(ss.plane, chains, path, one_curve=one)
          (Spatial(path), None) =>
            @loft.sweep_sheet_along(ss.plane, chains, path, one_curve=one)
        }
      } catch {
        e => raise loft_failure(e, "a surface sweep:")
      }
      let faces : Array[@brep.FaceHistory] = made.segments.map(own => {
        origins: own.map(k => @brep.FaceOrigin::Profile(segment=k)),
        change: Generated,
      })
      Tools([chain_tool(ss, chains, { body: made.brep, faces, notes: [], })])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
  self.number_apart(f, route, key)
}
