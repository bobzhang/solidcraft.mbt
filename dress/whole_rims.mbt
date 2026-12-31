// New in this port, not ported: circles that a boolean left in several arcs between the same two
// faces, made one edge each where a blend of the arcs isn't covered. The original blends the
// pieces one by one to the same body, its bands in as many pieces.

///|
/// The body with the arcs of each circle among its edges `picked` made one; what became of its
/// faces, and None where there are none such. Only between surfaces that are of revolution or flat:
/// beside a free wall it matters to the original how many pieces a rim has (`kept_beside_another`).
fn Draft::with_whole_rims(
  self : Draft,
  picked : Array[Int32],
) -> Dressed? raise DressError {
  let out = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  let left : Array[Int32] = []
  for e in picked {
    if !left.contains(e) && at(self.edges, e).curve is Circle(..) {
      left.push(e)
    }
  }
  // how many edges end at each vertex
  let count : Array[Int32] = self.vertices.map(_ => 0)
  let seen = self.edges.map(_ => false)
  for f in self.faces {
    for l in f.loops {
      for q in l {
        if !at(seen, q.edge) {
          seen[q.edge] = true
          let (a, b) = at(self.edges, q.edge).ends
          count[a] = at(count, a) + 1
          count[b] = at(count, b) + 1
        }
      }
    }
  }
  let simple = (f : Int32) => {
    self.faces.get(f)
    is Some(
      {
        surface: Plane(..)
        | Cylinder(..)
        | Cone(..)
        | Sphere(..)
        | Torus(..),
        ..
      },
    )
  }
  let pair = (e : Int32) => {
    let (a, b) = out.edge_faces(e)
    if a < b {
      (a, b)
    } else {
      (b, a)
    }
  }
  let mut any = false
  let mut i = 0
  while left.get(i) is Some(a) {
    let faces = pair(a)
    let mut found : (Int32, Int32)? = None
    if faces.0 != faces.1 && simple(faces.0) && simple(faces.1) {
      for b in left {
        guard b != a && pair(b) == faces else { continue }
        let (p, q) = at(out.edges, a).ends
        let (r, s) = at(out.edges, b).ends
        for v in [p, q] {
          guard (v == r || v == s) && at(count, v) == 2 else { continue }
          let done = out.append_edge(a, b, about=v) catch {
            NotCovered(_) => false
            e => raise e
          }
          if done {
            found = Some((a, b))
            break
          }
        }
        if found is Some(_) {
          break
        }
      }
    }
    match found {
      Some((one, gone)) => {
        any = true
        left[i] = one
        let keep = left[:].iter().filter(e => e != gone).to_array()
        left.clear()
        let once : Array[Int32] = []
        for e in keep {
          if !once.contains(e) {
            once.push(e)
          }
        }
        left.append(once)
        i = 0
      }
      None => i += 1
    }
  }
  guard any else { return None }
  Some(out.finish())
}

///|
/// The picked edges, with those that carry them on where `chained`.
fn edge_picks(
  draft : Draft,
  picks : EdgePicks,
  names : Array[String],
  allow_nearest : Bool,
  chained : Bool,
) -> Array[Int32] raise DressError {
  let (picked, _) = resolve_edges(draft, picks, names, allow_nearest, chained)
  if chained {
    chain_of(draft, picked).map(e => e.1)
  } else {
    draft.over_seams(picked.map(e => e.1))
  }
}

///|
/// The edges `picked` one by one, with the other arcs of a circle where it closes over the seam of
/// its wall. As the original's app has it: an arc goes on over the vertex of a seam and ends at one
/// that a tool left on the rim, so a rim with one of these is blended all round and one with more
/// only between two of them (which stays refused here, no arc being joined).
fn Draft::over_seams(
  self : Draft,
  picked : Array[Int32],
) -> Array[Int32] raise DressError {
  // the vertices where a face's own seam ends
  let seams : Array[Int32] = []
  for f in self.faces {
    if f.own_seam() is Some(q) {
      let (a, b) = at(self.edges, q.edge).ends
      seams.push(a)
      seams.push(b)
    }
  }
  let out = picked.copy()
  for first in picked {
    guard at(self.edges, first).curve is Circle(..) else { continue }
    let (a, b) = self.edge_faces(first)
    let run = [first]
    let mut next = 0
    while run.get(next) is Some(e) {
      next += 1
      let ends = at(self.edges, e).ends
      for v in [ends.0, ends.1] {
        guard seams.contains(v) else { continue }
        for k, o in self.edges {
          if !run.contains(k) &&
            (o.ends.0 == v || o.ends.1 == v) &&
            one_circle(at(self.edges, e).curve, o.curve) {
            let (c, d) = self.edge_faces(k)
            if (a == c && b == d) || (a == d && b == c) {
              run.push(k)
            }
          }
        }
      }
    }
    // a ring: every vertex is the end of two of them
    let ends : Array[Int32] = []
    for e in run {
      let (v, w) = at(self.edges, e).ends
      ends.push(v)
      ends.push(w)
    }
    if ends.iter().all(v => ends.iter().filter(w => w == v).count() == 2) {
      for e in run {
        if !out.contains(e) {
          out.push(e)
        }
      }
    }
  }
  out
}

///|
/// What `blend` makes of the body with its picked circles whole, in terms of the body as it is.
/// Raises `refused` where that comes to nothing either.
fn blend_whole_rims(
  body : @brep.Brep,
  picks : EdgePicks,
  names : Array[String],
  allow_nearest : Bool,
  chained : Bool,
  refused : DressError,
  blend : (@brep.Brep, Array[String], (Int32) -> Int32?) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let whole = draft.with_whole_rims(
    edge_picks(draft, picks, names, allow_nearest, chained),
  ) catch {
    _ => raise refused
  }
  guard whole is Some(whole) else { raise refused }
  let old_face = (i : Int32) => {
    match whole.faces.get(i) {
      Some(Operand(k)) => Some(k)
      _ => None
    }
  }
  let its = if names.length() == body.faces.length() {
    whole.faces.mapi((i, _) => {
      names.get(old_face(i).unwrap_or(-1)).unwrap_or("")
    })
  } else {
    names
  }
  let made = blend(whole.body, its, k => {
    place_of(whole.faces, f => f == Operand(k))
  }) catch {
    _ => raise refused
  }
  let now = Draft::hollow(whole.body)
  let faces : Array[FaceFrom] = []
  for f in made.faces {
    faces.push(
      match f {
        Operand(i) => {
          guard old_face(i) is Some(k) else { raise refused }
          Operand(k)
        }
        Blend(edge~, pick~) => {
          let e = at(now.edges, edge)
          let mut old : Int32? = None
          for k, o in draft.edges {
            if e.nearest(o.middle()) < 1.0e-7 {
              old = Some(k)
              break
            }
          }
          guard old is Some(edge) else { raise refused }
          Blend(edge~, pick~)
        }
        Corner(v) => {
          let p = at(now.vertices, v).point
          guard place_of(draft.vertices, o => (o.point - p).len() < 1.0e-9)
            is Some(v) else {
            raise refused
          }
          Corner(v)
        }
        _ => raise refused
      },
    )
  }
  let touches = edge_picks(draft, picks, names, allow_nearest, chained)
    .iter()
    .any(e => draft.touches_another_shell(e)) catch {
      _ => true
    }
  let warning = if !touches {
    made.warning
  } else if made.warning == "" {
    TOUCHING_RIM_NOTE
  } else {
    made.warning + "; " + TOUCHING_RIM_NOTE
  }
  { ..made, faces, warning, }
}

///|
/// Its app makes such a chamfer and then can't write the body down; what it takes off here is the
/// ring that the cone's own sizes give.
const TOUCHING_RIM_NOTE : String = "SolidCraft may refuse this chamfer, whose edge touches another wall of the body"

///|
/// Whether the circle `edge` touches, from within, a flat face that no edge joins to its own faces:
/// a cavity as wide as the body around it.
fn Draft::touches_another_shell(
  self : Draft,
  edge : Int32,
) -> Bool raise DressError {
  guard at(self.edges, edge).curve is Circle(frame~, radius~) else {
    return false
  }
  let axis = unit_of(frame.x_axis.cross(frame.y_axis))
  let (own, _) = self.edge_faces(edge)
  for shell in self.shells() {
    if shell.contains(own) {
      continue
    }
    for f in shell {
      guard at(self.faces, f).surface is Plane(..) else { continue }
      let (origin, n) = self.flat_face(f)
      let far = (frame.origin - origin).dot(n).abs()
      let along = n.dot(axis)
      let reach = radius * fmax(1.0 - along * along, 0.0).sqrt()
      if reach > 0.0 && (far - reach).abs() < 1.0e-6 {
        return true
      }
    }
  }
  false
}
