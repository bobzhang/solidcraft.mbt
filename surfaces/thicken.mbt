// Thickening: `thicken` of crates/kernel-solidcore/src/surfaces.rs, its checks and messages.
// The original hands the walls and skins to SMLib; here faces whose offsets are flat or turned
// too are thickened: smooth ones below, the others by faces/sheets.mbt.

///|
/// The longest thickness, either way (mm).
const MAX_THICKNESS : Double = 1.0e6

///|
/// The sheet `body` thickened to a solid by `thickness` along the side it faces (against it
/// when negative), or by half of it each way when `symmetric`. Operand 0 is `body`.
///
/// Faces come, for each sheet face, first its walls in the order of its boundary edges (origin
/// `Edge`: the original's names are `F<id>:blend(<edge name>)`), then its offset (`Offset`:
/// `F<id>:inner(<face name>)`), then the face itself (`Face`, which keeps its name).
///
/// Covered: flat faces and walls of cylinders, cones, spheres and tori, run smoothly on from one
/// another or meeting at sharp edges, where the skins run on until they meet;
/// spline faces that cover their nets and run smoothly on, unless the body is thin (`THIN`).
pub fn thicken(
  body : @brep.Brep,
  thickness : Double,
  symmetric : Bool,
) -> Made raise SurfacesError {
  let flat = body.faces.map(plane_of_net)
  let others = body.faces
    .mapi((i, f) => {
      flat[i] is None && f.surface is (Spline(..) | RationalSpline(..))
    })
    .any(x => x)
  if others || flat.all(f => f is None) {
    return thicken_faces(body, thickness, symmetric)
  }
  // Flat faces held as nets: thickened as the planes they are, and nets again in the end.
  let planes = body.faces.mapi((i, f) => flat[i].unwrap_or(f))
  let made = thicken_faces({ ..body, faces: planes, }, thickness, symmetric)
  let faces = made.body.faces.mapi((i, f) => {
    match made.faces.get(i) {
      Some({ origins: [Face(face=k, ..) | Offset(face=k, ..)], .. }) if flat.get(
          k,
        )
        is Some(Some(_)) => net_of_plane(f)
      _ => f
    }
  })
  { ..made, body: { ..made.body, faces, }, }
}

///|
/// A flat face held as a net of four points, as the walls of curves that only move are, with its plane over the
/// same (u, v); `None` for any other.
fn plane_of_net(f : @brep.Face) -> @brep.Face? {
  guard f.nurbs is None &&
    f.surface
    is Spline(
      u_knots=[a, b, c, d],
      v_knots=[p, q, r, t],
      points=[[o, y], [x, z]],
    ) &&
    a == b &&
    c == d &&
    a < c &&
    p == q &&
    r == t &&
    p < r else {
    return None
  }
  let (u, v) = (x - o, y - o)
  guard (z - o - u - v).len() <= 1.0e-9 && u.cross(v).len() > 0.0 else {
    return None
  }
  let (u_axis, v_axis) = (u.scale(1.0 / (c - a)), v.scale(1.0 / (r - p)))
  Some({
    ..f,
    surface: Plane(
      origin=o - u_axis.scale(a) - v_axis.scale(p),
      u_axis~,
      v_axis~,
    ),
  })
}

///|
/// The other way round (`plane_of_net`).
fn net_of_plane(f : @brep.Face) -> @brep.Face {
  guard f.nurbs is None && f.surface is Plane(origin~, u_axis~, v_axis~) else {
    return f
  }
  let (u, v) = f.domain
  guard u.0 < u.1 && v.0 < v.1 else { return f }
  let point = (s : Double, t : Double) => {
    origin + u_axis.scale(s) + v_axis.scale(t)
  }
  {
    ..f,
    surface: Spline(
      u_knots=[u.0, u.0, u.1, u.1],
      v_knots=[v.0, v.0, v.1, v.1],
      points=[
        [point(u.0, v.0), point(u.0, v.1)],
        [point(u.1, v.0), point(u.1, v.1)],
      ],
    ),
  }
}

///|
/// `thicken`, with flat faces on planes.
fn thicken_faces(
  body : @brep.Brep,
  thickness : Double,
  symmetric : Bool,
) -> Made raise SurfacesError {
  let net = Net::new(body.tolerance)
  let numbers = net.add(body, i => Some(same_face(0, i, Modified)))
  let count = net.uses()
  let number = net.edges.length()
  // the faces two others hold together must face one way
  for e in 0..<number {
    if at(count, e) == 2 {
      let sides = []
      for i, f in net.faces {
        for l in f.loops {
          for u in l {
            if u.edge == e {
              sides.push((i, u.forward == f.forward))
            }
          }
        }
      }
      if sides is [(a, s), (b, t)] && s == t {
        raise Refused(
          "not supported yet: thickening a sheet whose faces face different ways (faces \{a} and \{b}): turn them to one side with Reverse Normal first",
        )
      }
    }
  }
  let closed = body.regions.length() > 1
  if closed &&
    (body.shells.length() != 1 || body.regions[1:].iter().any(r => r.void_)) {
    raise Refused(
      "thicken: cannot thicken a closed body that has multiple shells or an inner cavity",
    )
  }
  guard thickness.abs() <= MAX_THICKNESS else {
    raise Refused(
      "thicken: the thickness must be at most 1000000 mm either way",
    )
  }
  guard thickness.is_finite() && thickness.abs() > 1.0e-9 else {
    raise Refused("thickness must be non-zero")
  }
  if closed {
    return thicken_turned(body, thickness, symmetric)
  }
  let made = try {
    if net.faces.iter().any(NFace::on_net) {
      thicken_skins(net, numbers, thickness, symmetric)
    } else {
      thicken_smooth(net, numbers, thickness, symmetric) catch {
        NotCovered(_) => thicken_turned(body, thickness, symmetric)
        e => raise e
      }
    }
  } catch {
    NotCovered(_) if net.touches_in_a_point() => raise Refused(NOT_CLOSED)
    e => raise e
  }
  let solid = Net::of(made.body, 0)
  // Parts that share a corner alone share the wall's edge there: no closed solid (`thicken` of
  // solidcore/crates/solidcore-ops/src/offset.rs takes no other).
  if solid.uses().iter().any(n => n > 2) {
    raise Refused(NOT_CLOSED)
  }
  solid.none_back_to_back()
  made
}

///|
const NOT_CLOSED : String = "SMLib thicken: operation: SMLib's result is not a closed solid"

///|
/// Whether parts of the sheet share a corner alone, all facing one way there: the walls of all of
/// them meet in one edge.
fn Net::touches_in_a_point(self : Net) -> Bool raise SurfacesError {
  let count = self.uses()
  let free = self.vertices.map(_ => 0)
  for e, edge in self.edges {
    if at(count, e) == 1 {
      put(free, edge.ends.0, at(free, edge.ends.0) + 1)
      put(free, edge.ends.1, at(free, edge.ends.1) + 1)
    }
  }
  for v, n in free {
    if n <= 2 {
      continue
    }
    let p = at(self.vertices, v).point
    let ways = []
    for f in self.faces {
      if f.loops.any(l => {
          l.any(u => {
            self.edges.get(u.edge) is Some(e) &&
            (e.ends.0 == v || e.ends.1 == v)
          })
        }) {
        ways.push(f.facing(p) catch { _ => return false })
      }
    }
    if ways is [first, .. rest] && rest.all(w => (w - first).len() <= 1.0e-9) {
      return true
    }
  }
  false
}

///|
/// Raises where two flat faces lie on one another, facing apart: a solid that touches itself,
/// as at the ends of a round on a sheet that runs on past it.
fn Net::none_back_to_back(self : Net) -> Unit raise SurfacesError {
  let flat = []
  for i, f in self.faces {
    guard f.surface is Plane(origin~, u_axis=x, v_axis=y) else { continue }
    let points = []
    for l in f.loops {
      for u in l {
        for s in at(self.edges, u.edge).samples(8) {
          points.push(s.1)
        }
      }
    }
    flat.push(
      (i, f.facing(origin), ({ origin, x, y, } : @values.Plane), points),
    )
  }
  for k, a in flat {
    for b in flat[:k] {
      if a.1.dot(b.1) > -1.0 + 1.0e-9 ||
        (a.2.origin - b.2.origin).dot(a.1).abs() > 1.0e-6 {
        continue
      }
      let box = (points : Array[@values.Vec3]) => {
        let mut lo = v2(@double.infinity, @double.infinity)
        let mut hi = v2(-@double.infinity, -@double.infinity)
        for p in points {
          let q = in_plane(a.2, p)
          lo = v2(fmin(lo.x, q.x), fmin(lo.y, q.y))
          hi = v2(fmax(hi.x, q.x), fmax(hi.y, q.y))
        }
        (lo, hi)
      }
      let (la, ha) = box(a.3)
      let (lb, hb) = box(b.3)
      if fmin(ha.x, hb.x) - fmax(la.x, lb.x) <= 1.0e-6 ||
        fmin(ha.y, hb.y) - fmax(la.y, lb.y) <= 1.0e-6 {
        continue
      }
      let shared = regions_of(
        [self.region_on(at(self.faces, a.0), a.2)],
        [self.region_on(at(self.faces, b.0), a.2)],
        Intersection,
        1.0e-7,
      )
      if area_of(shared) > 1.0e-9 {
        raise NotCovered("a thickened sheet that touches itself")
      }
    }
  }
}

///|
/// Flat faces and cylinder walls cut square that run smoothly on from one another.
fn thicken_smooth(
  net : Net,
  numbers : Array[Int32?],
  thickness : Double,
  symmetric : Bool,
) -> Made raise SurfacesError {
  let count = net.uses()
  let number = net.edges.length()
  // half each way is the same solid either way round: the skin behind keeps the face's name
  let d = if symmetric { thickness.abs() } else { thickness }
  let base = if symmetric { net.moved_whole(-d / 2.0) } else { net }
  let far = base.moved_whole(d)
  let out = Net::new(net.tolerance)
  out.vertices.append(base.vertices)
  out.vertices.append(far.vertices)
  let corners = base.vertices.length()
  out.edges.append(base.edges)
  for e in far.edges {
    out.edges.push({ ..e, ends: (e.ends.0 + corners, e.ends.1 + corners), })
  }
  let post : Map[Int32, Int32] = Map([])
  let post_at = (v : Int32) => {
    match post.get(v) {
      Some(n) => n
      None => {
        let n = out.edges.length()
        out.edges.push({
          curve: Line(
            start=at(out.vertices, v).point,
            end=at(out.vertices, v + corners).point,
          ),
          nurbs: None,
          interval: (0.0, 1.0),
          ends: (v, v + corners),
          tolerance: net.tolerance,
        })
        post[v] = n
        n
      }
    }
  }
  let old_of : Map[Int32, Int32] = Map([])
  for k, n in numbers {
    if n is Some(n) {
      old_of[n] = k
    }
  }
  for i, f in base.faces {
    let ahead = d > 0.0
    for l in f.loops {
      for u in l {
        if at(count, u.edge) != 1 {
          continue
        }
        let from : @brep.FaceHistory = {
          origins: [Edge(operand=0, edge=found(old_of, u.edge))],
          change: Generated,
        }
        let e = at(out.edges, u.edge)
        let high = u.edge + number
        // the solid lies on the left of the loop seen from the side the face faces
        let along = u.forward == f.forward
        if f.surface is Cylinder(_) && !(e.curve is Line(..)) {
          let s = e.samples(2)
          let (_, p, t) = at(s, 1)
          let t = if along { t } else { -t }
          let out_way = t.cross(f.facing(p))
          out.ring_wall(u.edge, high, post_at, out_way, from)
          continue
        }
        let first = post_at(e.ends.0)
        let last = post_at(e.ends.1)
        let h = at(out.vertices, e.ends.0 + corners).point -
          at(out.vertices, e.ends.0).point
        let g = at(out.vertices, e.ends.1 + corners).point -
          at(out.vertices, e.ends.1).point
        if h.dist(g) > 1.0e-9 * (1.0 + h.len()) {
          raise NotCovered("thickening past a slanted edge")
        }
        out.wall((u.edge, high, first, last), h, along != ahead, from)
      }
    }
    let skin = at(far.faces, i)
    out.faces.push({
      ..skin,
      loops: skin.loops.map(l => l.map(u => { ..u, edge: u.edge + number, })),
      forward: f.forward == ahead,
      from: { origins: [Offset(operand=0, face=i)], change: Generated, },
    })
    out.faces.push({ ..f, forward: f.forward != ahead, })
  }
  out.made()
}

///|
/// The flat wall between an arc and the arc about the same axis in its plane it is moved to.
fn Net::ring_wall(
  self : Net,
  low : Int32,
  high : Int32,
  post_at : (Int32) -> Int32 raise SurfacesError,
  out_way : @values.Vec3,
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let a = at(self.edges, low)
  let b = at(self.edges, high)
  let (fa, fb) = (a.form(), b.form())
  guard (fa.round(), fb.round()) is (Some((frame, ra)), Some((other, rb))) &&
    frame.origin.dist(other.origin) <= 1.0e-7 &&
    a.interval == b.interval else {
    raise NotCovered("thickening past a slanted edge")
  }
  let (o, x, y) = (frame.origin, frame.x_axis, frame.y_axis)
  let use_ = (edge, forward, form : Form) => {
    ({ edge, forward, pcurve: form.on_plane(o, x, y), } : NUse)
  }
  let grows = rb > ra
  let loops = if a.ends.0 == a.ends.1 {
    let (outer, inner) = if grows {
      (use_(high, true, fb), use_(low, false, fa))
    } else {
      (use_(low, true, fa), use_(high, false, fb))
    }
    [[outer], [inner]]
  } else {
    let first = post_at(a.ends.0)
    let last = post_at(a.ends.1)
    let first_form = at(self.edges, first).form()
    let last_form = at(self.edges, last).form()
    [
      if grows {
        [
          use_(high, true, fb),
          use_(last, false, last_form),
          use_(low, false, fa),
          use_(first, true, first_form),
        ]
      } else {
        [
          use_(low, true, fa),
          use_(last, true, last_form),
          use_(high, false, fb),
          use_(first, false, first_form),
        ]
      },
    ]
  }
  guard uv_box(loops) is Some(domain) else {
    raise Broken("a wall with no size")
  }
  self.faces.push({
    surface: Plane(origin=o, u_axis=x, v_axis=y),
    nurbs: None,
    domain,
    loops,
    forward: x.cross(y).dot(out_way) > 0.0,
    from,
  })
}

///|
fn moved_plane(
  s : @brep.Surface,
  d : @values.Vec3,
) -> @brep.Surface raise SurfacesError {
  match s {
    Plane(origin~, u_axis~, v_axis~) =>
      Plane(origin=origin + d, u_axis~, v_axis~)
    PlaneThrough(origin~, u_point~, v_point~) =>
      PlaneThrough(origin=origin + d, u_point=u_point + d, v_point=v_point + d)
    _ => raise NotCovered("moving a curved face")
  }
}
