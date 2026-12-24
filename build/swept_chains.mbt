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
  if control is Some(_) {
    raise NotCovered(
      "a surface sweep of open or several chains with a twist, a scale, a direction or rails",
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
  ].join("|")
  guard self.keep(key, () => {
      let one = if whole { one_curve_of(ss) } else { (_, _) => false }
      let made = try {
        match route {
          Drawn(path) =>
            @loft.sweep_sheet(ss.plane, chains, path, one_curve=one)
          Spatial(path) =>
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
}
