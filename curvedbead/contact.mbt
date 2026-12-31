// The edges of one part that lie on another, found from a weld's picks. Ported from
// `crates/feature-weld/src/weld_build/contact.rs`.

///|
/// A picked edge or face of a part.
pub(all) struct Pick {
  part : Int32
  index : Int32
  edge : Bool
}

///|
/// An edge of a part lying on another part along all its length.
priv struct ContactEdge {
  part : Int32
  edge : Int32
  on : Int32
}

///|
/// Whether two edges are the same trim, in either direction.
fn same_trim(a : Body, i : Int32, b : Body, j : Int32) -> Bool {
  guard a.curve(i) is Some(a) && b.curve(j) is Some(b) else { return false }
  let ((s, t), (u, v)) = (a.interval, b.interval)
  let along = (reverse : Bool) => {
    for k in 0..<=4 {
      let f = k.to_double() / 4.0
      let g = if reverse { 1.0 - f } else { f }
      guard a.point(s + f * (t - s)) is Some(p) &&
        b.point(u + g * (v - u)) is Some(q) &&
        (p - q).len() <= TOUCH else {
        return false
      }
    }
    true
  }
  along(false) || along(true)
}

///|
/// The contact edge an edge of a part is, and whether it or what it lies between is curved. The
/// part under its middle is the one it lies on; to either side it may lie on another where it
/// crosses a joint between parts. `selected`: the face it has to lie on somewhere.
fn contact(
  parts : Array[Body],
  part : Int32,
  edge : Int32,
  selected : (Int32, Int32)?,
) -> (ContactEdge, Bool)? {
  let body = parts[part]
  guard body.beside(edge) is Some(faces) && body.curve(edge) is Some(curve) else {
    return None
  }
  let (a, b) = curve.interval
  guard curve.point(a + (b - a) * 0.25) is Some(quarter) &&
    curve.point(a + (b - a) * 0.5) is Some(middle) &&
    curve.point(a + (b - a) * 0.75) is Some(three_quarters) else {
    return None
  }
  let on_selected = (p : Vec3) => {
    match selected {
      Some((other, face)) if parts[other].off_face(face, p, TOUCH) is Some(_) =>
        Some((0.0, other, face))
      _ => None
    }
  }
  // a picked face holds the pick; it isn't carried on across empty space
  if selected is Some(_) &&
    [middle, quarter, three_quarters].all(p => on_selected(p) is None) {
    return None
  }
  let support = (p : Vec3, ranked : Bool) => {
    if on_selected(p) is Some(hit) {
      return Some(hit)
    }
    let found : Array[(Double, Int32, Int32)] = []
    for other, body in parts {
      if other != part && body.near(p, TOUCH) is Some((d, face)) {
        found.push((d, other, face))
      }
    }
    if found.is_empty() {
      return None
    }
    let nearest = found.fold(init=@double.infinity, (d, x) => d.min(x.0))
    if ranked && found.length() > 1 {
      // another part can cover the middle of a seam and be nearer there by a hair than the one
      // the edge lies on: of those equally near, the one under more of the edge
      let tied = found.filter(x => x.0 <= nearest + 0.001)
      let covers = tied.map(x => {
        let mut n = 0
        for s in ([0.0625, 0.25, 0.75, 0.9375] : Array[Double]) {
          if curve.point(a + s * (b - a)) is Some(q) && parts[x.1].touches(q) {
            n += 1
          }
        }
        (n, x)
      })
      covers.sort_by((x, y) => {
        let by_cover = y.0.compare(x.0)
        if by_cover != 0 {
          return by_cover
        }
        let by_distance = x.1.0.compare(y.1.0)
        if by_distance != 0 {
          by_distance
        } else {
          x.1.1.compare(y.1.1)
        }
      })
      return Some(covers[0].1)
    }
    found.iter().find_first(x => x.0 == nearest)
  }
  guard support(middle, true) is Some((_, on, face)) else { return None }
  let shoulders = [support(quarter, false), support(three_quarters, false)]
  if shoulders.all(s => s is None) {
    return None
  }
  let changes = shoulders.any(s => {
    s is Some((_, p, f)) && (p != on || f != face)
  })
  let flat = (body : Body, f : Int32) => body.shape(f).surf is Some(Plane(..))
  let curved = changes ||
    !(curve.shape is Line(_, _)) ||
    !flat(parts[on], face) ||
    !flat(body, faces.0) ||
    !flat(body, faces.1)
  Some(({ part, edge, on, }, curved))
}

///|
/// The contact edges the picks name, with `all_around` every edge they run on into. `None` where
/// a pick names none, or all of them are straight edges between flat faces of two parts, which
/// another builder takes, unless `straight_too`.
fn contact_edges(
  line : Array[Pick],
  parts : Array[Body],
  all_around : Bool,
  straight_too : Bool,
) -> Array[ContactEdge]? {
  let seeds : Array[(ContactEdge, Bool)] = []
  for p in line {
    if p.edge {
      guard contact(parts, p.part, p.index, None) is Some(found) else {
        return None
      }
      seeds.push(found)
    }
  }
  let faces = line.filter(p => !p.edge)
  // faces name the joints between each two of them on different parts; a pair that meets nowhere
  // names none
  let pairs = []
  for i, a in faces {
    for b in faces[i + 1:] {
      if a.part != b.part {
        pairs.push((a, b))
      }
    }
  }
  if !faces.is_empty() && pairs.is_empty() {
    return None
  }
  let mut paired = faces.is_empty()
  for pair in pairs {
    let (a, b) = pair
    // at a cope both parts can have the same trim: the edge whose rising wall is the picked face
    // is the one
    for way in [(a, b), (b, a)] {
      let (rest, below) = way
      let top = parts[rest.part]
      let seats = parts[below.part].running_on(below.index)
      let found = []
      for edge in 0..<top.brep.edges.length() {
        guard top.beside(edge) is Some((f, g)) &&
          (f == rest.index || g == rest.index) else {
          continue
        }
        for seat in seats {
          if contact(parts, rest.part, edge, Some((below.part, seat)))
            is Some(one) {
            if contact_roots(parts, [one.0], false).any(run => {
                run.any(root => root.wall == rest.index)
              }) {
              found.push(one)
            }
            break
          }
        }
      }
      if !found.is_empty() {
        paired = true
        seeds.append(found)
        break
      }
    }
  }
  if !paired {
    return None
  }
  in_order(seeds)
  let kept : Array[(ContactEdge, Bool)] = []
  for one in seeds {
    if !(kept.last() is Some(last) &&
      last.0.part == one.0.part &&
      last.0.edge == one.0.edge) {
      kept.push(one)
    }
  }
  if all_around {
    for part, body in parts {
      let picked = kept.filter_map(one => {
        if one.0.part == part {
          Some(one.0.edge)
        } else {
          None
        }
      })
      if !picked.is_empty() {
        walk_around(parts, part, body, picked, kept)
      }
    }
  }
  in_order(kept)
  // a run that goes over from one part to another needs its beads cut at the parts even where all
  // of it is straight
  let junction = all_around &&
    kept.length() > 1 &&
    kept[0].0.part != kept[kept.length() - 1].0.part
  if straight_too || junction || kept.any(one => one.1) {
    Some(kept.map(one => one.0))
  } else {
    None
  }
}

///|
fn in_order(edges : Array[(ContactEdge, Bool)]) -> Unit {
  edges.sort_by((a, b) => {
    match a.0.part.compare(b.0.part) {
      0 => a.0.edge.compare(b.0.edge)
      c => c
    }
  })
}

///|
/// Adds every contact edge of a part that the `picked` ones run on into.
fn walk_around(
  parts : Array[Body],
  part : Int32,
  body : Body,
  picked : Array[Int32],
  found : Array[(ContactEdge, Bool)],
) -> Unit {
  let seen = Array::make(body.brep.edges.length(), false)
  for edge in picked {
    seen[edge] = true
  }
  let ends = (edge : Int32) => {
    let (v, w) = body.brep.edges[edge].vertices
    [body.brep.vertices[v].point, body.brep.vertices[w].point]
  }
  while picked.pop() is Some(edge) {
    for p in ends(edge) {
      for next in 0..<seen.length() {
        if seen[next] || ends(next).all(q => (p - q).len() > TOUCH) {
          continue
        }
        seen[next] = true
        guard contact(parts, part, next, None) is Some(one) else { continue }
        // an edge inside the contact leads through the part to its other side
        if inside_contact(body, next, p => {
            for i, other in parts {
              if i != part && other.touches(p) {
                return true
              }
            }
            false
          }) {
          continue
        }
        found.push(one)
        picked.push(next)
      }
    }
  }
}
