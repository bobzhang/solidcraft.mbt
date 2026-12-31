// Beads kept out of the parts and out of each other.

///|
/// Whether the boxes of two bodies overlap by more than a touch every way.
fn boxes_cross(a : Part, b : Part) -> Bool raise Refusal {
  let (lo, hi) = a.bounds()
  let (lo2, hi2) = b.bounds()
  hi.x.min(hi2.x) - lo.x.max(lo2.x) > TOUCH &&
  hi.y.min(hi2.y) - lo.y.max(lo2.y) > TOUCH &&
  hi.z.min(hi2.z) - lo.z.max(lo2.z) > TOUCH
}

///|
/// The beads without what runs inside a part; one cut through is a bead each side.
fn out_of_parts(
  beads : Array[Part],
  parts : Array[Part],
) -> Array[Part] raise Refusal {
  let mut pieces = beads
  for part in parts {
    let next = []
    for piece in pieces {
      if !boxes_cross(piece, part) {
        next.push(piece)
        continue
      }
      let whole = piece.volume()
      let common = shared_by(piece, part, INSIDE_SHARE * whole)
      let shared = match common {
        Some(c) => c.volume()
        None => 0.0
      }
      if shared <= INSIDE_SHARE * whole ||
        (shared < 0.5 * whole && common is Some(c) && along_whole_run(piece, c)) {
        next.push(piece)
        continue
      }
      if combined(piece, part, Difference) is Some(cut) {
        next.append(made_lumps(cut))
      }
    }
    pieces = next
  }
  pieces
}

///|
/// Whether what a bead shares with a part runs the bead's whole length.
fn along_whole_run(bead : Part, common : Part) -> Bool raise Refusal {
  let (lo, hi) = bead.bounds()
  let (lo2, hi2) = common.bounds()
  let (run, shared) = (hi - lo, hi2 - lo2)
  let mut most = (run.x, shared.x)
  // the last of equal lengths, as the original takes it
  if run.y >= most.0 {
    most = (run.y, shared.y)
  }
  if run.z >= most.0 {
    most = (run.z, shared.z)
  }
  most.1 >= most.0 - 2.0 * TOUCH
}

///|
/// Whether two beads share more than a thousandth of the smaller.
fn overlap(a : Part, b : Part) -> Bool raise Refusal {
  let least = 1.0e-3 * a.volume().min(b.volume())
  shared_by(a, b, least) is Some(common) && common.volume() > least
}

///|
/// The beads with those that share some volume joined into one.
fn crossings_joined(beads : Array[Part]) -> Array[Part] raise Refusal {
  let joined : Array[Part] = []
  for first in beads {
    let mut bead = first
    let mut k = 0
    while k < joined.length() {
      // passes of one bead share walls, never volume
      if (bead.pass_of == 0 || bead.pass_of != joined[k].pass_of) &&
        boxes_cross(bead, joined[k]) &&
        overlap(bead, joined[k]) &&
        combined(joined[k], bead, Union) is Some(one) {
        // the last takes its place
        let last = joined.unsafe_pop()
        if k < joined.length() {
          joined[k] = last
        }
        bead = one
        k = 0
        continue
      }
      k += 1
    }
    joined.push(bead)
  }
  joined
}

///|
/// Whether two of the beads meet at an outside corner: an end of one on another, neither running
/// into the other there.
fn prisms_meet(beads : Array[Part]) -> Bool raise Refusal {
  let mut touching = false
  for i, bead in beads {
    let corners = []
    for e in bead.edges() {
      if e.1 is [first, .., last] {
        corners.push(first)
        corners.push(last)
      }
    }
    let middle = corners
      .fold(init=vec3(0.0, 0.0, 0.0), (s, p) => s + p)
      .scale(1.0 / corners.length().max(1).to_double())
    for v in corners {
      for j, other in beads {
        if j == i || other.distance(v, TOUCH) > TOUCH {
          continue
        }
        let to = middle - v
        let step = (0.05 * length(to)).min(0.5)
        if unit(to) is Some(d) && other.inside(v + d.scale(step)) {
          return false
        }
        touching = true
      }
    }
  }
  touching
}

///|
/// The other side's beads added; where it has none, the arrow side stands and the notice says why.
/// `cut`: without what the arrow side fills already.
fn add_other_side(
  made : Making,
  build : () -> Making raise Refusal,
  cut : Bool,
) -> Unit raise Refusal {
  let far = build() catch {
    Refused(_) | TooLarge(..) as e => {
      let why = e.message()
      made.notices.push(OtherSideNotBuilt(why))
      return
    }
    e => raise e
  }
  let own = []
  for bead in far.beads {
    let mut twice = false
    for near in made.beads {
      if same_bead(near, bead) {
        twice = true
        break
      }
    }
    if !twice {
      own.push(bead)
    }
  }
  if own.is_empty() && !far.beads.is_empty() {
    made.notices.push(
      OtherSideNotBuilt(
        "the other side found here is the arrow side's corner again: these parts have no other side to weld here",
      ),
    )
    return
  }
  let near = made.beads.copy()
  for bead in own {
    let mut left = Some(bead)
    if cut {
      for one in near {
        guard left is Some(whole) else { break }
        left = combined(whole, one, Difference)
      }
    }
    if left is Some(left) {
      made.beads.push(left)
    }
  }
  made.notices.append(far.notices)
}

///|
fn same_bead(a : Part, b : Part) -> Bool raise Refusal {
  let close = (p : Vec3, q : Vec3) => {
    (p.x - q.x).abs() < 1.0e-6 &&
    (p.y - q.y).abs() < 1.0e-6 &&
    (p.z - q.z).abs() < 1.0e-6
  }
  let (lo, hi) = a.bounds()
  let (lo2, hi2) = b.bounds()
  if !close(lo, lo2) || !close(hi, hi2) {
    return false
  }
  let (u, v) = (a.volume(), b.volume())
  (u - v).abs() <= 1.0e-6 * u.abs().max(v.abs()).max(1.0)
}
