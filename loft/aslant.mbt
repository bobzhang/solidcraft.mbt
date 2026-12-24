// New in this port: the walls of a profile that stands aslant to its path. The original
// (`swept_run` of `crates/kernel-solidcore/src/smlib_sweeps.rs`) carries such a profile rigidly,
// turning with the path, as it does a square one.

///|
/// Refuses a profile whose walls along the path's arcs may fold: every point of the section
/// has to move to the same side of it, and by an eighth of a turn stay there.
fn refuse_folding(
  region : @values.Region2,
  route : Route,
) -> Unit raise LoftError {
  for i, g in route.legs {
    guard g.arc is Some((o, axis, radius, turn)) else { continue }
    let here = route.planes[i]
    guard unit3(here.normal()) is Some(n) else { raise Invalid("sweep frame") }
    let n = if n.dot(g.leaving) < 0.0 { -n } else { n }
    if n.dot(g.leaving) < 0.7072 {
      raise Unsupported("a profile so far aslant to a bend of its path")
    }
    if turn >= TAU - 1.0e-6 {
      raise Unsupported("a profile aslant to a full circle")
    }
    // n · (axis × (p - o)) for each point p of the section
    let least = -outline_reach(here, region, Carry::still(), o, axis.cross(n))
    if !(least > 1.0e-6 * radius) {
      raise Unsupported("a profile aslant to a bend that would fold its walls")
    }
  }
}

///|
/// The walls of the profile on `plane`, aslant to the leg, carried along it, with the sections
/// at its ends.
fn Leg::aslant_walls(
  self : Leg,
  plane : @values.Plane,
  region : @values.Region2,
) -> Part raise LoftError {
  guard self.arc is Some((o, axis, _, turn)) else {
    let solid = moved_along(plane, region, [Line(a=self.start, b=self.finish)])
    // the edges along it as the lines they are, for the mitres to end
    let edges = solid.brep.edges.map(e => {
      match e.curve {
        Spline(knots~, points=[start, end]) if knots == [0.0, 0.0, 1.0, 1.0] &&
          e.interval == (0.0, 1.0) =>
          { ..e, curve: @brep.Curve::Line(start~, end~), nurbs: None, }
        _ => e
      }
    })
    return { brep: { ..solid.brep, edges, }, origins: solid.origins, }
  }
  let spans = fmax((turn / (PI / 2.0) - 1.0e-9).ceil(), 1.0).to_int()
  let half = turn / (2 * spans).to_double()
  let knots = [0.0, 0.0, 0.0]
  for i in 1..<spans {
    let k = i.to_double() / spans.to_double()
    knots.push(k)
    knots.push(k)
  }
  for _ in 0..<3 {
    knots.push(1.0)
  }
  let runs = profile_runs(plane, region)
  let skins = runs.map(l => {
    let across = joined_runs(l)
    let rows = Array::makei(2 * spans + 1, k => {
      let between = k % 2 == 1
      let angle = half * k.to_double()
      across.points.map(h => {
        // homogeneous, about the centre
        let r = v3(h.x, h.y, h.z) - o.scale(h.w)
        let rise = axis.scale(r.dot(axis))
        let round = turned_about(r - rise, axis, angle)
        if between {
          let c = @det.cos(half)
          let p = (o.scale(h.w) + rise).scale(c) + round
          hp(p.x, p.y, p.z, h.w * c)
        } else {
          let p = o.scale(h.w) + rise + round
          hp(p.x, p.y, p.z, h.w)
        }
      })
    })
    let skin : Skin = {
      u_degree: 2,
      v_degree: across.degree,
      u_knots: knots,
      v_knots: across.knots,
      rows,
    }
    skin
  })
  let end = self.carried(plane)
  let sections = [
    section_at(runs, plane, Carry::still()),
    section_at(profile_runs(end, region), end, Carry::still()),
  ]
  carried_part(assembled(sections, skins, true))
}
