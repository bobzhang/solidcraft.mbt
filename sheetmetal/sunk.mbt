// The recesses and countersinks of a body Recognize reads as sheet metal, from either face of a
// panel: what `onto_panels` of crates/doc/src/sheet_surface_cuts.rs reads of them.

///|
/// What is sunk into a flat panel and not through it, in the panel's chart.
#derive(@debug.Debug)
pub(all) struct Recess {
  panel : Int32
  /// Opens from the panel's other face, the one a thickness into the material.
  far : Bool
  shape : RecessShape
  /// From the face it opens from.
  depth : Double
  /// The sheet's.
  thickness : Double
}

///|
#derive(@debug.Debug)
pub(all) enum RecessShape {
  /// Square walls down to a flat floor.
  Flat(@values.Region2)
  /// A cone narrowing from its radius at the face to that at its depth.
  Countersink(centre~ : @values.Vec2, radius~ : Double, end~ : Double)
}

///|
/// What an inner loop of a flat face opens onto short of the sheet's other face.
priv struct Opening {
  /// Halfway along the loop's first edge, in the face's chart.
  rim : @values.Vec2
  /// The walls and floors.
  own : Array[Int32]
  /// In the face's chart, each with its depth.
  shapes : Array[(RecessShape, Double)]
  /// What goes on through the sheet, in the face's chart.
  through : Array[@values.Loop2]
  /// Why it can't be read.
  why : String?
}

///|
/// The loop of `loops` that the point `p` is on.
fn loop_at(
  loops : Array[@values.Loop2],
  p : @values.Vec2,
  tol : Double,
) -> Int32? {
  loops.search_by(l => l.segs.any(s => on_edge(s, p, tol)))
}

///|
/// The openings of face `f` that don't run straight through a sheet `t` thick.
fn Skins::openings(
  self : Skins,
  f : Int32,
  t : Double,
) -> Array[Opening] raise SheetError {
  let out : Array[Opening] = []
  guard at(self.skins, f) is Plain(own) else { return out }
  let (near, wide) = (self.tol * 10.0, self.tol * 100.0)
  let back = own.place.inverse()
  let on_chart = (p : @values.Vec3) => {
    let q = back.point(p)
    v2(q.x, q.y)
  }
  // The faces beyond a loop's edges, seen from face `g`.
  let beyond = (g : Int32, edges : Array[@brep.OrientedEdge]) => {
    edges.filter_map(u => {
      match self.pairs.get(u.edge) {
        Some(Some((x, y))) => Some(if x == g { y } else { x })
        _ => None
      }
    })
  }
  for l in at(self.body.faces, f).loops {
    guard l is Edges(edges~) && edges.get(0) is Some(u) else { continue }
    let rim = on_chart(at(self.rims, u.edge).point(0.5))
    if loop_at([own.region.outer], rim, wide) is Some(_) {
      continue
    }
    let seen = [f]
    let walls = []
    let levels = []
    let queue = beyond(f, edges)
    let mut head = 0
    while head < queue.length() {
      let g = at(queue, head)
      head += 1
      if seen.contains(g) {
        continue
      }
      seen.push(g)
      match self.level(f, g) {
        Some((depth, same)) => {
          levels.push((g, depth, same))
          // On from a floor to what goes down from it.
          if same && depth > near {
            for x in at(self.beside, g) {
              queue.push(x.1)
            }
          }
        }
        None => {
          walls.push(g)
          for x in at(self.beside, g) {
            queue.push(x.1)
          }
        }
      }
    }
    // What stands on the face is no recess of it.
    if levels.any(x => x.1 < -near || x.1 > t + near) {
      continue
    }
    let floors = levels.filter(x => x.2 && x.1 > near)
    let rings_of = (g : Int32) => {
      let rings = []
      for x in at(self.beside, g) {
        let r = at(self.rims, x.0)
        if r.round is Some((c, _, _)) {
          rings.push((back.point(c).z, on_chart(c), c.dist(r.a)))
        }
      }
      rings
    }
    let cones = walls.filter(g => {
      at(self.body.faces, g).surface is @brep.Surface::Cone(..)
    })
    // One that opens from the other face is that one's.
    let backs = cones.filter(g => {
      let rings = rings_of(g)
      let wide = rings.fold(init=0.0, (m, x) => fmax(m, x.2))
      rings.any(x => (x.0 - t).abs() <= near && x.2 >= wide - near)
    })
    if floors.is_empty() && cones.length() == backs.length() {
      continue
    }
    let mut why = None
    let shapes = []
    let through = []
    for g in walls {
      let square = match at(self.skins, g) {
        Plain(x) => x.place.z.dot(own.place.z).abs() <= 1.0e-9
        Round(x) => x.axis.cross(own.place.z).len() <= 1.0e-9
        _ => cones.contains(g)
      }
      if !square {
        why = Some("a recess with a wall that isn't square to the sheet")
      }
    }
    // A floor reaches over what goes on down from it, and round what stands on it.
    for x in floors {
      let (g, depth, _) = x
      guard at(self.skins, g) is Plain(floor) else { continue }
      let laid = on_plane(own.place, floor)
      let holes = []
      for m in at(self.body.faces, g).loops {
        guard m is Edges(edges=inner) && inner.get(0) is Some(u) else {
          continue
        }
        let mid = on_chart(at(self.rims, u.edge).point(0.5))
        guard loop_at(laid.holes, mid, wide) is Some(k) else { continue }
        let rises = beyond(g, inner).any(w => {
          at(self.beside, w).any(x => {
            levels.any(y => y.0 == x.1 && y.1 < depth - near)
          })
        })
        if rises {
          holes.push(laid.holes[k])
        }
      }
      shapes.push((RecessShape::Flat({ outer: laid.outer, holes, }), depth))
    }
    for g in cones {
      if backs.contains(g) {
        continue
      }
      guard at(self.body.faces, g).surface is @brep.Surface::Cone(frame~, ..) else {
        continue
      }
      let axis = frame.x_axis.cross(frame.y_axis)
      if at(self.beside, g).any(x => {
          !(self.rims.get(x.0) is Some({ known: true, .. }))
        }) {
        why = Some("a countersink cut by a face")
      }
      let rings = rings_of(g)
      let mouth = rings.filter(x => x.0.abs() <= near)
      let end = rings.filter(x => x.0 > near)
      match (mouth, end) {
        ([a, ..], [b, ..]) if axis.cross(own.place.z).len() <= 1.0e-9 &&
          a.2 > b.2 &&
          rings.all(x => {
            let y = if x.0.abs() <= near { a } else { b }
            (x.0 - y.0).abs() <= near && (x.2 - y.2).abs() <= near
          }) =>
          // Both halves of a cone are one.
          if !shapes.any(x => {
              x.0 is Countersink(centre~, ..) && centre.dist2(a.1) <= near
            }) {
            shapes.push(
              (
                RecessShape::Countersink(centre=a.1, radius=a.2, end=b.2),
                fmin(b.0, t),
              ),
            )
          }
        _ => why = Some("a cone that is no countersink")
      }
    }
    // Where what goes down meets a face that faces back.
    for x in levels {
      let (g, _, same) = x
      if same {
        continue
      }
      guard at(self.skins, g) is Plain(other) else { continue }
      let laid = on_plane(own.place, other)
      for m in at(self.body.faces, g).loops {
        guard m is Edges(edges=inner) && inner.get(0) is Some(u) else {
          continue
        }
        if !beyond(g, inner).any(w => walls.contains(w)) {
          continue
        }
        let mid = on_chart(at(self.rims, u.edge).point(0.5))
        match loop_at(laid.holes, mid, wide) {
          Some(k) => through.push(laid.holes[k])
          None => why = Some("a recess that reaches the sheet's edge")
        }
      }
    }
    out.push({
      rim,
      own: [..walls, ..floors.map(x => x.0)],
      shapes,
      through,
      why,
    })
  }
  out
}

///|
/// `r` of the chart `from` in the chart `to`, the plane a thickness from it.
fn relaid(
  r : @values.Region2,
  from : @geom.Rigid3,
  to : @geom.Rigid3,
) -> @values.Region2 {
  on_plane(to, { place: from, region: r, beyond: [], })
}
