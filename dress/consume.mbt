// The plan is that of solidcore-blend's blend/consume.rs and solidcore-ops's blend/consume.rs: a
// blend wider than a flat strip with two or more of its edges picked is the blend of the body
// with that strip taken out, its neighbours run on to meet, where that lies in the body as it
// was. New in this port: only strips between two parallel picked edges are taken out, and the
// building is this package's own.

///|
/// How long, in blend sizes, an edge of such a strip that is not picked may be.
const ACROSS : Double = 4.0

///|
fn blend_consuming(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let strips : Array[Strip] = []
  let mut size : Double? = None
  for c in cuts {
    let s = strip_of(draft, c.0, c.1, c.2, None)
    let own = match c.2 {
      Round(r) => r
      Flat(a, b) => if a == b { a } else { raise too_large() }
    }
    guard !s.concave &&
      s.arc is None &&
      s.bent is None &&
      (size is None || size == Some(own)) else {
      raise too_large()
    }
    size = Some(own)
    strips.push(s)
  }
  guard size is Some(size) else { raise too_large() }
  let picked = strips.map(s => s.edge)
  let dead = Array::make(draft.faces.length(), false)
  let flats : Map[Int32, (Int32, Int32)] = Map([])
  // the edges that are gone with the strips, and the one that is left of each two
  let gone : Array[Int32] = []
  for i, f in draft.faces {
    guard f.loops is [ring] && f.surface is Plane(..) else { continue }
    let on = ring.filter(q => picked.contains(q.edge)).map(q => q.edge)
    if on.length() < 2 {
      continue
    }
    // every vertex ends a picked edge, and what is not picked is short
    let ends : Array[Int32] = []
    for e in on {
      let v = at(draft.edges, e).ends
      ends.append([v.0, v.1])
    }
    let mut taken = true
    for q in ring {
      let e = at(draft.edges, q.edge)
      if !on.contains(q.edge) {
        let across = (at(draft.vertices, e.ends.0).point -
        at(draft.vertices, e.ends.1).point).len()
        taken = taken &&
          ends.contains(e.ends.0) &&
          ends.contains(e.ends.1) &&
          across <= ACROSS * size
      }
    }
    if !taken {
      continue
    }
    let mut pair : (Int32, Int32)? = None
    for a in strips {
      for b in strips {
        if a.edge < b.edge &&
          on.contains(a.edge) &&
          on.contains(b.edge) &&
          a.d.cross(b.d).len() <= 1.0e-9 {
          guard pair is None else { raise too_large() }
          pair = Some((a.edge, b.edge))
        }
      }
    }
    guard pair is Some(pair) && ring.length() == 4 else { raise too_large() }
    guard !gone.contains(pair.0) && !gone.contains(pair.1) else {
      raise too_large()
    }
    dead[i] = true
    flats[i] = pair
    gone.append(on)
  }
  guard dead.contains(true) else { raise too_large() }
  let sharp = draft.without(dead, flats)
  let live : Array[Int32] = []
  for i, d in dead {
    if !d {
      live.push(i)
    }
  }
  let whole = {
    ..sharp,
    faces: live.map(i => { ..sharp.faces[i], from: Operand(i), }),
  }.checked(_ => true)
  let healed = Draft::hollow(whole.body)
  // the picked edges on the healed body: by a point of each
  let again : Array[(Int32, Int32, Cut)] = []
  let old : Array[Int32] = []
  for s in strips {
    if !sharp.faces.any(f => f.loops.any(l => l.any(q => q.edge == s.edge))) {
      continue
    }
    let point = at(sharp.edges, s.edge).middle()
    let mut found : Int32? = None
    for i, e in healed.edges {
      if e.curve is Line(..) && e.distance(point) < 1.0e-9 {
        guard found is None else { raise too_large() }
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise too_large() }
    again.push((s.pick, edge, s.cut))
    old.push(s.edge)
  }
  // all that the healing added is taken off again: the blend of the edge a strip became lies
  // behind the strip's plane
  for i, pair in flats {
    let (o, n) = draft.flat_face(i)
    guard place_of(old, e => e == pair.0 || e == pair.1) is Some(k) else {
      raise too_large()
    }
    let (_, edge, cut) = at(again, k)
    let s = strip_of(healed, 0, edge, cut, None)
    let clear = match cut {
      Round(r) => (s.start + s.center - o).dot(n) <= -r
      Flat(_, _) =>
        (s.start + s.into.0.scale(s.back.0) - o).dot(n) <= 0.0 &&
        (s.start + s.into.1.scale(s.back.1) - o).dot(n) <= 0.0
    }
    guard !s.concave && clear else { raise too_large() }
  }
  let made = blend_edges(whole.body, again, warning)
  let faces : Array[FaceFrom] = []
  for f in made.faces {
    faces.push(
      match f {
        Operand(i) => at(whole.faces, i)
        Blend(edge~, pick~) => {
          guard place_of(again, c => c.1 == edge) is Some(k) else {
            raise Broken("a blend of no edge")
          }
          Blend(edge=at(old, k), pick~)
        }
        Corner(v) => {
          // the vertex of the body as it was that the ends of its edges come from
          let p = at(healed.vertices, v).point
          let mut near = 0
          for i, q in draft.vertices {
            if (q.point - p).len() < (at(draft.vertices, near).point - p).len() {
              near = i
            }
          }
          Corner(near)
        }
        f => f
      },
    )
  }
  { ..made, faces, }
}
