// A fillet along contact edges (cope cuts, round tubes, joints of several parts), by the builder of
// curved beads. Ported from `crates/feature-weld/src/weld_build/curved.rs`.

///|
/// Whether the picks name a curved joint: by an edge that is neither straight nor round (a cope's
/// foot on a tube), by round edges only, or by a face that is not flat (a round tube's skin).
fn curved_by_picks(
  line : Array[Picked],
  parts : Array[Part],
) -> Bool raise Refusal {
  let mut arcs = 0
  let mut edges = 0
  for p in line {
    let part = parts[p.part]
    if p.edge {
      edges += 1
      match part.brep.edges[p.index].curve {
        Line(..) => ()
        Circle(..) => arcs += 1
        _ => return true
      }
    } else if !part.flat(p.index) {
      return true
    }
  }
  edges > 0 && arcs == edges
}

///|
/// Whether the builder of curved beads is for a weld with these settings at all: a fillet on one
/// side along its whole joint, in one pass.
fn curved_takes(s : @weld.Settings, size : Size) -> Bool {
  !(s.both_sides ||
  s.side == "other" ||
  s.spans is Some(_) ||
  s.stretch is Some(_) ||
  s.extent is Some(_) ||
  in_passes(s, size) ||
  s.different_halves ||
  (s.last_end is Some(e) && e != s.ends))
}

///|
/// The beads of a curved joint; `None` for a weld that is another builder's. `Err`: why the
/// original has none from this builder and goes on to the next.
fn curved_fillet(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
) -> Result[Making, Refusal]? raise Refusal {
  let size = size_of(s)
  if !curved_takes(s, size) || !curved_by_picks(line, parts) {
    return None
  }
  let straight = line.any(p => {
    p.edge && parts[p.part].brep.edges[p.index].curve is Line(..)
  })
  let joints = joints_of(line, parts).0
  if !straight && runs_closed(joints, parts) {
    return None
  }
  let shaped = s.ends == "tapered" || s.ends == "rounded"
  let reading = bent(() => {
    @curvedbead.read(
      line.map(p => { part: p.part, index: p.index, edge: p.edge, }),
      parts.map(p => @curvedbead.Body::new(p.brep)),
      parts.map(p => p.name),
      s.all_around,
      shaped,
    )
  })
  guard reading is Some(reading) else { return None }
  if s.size.contains("s") {
    uncovered("a fillet with its penetration drawn")
  }
  // a leg longer than a sheet's end on a curved sheet stands high is made as long as that
  let face = face_of(s)
  let legs = match size {
    Legs(a, b) => (a, b)
    Throat(a) => {
      let leg = (a + face.dip()) * SQRT_2
      (leg, leg)
    }
  }
  let largest = size.largest()
  let cap = match joints {
    [first, ..] => thinner_sheet(first, parts, ends_only=true)
    [] => None
  }
  let (legs, share) = match cap {
    Some(end) if end < largest - TOUCH => {
      let k = end / largest
      let legs = match size {
        Throat(_) => (end, end)
        Legs(a, b) => (a * k, b * k)
      }
      (legs, Some(k))
    }
    _ => (legs, None)
  }
  let finish : @curvedbead.Finish = match face {
    Flat => Flat
    Concave(h) => Concave(h)
    Convex(h) => Convex(h)
  }
  let end : @curvedbead.End = match s.ends {
    "tapered" => Taper
    "rounded" => Round
    _ => Square
  }
  let made = bent(() => reading.weld({ legs, finish, }, end)) catch {
    Refused(_) as e => return Some(Err(e))
    e => raise e
  }
  let notices = made.notices.map(text => Curved(text))
  if share is Some(k) {
    notices.push(SizeReduced(k))
  }
  notices.push(NotCompared)
  Some(Ok({ beads: made.bodies.map(b => Part::new("", b)), notices, }))
}

///|
/// Runs `f`, its refusals read as this package's.
fn[T] bent(f : () -> T raise @curvedbead.Refusal) -> T raise Refusal {
  f() catch {
    NotCovered(why) => raise NotCovered(why)
    e => raise Refused(e.message())
  }
}
