// New in this port, not ported: a picked edge that a larger round takes away whole. The original
// says so in `removed_note` of crates/doc/src/eval.rs, but which edge that is its engine settles,
// whose source isn't there; the rule here is what SolidCraft's own app does on some 250 designs:
// where the round of one picked edge alone runs over an edge at its end that isn't picked, and
// takes it away whole, that round is built first, and the picks it takes away with it are left
// out. The others round what is left of their edges.

///|
const REMOVED_PICK : String = "an edge that a larger round of the same feature may remove"

///|
/// Whether nothing of `edge` of `was` is an edge of this body.
fn Draft::lost(
  self : Draft,
  was : Draft,
  edge : Int32,
) -> Bool raise DressError {
  let e = at(was.edges, edge)
  let (t0, t1) = e.interval
  // (not at its very ends: a round that just reaches its end runs along it there)
  for s in [0.03, 0.1, 0.3, 0.5, 0.7, 0.9, 0.97] {
    let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t0 + (t1 - t0) * s)
    let near = 1.0e-7 * (1.0 + p.len())
    for f in self.edges {
      if f.distance(p) < near {
        return false
      }
    }
  }
  true
}

///|
/// How far from a sharp straight edge between flat faces a round of radius `r` reaches.
fn Draft::reach_of(
  self : Draft,
  edge : Int32,
  r : Double,
) -> Double? raise DressError {
  let e = at(self.edges, edge)
  guard e.curve is Line(..) && self.faces_of(edge) is [f, g] && f != g else {
    return None
  }
  guard at(self.faces, f).surface is Plane(..) &&
    at(self.faces, g).surface is Plane(..) else {
    return None
  }
  let (m, n) = (self.normal_of(f, edge), self.normal_of(g, edge))
  Some(r * @det.tan(@det.atan2(m.cross(n).len(), m.dot(n)) / 2.0))
}

///|
/// The far end of `edge` from the vertex it shares with `other`, that vertex, and the way there.
fn Draft::away(
  self : Draft,
  edge : Int32,
  other : Int32,
) -> (Int32, Int32)? raise DressError {
  let (a, b) = at(self.edges, edge).ends
  let (c, d) = at(self.edges, other).ends
  if a == b || c == d {
    None
  } else if a == c || a == d {
    Some((b, a))
  } else if b == c || b == d {
    Some((a, b))
  } else {
    None
  }
}

///|
/// The round of `picked` edges, one of which takes another away: `None` where none does. Where one
/// may, and that isn't as in the rule above, it isn't covered.
fn round_removing(
  body : @brep.Brep,
  draft : Draft,
  points : Array[@values.Vec3],
  picked : Array[(Int32, Int32)],
  r : Double,
  warning : String,
) -> Dressed? raise DressError {
  let is_picked = (i : Int32) => picked.iter().any(p => p.1 == i)
  let ends_at = (v : Int32, but : Int32) => {
    picked
    .iter()
    .any(p => {
      p.1 != but &&
      (match draft.edges.get(p.1) {
        Some(e) => e.ends.0 == v || e.ends.1 == v
        None => false
      })
    })
  }
  let first : Array[(Int32, Int32)] = []
  let gone : Array[(Int32, Int32)] = []
  let mut alone : Dressed? = None
  for f in picked {
    // (of ridges: nothing of the kind is known of valleys)
    guard draft.convex(f.1) is Some(true) &&
      draft.reach_of(f.1, r) is Some(reach) else {
      continue
    }
    let e = at(draft.edges, f.1)
    let from = at(draft.vertices, e.ends.0).point
    let way = unit_of(at(draft.vertices, e.ends.1).point - from)
    let mine : Array[(Int32, Int32)] = []
    // whether one is as long as the round reaches, with another round at its end
    let mut just = false
    let mut unsure = false
    for g in picked {
      guard g.1 != f.1 && draft.away(g.1, f.1) is Some((far, met)) else {
        continue
      }
      guard draft.convex(g.1) is Some(true) && draft.reach_of(g.1, r) is Some(_) else {
        continue
      }
      let q = at(draft.vertices, far).point - from
      let off = q.cross(way).len()
      guard off < reach + 1.0e-6 * (1.0 + reach) else { continue }
      // too short for the rounds at both of its ends: their corners meet, and it stays one blend
      if ends_at(far, g.1) {
        let long = (at(draft.vertices, far).point -
        at(draft.vertices, met).point).len()
        let along = unit_of(
          at(draft.vertices, far).point - at(draft.vertices, met).point,
        )
        // what the rounds take of it at one end, `d` the way another edge leaves that
        let taken = (d : @values.Vec3, on : @values.Vec3) => {
          let turn = PI - @det.atan2(d.cross(on).len(), d.dot(on))
          reach * @det.tan(turn / 2.0)
        }
        let leaves = (h : Int32, v : Int32) => {
          let (a, b) = at(draft.edges, h).ends
          let to = if a == v { b } else { a }
          unit_of(at(draft.vertices, to).point - at(draft.vertices, v).point)
        }
        let mut both = taken(leaves(f.1, met), along)
        let trio = [f.1, g.1]
        for h in picked {
          if h.1 != g.1 && draft.away(h.1, g.1) is Some((_, b)) && b == far {
            both += taken(leaves(h.1, far), -along)
            trio.push(h.1)
          }
        }
        if long < both * (1.0 - 1.0e-9) {
          // (but with a round of another edge no longer than it reaches the app went the other way)
          for h in picked {
            let (a, b) = at(draft.edges, h.1).ends
            if !trio.contains(h.1) &&
              (at(draft.vertices, a).point - at(draft.vertices, b).point).len() <
              reach {
              unsure = true
            }
          }
          continue
        }
        just = just || off > reach * (1.0 - 1.0e-6)
      }
      mine.push(g)
    }
    if mine.is_empty() && !unsure {
      continue
    }
    let done = blend_all(body, [(f.0, f.1, Round(r))], "", false) catch {
      _ => raise NotCovered(REMOVED_PICK)
    }
    let now = Draft::hollow(done.body)
    // does it run over an edge that isn't picked?
    let mut over = false
    for i, u in draft.edges {
      if is_picked(i) {
        continue
      }
      let far = if u.ends.0 == e.ends.0 || u.ends.0 == e.ends.1 {
        u.ends.1
      } else if u.ends.1 == e.ends.0 || u.ends.1 == e.ends.1 {
        u.ends.0
      } else {
        continue
      }
      // (between two picked edges it is their corner that takes it, in one blend)
      if ends_at(far, f.1) || !now.lost(draft, i) {
        continue
      }
      let off = (at(draft.vertices, far).point - from).cross(way).len()
      over = over || off < reach * (1.0 - 1.0e-6)
    }
    guard over else { continue }
    let taken = mine.filter(g => now.lost(draft, g.1))
    guard !unsure && !(just && !taken.is_empty()) else {
      raise NotCovered(REMOVED_PICK)
    }
    if taken.is_empty() {
      continue
    }
    gone.append(taken)
    guard first.is_empty() else { raise NotCovered(REMOVED_PICK) }
    first.push(f)
    alone = Some(done)
  }
  guard alone is Some(alone) else { return None }
  let rest = picked.filter(p => {
    !first.iter().any(q => q.1 == p.1) && !gone.iter().any(q => q.1 == p.1)
  })
  let notes = if warning == "" { [] } else { [warning] }
  gone.sort_by_key(g => g.0)
  let places : Array[String] = []
  for g in gone {
    guard points.get(g.0) is Some(p) else { raise NotCovered(REMOVED_PICK) }
    places.push("(\{shown_mm(p.x)}, \{shown_mm(p.y)}, \{shown_mm(p.z)})")
  }
  notes.push(
    if places is [one] {
      "the edge at \{one} was removed by the larger round, so it is not rounded"
    } else {
      "the edges at \{places.join(", ")} were removed by the larger round, so they are not rounded"
    },
  )
  let warning = notes.join("; ")
  if rest.is_empty() {
    return Some({ ..alone, warning, })
  }
  // the others round what is left of their edges
  let now = Draft::hollow(alone.body)
  let cuts : Array[(Int32, Int32, Cut)] = []
  let was : Array[Int32] = []
  for p in rest {
    let old = at(draft.edges, p.1)
    let mut left : Int32? = None
    for i, e in now.edges {
      let m = e.middle()
      if old.distance(m) < 1.0e-9 * (1.0 + m.len()) {
        guard left is None else { raise NotCovered(REMOVED_PICK) }
        left = Some(i)
      }
    }
    guard left is Some(i) else { raise NotCovered(REMOVED_PICK) }
    cuts.push((p.0, i, Round(r)))
    was.push(p.1)
  }
  let next = blend_all(alone.body, cuts, "", false) catch {
    _ => raise NotCovered(REMOVED_PICK)
  }
  guard next.warning == "" else { raise NotCovered(REMOVED_PICK) }
  let names : Array[FaceFrom] = []
  for from in next.faces {
    names.push(
      match from {
        Operand(i) => at(alone.faces, i)
        Blend(edge~, pick~) => {
          guard place_of(cuts, c => c.1 == edge) is Some(k) else {
            raise NotCovered(REMOVED_PICK)
          }
          Blend(edge=at(was, k), pick~)
        }
        _ => raise NotCovered(REMOVED_PICK)
      },
    )
  }
  Some({ ..next, faces: names, warning, })
}
