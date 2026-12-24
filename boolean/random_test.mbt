// Not a port: random solids checked by what must hold whatever the engine does. The volumes
// of a union and an intersection add up to the operands', and a point is in the result
// exactly when the operation says so for the solids' formulas.

///|
priv struct Rng {
  mut state : UInt64
}

///|
/// The next number in [0, 1) (Knuth's 64-bit linear congruential generator).
fn Rng::next(self : Rng) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 32).to_double() / 4294967296.0
}

///|
fn Rng::between(self : Rng, a : Double, b : Double) -> Double {
  a + (b - a) * self.next()
}

///|
/// A whole number from `a` to `b`.
fn Rng::whole(self : Rng, a : Int32, b : Int32) -> Double {
  (a + (self.next() * (b - a + 1).to_double()).to_int()).to_double()
}

///|
fn Rng::point(self : Rng, a : Double, b : Double) -> @values.Vec3 {
  @values.vec3(self.between(a, b), self.between(a, b), self.between(a, b))
}

///|
fn Rng::spot(self : Rng, a : Int32, b : Int32) -> @values.Vec3 {
  @values.vec3(self.whole(a, b), self.whole(a, b), self.whole(a, b))
}

///|
/// A rigid motion.
priv struct Motion {
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
  at : @values.Vec3
}

///|
let still : Motion = {
  x: @values.vec3(1.0, 0.0, 0.0),
  y: @values.vec3(0.0, 1.0, 0.0),
  z: @values.vec3(0.0, 0.0, 1.0),
  at: @values.vec3(0.0, 0.0, 0.0),
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn length(a : @values.Vec3) -> Double {
  dot(a, a).sqrt()
}

///|
/// A random turn (a unit quaternion's) and shift.
fn Rng::motion(self : Rng, reach : Double) -> Motion {
  let (a, b, c, d) = (
    self.between(-1.0, 1.0),
    self.between(-1.0, 1.0),
    self.between(-1.0, 1.0),
    self.between(0.1, 1.0),
  )
  let n = (a * a + b * b + c * c + d * d).sqrt()
  let (w, x, y, z) = (a / n, b / n, c / n, d / n)
  {
    x: @values.vec3(
      1.0 - 2.0 * (y * y + z * z),
      2.0 * (x * y + w * z),
      2.0 * (x * z - w * y),
    ),
    y: @values.vec3(
      2.0 * (x * y - w * z),
      1.0 - 2.0 * (x * x + z * z),
      2.0 * (y * z + w * x),
    ),
    z: @values.vec3(
      2.0 * (x * z + w * y),
      2.0 * (y * z - w * x),
      1.0 - 2.0 * (x * x + y * y),
    ),
    at: self.point(-reach, reach),
  }
}

///|
/// A solid as a record and as a formula: how far inside a point is (negative outside; only
/// the sign and small values matter).
priv struct Body {
  brep : @brep.Brep
  depth : (@values.Vec3) -> Double
  text : String
}

///|
fn least(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn Body::moved(self : Body, m : Motion) -> Body raise {
  let depth = self.depth
  let solid : @primitives.Solid = { brep: self.brep, origins: [], }
  {
    brep: @primitives.transform(
      solid,
      @geom.Matrix::of_axes(m.x, m.y, m.z, m.at),
    ).brep,
    depth: p => {
      let v = @values.vec3(p.x - m.at.x, p.y - m.at.y, p.z - m.at.z)
      depth(@values.vec3(dot(v, m.x), dot(v, m.y), dot(v, m.z)))
    },
    text: self.text + "'",
  }
}

///|
fn block(c : @values.Vec3, s : @values.Vec3) -> Body raise {
  {
    brep: @primitives.make_box(c, s).brep,
    depth: p => {
      let x = least(p.x - c.x, c.x + s.x - p.x)
      let y = least(p.y - c.y, c.y + s.y - p.y)
      let z = least(p.z - c.z, c.z + s.z - p.z)
      least(x, least(y, z))
    },
    text: "box(\{c.x},\{c.y},\{c.z}|\{s.x},\{s.y},\{s.z})",
  }
}

///|
fn rod(
  c : @values.Vec3,
  a : @values.Vec3,
  r : Double,
  h : Double,
) -> Body raise {
  let n = length(a)
  {
    brep: @primitives.make_cylinder(c, a, r, h).brep,
    depth: p => {
      let v = @values.vec3(p.x - c.x, p.y - c.y, p.z - c.z)
      let z = dot(v, a) / n
      let rho = @cmp.maximum(dot(v, v) - z * z, 0.0).sqrt()
      least(r - rho, least(z, h - z))
    },
    text: "rod(\{c.x},\{c.y},\{c.z}|\{a.x},\{a.y},\{a.z}|\{r}|\{h})",
  }
}

///|
fn ball(c : @values.Vec3, r : Double) -> Body raise {
  {
    brep: @primitives.make_sphere(c, r).brep,
    depth: p => r - length(@values.vec3(p.x - c.x, p.y - c.y, p.z - c.z)),
    text: "ball(\{c.x},\{c.y},\{c.z}|\{r})",
  }
}

///|
fn taper(c : @values.Vec3, r0 : Double, r1 : Double, h : Double) -> Body raise {
  let up = @values.vec3(0.0, 0.0, 1.0)
  {
    brep: @primitives.make_cone(c, up, r0, r1, h).brep,
    depth: p => {
      let (x, y, z) = (p.x - c.x, p.y - c.y, p.z - c.z)
      let side = r0 + (r1 - r0) * z / h - (x * x + y * y).sqrt()
      least(side / (1.0 + (r1 - r0).abs() / h), least(z, h - z))
    },
    text: "cone(\{c.x},\{c.y},\{c.z}|\{r0}|\{r1}|\{h})",
  }
}

///|
/// Anywhere, any way round.
fn Rng::free(self : Rng, balls : Bool) -> Body raise {
  let k = if balls { self.next() } else { 0.5 * self.next() }
  if k < 0.25 {
    let s = self.point(3.0, 12.0)
    block(self.point(-8.0, 0.0), s).moved(self.motion(4.0))
  } else if k < 0.5 {
    let axis = self.point(-1.0, 1.0)
    let axis = if length(axis) < 0.1 { still.z } else { axis }
    let r = self.between(1.0, 6.0)
    rod(self.point(-6.0, 6.0), axis, r, self.between(3.0, 14.0))
  } else if k < 0.75 {
    ball(self.point(-3.0, 3.0), self.between(2.0, 6.0))
  } else {
    let (r0, r1) = (self.between(1.0, 5.0), self.between(1.0, 5.0))
    taper(self.point(-3.0, 3.0), r0, r1, self.between(3.0, 12.0))
  }
}

///|
/// On whole millimetres, along the axes: flush, tangent and coincident faces all the time.
fn Rng::grid(self : Rng, balls : Bool) -> Body raise {
  let k = if balls { self.next() } else { 0.8 * self.next() }
  let c = self.spot(-4, 4)
  if k < 0.4 {
    block(c, self.spot(1, 6))
  } else if k < 0.8 {
    let axis = match self.whole(0, 5) {
      0.0 => still.x
      1.0 => still.y
      2.0 => still.z
      3.0 => @values.vec3(-1.0, 0.0, 0.0)
      4.0 => @values.vec3(0.0, -1.0, 0.0)
      _ => @values.vec3(0.0, 0.0, -1.0)
    }
    let r = self.whole(1, 4)
    rod(c, axis, r, self.whole(1, 6))
  } else if k < 0.9 {
    ball(c, self.whole(1, 4))
  } else {
    let r = self.whole(1, 4)
    taper(c, r, self.whole(1, 4) + 0.5, self.whole(1, 6))
  }
}

///|
fn volume(b : @brep.Brep?) -> Double raise {
  match b {
    Some(b) => @boolean.measure(b).0
    None => 0.0
  }
}

///|
priv struct Tally {
  mut ok : Int32
  mut bad : Int32
  mut refused : Int32
}

///|
/// Points clear of both surfaces, at random over the bodies.
fn Rng::samples(
  self : Rng,
  n : Int32,
  near : Array[(@values.Vec3) -> Double],
) -> Array[@values.Vec3] {
  let out = []
  for _ in 0..<n {
    let p = self.point(-10.0, 10.0)
    if near.iter().all(d => d(p).abs() > 1.0e-3) {
      out.push(p)
    }
  }
  out
}

///|
/// All three operations on `a` and `b`: what is wrong with them, if anything.
fn Rng::check_pair(self : Rng, a : Body, b : Body) -> String raise {
  let ops : Array[@boolean.Op] = [Union, Difference, Intersection]
  let r = ops.map(op => @boolean.boolean(a.brep, b.brep, op).body)
  let (va, vb) = (volume(Some(a.brep)), volume(Some(b.brep)))
  let v = r.map(volume)
  let whole = va + vb
  if !((v[0] + v[2] - whole).abs() <= 1.0e-8 * whole) {
    return "union and intersection: \{v[0] + v[2] - whole}"
  }
  if !((v[1] + v[2] - va).abs() <= 1.0e-8 * whole) {
    return "difference and intersection: \{v[1] + v[2] - va}"
  }
  let points = self.samples(40, [a.depth, b.depth])
  for i, op in ops {
    let have = match r[i] {
      Some(b) => @boolean.contains(b, points)
      None => points.map(_ => false)
    }
    for j, p in points {
      let (x, y) = ((a.depth)(p) > 0.0, (b.depth)(p) > 0.0)
      let want = match op {
        Union => x || y
        Difference => x && !y
        Intersection => x && y
      }
      if have[j] != want {
        return "\{p.x}, \{p.y}, \{p.z} on the wrong side"
      }
    }
  }
  ""
}

///|
fn pairs(seed : UInt64, n : Int32, make : (Rng) -> Body raise) -> String raise {
  let rng = { state: seed, }
  let t = { ok: 0, bad: 0, refused: 0, }
  for i in 0..<n {
    let a = make(rng)
    let b = make(rng)
    let why = rng.check_pair(a, b) catch {
      e => {
        t.refused += 1
        println("\{i} \{a.text} \{b.text}: \{e}")
        continue
      }
    }
    if why == "" {
      t.ok += 1
    } else {
      t.bad += 1
      println("\{i} \{a.text} \{b.text}: \{why}")
    }
  }
  "\{t.ok} right, \{t.bad} wrong, \{t.refused} refused"
}

///|
test "random boxes and cylinders in general position" {
  inspect(
    pairs(1, 100, r => r.free(false)),
    content="100 right, 0 wrong, 0 refused",
  )
}

///|
test "random boxes and cylinders flush, tangent and coincident" {
  inspect(
    pairs(2, 300, r => r.grid(false)),
    content="300 right, 0 wrong, 0 refused",
  )
}

///|
test "random boxes, cylinders, spheres and cones in general position" {
  inspect(
    pairs(3, 60, r => r.free(true)),
    content="60 right, 0 wrong, 0 refused",
  )
}

///|
test "random boxes, cylinders, spheres and cones flush, tangent and coincident" {
  inspect(
    pairs(4, 200, r => r.grid(true)),
    content="200 right, 0 wrong, 0 refused",
  )
}

///|
/// `n` bodies, each made by `steps` operations one after another, all moved the same way.
fn chains(
  seed : UInt64,
  n : Int32,
  steps : Int32,
  turned : Bool,
) -> String raise {
  let rng = { state: seed, }
  let t = { ok: 0, bad: 0, refused: 0, }
  for i in 0..<n {
    let m = if turned { rng.motion(50.0) } else { still }
    let place = (b : Body) => if turned { b.moved(m) } else { b }
    let first = place(rng.grid(true))
    let mut body = first.brep
    let mut inside : (@values.Vec3) -> Bool = p => (first.depth)(p) > 0.0
    let near = [first.depth]
    let mut why = ""
    let mut text = first.text
    try {
      for _ in 0..<steps {
        let tool = place(rng.grid(true))
        let k = rng.next()
        let op : @boolean.Op = if k < 0.35 {
          Union
        } else if k < 0.85 {
          Difference
        } else {
          Intersection
        }
        text += " \{if k < 0.35 { "+" } else if k < 0.85 { "-" } else { "&" }} \{tool.text}"
        let r = @boolean.boolean(body, tool.brep, op).body
        let rest = @boolean.boolean(
            body,
            tool.brep,
            if op is Difference {
              Intersection
            } else if op is Union {
              Intersection
            } else {
              Difference
            },
          ).body
        let (va, vb) = (volume(Some(body)), volume(Some(tool.brep)))
        let whole = if op is Union { va + vb } else { va }
        if !((volume(r) + volume(rest) - whole).abs() <= 1.0e-7 * (va + vb)) {
          why = "volume \{volume(r) + volume(rest) - whole}"
          break
        }
        let was = inside
        inside = match op {
          Union => p => was(p) || (tool.depth)(p) > 0.0
          Difference => p => was(p) && !((tool.depth)(p) > 0.0)
          Intersection => p => was(p) && (tool.depth)(p) > 0.0
        }
        near.push(tool.depth)
        guard r is Some(b) else { break }
        body = b
        let points = []
        for _ in 0..<30 {
          let p = rng.point(-9.0, 9.0)
          let q = if turned {
            @values.vec3(
              m.at.x + p.x * m.x.x + p.y * m.y.x + p.z * m.z.x,
              m.at.y + p.x * m.x.y + p.y * m.y.y + p.z * m.z.y,
              m.at.z + p.x * m.x.z + p.y * m.y.z + p.z * m.z.z,
            )
          } else {
            p
          }
          if near.iter().all(d => d(q).abs() > 1.0e-3) {
            points.push(q)
          }
        }
        let have = @boolean.contains(body, points)
        for j, p in points {
          if have[j] != inside(p) {
            why = "\{p.x}, \{p.y}, \{p.z} on the wrong side"
          }
        }
      }
      if why == "" {
        t.ok += 1
      } else {
        t.bad += 1
        println("\{i} \{text}: \{why}")
      }
    } catch {
      e => {
        t.refused += 1
        println("\{i} \{text}: \{e}")
      }
    }
  }
  "\{t.ok} right, \{t.bad} wrong, \{t.refused} refused"
}

///|
test "one operation after another, on the axes" {
  inspect(chains(5, 40, 6, false), content="40 right, 0 wrong, 0 refused")
}

///|
test "one operation after another, turned and shifted" {
  inspect(chains(6, 40, 6, true), content="40 right, 0 wrong, 0 refused")
}
