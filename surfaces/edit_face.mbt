// Edit Face: one face of a body displaced in place by an offset field on its control net:
// `field_face`, `field_of_moves` and `offset_field` of
// solidcore/crates/solidcore-ops/src/surface_cvs/field.rs, with `follow`, `follow_and_splice` and
// `splice_judged` of surface_cvs.rs, `seam_twins` of solidcore-kernel/src/nurbs/srf_seam.rs,
// `net_ties` of nurbs/b_spline_surface/net_ties.rs and `editable_sheet` of
// topology/brep/sheet.rs. New in this port: a moved edge keeps its direction, a trim on a side is
// the straight one the record keeps there, and of a solid's own check only that the edited faces
// bound it is made (a failure is not covered). Not covered: a plane with a curved edge that is
// not a spline taken freeform, a moved side of several edges, a neighbour a moved edge follows only
// within the tolerance.

///|
/// The net an edit of a face moves.
pub(all) struct EditNet {
  net : @network.TensorNet
  /// The points that are one point and move together: a closed face's seam, a pole.
  ties : Array[Array[(Int32, Int32)]]
  /// Whether the face faces the way its surface does; nothing for a net made of an analytic face.
  same_sense : Bool?
}

///|
/// Why a face has no net an edit moves.
#derive(Eq, @debug.Debug)
pub(all) enum NoNet {
  /// The kind of its surface.
  NotSpline(String)
  Trimmed
}

///|
/// A face as an edit reads it: its net and the uses along the sides of its box in the order of its
/// loop. Those of a plane taken freeform lie on the new net's sides, not where their trims say.
priv struct NetFace {
  face : Int32
  net : @network.TensorNet
  uses : Array[SideUse]
  relaid : Bool
}

///|
/// The face on its own net, or on its exact form where `freeform`.
fn editable_face(
  body : @brep.Brep,
  face : Int32,
  freeform : Bool,
) -> Result[NetFace, NoNet] raise SurfacesError {
  let f = at(body.faces, face)
  // a ring whose tube reaches past the axis is a spline in the original, not a torus
  let (f, body) = match (f.surface, f.nurbs) {
    (Torus(major_radius~, minor_radius~, ..), Some(form)) if minor_radius >
      major_radius => {
      let f : @brep.Face = { ..f, surface: form, nurbs: None, }
      let faces = body.faces.copy()
      faces[face] = f
      (f, { ..body, faces, })
    }
    _ => (f, body)
  }
  let kind = record_kind(f.surface)
  let read = (b : @brep.Brep) => {
    let (net, uses) = read_net(b, face) catch {
      Refused(why) =>
        if why.has_suffix("(trimmed)") {
          return Err(NoNet::Trimmed)
        } else if why.has_suffix("(not_spline)") {
          return Err(NoNet::NotSpline(kind))
        } else {
          raise NotCovered(why)
        }
      e => raise e
    }
    Ok({ face, net, uses, relaid: false, })
  }
  match (f.surface, f.nurbs) {
    (Spline(..) | RationalSpline(..), None) => read(body)
    (Plane(..) | PlaneThrough(..), _) if freeform =>
      match coons_of_face(body, face) {
        Some(n) => Ok(n)
        None => Err(NotSpline(kind))
      }
    (
      Cylinder(..)
      | Cone(..)
      | Sphere(..)
      | Torus(..)
      | PlacedRevolution(..),
      Some(form),
    ) if freeform => {
      // the exact form is on the parameters of the face's own trims
      let faces = body.faces.copy()
      faces[face] = on_the_sides({ ..f, surface: form, nurbs: None, })
      match read({ ..body, faces, }) {
        Err(_) => Err(NotSpline(kind))
        found => found
      }
    }
    (
      Cylinder(..)
      | Cone(..)
      | Sphere(..)
      | Torus(..)
      | PlacedRevolution(..),
      None,
    ) if freeform => raise NotCovered("a \{kind} without its exact form")
    _ => Err(NotSpline(kind))
  }
}

///|
/// The face with trims that miss a side of its net's box by the last digits of an angle put onto it.
fn on_the_sides(f : @brep.Face) -> @brep.Face {
  guard homogeneous_net(f.surface) is Some((u_knots, v_knots, _)) &&
    u_knots is [u0, .., u1] &&
    v_knots is [v0, .., v1] else {
    return f
  }
  let snap = (x : Double, lo : Double, hi : Double) => {
    let near = 1.0e-13 * (hi - lo + lo.abs() + hi.abs())
    if (x - lo).abs() <= near {
      lo
    } else if (x - hi).abs() <= near {
      hi
    } else {
      x
    }
  }
  let ((a, b), (c, d)) = f.domain
  {
    ..f,
    domain: (
      (snap(a, u0, u1), snap(b, u0, u1)),
      (snap(c, v0, v1), snap(d, v0, v1)),
    ),
    loops: f.loops.map(l => {
      guard l is Edges(edges~) else { return l }
      Edges(
        edges=edges.map(e => {
          guard e.pcurve is Spline(knots~, points~) else { return e }
          {
            ..e,
            pcurve: Spline(
              knots~,
              points=points.map(p => v2(snap(p.x, u0, u1), snap(p.y, v0, v1))),
            ),
          }
        }),
      )
    }),
  }
}

///|
/// A flat face of three or four straight or spline edges on the bilinear Coons patch of its edges, the
/// loop's first along v's start: `face_spline_sheet`. Nothing where the face has another outline or
/// its patch folds.
fn coons_of_face(
  body : @brep.Brep,
  face : Int32,
) -> NetFace? raise SurfacesError {
  let f = at(body.faces, face)
  guard f.loops is [Edges(edges~)] else { return None }
  let n = edges.length()
  if n != 3 && n != 4 {
    return None
  }
  // the edges as the loop runs, each on [0, 1]
  let sides = edges.map(u => {
    let e = at(body.edges, u.edge)
    let (a, b) = e.interval
    let (degree, knots, points) = match e.parameters() {
      Line(..) as c =>
        (1, [0.0, 0.0, 1.0, 1.0], [curve_at(c, a).0, curve_at(c, b).0])
      Spline(knots~, points~) => {
        if at(knots, 0) != a || at(knots, knots.length() - 1) != b {
          raise NotCovered("an edge on part of its curve")
        }
        (
          knots.length() - points.length() - 1,
          knots.map(k => {
            if k <= a {
              0.0
            } else if k >= b {
              1.0
            } else {
              (k - a) / (b - a)
            }
          }),
          points.copy(),
        )
      }
      _ => raise NotCovered("a flat face with a curved edge taken freeform")
    }
    if u.forward {
      (degree, knots, points)
    } else {
      (degree, knots.rev().map(k => 1.0 - k), points.rev())
    }
  })
  let backwards = (c : (Int32, Array[Double], Array[@values.Vec3])) => {
    (c.0, c.1.rev().map(k => 1.0 - k), c.2.rev())
  }
  let start = at(sides[0].2, 0)
  let last = if n == 4 {
    sides[3]
  } else {
    (1, [0.0, 0.0, 1.0, 1.0], [start, start])
  }
  let pair = (
    a : (Int32, Array[Double], Array[@values.Vec3]),
    b : (Int32, Array[Double], Array[@values.Vec3]),
  ) => {
    @network.compatible_rows(a, b) catch {
      FieldInvalid(why) | FieldUncovered(why) => raise NotCovered(why)
    }
  }
  let (p, ku, u0, u1) = pair(sides[0], backwards(sides[2]))
  let (q, kv, v0, v1) = pair(backwards(last), sides[1])
  // where each control point of the linear functions lies
  let places = (k : Array[Double], p : Int32) => {
    Array::makei(k.length() - p - 1, i => {
      let mut sum = 0.0
      for j in 1..<=p {
        sum += k[i + j]
      }
      sum / p.to_double()
    })
  }
  let (xs, ys) = (places(ku, p), places(kv, q))
  let ends = (r : Array[@values.Vec3]) => (r[0], r[r.length() - 1])
  let ((p00, p10), (p01, p11)) = (ends(u0), ends(u1))
  let points = xs.mapi((i, x) => {
    ys.mapi((j, y) => {
      let across = u0[i].scale(1.0 - y) + u1[i].scale(y)
      let along = v0[j].scale(1.0 - x) + v1[j].scale(x)
      let flat = (p00.scale(1.0 - x) + p10.scale(x)).scale(1.0 - y) +
        (p01.scale(1.0 - x) + p11.scale(x)).scale(y)
      // the patch's sides are the edges themselves
      let q = if j == 0 {
        u0[i]
      } else if j == ys.length() - 1 {
        u1[i]
      } else if i == 0 {
        v0[j]
      } else if i == xs.length() - 1 {
        v1[j]
      } else {
        across + along - flat
      }
      @geom.HPoint::weighted(q, 1.0)
    })
  })
  let net : @network.TensorNet = {
    degree: (p, q),
    knots: (ku, kv),
    points,
    rational: false,
  }
  // no fold: the patch faces the plane's way inside its box and beside each corner
  let (_, a, b) = surface_at(f.surface, 0.0, 0.0)
  let normal = a.cross(b)
  let inside = Array::makei(25, k => {
    ((k / 5 + 1).to_double() / 6.0, (k % 5 + 1).to_double() / 6.0)
  })
  let near = 1.0e-4
  for
    uv in [
      ..inside,
      (near, near),
      (1.0 - near, near),
      (near, 1.0 - near),
      (1.0 - near, 1.0 - near),
    ] {
    let d = second_partials(net, uv.0, uv.1)
    if !(d[1].cross(d[2]).dot(normal) > 0.0) {
      return None
    }
  }
  let order : FixedArray[@network.BoxSide] = [Bottom, Right, Top, Left]
  let uses = edges.mapi((i, u) => {
    let side = order[i]
    (
      { edge: u.edge, side, rising: u.forward == (side is (Bottom | Right)), } :
      SideUse)
  })
  Some({ face, net, uses, relaid: true, })
}

///|
/// The points of a net along a side of its box.
fn along_box(
  net : @network.TensorNet,
  side : @network.BoxSide,
) -> Array[(Int32, Int32)] {
  let (nu, nv) = net.count()
  match side {
    Left => Array::makei(nv, j => (0, j))
    Right => Array::makei(nv, j => (nu - 1, j))
    Bottom => Array::makei(nu, i => (i, 0))
    Top => Array::makei(nu, i => (i, nv - 1))
  }
}

///|
fn net_point(
  net : @network.TensorNet,
  p : (Int32, Int32),
) -> @values.Vec3 raise SurfacesError {
  match at(at(net.points, p.0), p.1).project() {
    Some(q) => q
    None => raise Broken("a control point without a weight")
  }
}

///|
/// The points of a net that are one point within `tol` and move together: a closed net's opposite
/// lines, a line that is a pole.
fn net_ties(
  net : @network.TensorNet,
  tol : Double,
) -> Array[Array[(Int32, Int32)]] raise SurfacesError {
  let groups : Array[Array[(Int32, Int32)]] = []
  let find = p => {
    for k, g in groups {
      if g.contains(p) {
        return Some(k)
      }
    }
    None
  }
  let tie = (a : (Int32, Int32), b : (Int32, Int32)) => {
    match (find(a), find(b)) {
      (None, None) => groups.push([a, b])
      (Some(i), None) => groups[i].push(b)
      (None, Some(j)) => groups[j].push(a)
      (Some(i), Some(j)) =>
        if i != j {
          groups[i].append(groups[j])
          groups.remove(j) |> ignore
        }
    }
  }
  let same = (a, b) => net_point(net, a).dist(net_point(net, b)) <= tol
  for pair in [(@network.BoxSide::Left, @network.BoxSide::Right), (Bottom, Top)] {
    let (first, last) = (along_box(net, pair.0), along_box(net, pair.1))
    let mut closed = true
    for k, a in first {
      if !same(a, last[k]) {
        closed = false
      }
    }
    if closed {
      for k, a in first {
        tie(a, last[k])
      }
    }
  }
  for side in net_sides {
    guard along_box(net, side) is [head, .. rest] else { continue }
    let mut collapsed = !rest.is_empty()
    for p in rest {
      if !same(head, p) {
        collapsed = false
      }
    }
    if collapsed {
      for p in rest {
        tie(head, p)
      }
    }
  }
  for g in groups {
    g.sort()
  }
  groups
}

///|
/// The control points two faces have in common along an edge, or why their rows are not one curve's.
priv enum Twins {
  Tied(Array[((Int32, Int32), (Int32, Int32))])
  Mismatched(String)
}

///|
fn seam_twins(
  a : @network.TensorNet,
  side_a : @network.BoxSide,
  b : @network.TensorNet,
  side_b : @network.BoxSide,
  tol : Double,
) -> Twins raise SurfacesError {
  let line = (s : @network.TensorNet, side : @network.BoxSide) => {
    if side.runs_along_v() {
      (s.degree.1, s.knots.1)
    } else {
      (s.degree.0, s.knots.0)
    }
  }
  let ((pa, ka), (pb, kb)) = (line(a, side_a), line(b, side_b))
  if pa != pb {
    return Mismatched("its rows are of degree \{pa} and \{pb}")
  }
  let (ra, rb) = (along_box(a, side_a), along_box(b, side_b))
  if ka.length() != kb.length() || ra.length() != rb.length() {
    return Mismatched("its rows have \{ka.length()} and \{kb.length()} knots")
  }
  let last = ra.length() - 1
  if last < 1 {
    raise Broken("a row of fewer than two points")
  }
  let gap = (i : Int32, j : Int32) => {
    net_point(a, ra[i]).dist(net_point(b, rb[j]))
  }
  let forward = fmax(gap(0, 0), gap(1, 1))
  let backward = fmax(gap(0, last), gap(1, last - 1))
  let reversed = if forward <= tol {
    false
  } else if backward <= tol {
    true
  } else {
    return Mismatched(
      "its rows' point 0 is \{fmin(forward, backward)} from its twin",
    )
  }
  let twin = (k : Int32) => if reversed { last - k } else { k }
  let n = ka.length()
  let unit = (k : Array[Double], i : Int32, back : Bool) => {
    let (first, end) = (k[0], k[n - 1])
    if back {
      (end - k[n - 1 - i]) / (end - first)
    } else {
      (k[i] - first) / (end - first)
    }
  }
  for i in 0..<n {
    let d = unit(ka, i, false) - unit(kb, i, reversed)
    if !(d.abs() <= 1.2e-8) {
      return Mismatched("its rows' knot \{i} differs")
    }
  }
  let weight = (s : @network.TensorNet, p : (Int32, Int32)) => {
    at(at(s.points, p.0), p.1).w
  }
  let (wa, wb) = (weight(a, ra[0]), weight(b, rb[twin(0)]))
  let pairs = []
  for k in 0..<=last {
    let (p, q) = (ra[k], rb[twin(k)])
    if !((weight(a, p) / wa - weight(b, q) / wb).abs() <= 1.2e-8) {
      return Mismatched("its rows' weight \{k} differs")
    }
    let d = gap(k, twin(k))
    if !(d <= tol) {
      return Mismatched("its rows' point \{k} is \{d} from its twin")
    }
    pairs.push((p, q))
  }
  Tied(pairs)
}

///|
fn NetFace::side(self : NetFace, edge : Int32) -> @network.BoxSide? {
  match self.uses.iter().find_first(u => u.edge == edge) {
    Some(u) => Some(u.side)
    None => None
  }
}

///|
/// Every control point tied to one of `seeds`, with where it moves, by face: through each face's own ties
/// and the twins across each edge two faces with nets share.
fn follow_ties(
  body : @brep.Brep,
  faces : Map[Int32, NetFace],
  seeds : Array[((Int32, (Int32, Int32)), @values.Vec3)],
) -> Map[Int32, Map[(Int32, Int32), @values.Vec3]] raise SurfacesError {
  let own : Map[Int32, Array[Array[(Int32, Int32)]]] = Map([])
  let seams : Map[Int32, Twins] = Map([])
  let out : Map[Int32, Map[(Int32, Int32), @values.Vec3]] = Map([])
  let todo = seeds.copy()
  while todo.pop() is Some(((face, here), to)) {
    let mine = match out.get(face) {
      Some(m) => m
      None => {
        let m : Map[(Int32, Int32), @values.Vec3] = Map([])
        out[face] = m
        m
      }
    }
    if mine.contains(here) {
      continue
    }
    mine[here] = to
    guard faces.get(face) is Some(nf) else { continue }
    let ties = match own.get(face) {
      Some(t) => t
      None => {
        let t = net_ties(nf.net, body.tolerance)
        own[face] = t
        t
      }
    }
    if ties.iter().find_first(g => g.contains(here)) is Some(group) {
      for p in group {
        todo.push(((face, p), to))
      }
    }
    let edges = nf.uses.map(u => u.edge)
    edges.sort()
    edges.dedup()
    for e in edges {
      let edge = at(body.edges, e)
      guard edge.uses is [a, b] && a.face != b.face else { continue }
      guard faces.get(a.face) is Some(na) && faces.get(b.face) is Some(nb) else {
        continue
      }
      guard (na.side(e), nb.side(e)) is (Some(sa), Some(sb)) else { continue }
      let first = a.face == face
      if !along_box(nf.net, if first { sa } else { sb }).contains(here) {
        continue
      }
      let twins = match seams.get(e) {
        Some(t) => t
        None => {
          let tol = fmax(body.tolerance, edge.tolerance)
          let t = seam_twins(na.net, sa, nb.net, sb, tol)
          seams[e] = t
          t
        }
      }
      match twins {
        Mismatched(why) =>
          edit_failed(
            "edge \{e} is not one curve on its two faces, so its points cannot move together: \{why}",
          )
        Tied(pairs) =>
          for pair in pairs {
            let (p, twin) = if first { pair } else { (pair.1, pair.0) }
            if p == here {
              todo.push(((if first { b.face } else { a.face }, twin), to))
            }
          }
      }
    }
  }
  out
}

///|
fn[T] edit_failed(why : String) -> T raise SurfacesError {
  edit_stop("failed", "the edit failed: \{why}")
}

///|
/// The curve along a side of a net, run backwards for an edge that falls.
fn net_side_curve(
  net : @network.TensorNet,
  use_ : SideUse,
) -> (@brep.Curve, (Double, Double)) {
  let knots = if use_.side.runs_along_v() { net.knots.1 } else { net.knots.0 }
  let (lo, hi) = (knots[0], knots[knots.length() - 1])
  let row = net.row_along(use_.side)
  let (knots, row) = if use_.rising {
    (knots, row)
  } else {
    (
      knots
      .rev()
      .map(k => if k == lo { hi } else if k == hi { lo } else { lo + (hi - k) }),
      row.rev(),
    )
  }
  let curve : @brep.Curve = if net.rational {
    RationalSpline(knots~, homogeneous=row)
  } else {
    Spline(knots~, points=row.map(p => p.xyz()))
  }
  (curve, (lo, hi))
}

///|
/// The trim of an edge over `interval` along a side of a net's box.
fn net_side_trim(
  net : @network.TensorNet,
  use_ : SideUse,
  interval : (Double, Double),
) -> @brep.Curve2 {
  let ends = (k : Array[Double]) => (k[0], k[k.length() - 1])
  let ((u0, u1), (v0, v1)) = (ends(net.knots.0), ends(net.knots.1))
  let (a, b) = match use_.side {
    Left => (v2(u0, v0), v2(u0, v1))
    Right => (v2(u1, v0), v2(u1, v1))
    Bottom => (v2(u0, v0), v2(u1, v0))
    Top => (v2(u0, v1), v2(u1, v1))
  }
  if use_.rising {
    uv_line(a, b, interval)
  } else {
    uv_line(b, a, interval)
  }
}

///|
fn flat_face(f : @brep.Face) -> Bool {
  f.surface is (Plane(..) | PlaneThrough(..)) && f.nurbs is None
}

///|
/// The trim of a moved edge on a plane it bounds, or nothing where it leaves the plane.
fn trim_on_plane(
  surface : @brep.Surface,
  curve : @brep.Curve,
  tol : Double,
) -> @brep.Curve2? raise SurfacesError {
  let (o, a, b) = surface_at(surface, 0.0, 0.0)
  let normal = unit_of(a.cross(b))
  let (e, f, g) = (a.dot(a), a.dot(b), b.dot(b))
  let det = e * g - f * f
  let flat = (p : @values.Vec3) => {
    let r = p - o
    let (x, y) = (r.dot(a), r.dot(b))
    v2((g * x - f * y) / det, (e * y - f * x) / det)
  }
  let off = (p : @values.Vec3) => (p - o).dot(normal).abs()
  let (points, trim, ends) = match curve {
    Line(start~, end~) =>
      ([start, end], uv_line(flat(start), flat(end), (0.0, 1.0)), (0.0, 1.0))
    Spline(knots~, points~) =>
      (
        points,
        Spline(knots~, points=points.map(flat)),
        (knots[0], knots[knots.length() - 1]),
      )
    RationalSpline(knots~, homogeneous~) => {
      let points = homogeneous.map(h => {
        match h.project() {
          Some(p) => p
          None => raise Broken("a control point without a weight")
        }
      })
      (
        points,
        RationalSpline(
          knots~,
          homogeneous=points.mapi((i, p) => {
            let (q, w) = (flat(p), homogeneous[i].w)
            v3(q.x * w, q.y * w, w)
          }),
        ),
        (knots[0], knots[knots.length() - 1]),
      )
    }
    _ => raise Broken("a moved edge of another kind")
  }
  if points.all(p => off(p) <= tol) {
    return Some(trim)
  }
  for k in 0..<=256 {
    let t = ends.0 + (ends.1 - ends.0) * (k.to_double() / 256.0)
    if off(curve_at(curve, t).0) > tol {
      return None
    }
  }
  raise NotCovered("an edge that follows a plane closely")
}

///|
/// The net an edit of face `face` of `body` moves; an analytic face's on its exact form where
/// `freeform`.
pub fn edit_net(
  body : @brep.Brep,
  face : Int32,
  freeform : Bool,
) -> Result[EditNet, NoNet] raise SurfacesError {
  match editable_face(body, face, freeform) {
    Err(why) => Err(why)
    Ok(f) => {
      let analytic = !(at(body.faces, face).surface
        is (Spline(..) | RationalSpline(..)))
      let mut same_sense = None
      if !analytic {
        for shell in body.shells {
          if same_sense is None &&
            shell is Faces(faces~, ..) &&
            faces.iter().find_first(u => u.face == face) is Some(u) {
            same_sense = Some(u.forward)
          }
        }
      }
      Ok({ net: f.net, ties: net_ties(f.net, body.tolerance), same_sense, })
    }
  }
}

///|
/// `body` with face `face` displaced by `field`: the face on its displaced net (an analytic face, taken
/// `freeform`, on its exact form, which it keeps), its edges moved with it, and the faces beside a
/// moved edge following it: a spline by the points it has in common, a plane while the edge stays
/// in it. Faces, edges and vertices keep their numbers.
pub fn field_face(
  body : @brep.Brep,
  face : Int32,
  field : @network.OffsetField,
  freeform : Bool,
) -> Made raise SurfacesError {
  body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  let own = match editable_face(body, face, freeform) {
    Ok(f) => f
    Err(_) => raise Broken("a face without a net")
  }
  let changed = "face \{face}'s control net changed since its edit was made, and the edit moves one of its sides"
  let (displaced, sides) = try {
    if own.net.rational && !field.on_net(own.net) {
      edit_stop("net_changed", changed)
    }
    let displaced = field.apply(own.net)
    (displaced, @network.moved_sides(own.net, displaced))
  } catch {
    @network.FieldInvalid(why) => raise NotCovered("an edit's field: \{why}")
    @network.FieldUncovered(why) => raise NotCovered(why)
    Refused(why) => raise Refused(why)
    _ => raise Broken("an edit's field")
  }
  // the boundary points on the sides the field moved, and all that move with them
  let picked : Array[(Int32, Int32)] = []
  let (rows, cols) = displaced.count()
  if sides.0 || sides.1 || sides.2 || sides.3 {
    if displaced.count() != own.net.count() {
      edit_stop("net_changed", changed)
    }
    for i in 0..<rows {
      for j in 0..<cols {
        if (sides.0 && i == 0) ||
          (sides.1 && i == rows - 1) ||
          (sides.2 && j == 0) ||
          (sides.3 && j == cols - 1) {
          picked.push((i, j))
        }
      }
    }
  }
  let faces : Map[Int32, NetFace] = Map([])
  if !picked.is_empty() {
    for i in 0..<body.faces.length() {
      if i != face && editable_face(body, i, false) is Ok(f) {
        faces[i] = f
      }
    }
  }
  faces[face] = own
  let moves = follow_ties(
    body,
    faces,
    picked.map(p => ((face, p), net_point(displaced, p))),
  )
  // each face the edit moves, on its moved net: the edited one first
  let edits : Array[(NetFace, Array[(Int32, Int32)])] = []
  let others = moves.keys().filter(g => g != face).to_array()
  others.sort()
  for g in [face, ..others] {
    guard faces.get(g) is Some(f) else { continue }
    let points = moves.get(g).unwrap_or(Map([]))
    let net = if g == face { displaced } else { f.net }
    let moved = {
      ..net,
      points: net.points.mapi((i, row) => {
        row.mapi((j, c) => {
          match points.get((i, j)) {
            Some(to) if !(g == face && picked.contains((i, j))) =>
              @geom.HPoint::weighted(to, c.w)
            _ => c
          }
        })
      }),
    }
    edits.push(({ ..f, net: moved, }, points.keys().to_array()))
  }
  splice_faces(body, edits)
}

///|
/// The body with each edited face on its moved net, the edges of the sides that hold a moved point laid
/// along it, each line between flat faces that a moved vertex ends run on to it, and every face
/// such an edge bounds given its trims again.
fn splice_faces(
  body : @brep.Brep,
  edits : Array[(NetFace, Array[(Int32, Int32)])],
) -> Made raise SurfacesError {
  let tol = body.tolerance
  let edges = body.edges.copy()
  let vertices = body.vertices.copy()
  let edited = (i : Int32) => edits.any(e => e.0.face == i)
  // by face, loop and place in it
  let trims : Map[(Int32, Int32, Int32), @brep.Curve2] = Map([])
  let moved : Array[Int32] = []
  // the edited face that gave each its curve
  let given : Map[Int32, Int32] = Map([])
  let shifted : Array[Int32] = []
  for e in edits {
    let (f, points) = e
    let (rows, cols) = f.net.count()
    for u in f.uses {
      if !along_box(f.net, u.side).iter().any(p => points.contains(p)) ||
        moved.contains(u.edge) {
        continue
      }
      if f.uses.iter().any(o => o.side == u.side && o.edge != u.edge) {
        raise NotCovered("a moved side that holds several edges")
      }
      let old = at(edges, u.edge)
      let (curve, interval) = net_side_curve(f.net, u)
      edges[u.edge] = { ..old, curve, nurbs: None, interval, }
      let ends = (curve_at(curve, interval.0).0, curve_at(curve, interval.1).0)
      let (a, b) = old.vertices
      vertices[a] = { ..at(vertices, a), point: ends.0, }
      vertices[b] = { ..at(vertices, b), point: ends.1, }
      moved.push(u.edge)
      given[u.edge] = f.face
    }
    // the vertices where two sides meet at a corner of the net that moved
    guard at(at(body.faces, f.face).loops, 0) is Edges(edges=loop_) else {
      raise Broken("a net without its loop")
    }
    for k, u in f.uses {
      let next = at(f.uses, (k + 1) % f.uses.length())
      let corner = match (u.side, next.side) {
        (Left, Bottom) | (Bottom, Left) => (0, 0)
        (Left, Top) | (Top, Left) => (0, cols - 1)
        (Right, Bottom) | (Bottom, Right) => (rows - 1, 0)
        (Right, Top) | (Top, Right) => (rows - 1, cols - 1)
        _ => continue
      }
      if points.contains(corner) {
        let ends = at(body.edges, u.edge).vertices
        shifted.push(if at(loop_, k).forward { ends.1 } else { ends.0 })
      }
    }
  }
  // the edges a moved vertex ends
  let followed = []
  for i, was in body.edges {
    if moved.contains(i) ||
      !(shifted.contains(was.vertices.0) || shifted.contains(was.vertices.1)) {
      continue
    }
    let between = was.uses.all(u => {
      !edited(u.face) &&
      body.faces.get(u.face) is Some(f) &&
      flat_face(f) &&
      !on_turned_net(body, i, u.face)
    })
    if !(between && was.nurbs is None && was.curve is Line(..)) {
      edit_failed(
        "edge \{i} cannot follow its moved end: it is not a line between planar faces",
      )
    }
    let (a, b) = was.vertices
    edges[i] = {
      ..was,
      curve: Line(start=at(vertices, a).point, end=at(vertices, b).point),
      interval: (0.0, 1.0),
    }
    followed.push(i)
  }
  let neighbours : Array[Int32] = []
  for i in [..moved, ..followed] {
    for r in at(edges, i).uses {
      if edited(r.face) || neighbours.contains(r.face) {
        continue
      }
      if !flat_face(at(body.faces, r.face)) || on_turned_net(body, i, r.face) {
        edit_failed(
          "not supported yet: a moved edge bounds a face that is not planar, which is not rebuilt yet",
        )
      }
      neighbours.push(r.face)
    }
  }
  for n in neighbours {
    let surface = at(body.faces, n).surface
    for i in [..moved, ..followed] {
      for r in at(edges, i).uses {
        if r.face == n {
          let trim = match trim_on_plane(surface, at(edges, i).curve, tol) {
            Some(trim) => trim
            None =>
              edit_failed(
                "not supported yet: a moved edge leaves the plane of a face it bounds",
              )
          }
          trims[(n, r.loop_, r.position)] = trim
        }
      }
    }
  }
  // the trims of the edited faces: every side's row is its edge's curve
  for e in edits {
    let f = e.0
    guard at(at(body.faces, f.face).loops, 0) is Edges(edges=loop_) else {
      raise Broken("a net without its loop")
    }
    for k, u in f.uses {
      let edge = at(edges, at(loop_, k).edge)
      if !moved.contains(u.edge) && !f.relaid {
        continue
      }
      // Both sides at a face's own seam take their trims as they are: the original does not ask whether a
      // field that moved only one of them left the seam shut.
      if moved.contains(u.edge) && !(given.get(u.edge) == Some(f.face)) {
        let (row, interval) = net_side_curve(f.net, u)
        for n in 0..<=16 {
          let t = n.to_double() / 16.0
          let on = (c : @brep.Curve, r : (Double, Double)) => {
            curve_at(c, r.0 + (r.1 - r.0) * t).0
          }
          if !(on(row, interval).dist(on(edge.curve, edge.interval)) <=
            fmax(tol, edge.tolerance)) {
            edit_failed(
              "not supported yet: the moved face's edges have no pcurves on it",
            )
          }
        }
      }
      trims[(f.face, 0, k)] = net_side_trim(f.net, u, edge.interval)
    }
  }
  let faces = body.faces.mapi((i, f) => {
    let loops : Array[@brep.Loop] = f.loops.mapi((li, l) => {
      match l {
        Edges(edges~) =>
          Edges(
            edges=edges.mapi((k, u) => {
              match trims.get((i, li, k)) {
                Some(pcurve) => { ..u, pcurve, }
                None => u
              }
            }),
          )
        l => l
      }
    })
    match edits.iter().find_first(e => e.0.face == i) {
      Some((e, _)) => {
        let net = e.net
        let (u_knots, v_knots) = net.knots
        let surface : @brep.Surface = if net.rational {
          RationalSpline(u_knots~, v_knots~, homogeneous=net.points)
        } else {
          Spline(
            u_knots~,
            v_knots~,
            points=net.points.map(r => r.map(q => q.xyz())),
          )
        }
        let domain = if e.relaid {
          (
            (u_knots[0], u_knots[u_knots.length() - 1]),
            (v_knots[0], v_knots[v_knots.length() - 1]),
          )
        } else {
          f.domain
        }
        ({ surface, nurbs: None, loops, domain, } : @brep.Face)
      }
      None =>
        if neighbours.contains(i) {
          { ..f, loops, domain: loops_box(loops).unwrap_or(f.domain), }
        } else {
          f
        }
    }
  })
  let result : @brep.Brep = { ..body, faces, edges, vertices, }
  result.validate_built() catch {
    e => raise Broken("the result: " + e.to_string())
  }
  still_bounds(body, result, edits.map(e => e.0.face), "edited")
  let history = body.faces.mapi((i, _) => {
    let change : @brep.Change = if edited(i) || neighbours.contains(i) {
      Modified
    } else {
      Kept
    }
    same_face(0, i, change)
  })
  { body: result, faces: history, notes: [], }
}
