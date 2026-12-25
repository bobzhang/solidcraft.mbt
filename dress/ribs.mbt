// New in this port, not ported: chamfers beside a rib that stands across a flat face and begins
// within the chamfer's band, its other end in the face's outline, so that it is no island
// (islands.mbt). The original's blend executives (solidcore-blend) cut the band out below it and
// leave it hanging, as they do a boss with flat sides; here the body is cut in two along the flat
// face, the part below is blended, and what stood on it is put back.

///|
/// The body with the ridges `cuts`, all of one flat face, chamfered by `blend` on the part of it
/// below that face alone.
fn blend_under_ribs(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a chamfer without a rib across it")
  let draft = Draft::hollow(body)
  // the face with something on it, beside one of the edges at least
  let mut top : Int32? = None
  for c in cuts {
    let (a, b) = draft.edge_faces(c.1)
    guard c.2 is Flat(_, _) &&
      draft.convex(c.1) == Some(true) &&
      at(draft.edges, c.1).curve is Line(..) &&
      at(draft.faces, a).surface is Plane(..) &&
      at(draft.faces, b).surface is Plane(..) else {
      raise no()
    }
    for f in [a, b] {
      let (o, n) = draft.flat_face(f)
      if draft.vertices.iter().any(v => (v.point - o).dot(n) > 1.0e-6) {
        guard top is None || top == Some(f) else { raise no() }
        top = Some(f)
      }
    }
  }
  guard top is Some(top) else { raise no() }
  let (o, n) = draft.flat_face(top)
  let mut size = 0.0
  for v in draft.vertices {
    size = fmax(size, (v.point - o).len())
  }
  // (a wall may bulge past the corners)
  let size = 4.0 * (size + 1.0)
  let all : Array[ToolFace] = Array::makei(body.faces.length(), i => Carried(i))
  let (low, low_faces) = cut_behind(
    body,
    all,
    { point: o, normal: n, face: top, },
    o,
    size,
  )
  let (high, high_faces) = cut_behind(
    body,
    all,
    { point: o, normal: -n, face: top, },
    o,
    size,
  )
  // each foot is clear of the band, or its flat sides run over the band's end
  // (several ribs are as many bodies)
  let above = Draft::reading(high)
  let mut within = false
  for i, f in above.faces {
    guard at(high_faces, i) is Wall(_) else { continue }
    for c in cuts {
      let (a, b) = draft.edge_faces(c.1)
      guard a == top || b == top else { continue }
      let s = strip_of(draft, c.0, c.1, c.2, None)
      let (_, _, width) = s.side_values(if s.faces.0 == top { 0 } else { 2 })
      let edge = at(draft.edges, c.1)
      let slack = 1.0e-3 * width
      let mut near = @double.infinity
      for l in f.loops {
        for p in above.loop_points(l, 16) {
          near = fmin(near, edge.nearest(p))
        }
      }
      if near >= width + slack {
        continue
      }
      guard near > slack && near < width - slack && f.loops is [foot] else {
        raise NotCovered("a rib that ends where a chamfer does")
      }
      let mut crosses = false
      let mut across = false
      let mut clear = false
      for q in foot {
        let e = at(above.edges, q.edge)
        let x = edge.nearest(at(above.vertices, e.ends.0).point)
        let y = edge.nearest(at(above.vertices, e.ends.1).point)
        guard (x - width).abs() > slack && (y - width).abs() > slack else {
          raise NotCovered("a rib that ends where a chamfer does")
        }
        let middle = e.middle()
        let mut on_top = false
        for k, o in draft.edges {
          if o.nearest(middle) < 1.0e-6 {
            let (a, b) = draft.edge_faces(k)
            on_top = on_top || a == top || b == top
          }
        }
        if e.curve is Line(..) {
          // (one with both ends in the face's outline is a step, which leaves no room)
          crosses = crosses || (on_top && (x < width) != (y < width))
        } else {
          guard x < width && y < width else {
            raise NotCovered("a chamfer that ends within a round rib")
          }
        }
        across = across || !on_top
        clear = clear || (on_top && x > width && y > width)
      }
      // a side of a rib that is clear of the band is in the face's outline: beside another the
      // original finds no room. (A boss that stands free has such sides.)
      guard !(across && clear) else {
        raise NotCovered("a rib along a chamfer")
      }
      guard crosses else {
        raise NotCovered("a rib that is all within a chamfer's band")
      }
      within = true
    }
  }
  guard within else { raise no() }
  let named = (kinds : Array[ToolFace], i : Int32) => {
    match at(kinds, i) {
      Carried(f) | Wall(f) => Operand(f)
      _ => raise too_large()
    }
  }
  let now = Draft::hollow(low)
  let here : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    let middle = at(draft.edges, c.1).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if (e.middle() - middle).len() < 1.0e-9 {
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise no() }
    here.push((c.0, edge, c.2))
  }
  let made = blend(low, here) catch {
    e => {
      guard (e.is_too_large() || e.is_hidden()) && !now.has_a_round_boss() else {
        raise e
      }
      blend_past_islands(low, here, "chamfer", true, blend)
    }
  }
  let (whole, from) = combined(made.body, high, Union)
  let faces = from.map(list => {
    match list {
      [(0, i), ..] =>
        match at(made.faces, i) {
          Operand(k) => named(low_faces, k)
          Blend(edge~, pick~) => {
            guard place_of(here, h => h.1 == edge) is Some(k) else {
              raise Broken("a blend without its edge")
            }
            Blend(edge=at(cuts, k).1, pick~)
          }
          _ => raise no()
        }
      [(1, i), ..] => named(high_faces, i)
      _ => raise Broken("a face of no origin")
    }
  })
  let after = Draft::of(whole)
  let (v, _) = after.measure()
  let (v0, _) = Draft::of(made.body).measure()
  let (v1, _) = Draft::reading(high).measure()
  guard (v - v0 - v1).abs() <= 1.0e-9 * v else { raise no() }
  after.check_joined()
  whole.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: whole, faces, warning, }
}

///|
/// Whether a boss with a round wall stands in a flat face: beside a rib that hangs over a chamfer
/// the original refuses one that the chamfer ends on.
fn Draft::has_a_round_boss(self : Draft) -> Bool raise DressError {
  for i, f in self.faces {
    guard f.surface is Plane(..) else { continue }
    for k, l in f.loops {
      if l
        .iter()
        .all(q => self.edges.get(q.edge) is Some({ curve: Line(..), .. })) {
        continue
      }
      if self.island(i, k, []) is Some(island) &&
        self.island_body(island, true).measure().0 > 0.0 {
        return true
      }
    }
  }
  false
}
