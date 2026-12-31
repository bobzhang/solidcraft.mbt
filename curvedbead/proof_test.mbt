// Beads of a round post on a round pipe, against what the joint's own geometry says, worked out
// here without the builder: the volume by an integral along the joint's curve, the height of the
// face over the root at many places, and the skin of the bead as triangles that close and nowhere
// pass through each other.

///|
/// A post of radius `q` on a pipe of radius `pipe` along x, leaning `lean` degrees towards x and
/// `off` beside the pipe's middle, both hollow by `wall` where it isn't zero.
priv struct Post {
  pipe : Double
  q : Double
  off : Double
  lean : Double
  wall : Double
  legs : (Double, Double)
}

///|
/// A place on the joint's curve: the point, the way along, the post's and the pipe's outward
/// normals, and how the ways of the two legs open.
priv struct Place {
  p : Vec3
  t : Vec3
  open : Double
  up : Vec3
  down : Vec3
}

///|
fn Post::axis(self : Post) -> Vec3 {
  let lean = self.lean * PI / 180.0
  vec3(@det.sin(lean), 0.0, @det.cos(lean))
}

///|
fn norm(v : Vec3) -> Vec3 {
  v.scale(1.0 / v.len())
}

///|
/// How far `p` is outside the post and the pipe.
fn Post::outside(self : Post, p : Vec3) -> (Double, Double) {
  let v = p - vec3(0.0, self.off, 0.0)
  let a = self.axis()
  (
    (v - a.scale(v.dot(a))).len() - self.q,
    (p.y * p.y + p.z * p.z).sqrt() - self.pipe,
  )
}

///|
/// The joint's curve at the angle `phi` round the post.
fn Post::place(self : Post, phi : Double) -> Place {
  let a = self.axis()
  let side = vec3(a.z, 0.0, -a.x)
  let out = side.scale(@det.cos(phi)) + vec3(0.0, @det.sin(phi), 0.0)
  let c = vec3(0.0, self.off, 0.0) + out.scale(self.q)
  let high = (self.pipe * self.pipe - c.y * c.y).max(0.0).sqrt()
  let p = c + a.scale((high - c.z) / a.z)
  let round = vec3(0.0, p.y, p.z).scale(1.0 / self.pipe)
  let t = norm(out.cross(round))
  let turned = (n : Vec3, away : Vec3) => {
    let d = norm(n.cross(t))
    if d.dot(away) < 0.0 {
      -d
    } else {
      d
    }
  }
  let up = turned(out, round)
  let down = turned(round, out)
  { p, t, open: @det.acos(up.dot(down).max(-1.0).min(1.0)), up, down, }
}

///|
/// The point `far` from the root in the plane square to the curve, on the post or on the pipe:
/// found by halving the angle from the leg's own way.
fn Post::toe(self : Post, at : Place, far : Double, on_post : Bool) -> Vec3 {
  let (e, other) = if on_post { (at.up, at.down) } else { (at.down, at.up) }
  let f = norm(other - e.scale(other.dot(e)))
  let point = (x : Double) => {
    at.p + (e.scale(@det.cos(x)) + f.scale(@det.sin(x))).scale(far)
  }
  let off = (x : Double) => {
    let (post, pipe) = self.outside(point(x))
    if on_post {
      post
    } else {
      pipe
    }
  }
  let mut lo = -1.2
  let mut hi = 0.3
  for _ in 0..<60 {
    let mid = 0.5 * (lo + hi)
    if off(mid) < 0.0 {
      lo = mid
    } else {
      hi = mid
    }
  }
  point(0.5 * (lo + hi))
}

///|
/// The legs there: whole up to an opening of 135 degrees, then down a sine to none at 180.
fn Post::legs_at(self : Post, at : Place) -> (Double, Double) {
  let left = ((PI - at.open) / (0.25 * PI)).max(0.0).min(1.0)
  let share = @det.sin(left * 0.5 * PI)
  (self.legs.0 * share, self.legs.1 * share)
}

///|
/// The section's area there and its middle, its sides read in `n` steps.
fn Post::section(self : Post, at : Place, n : Int32) -> (Double, Vec3) {
  let (z1, z2) = self.legs_at(at)
  if z1 < 1.0e-6 || z2 < 1.0e-6 {
    return (0.0, at.p)
  }
  let points = [at.p]
  for k in 1..<(n + 1) {
    points.push(self.toe(at, z2 * k.to_double() / n.to_double(), false))
  }
  for k = n; k > 0; k = k - 1 {
    points.push(self.toe(at, z1 * k.to_double() / n.to_double(), true))
  }
  let mut twice = 0.0
  let mut sum = vec3(0.0, 0.0, 0.0)
  for k in 1..<(points.length() - 1) {
    let (u, v) = (points[k] - at.p, points[k + 1] - at.p)
    let area = u.cross(v).dot(at.t)
    twice += area
    sum = sum + (u + v).scale(area / 3.0)
  }
  (twice.abs() / 2.0, at.p + sum.scale(1.0 / twice))
}

///|
/// The bead's volume, the section's area along the way of its middle.
fn Post::volume(self : Post) -> Double {
  let n = 720
  let step = 2.0 * PI / n.to_double()
  let mut total = 0.0
  for i in 0..<n {
    let phi = (i.to_double() + 0.5) * step
    let at = self.place(phi)
    let h = 1.0e-4
    let (a, b) = (self.place(phi - h), self.place(phi + h))
    let way = (b.p - a.p).scale(0.5 / h)
    let turn = (b.t - a.t).scale(0.5 / h)
    let sign = if way.dot(at.t) < 0.0 { -1.0 } else { 1.0 }
    let slice = (steps : Int32) => {
      let (area, middle) = self.section(at, steps)
      area * (way.len() - sign * turn.dot(middle - at.p)) * step
    }
    // the steps' own error goes with their square
    let (rough, fine) = (slice(16), slice(32))
    total += fine + (fine - rough) / 3.0
  }
  total
}

///|
fn Post::parts(self : Post) -> (@brep.Brep, @brep.Brep) raise {
  let r = self.pipe
  let from = vec3(-6.0 * r, 0.0, 0.0)
  let long = 12.0 * r
  let bar = (p, axis, radius, height) => {
    @primitives.make_cylinder(p, axis, radius, height).brep
  }
  let whole = bar(from, along_x, r, long)
  let base = vec3(0.0, self.off, 0.0)
  let high = 3.5 * r
  let post = both(bar(base, self.axis(), self.q, high), whole, Difference)
  if self.wall == 0.0 {
    return (post, whole)
  }
  (
    both(
      post,
      bar(base, self.axis(), self.q - self.wall, high + 1.0),
      Difference,
    ),
    both(
      whole,
      bar(from - along_x, along_x, r - self.wall, long + 2.0),
      Difference,
    ),
  )
}

///|
/// Whether two triangles pass through each other: an edge of one goes through the other's inside.
fn pierces(
  a : (Vec3, Vec3, Vec3),
  b : (Vec3, Vec3, Vec3),
  tol : Double,
) -> Bool {
  let through = (p : Vec3, q : Vec3, t : (Vec3, Vec3, Vec3)) => {
    let n = (t.1 - t.0).cross(t.2 - t.0)
    let size = n.len()
    if size < 1.0e-14 {
      return false
    }
    let n = n.scale(1.0 / size)
    let (d, e) = ((p - t.0).dot(n), (q - t.0).dot(n))
    if !((d > tol && e < -tol) || (d < -tol && e > tol)) {
      return false
    }
    let x = p + (q - p).scale(d / (d - e))
    let inside = (u : Vec3, v : Vec3) => {
      (v - u).cross(x - u).dot(n) > tol * (v - u).len()
    }
    inside(t.0, t.1) && inside(t.1, t.2) && inside(t.2, t.0)
  }
  through(a.0, a.1, b) ||
  through(a.1, a.2, b) ||
  through(a.2, a.0, b) ||
  through(b.0, b.1, a) ||
  through(b.1, b.2, a) ||
  through(b.2, b.0, a)
}

///|
/// How many edges of a skin of triangles aren't shared by exactly two, turned the opposite ways, and
/// how many pairs of triangles pass through each other.
fn skin(mesh : @tess.BodyMesh) -> (Int32, Int32) {
  let ids : Map[String, Int32] = Map([])
  let id = mesh.positions.map(p => {
    let key = "\{(p.x * 1.0e7).round()},\{(p.y * 1.0e7).round()},\{(p.z * 1.0e7).round()}"
    match ids.get(key) {
      Some(i) => i
      None => {
        let i = ids.length()
        ids[key] = i
        i
      }
    }
  })
  let edges : Map[(Int32, Int32), Int32] = Map([])
  let tris = []
  for t in mesh.triangles {
    let k = (id[t.0], id[t.1], id[t.2])
    if k.0 == k.1 || k.1 == k.2 || k.2 == k.0 {
      continue
    }
    let (a, b, c) = (
      mesh.positions[t.0],
      mesh.positions[t.1],
      mesh.positions[t.2],
    )
    tris.push(((a, b, c), a.x.min(b.x).min(c.x), a.x.max(b.x).max(c.x)))
    for e in [(k.0, k.1), (k.1, k.2), (k.2, k.0)] {
      let (key, one) = if e.0 < e.1 { (e, 1) } else { ((e.1, e.0), 1000) }
      edges[key] = edges.get(key).unwrap_or(0) + one
    }
  }
  let mut open = 0
  for _, n in edges {
    if n != 1001 {
      open += 1
    }
  }
  tris.sort_by((a, b) => a.1.compare(b.1))
  let mut crossed = 0
  for i, a in tris {
    let range = (t : (Vec3, Vec3, Vec3), f : (Vec3) -> Double) => {
      let (u, v, w) = (f(t.0), f(t.1), f(t.2))
      (u.min(v).min(w), u.max(v).max(w))
    }
    let (ay, az) = (range(a.0, p => p.y), range(a.0, p => p.z))
    for j in (i + 1)..<tris.length() {
      let b = tris[j]
      if b.1 > a.2 {
        break
      }
      let (by, bz) = (range(b.0, p => p.y), range(b.0, p => p.z))
      if by.0 > ay.1 || by.1 < ay.0 || bz.0 > az.1 || bz.1 < az.0 {
        continue
      }
      if pierces(a.0, b.0, 1.0e-6) {
        crossed += 1
      }
    }
  }
  (open, crossed)
}

///|
/// Welds the joint and proves the bead: `flush` for a post so wide that the joint opens to all but
/// flush at its sides, where the face has to stand prouder than flat.
fn prove(post : Post, flush~ : Bool = false) -> Unit raise {
  let (wall, seat) = post.parts()
  let bodies = [@curvedbead.Body::new(wall), @curvedbead.Body::new(seat)]
  let mut index = -1
  let mut near = 1.0e-3
  for i in 0..<wall.edges.length() {
    guard bodies[0].edge_middle(i) is Some(p) else { continue }
    let (a, b) = post.outside(p)
    if a.abs().max(b.abs()) < near {
      near = a.abs().max(b.abs())
      index = i
    }
  }
  guard @curvedbead.read(
      [{ part: 0, index, edge: true, }],
      bodies,
      ["post", "pipe"],
      true,
      false,
    )
    is Some(reading) else {
    fail("not read")
  }
  let made = reading.weld({ legs: post.legs, finish: Flat, }, Square)
  assert_eq(made.notices, [])
  guard made.bodies is [bead] else { fail("not one bead") }
  bead.validate_built()
  assert_eq(@boolean.lumps(bead).length(), 1)
  // closed, crossing itself nowhere, in neither part
  let mesh = @tess.tessellate(
    bead,
    Tolerance({ chord: 5.0e-3, angle: Some(0.3), }),
  )
  assert_eq(skin(mesh), (0, 0))
  for p in mesh.positions {
    let (a, b) = post.outside(p)
    assert_true(a > -5.0e-6 && b > -5.0e-6)
  }
  let more = @boolean.measure(bead).0 / post.volume() - 1.0
  if flush {
    assert_true(more > 0.0 && more < 3.0e-3)
  } else {
    assert_true(more.abs() < 1.0e-6)
  }
  let caster = @boolean.Caster::new(bead)
  for i in 0..<24 {
    let at = post.place((i.to_double() + 0.37) * 2.0 * PI / 24.0)
    let (z1, z2) = post.legs_at(at)
    if z1.min(z2) < 0.2 {
      continue
    }
    let (w, s) = (post.toe(at, z1, true), post.toe(at, z2, false))
    let c = norm(s - w)
    let out = at.up + at.down
    let m = norm(out - c.scale(out.dot(c)))
    let throat = (w - at.p).dot(m)
    let mut found = 0.0
    for h in caster.hits(at.p - m, m) {
      found = found.max((h.point - at.p).dot(m))
    }
    if flush {
      // (a ray that only just meets a face isn't told)
      assert_true(
        found < 1.0e-6 || (found > throat - 1.0e-6 && found < throat + 0.05),
      )
    } else {
      assert_true((found - throat).abs() < 5.0e-5)
    }
  }
}

///|
test "a post on a pipe, upright, beside its middle and leaning" {
  let post : Post = {
    pipe: 20.0,
    q: 10.0,
    off: 0.0,
    lean: 0.0,
    wall: 1.5,
    legs: (4.0, 4.0),
  }
  prove(post)
  prove({ ..post, wall: 0.5, legs: (3.0, 5.0), })
  prove({ ..post, q: 8.0, off: 5.0, lean: 35.0, wall: 0.8, legs: (3.0, 3.0), })
  prove({ ..post, lean: 60.0, legs: (3.0, 3.0), })
  prove({ ..post, pipe: 6.0, q: 2.0, wall: 0.0, legs: (1.0, 1.0), })
}

///|
test "a post nearly as wide as its pipe" {
  let post : Post = {
    pipe: 20.0,
    q: 17.0,
    off: 0.0,
    lean: 0.0,
    wall: 2.0,
    legs: (3.0, 3.0),
  }
  prove(post)
  prove({ ..post, lean: 45.0, })
  prove({ ..post, q: 19.8, }, flush=true)
}
