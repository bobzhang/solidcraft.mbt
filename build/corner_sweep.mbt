// The joining of a controlled sweep's runs at its path's corners, from `cornered_controlled`
// and `joined_runs` of `crates/kernel-solidcore/src/smlib_sweeps.rs`; `loft` makes the pieces.

///|
/// `a` joined with or cut by `b`, each face with the names of those it came from.
fn joined_tool(a : Tool, b : Tool, kind : BooleanKind) -> Tool raise Failure {
  guard boolean_brep(a.brep, b.brep, kind) is Some((brep, sources)) else {
    raise Failure::NotCovered("sweeping: a corner of which nothing is left")
  }
  let roles = sources.map(from => {
    let roles = []
    for source in from {
      let (operand, face) = source
      let own = if operand == 0 { a.roles } else { b.roles }
      for role in own.get(face).unwrap_or([]) {
        if !roles.contains(role) {
          roles.push(role)
        }
      }
    }
    roles
  })
  { brep, roles, prism: None, }
}

///|
/// The volume of a body between corners, by the faces' own (u, v) curves: a boolean's edges can
/// measure right where a curve of one of them on its face doesn't.
fn tool_volume(tool : Tool) -> Double raise Failure {
  @tess.measure(tool.brep).volume catch {
    e => raise Failure::NotCovered("sweeping: \{e}")
  }
}

///|
/// The region swept along a path with corners, twisted, sized, kept to a direction or railed, or along one with
/// a free-form curve; `None` where `loft` sweeps the path whole.
fn cornered_tool(
  ss : Solved,
  region : @values.Region2,
  route : Route,
  control : @loft.SweepControl?,
) -> Tool? raise Failure {
  match (control, route) {
    (Some(control), _) => {
      let runs = @loft.sweep_cornered(ss.plane, region, route.spans(), control) catch {
        e => raise loft_failure(e, "sweeping:")
      }
      match runs {
        Some(runs) => Some(joined_runs(ss, region, runs))
        None => None
      }
    }
    (None, Drawn(path)) => {
      let sewn = (closely : Bool) => {
        let made = @loft.sweep_spline_sewn(ss.plane, region, path, closely~)
        made.map(made => {
          let tool : Tool = {
            brep: made.brep,
            roles: swept_roles(ss, region, made.origins),
            prism: None,
          }
          tool
        })
      }
      // the walls sewn; where they don't meet that closely the runs joined as bodies; where that isn't
      // possible the walls sewn as a sheet's are
      sewn(true) catch {
        _ =>
          @loft.sweep_spline_cornered(ss.plane, region, path).map(runs => {
            joined_runs(ss, region, runs)
          }) catch {
            _ => sewn(false) catch { e => raise loft_failure(e, "sweeping:") }
          }
      }
    }
    (None, Spatial(_)) => None
  }
}

///|
/// The runs of a sweep, each ended in its corners, joined in one.
fn joined_runs(
  ss : Solved,
  region : @values.Region2,
  runs : Array[@loft.CorneredRun],
) -> Tool raise Failure {
  let mut parts : Array[Tool] = []
  let mut due = 0.0
  for i, run in runs {
    let origins = run.body.origins.map(o => {
      match o {
        StartCap if i > 0 => @loft.FaceOrigin::Side(loop_=0, segments=[])
        EndCap if i + 1 < runs.length() => Side(loop_=0, segments=[])
        o => o
      }
    })
    let mut tool : Tool = {
      brep: run.body.brep,
      roles: swept_roles(ss, region, origins),
      prism: None,
    }
    for step in run.steps {
      tool = match step {
        // what runs on past a corner has no name of its own
        Join(solid) =>
          joined_tool(tool, { brep: solid.brep, roles: [], prism: None, }, Join)
        Cut(brep) => joined_tool(tool, { brep, roles: [], prism: None, }, Cut)
      }
    }
    due = due + tool_volume(tool)
    parts.push(tool)
  }
  while parts.length() > 1 {
    let next : Array[Tool] = []
    for i = 0; i < parts.length(); i = i + 2 {
      next.push(
        if i + 1 < parts.length() {
          joined_tool(parts[i], parts[i + 1], Join)
        } else {
          parts[i]
        },
      )
    }
    parts = next
  }
  // the runs only touch, in their mitres
  let volume = tool_volume(parts[0])
  if !((volume - due).abs() <= 1.0e-7 * due) {
    raise Failure::NotCovered(
      "sweeping: a sweep whose runs meet beyond their corners",
    )
  }
  parts[0]
}
