// Two blends of one step at one corner, one along a ridge and one along a valley, the corner's
// third edge left sharp. Their lines on the face between them cross in a point, and on the third
// edge's line they end on different sides of the corner: one on the edge itself, the other on the
// edge run on. A face of the corner's own closes what is between: between chamfers a flat one, between
// rounds a patch (ridge_valley_patch.mbt). After the 3x2 corner of mixed convexity of
// solidcore-blend (blend/fillet_corner/topology/mixed_3x2.rs, `make_3x2_mixed_corner_topology`, and
// p3.rs, `create_corner_patch_3x2`): the convexity of the third edge says whose line crosses it.

///|
const RIDGE_AND_VALLEY : String = "a ridge and a valley blended to one corner"

///|
/// A corner closed by a face of its own.
priv struct Closing {
  vertex : Int32
  /// The face round the third edge's line where that runs on.
  face : Int32
  /// The third edge's rest up to the old vertex, and from there on the edge run on: both start at
  /// their strips' ends.
  rest : Int32
  on : Int32
  /// The strips, the one that cuts the third edge back first, and which of their ends it is.
  strips : ((Int32, Int32), (Int32, Int32))
}

///|
/// The plane `strip` ends at, by its normal and a point, and whether its line cuts the third edge
/// back. All the three faces are flat. Two chamfers end at one plane, rounds each at their own.
fn Draft::closing_plane(
  self : Draft,
  strip : Strip,
  other : Strip,
  edges : Array[Int32],
  v : Int32,
) -> (@values.Vec3, @values.Vec3, Bool) raise DressError {
  let flat = strip.cut is Flat(_, _)
  guard flat == (other.cut is Flat(_, _)) &&
    strip.smooth is None &&
    other.smooth is None &&
    strip.arc is None &&
    other.arc is None &&
    strip.bent is None &&
    other.bent is None else {
    raise NotCovered(RIDGE_AND_VALLEY)
  }
  let vertex = at(self.vertices, v).point
  let between = shared(strip.faces, other.faces)
  let far = (s : Strip) => {
    if s.faces.0 == between {
      s.faces.1
    } else {
      s.faces.0
    }
  }
  for f in [between, far(strip), far(other)] {
    guard at(self.faces, f).surface is Plane(..) else {
      raise NotCovered(RIDGE_AND_VALLEY)
    }
  }
  guard edges.iter().find_first(e => e != strip.edge && e != other.edge)
    is Some(third) &&
    at(self.edges, third).curve is Line(..) else {
    raise NotCovered(RIDGE_AND_VALLEY)
  }
  let along = at(self.edges, third).leaving(v)
  let (n, m, t) = strip.side_values(strip.side_of(between))
  let (_, m2, t2) = other.side_values(other.side_of(between))
  let inner = planes_meet(vertex, (m, t), (m2, t2), (n, 0.0))
  // where each line reaches the third edge's
  let (nf, mf, tf) = strip.side_values(strip.side_of(far(strip)))
  let (nf2, mf2, tf2) = other.side_values(other.side_of(far(other)))
  let end = planes_meet(vertex, (mf, tf), (nf, 0.0), (nf2, 0.0))
  let own = (end - vertex).dot(along)
  let its = (planes_meet(vertex, (mf2, tf2), (nf2, 0.0), (nf, 0.0)) - vertex).dot(
    along,
  )
  guard own * its < 0.0 else { raise NotCovered(RIDGE_AND_VALLEY) }
  if flat {
    // (one plane for both, whichever of them asks)
    return (unit_of((inner - vertex).cross(along)), vertex, own > 0.0)
  }
  (strip.section_plane(inner, end), inner, own > 0.0)
}

///|
/// The corner's own edges, once both strips have their vertices there.
fn Draft::closing(
  self : Draft,
  strips : Array[Strip],
  v : Int32,
  list : Array[(Int32, Int32, Bool)],
  tolerance : Double,
) -> Closing raise DressError {
  guard list is [a, b] && a.2 != b.2 else { raise NotCovered(RIDGE_AND_VALLEY) }
  let (a, b) = if a.2 { (a, b) } else { (b, a) }
  let (s, t) = (at(strips, a.0), at(strips, b.0))
  let between = shared(s.faces, t.faces)
  let far_end = (s : Strip, j : Int32) => {
    let ends = at(s.ends, j).vertices
    if s.faces.0 == between {
      ends.1
    } else {
      ends.0
    }
  }
  let stub = (from : Int32) => {
    self.edge(straight_edge(self, from, v, tolerance))
  }
  let rest = stub(far_end(s, a.1))
  let on = stub(far_end(t, b.1))
  {
    vertex: v,
    face: if t.faces.0 == between {
      t.faces.1
    } else {
      t.faces.0
    },
    rest,
    on,
    strips: ((a.0, a.1), (b.0, b.1)),
  }
}

///|
/// The two edges on the third edge's line, from the vertex `first` on.
fn Closing::way(
  self : Closing,
  draft : Draft,
  first : Int32,
) -> Array[Int32] raise DressError {
  if at(draft.edges, self.rest).ends.0 == first {
    [self.rest, self.on]
  } else if at(draft.edges, self.on).ends.0 == first {
    [self.on, self.rest]
  } else {
    raise Broken("a corner that doesn't close")
  }
}

///|
/// The corner's face: across the first strip's end, the second's, and back along the third edge's
/// line. It looks as the ridge's blend does. With it what the strips' own volumes leave out.
fn Closing::built(
  self : Closing,
  draft : Draft,
  strips : Array[Strip],
) -> (DFace, Double) raise DressError {
  let ((k, i), (l, j)) = self.strips
  let (s, t) = (at(strips, k), at(strips, l))
  if s.cut is Round(_) {
    return self.patch(draft, strips)
  }
  let (e, f) = (at(s.ends, i), at(t.ends, j))
  let corner = at(draft.vertices, self.vertex).point
  let place = (x : Int32) => at(draft.vertices, x).point
  let start = at(draft.edges, self.rest).ends.0
  let end = at(draft.edges, self.on).ends.0
  let first = at(draft.edges, e.edge)
  let second = at(draft.edges, f.edge)
  let inner = if first.ends.0 == start { first.ends.1 } else { first.ends.0 }
  guard second.ends == (inner, end) || second.ends == (end, inner) else {
    raise Broken("a corner that doesn't close")
  }
  // out of the material: away from where the ridge's strip goes on
  let (ridge, at_end) = if s.concave { (t, j) } else { (s, i) }
  let onward = ridge.d.scale(if at_end == 0 { 1.0 } else { -1.0 })
  let normal = if e.normal.dot(onward) > 0.0 { e.normal } else { -e.normal }
  let u_axis = unit_of(place(start) - corner)
  let surface : @brep.Surface = Plane(
    origin=corner,
    u_axis~,
    v_axis=normal.cross(u_axis),
  )
  let lay = (edge : Int32, forward : Bool) => {
    let u : DUse = {
      edge,
      forward,
      pcurve: plane_pcurve(surface, at(draft.edges, edge)),
    }
    u
  }
  let over = first.ends.0 == start
  let on = second.ends.0 == inner
  let left = (place(inner) - place(start))
    .cross(place(end) - place(start))
    .dot(normal) >
    0.0
  let loop_ = if left {
    [
      lay(e.edge, over),
      lay(f.edge, on),
      lay(self.on, true),
      lay(self.rest, false),
    ]
  } else {
    [
      lay(self.rest, true),
      lay(self.on, false),
      lay(f.edge, !on),
      lay(e.edge, !over),
    ]
  }
  let face : DFace = {
    surface,
    nurbs: None,
    domain: around([loop_]),
    loops: [loop_],
    forward: true,
    from: Corner(self.vertex),
  }
  (face, 0.0)
}

///|
fn straight_edge(
  draft : Draft,
  from : Int32,
  to : Int32,
  tolerance : Double,
) -> DEdge raise DressError {
  {
    curve: Line(
      start=at(draft.vertices, from).point,
      end=at(draft.vertices, to).point,
    ),
    nurbs: None,
    interval: (0.0, 1.0),
    ends: (from, to),
    tolerance,
  }
}

///|
/// The end of a chamfer where two others end too: the three planes meet in a point, and in lines
/// from there to where two chamfers' lines on one face cross.
fn Draft::peak_end(
  self : Draft,
  strip : Strip,
  others : Array[Strip],
  v : Int32,
) -> StripEnd raise DressError {
  let no = NotCovered("three chamfers at one corner")
  guard others is [a, b] &&
    [strip, a, b]
    .iter()
    .all(s => s.cut is Flat(_, _) && s.arc is None && s.bent is None) else {
    raise no
  }
  let vertex = at(self.vertices, v).point
  let plane = (s : Strip) => {
    guard at(self.faces, s.faces.0).surface is Plane(..) &&
      at(self.faces, s.faces.1).surface is Plane(..) else {
      raise no
    }
    let from = s.into.0.scale(s.back.0)
    let n = unit_of(s.d.cross(s.into.1.scale(s.back.1) - from))
    (n, n.dot(from))
  }
  let apex = planes_meet(vertex, plane(strip), plane(a), plane(b))
  let along = (p : @values.Vec3) => (p - strip.start).dot(strip.d)
  // where the line on that side crosses its neighbour's
  let reach = (side : Int32) => {
    let f = if side == 0 { strip.faces.0 } else { strip.faces.1 }
    let next = if a.faces.0 == f || a.faces.1 == f { a } else { b }
    guard next.faces.0 == f || next.faces.1 == f else { raise no }
    let (n, m, t) = strip.side_values(side)
    let (_, m2, t2) = next.side_values(next.side_of(f))
    along(planes_meet(vertex, (m, t), (m2, t2), (n, 0.0)))
  }
  {
    how: Peak(apex~, edges=[]),
    normal: strip.d,
    point: vertex,
    reach: (reach(0), along(vertex), reach(2)),
    vertices: (-1, -1),
    edge: -1,
    outward: true,
    level: None,
  }
}

///|
/// The volume between the edge and a chamfer that ends in such a point somewhere: between flat
/// pieces from the corner, each over a part of the section, by the mean length over it.
fn Strip::peaked_volume(self : Strip) -> Double raise DressError {
  let a = self.point(0, 0.0) - self.start
  let b = self.point(2, 0.0) - self.start
  let area = 0.5 * a.cross(b).len()
  let mean = (e : StripEnd) => {
    let (s0, s1, s2) = e.reach
    match e.how {
      Peak(apex~, ..) => {
        let r = apex - self.start
        let s = r.dot(self.d)
        let across = b - a
        // how far across from side 0 to side 1 the point is: it may be past either
        let x = (r - self.d.scale(s) - a).dot(across) / across.dot(across)
        (x * (s1 + s0 + s) + (1.0 - x) * (s1 + s + s2)) / 3.0
      }
      _ => (s0 + s1 + s2) / 3.0
    }
  }
  area * (mean(at(self.ends, 1)) - mean(at(self.ends, 0)))
}
