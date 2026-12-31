// New in this port, not ported: chamfers of edges with a rib or a block on the flat face beside
// them that runs on to that face's outline, so that it is no post of its own (islands.mbt has
// those). SolidCraft leaves such a one hanging over the chamfer, its underside in the face's plane,
// as it does a post with flat sides; here what stands on the plane is taken off, the edges
// chamfered, and it is put back.

///|
/// The chamfers `cuts` made by `blend` under what stands on the flat face beside them.
fn blend_under_ribs(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a chamfer beside no rib")
  let draft = Draft::hollow(body)
  let found : Array[(Int32, Array[Int32])] = []
  for f, face in draft.faces {
    guard face.surface is Plane(..) else { continue }
    for l in face.loops {
      guard cuts.iter().all(c => l.iter().any(q => q.edge == c.1)) else {
        continue
      }
      let feet = draft.rib_feet(f, l, cuts)
      if !feet.is_empty() {
        guard found.iter().all(g => g.0 != f) else { raise no() }
        found.push((f, feet))
      }
    }
  }
  match found {
    [] => raise no()
    [(top, feet)] => under_ribs_on(body, draft, top, feet, cuts, warning, blend)
    [(top, feet), (next, more), ..] =>
      // ribs on both faces: off one, and `blend` finds those on the other
      under_ribs_on(body, draft, top, feet, cuts, warning, blend) catch {
        Refused(why) => raise Refused(why)
        _ => under_ribs_on(body, draft, next, more, cuts, warning, blend)
      }
  }
}

///|
/// The chamfers `cuts` under the ribs whose feet on the flat face `top` are `feet`.
fn under_ribs_on(
  body : @brep.Brep,
  draft : Draft,
  top : Int32,
  feet : Array[Int32],
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a chamfer beside no rib")
  let (low, high) = parts_at(body, draft, top)
  // the ribs come off; posts of their own stay
  let mut low = low
  let mut ribs : (@brep.Brep, Array[ToolFace])? = None
  let lumps = @boolean.lumps(high.0) catch {
    e => raise NotCovered(e.message())
  }
  let joined = (
    a : (@brep.Brep, Array[ToolFace]),
    b : (@brep.Brep, Array[ToolFace]),
  ) => {
    let (whole, from) = combined(a.0, b.0, Union)
    let kinds : Array[ToolFace] = []
    for o in from {
      kinds.push(
        match o {
          [(0, i), ..] => at(a.1, i)
          [(_, i), ..] => at(b.1, i)
          _ => raise Broken("a face of no origin")
        },
      )
    }
    (whole, kinds)
  }
  let feet = feet.map(e => at(draft.edges, e).middle())
  for lump in lumps {
    let kinds : Array[ToolFace] = []
    for f in lump.faces {
      kinds.push(at(high.1, f))
    }
    let one = (lump.brep, kinds)
    let its = Draft::hollow(lump.brep)
    if its.edges
      .iter()
      .any(e => {
        let m = e.middle()
        feet.iter().any(p => (p - m).len() < 1.0e-9)
      }) {
      ribs = match ribs {
        None => Some(one)
        Some(r) => Some(joined(r, one))
      }
    } else {
      low = joined(low, one)
    }
  }
  guard ribs is Some(ribs) else { raise no() }
  // without the ribs the edges must end where they did: the walls of a window are no ribs
  let now = Draft::hollow(low.0)
  for c in cuts {
    let e = at(draft.edges, c.1)
    let ends = (e : DEdge, d : Draft) => {
      (at(d.vertices, e.ends.0).point, at(d.vertices, e.ends.1).point)
    }
    let (a, b) = ends(e, draft)
    let mut same = false
    for g in now.edges {
      let (p, q) = ends(g, now)
      if (g.middle() - e.middle()).len() < 1.0e-9 &&
        (
          ((p - a).len() < 1.0e-9 && (q - b).len() < 1.0e-9) ||
          ((p - b).len() < 1.0e-9 && (q - a).len() < 1.0e-9)
        ) {
        same = true
      }
    }
    guard same else { raise no() }
  }
  blend_on_part(cuts, warning, draft, low, ribs, blend)
}

///|
/// The feet of the walls that stand on the flat face `f` along its outline `outline`, if any is
/// nearer to the edges `cuts` than those are chamfered: flat ones alone, or the chamfer is left.
fn Draft::rib_feet(
  self : Draft,
  f : Int32,
  outline : Array[DUse],
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Int32] raise DressError {
  let feet : Array[Int32] = []
  let mut found = false
  for q in outline {
    let i = q.edge
    guard self.convex(i) == Some(false) else { continue }
    feet.push(i)
    let ends = at(self.edges, i).ends
    let points = self.loop_points([q], 16)
    points.push(at(self.vertices, ends.0).point)
    points.push(at(self.vertices, ends.1).point)
    for c in cuts {
      guard c.2 is Flat(a, b) && self.convex(c.1) == Some(true) else {
        raise NotCovered("a rib beside a round")
      }
      let e = at(self.edges, c.1)
      // its width on this face
      let wide = if self.edge_faces(c.1).0 == f { a } else { b }
      let mut near = @double.infinity
      for p in points {
        near = fmin(near, e.nearest(p))
      }
      guard (near - wide).abs() > 1.0e-3 * wide else {
        raise NotCovered("a rib that ends where a chamfer does")
      }
      if near < wide {
        guard at(self.edges, i).curve is Line(..) else {
          raise NotCovered("a round wall beside a chamfer")
        }
        found = true
      }
    }
  }
  guard found else { return [] }
  self.ribs_at_ends(f, outline.map(q => q.edge), feet, cuts)
  feet
}

///|
/// The original's refusal of a chamfer whose edge ends at a wall that a rib nearer than the
/// chamfer is wide stands flush with, the flat face going on along that wall behind the rib.
fn Draft::ribs_at_ends(
  self : Draft,
  f : Int32,
  outline : Array[Int32],
  feet : Array[Int32],
  cuts : Array[(Int32, Int32, Cut)],
) -> Unit raise DressError {
  let beyond = (e : Int32) => {
    let (a, b) = self.edge_faces(e)
    if a == f {
      b
    } else {
      a
    }
  }
  for c in cuts {
    let e = at(self.edges, c.1)
    for v in [e.ends.0, e.ends.1] {
      for i in outline {
        let ends = at(self.edges, i).ends
        guard i != c.1 && (ends.0 == v || ends.1 == v) else { continue }
        let wall = beyond(i)
        let mut again = false
        for k in outline {
          if k != i && beyond(k) == wall {
            again = true
          }
        }
        guard again else { continue }
        let mut near = @double.infinity
        let mut far = 0.0
        for k in feet {
          let ends = at(self.edges, k).ends
          for w in [ends.0, ends.1] {
            let d = e.nearest(at(self.vertices, w).point)
            near = fmin(near, d)
            far = fmax(far, d)
          }
        }
        let (a, b) = match c.2 {
          Flat(a, b) => (a, b)
          Round(r) => (r, r)
        }
        guard near < a else { continue }
        // (the largest is known with that rib alone)
        guard cuts.length() == 1 && a == b && feet.length() == 3 else {
          raise NotCovered("a rib flush with the wall a chamfer ends at")
        }
        let place = if far < a {
          let p = e.middle()
          ", at the edge at (\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)})"
        } else {
          ""
        }
        raise Refused(
          "the chamfer is larger than the faces beside its edges allow\{place}; the largest distance that fits is \{trimmed_mm(near)} mm",
        )
      }
    }
  }
}

///|
/// The original's refusal of a chamfer that ends on a round post which stands less deep in the
/// body than the chamfer goes there, where a rib stands on the same flat face along its outline,
/// and of one that takes the whole foot of a post and reaches a rib or a step on either face.
/// (Without a rib it carries the post down. Asked of SolidCraft's app with ribs, blocks, notches,
/// pockets, steps and posts at 20 places.)
fn pins_beside_ribs(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
) -> String? raise DressError {
  guard cuts is [(_, edge, Flat(a, b))] && a == b else { return None }
  let draft = Draft::hollow(body)
  let e = at(draft.edges, edge)
  guard e.curve is Line(..) && draft.convex(edge) == Some(true) else {
    return None
  }
  let faces = draft.edge_faces(edge)
  guard at(draft.faces, faces.0).surface is Plane(..) &&
    at(draft.faces, faces.1).surface is Plane(..) &&
    draft.flat_face(faces.0).1.dot(draft.flat_face(faces.1).1).abs() < 1.0e-9 else {
    return None
  }
  // how near the nearest rib is, and where each post ends
  let mut rib = @double.infinity
  let ends : Array[Double] = []
  // of each pin beside a rib: where it begins and ends, and how deep it stands
  let pins : Array[(Double, Double, Double)] = []
  for f in [faces.0, faces.1] {
    let loops = at(draft.faces, f).loops
    let mut ribs = false
    for l in loops {
      guard l.iter().any(q => q.edge == edge) else { continue }
      for q in l {
        if draft.convex(q.edge) == Some(false) {
          ribs = true
          for p in draft.loop_points([q], 1) {
            rib = fmin(rib, e.nearest(p))
          }
          rib = fmin(rib, e.nearest(at(draft.vertices, q.end(draft)).point))
        }
      }
    }
    for k, l in loops {
      let mut post = true
      let mut round = true
      for q in l {
        post = post && draft.convex(q.edge) == Some(false)
        round = round && at(draft.edges, q.edge).curve is Circle(..)
      }
      guard post else { continue }
      if round &&
        at(draft.edges, at(l, 0).edge).curve is Circle(frame~, radius~) {
        let middle = e.nearest(frame.origin)
        ends.push(middle + radius)
        if ribs {
          guard draft.sunk(f, k) is Some(sunk) && sunk > 0.0 else {
            return None
          }
          pins.push((middle - radius, middle + radius, sunk))
        }
      } else {
        let mut far = 0.0
        for p in draft.loop_points(l, 32) {
          far = fmax(far, e.nearest(p))
        }
        ends.push(far)
      }
    }
  }
  let short = (d : Double) => {
    pins.iter().any(p => d > p.0 + 1.0e-9 && d < p.1 && d - p.0 > p.2 + 1.0e-9)
  }
  let taken = (d : Double) => {
    d > rib + 1.0e-9 && ends.iter().any(x => d >= x - 1.0e-9)
  }
  guard short(a) || taken(a) else { return None }
  let found = largest_that_fits(a, None, d => {
    if short(d) || taken(d) {
      Err(None)
    } else {
      Ok(())
    }
  })
  guard found is Some((largest, _)) else { return None }
  let place = if short(a) {
    let p = e.middle()
    ", at the edge at (\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)}): the blend runs off a face into the material"
  } else {
    ""
  }
  Some(
    "the chamfer is larger than the faces beside its edges allow\{place}; the largest distance that fits is \{trimmed_mm(largest)} mm",
  )
}
