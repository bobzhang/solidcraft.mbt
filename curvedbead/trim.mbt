// The beads cut off at the joint's other parts. Ported from `trimmed` in
// `crates/weld-curved/src/lib.rs`.

///|
/// The box of a solid's corners and the points read along its edges.
fn edge_box(brep : @brep.Brep) -> (Vec3, Vec3)? {
  let mut found : (Vec3, Vec3)? = None
  let take = (p : Vec3) => {
    found = match found {
      None => Some((p, p))
      Some((lo, hi)) => Some((lowest(lo, p), highest(hi, p)))
    }
  }
  for v in brep.vertices {
    take(v.point)
  }
  for e in brep.edges {
    if EdgeCurve::of(e) is Some(curve) {
      let (a, b) = curve.interval
      curve.points(a, b, RIM_POINTS).each(take)
    }
  }
  found
}

///|
/// The beads cut off at the outer skin of each of `others` that a point of them lies under:
/// nothing is kept in another part, in its wall or in its hollow. `samples` are points of the
/// beads' curves.
fn trimmed(
  bodies : Array[@brep.Brep],
  others : Array[Cover],
  samples : Array[Vec3],
  roots : Array[Vec3],
  notices : Array[String],
) -> Array[@brep.Brep] raise Refusal {
  // Whether a piece a cut leaves is of the bead: a point of the root lies in its box, a hair
  // to spare. (A bead that ran on past its root's end through a thin part comes out on that
  // part's far side: that piece is left out.)
  let of_bead = (piece : @brep.Brep) => {
    guard edge_box(piece) is Some((lo, hi)) else { return true }
    let within = (x : Double, lo : Double, hi : Double) => {
      x > lo - UNDER && x < hi + UNDER
    }
    roots.any(p => {
      within(p.x, lo.x, hi.x) &&
      within(p.y, lo.y, hi.y) &&
      within(p.z, lo.z, hi.z)
    })
  }
  // Every part is asked about before any cut is made: a bead that lies wholly in the last of
  // them needs no cut at the others.
  let cutters = []
  for i, cover in others {
    // The points that may lie in the part at all, by formula; the deepest by the faces the whole
    // of it lies under first.
    let near = samples
      .filter(p => cover.may_hold(p))
      .map(p => (cover.depth(p), p))
    if near.is_empty() {
      continue
    }
    near.sort_by((a, b) => b.0.compare(a.0))
    let skin = cover.closed()
    if cover.left {
      notices.push("\{HOLLOW_LEFT} of part \{i}")
    }
    // One deep point tells that the bead is cut, and only a bead whose every point may lie in the
    // part is asked about to the last one.
    let mut enters = false
    let mut whole = near.length() == samples.length()
    for one in near {
      if !skin.on_skin(one.1, UNDER) && skin.inside([one.1])[0] {
        enters = true
      } else {
        whole = false
      }
      if enters && !whole {
        break
      }
    }
    skin.check()
    if !enters {
      continue
    }
    // Every point of the bead deep in the part: nothing of it is left, and no cut is made.
    if whole {
      notices.push("the bead lies wholly in part \{i} and is left out")
      return []
    }
    cutters.push((i, skin))
  }
  let mut bodies = bodies
  for cutter in cutters {
    let (i, skin) = cutter
    let kept = []
    let mut cut_any = false
    for bead in bodies {
      let pieces = made(() => {
        match @boolean.boolean(bead, skin.brep, Difference).body {
          Some(brep) => @boolean.lumps(brep).map(l => l.brep)
          None => []
        }
      })
      if pieces.is_empty() {
        notices.push("a stretch lies wholly in part \{i} and is left out")
        continue
      }
      cut_any = true
      // (Where no piece is told to be the bead's, every piece stays.)
      if pieces.length() > 1 && !roots.is_empty() && pieces.any(of_bead) {
        kept.append(pieces.filter(of_bead))
      } else {
        kept.append(pieces)
      }
    }
    bodies = kept
    if cut_any {
      notices.push("cut off at the outer skin of part \{i}")
    }
  }
  bodies
}
