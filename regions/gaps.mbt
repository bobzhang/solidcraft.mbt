// `crates/sketch/src/profiles.rs`: regions that crossing loops shut off without holding them
// (`enclosed_gaps`).

///|
/// Curves above which `enclosed_gaps` does not look for drawn loops (it then finds no gap).
const MAX_GAP_CURVES : Int32 = 20000

///|
/// Which of `profiles` are gaps between drawn loops: regions that closed loops crossing each
/// other shut off, but that lie inside none of those loops. The middle of four closed strips
/// laid out as a # is one (#19963). A drawn loop is a circle or another closed curve, or a run
/// of curves end to end that closes with exactly two curve ends at each corner. A profile is a
/// gap when every curve of its outer loop belongs to such a loop and no loop of their group
/// holds it. The group is the loops that bound a profile together, joined through every such
/// profile, so loops that cross each other (two loops that meet only at a point are not joined
/// by that). An outline that crosses none of them is not in the group: it counts only through
/// nesting. The centre cell of a 3 x 3 grid of overlapping squares is bounded by four squares
/// that do not hold it, but the middle square holds it, so it is no gap (#24857). A profile
/// bounded in part by any other curve (a line that crosses the drawing, a branch) is never a
/// gap, so regions that open curves close off stay as they are.
pub fn enclosed_gaps(
  sk : @sketch.Sketch,
  profiles : Array[Profile],
) -> Array[Bool] {
  if sk.curves.length() > MAX_GAP_CURVES {
    return Array::make(profiles.length(), false)
  }
  every_enclosed_gap(sk, profiles)
}

///|
/// `enclosed_gaps` for a sketch of any size: what a feature that saved a default pick needs on
/// every rebuild, so that a sketch growing past the limit never fills a gap it kept (#33362).
pub fn every_enclosed_gap(
  sk : @sketch.Sketch,
  profiles : Array[Profile],
) -> Array[Bool] {
  let loops = drawn_loops(sk)
  if loops.is_empty() {
    return Array::make(profiles.length(), false)
  }
  let loop_of : Map[String, Int32] = Map([])
  for l, drawn in loops {
    for ci in drawn.0 {
      if sk.curves.get(ci) is Some(c) {
        loop_of[c.id] = l
      }
    }
  }
  // The drawn loops around each profile's outer loop; `None` when another curve bounds it too.
  let arounds : Array[@hashset.HashSet[Int32]?] = profiles.map(p => {
    if p.outer_curves.is_empty() {
      return None
    }
    let around = @hashset.HashSet([])
    for id in p.outer_curves {
      guard loop_of.get(id) is Some(l) else { return None }
      around.insert(l)
    }
    Some(around)
  })
  // Loops that bound one profile together cross each other: one group, joined through every
  // such profile.
  let group = Array::makei(loops.length(), i => i)
  let any_of = (around : @hashset.HashSet[Int32]) => {
    for l in around {
      return Some(l)
    }
    None
  }
  for around in arounds {
    if around is Some(around) && any_of(around) is Some(first) {
      for l in around {
        @union_find.union(group, first, l)
      }
    }
  }
  let members : Map[Int32, Array[Int32]] = Map([])
  for l in 0..<loops.length() {
    members.add_to(@union_find.find(group, l), l)
  }
  // Each loop's polyline (as `Loop2Geom::contains` builds it) and box, once.
  let polys = loops.map(l => {
    let ring = l.1.polyline(CONTAINS_TOL)
    (ring, hull(ring.items))
  })
  let holds = (l : Int32, probe : @values.Vec2) => {
    let (ring, bounds) = polys[l]
    bounds.contains(probe) && ring.contains(probe)
  }
  profiles.mapi((i, p) => {
    guard arounds[i] is Some(around) && any_of(around) is Some(first) else {
      return false
    }
    let probe = p.region.interior_point()
    for l in around {
      if holds(l, probe) {
        return false
      }
    }
    // A loop of the group that does not bound the profile may still hold it: the middle square
    // of a 3 x 3 grid of overlapping squares holds the centre cell (#24857).
    guard members.get(@union_find.find(group, first)) is Some(others) else {
      return false
    }
    !others.any(l => !around.contains(l) && holds(l, probe))
  })
}

///|
/// An open curve between two corners.
priv struct OpenCurve {
  curve : Int32
  from : Int32
  to : Int32
}

///|
/// The sketch's closed drawn loops, each as its curves and the loop they make: closed curves on
/// their own, and runs of open curves end to end through corners where exactly two curve ends
/// meet (ends within `ENDPOINT_JOIN_TOL` are one corner).
fn drawn_loops(sk : @sketch.Sketch) -> Array[(Array[Int32], @values.Loop2)] {
  let d = Drawing::of(sk)
  let out : Array[(Array[Int32], @values.Loop2)] = []
  // Corners: positions of curve ends, found through a grid of cells `ENDPOINT_JOIN_TOL` wide.
  let corners = Nodes::new(ENDPOINT_JOIN_TOL)
  // The segments of a curve: chords for a free-form one.
  let segs = (ci : Int32) => {
    if sk.curves.get(ci) is Some(c) && whole_free_form(sk, c) {
      chords_of(sk, ci)
    } else {
      d.segs(ci)
    }
  }
  let open : Array[OpenCurve] = []
  for ci, c in d.curves {
    if !c.drawn {
      continue
    }
    match c.kind.ends() {
      None => {
        let segs = segs(ci)
        if !segs.is_empty() {
          out.push(([ci], { segs, }))
        }
      }
      Some((a, b)) =>
        if d.two_points(a, b) is Some((a, b)) && a.is_finite() && b.is_finite() {
          let from = corners.node(a)
          let to = corners.node(b)
          open.push({ curve: ci, from, to, })
        }
    }
  }
  // Open curves by their end corners.
  let at : Array[Array[Int32]] = Array::makei(corners.points.length(), _ => [])
  for k, o in open {
    at[o.from].push(k)
    at[o.to].push(k)
  }
  let used = Array::make(open.length(), false)
  for first in 0..<open.length() {
    if used[first] {
      continue
    }
    let start = open[first].from
    // Walk from `first`'s start corner along curves through corners of exactly two ends.
    let run = []
    let mut k = first
    let mut from = start
    let mut closed = false
    while !used[k] {
      used[k] = true
      let o = open[k]
      let reversed = from != o.from
      run.push((o.curve, reversed))
      let far = if reversed { o.from } else { o.to }
      if far == start {
        closed = true
        break
      }
      guard at[far] is [e0, e1] else { break }
      guard (if e0 != k { Some(e0) } else if e1 != k { Some(e1) } else { None })
        is Some(next) else {
        break
      }
      k = next
      from = far
    }
    // A closed run needs its start corner to hold exactly two ends too.
    if !closed || at[start].length() != 2 {
      continue
    }
    let loop_segs = []
    for r in run {
      let piece = segs(r.0)
      if r.1 {
        for i in piece.length()>..0 {
          loop_segs.push(piece[i].reversed())
        }
      } else {
        loop_segs.append(piece)
      }
    }
    if !loop_segs.is_empty() {
      out.push((run.map(r => r.0), { segs: loop_segs, }))
    }
  }
  out
}
