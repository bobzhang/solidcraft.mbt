// Leaning extrusions that `extrude` doesn't make in one: a circle that closes to a point, and
// holes that come to the outline, to one another or to nothing on the way. As `smlib_tapered` of
// crates/kernel-solidcore/src/build.rs has it, the outer loop is drafted and each hole, leaning
// the other way, is cut from it.

///|
/// The leaning tool over `region` in parts, `None` where it isn't of these kinds. `joined` is
/// the region with its arcs made whole.
fn parted_taper(
  ss : Solved,
  region : @values.Region2,
  joined : @values.Region2,
  interval : Interval,
  lean : Lean,
  thin : ThinWall?,
) -> Tool? raise Failure {
  if !region.holes.is_empty() {
    let mut tool = extruded(
      ss,
      { outer: region.outer, holes: [], },
      interval,
      thin?,
    )
    let past = CLOSED_WALL_PAST * fmax(interval.hi - interval.lo, 1.0)
    for hole in region.holes {
      // Its ends lie outside: they name nothing.
      let cutter = extruded(
        ss,
        { outer: hole, holes: [], },
        {
          lo: interval.lo - past,
          hi: interval.hi + past,
          caps: ("", ""),
          cap_synonyms: ([], []),
          lean: Some({ ..lean, slope: -lean.slope, }),
          beside: None,
        },
        thin?,
      )
      tool = joined_tool(tool, cutter, Cut)
    }
    return Some(tool)
  }
  guard joined.outer.segs is [Arc(center~, radius~, sweep~, ..)] &&
    (sweep.abs() - 2.0 * HALF_TURN).abs() < 1.0e-9 else {
    return None
  }
  let at = (z : Double) => radius + lean.slope * (z - lean.from)
  let (low, high) = (at(interval.lo), at(interval.hi))
  // Where it closes, between the ends or at one of them.
  let apex = lean.from - radius / lean.slope
  let (base, wide, tall, caps, synonyms) = if low > CLOSED_CIRCLE &&
    high <= CLOSED_CIRCLE {
    (
      interval.lo,
      low,
      apex - interval.lo,
      interval.caps.0,
      interval.cap_synonyms.0,
    )
  } else if high > CLOSED_CIRCLE && low <= CLOSED_CIRCLE {
    (
      interval.hi,
      high,
      apex - interval.hi,
      interval.caps.1,
      interval.cap_synonyms.1,
    )
  } else {
    return None
  }
  let plane = ss.plane.offset(base)
  let made = @primitives.make_cone(
    plane.to_world(center),
    plane.normal(),
    wide,
    0.0,
    tall,
  ) catch {
    e => raise primitive_failure(e)
  }
  let all = Array::makei(region.outer.segs.length(), i => i)
  let sides = side_roles(ss, [region.outer], 0, all, thin?)
  let roles = made.origins.map(origin => {
    match origin {
      Named("side") => sides
      _ => if caps == "" { [] } else { [caps, ..synonyms] }
    }
  })
  Some({ brep: made.brep, roles, prism: None, })
}

///|
/// A circle this small is a point.
const CLOSED_CIRCLE : Double = 1.0e-6
