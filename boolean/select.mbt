// Not a port (see error.mbt): which parts the result keeps. Parts on the other body's own
// faces are found first; the rest go by one ray for each patch of parts that no crossing
// separates.

///|
/// Where the ray from `p` along the unit `d` meets the whole surface, `None` where it
/// grazes it.
fn Srf::ray(self : Srf, p : @values.Vec3, d : @values.Vec3) -> Array[Double]? {
  match self {
    Plane(n~, ..) => {
      let c = n.dot(d)
      if c.abs() < 1.0e-4 {
        return if self.dist(p).abs() > 1.0e-3 { Some([]) } else { None }
      }
      Some([-self.dist(p) / c])
    }
    Wall(w) => w.ray(p, d)
    Net(w) => w.ray(p, d)
    Spun(w) => w.skin.ray(p, d)
    Cap(w) => w.skin.ray(p, d)
    Torus(a, big~, r~) => {
      let far = p.dist(a.o) + big + r + 1.0
      let line = Crv::Line(p, d)
      let found = curve_equation(line, -1.0, far, self, 1.0e-5, inf, _ => 0.0) catch {
        _ => return None
      }
      guard found is Some(At(ts)) else { return None }
      if ts.iter().any(t => self.grad(along(p, t, d)).dot(d).abs() < 1.0e-3) {
        return None
      }
      Some(ts)
    }
    Other(_) => None
    _ => {
      let (a, b, c) = self.form_along(p, d)
      let scale = match self {
        Cylinder(_, r~) | Sphere(_, r~) => r
        _ => 1.0
      }
      if a.abs() < 1.0e-8 {
        // along a cylinder's axis or a cone's side
        return if self is Cylinder(_, ..) && c.abs() > 1.0e-3 * scale {
          Some([])
        } else {
          None
        }
      }
      let disc = b * b - a * c
      if disc.abs() < 1.0e-6 * scale * scale {
        return None
      }
      if disc < 0.0 {
        return Some([])
      }
      let r = disc.sqrt()
      let ts = [(-b - r) / a, (-b + r) / a]
      match self {
        Cone(x, r0~, k~, ..) => {
          let out = []
          for t in ts {
            let rho = r0 + k * (along(p, t, d) - x.o).dot(x.z)
            if rho.abs() < 1.0e-4 {
              return None
            }
            if rho > 0.0 {
              out.push(t)
            }
          }
          Some(out)
        }
        _ => Some(ts)
      }
    }
  }
}

///|
/// Whether the half line meets the box.
fn Box::hit(self : Box, p : @values.Vec3, d : @values.Vec3) -> Bool {
  let mut lo = 0.0
  let mut hi = inf
  for
    s in [
      (p.x, d.x, self.x0, self.x1),
      (p.y, d.y, self.y0, self.y1),
      (p.z, d.z, self.z0, self.z1),
    ] {
    let (o, v, a, b) = s
    let (a, b) = (a - 1.0e-3, b + 1.0e-3)
    if v == 0.0 {
      if o < a || o > b {
        return false
      }
    } else {
      let t0 = (a - o) / v
      let t1 = (b - o) / v
      lo = dmax(dmin(t0, t1), lo)
      hi = dmin(dmax(t0, t1), hi)
    }
  }
  lo <= hi
}

///|
let ways : Array[(Double, Double, Double)] = [
  (0.5377, 0.3029, 0.7868),
  (-0.6313, 0.7419, 0.2261),
  (0.2939, -0.8367, 0.4621),
  (0.7717, 0.5903, -0.2371),
  (-0.3121, -0.4447, -0.8395),
  (0.1213, 0.9437, -0.3078),
  (-0.9043, -0.1931, 0.3808),
  (0.6151, -0.3643, -0.6993),
  (0.0871, 0.0453, 0.9952),
  (0.9931, -0.0759, 0.0891),
  (-0.0613, 0.9967, 0.0537),
  (-0.4813, 0.0717, -0.8736),
]

///|
/// Whether the point lies in the body's material: rays, until one meets every face clear of
/// its edges; the number it crosses and the side of the first must agree. `on` is the
/// surface the point is on, when that may be a sphere's shallow cap (or the disc that cuts
/// one off): their rims are exact, so there the sign of a depth under the tolerance tells.
fn Work::holds(
  self : Work,
  op : Int32,
  p : @values.Vec3,
  on? : Srf,
) -> Bool raise BooleanError {
  if !self.boxes[op].holds(p, self.eps) {
    return false
  }
  let faces = if op == 0 {
    self.faces[0:self.split]
  } else {
    self.faces[self.split:]
  }
  let mut strange = None
  for w in ways {
    let d = unit_or_z(@values.vec3(w.0, w.1, w.2))
    let mut count = 0
    let mut least = inf
    let mut inward = false
    let mut clear = true
    let hits = []
    for f in faces {
      if !f.box.hit(p, d) {
        continue
      }
      guard f.srf.ray(p, d) is Some(ts) else {
        if f.srf is Other(name) {
          strange = Some(name)
        }
        clear = false
        break
      }
      let near = match (on, f.srf) {
        (Some(Sphere(_, ..)), Plane(..) | Sphere(_, ..))
        | (Some(Plane(..)), Sphere(_, ..)) => 1.0e-10
        (Some(s), _) =>
          // Where one bulges into the other the rim is traced, and beside its middle the two
          // part every way: there too the sign tells, well over what the tracing leaves open.
          if bulges_beside(s, f.srf, p) {
            3.0e-7
          } else {
            self.eps
          }
        _ => self.eps
      }
      for t in ts {
        if t < -near {
          continue
        }
        let q = along(p, t, d)
        match self.place(f, q) {
          Out => ()
          On(_) => clear = false
          In => {
            if t <= near {
              raise Ambiguous(
                "a part's inside lies on the other body near \{show_point(p)}",
              )
            }
            count += 1
            hits.push((t, f.outward(q).dot(d) > 0.0))
            if t < least {
              least = t
              inward = f.outward(q).dot(d) > 0.0
            }
          }
        }
        if !clear {
          break
        }
      }
      if !clear {
        break
      }
    }
    if clear {
      if (count % 2 == 1) != inward && count > 0 {
        raise BadOperand(
          "its faces don't enclose a solid (seen from \{show_point(p)})",
        )
      }
      self.once(op, hits, p, d)
      return count % 2 == 1
    }
  }
  match strange {
    Some(name) =>
      raise NotCovered("telling inside from outside past a \{name} face")
    None =>
      raise Ambiguous(
        "can't tell whether \{show_point(p)} lies in the other body",
      )
  }
}

///|
/// Settles each part's side.
fn Work::classify(
  self : Work,
  parts : Array[Part],
  same : Array[(Int32, Int32, Bool)],
) -> Unit raise BooleanError {
  let of_face : Map[Int32, Array[Int32]] = Map([])
  for k, p in parts {
    match of_face.get(p.face) {
      Some(l) => l.push(k)
      None => of_face[p.face] = [k]
    }
  }
  for pair in same {
    let (i, j, _) = pair
    for turn in [(i, j), (j, i)] {
      let g = self.faces[turn.1]
      let f = self.faces[turn.0]
      for k in of_face.get_or_default(turn.0, []) {
        let p = parts[k]
        if p.side != Unknown {
          continue
        }
        for s in self.samples(p) {
          let q = s.0
          if g.srf.dist(q).abs() > 2.0 * self.eps {
            break
          }
          match self.place(g, q) {
            On(_) => continue
            Out => ()
            In =>
              p.side = if f.outward(q).dot(g.outward(q)) > 0.0 {
                Same
              } else {
                Opposite
              }
          }
          break
        }
      }
    }
  }
  // patches of parts joined over arcs the other body doesn't touch
  let by_arc : Map[Int32, Array[Int32]] = Map([])
  for k, p in parts {
    if p.side != Unknown {
      continue
    }
    for l in p.loops {
      for h in l {
        let a = self.arcs[h.arc]
        if !(a.on_a && a.on_b) {
          match by_arc.get(h.arc) {
            Some(x) => x.push(k)
            None => by_arc[h.arc] = [k]
          }
        }
      }
    }
  }
  for k in 0..<parts.length() {
    if parts[k].side != Unknown {
      continue
    }
    let patch = [k]
    let seen : Map[Int32, Bool] = Map([(k, true)])
    let mut at = 0
    let mut best = -1
    let mut most = 0.0
    let mut far = false
    let other = self.boxes[1 - self.faces[parts[k].face].op]
    while at < patch.length() {
      let p = parts[patch[at]]
      // no material of the other body is outside its box
      far = far ||
        p.loops
        .iter()
        .any(l => {
          l
          .iter()
          .any(h => !other.holds(self.arcs[h.arc].middle(), 2.0 * self.eps))
        })
      if far {
        // nothing more to find
      } else if !(self.faces[p.face].srf is Other(_)) || best < 0 {
        if at < 6 || best < 0 {
          if self.samples(p).get(0) is Some((_, clear)) && clear > most {
            most = clear
            best = patch[at]
          }
        }
      }
      for l in p.loops {
        for h in l {
          for o in by_arc.get_or_default(h.arc, []) {
            if !seen.contains(o) {
              seen[o] = true
              patch.push(o)
            }
          }
        }
      }
      at += 1
    }
    if far {
      for o in patch {
        parts[o].side = Outside
      }
      self.agreed(parts, patch, -1)
      continue
    }
    if best < 0 {
      raise Ambiguous(
        "a part of face \{self.faces[parts[k].face].idx} is thinner than the tolerance",
      )
    }
    // a point that touches the other body tells nothing: try the next
    let op = self.faces[parts[best].face].op
    let tries = self.samples(parts[best])
    let srf = self.faces[parts[best].face].srf
    for i, s in tries {
      let inside = self.holds(1 - op, s.0) catch {
        Ambiguous(_) if i < 39 && i + 1 < tries.length() => continue
        Ambiguous(_) => self.holds(1 - op, tries[0].0, on=srf)
        e => raise e
      }
      for o in patch {
        parts[o].side = if inside { Inside } else { Outside }
      }
      self.agreed(parts, patch, best)
      break
    }
  }
}

///|
/// Checks the side a patch was given on each of its parts but `told`, which it was told by: a
/// cut that is missing joins what is inside to what is outside, and the shape would be wrong
/// without a word. A part that can't be told is passed over.
fn Work::agreed(
  self : Work,
  parts : Array[Part],
  patch : Array[Int32],
  told : Int32,
) -> Unit raise BooleanError {
  for o in patch {
    let p = parts[o]
    let f = self.faces[p.face]
    if o == told || f.srf is Other(_) {
      continue
    }
    let other = self.boxes[1 - f.op]
    guard self.samples(p).get(0) is Some((q, _)) else { continue }
    // (outside the other's box is outside)
    if p.side is Outside && !other.holds(q, self.eps) {
      continue
    }
    let inside = self.holds(1 - f.op, q) catch {
      Ambiguous(_) => continue
      e => raise e
    }
    if inside == (p.side is Inside) {
      continue
    }
    // (no deeper than the tolerance they only touch there)
    let shallow = self.faces
      .iter()
      .any(g => {
        g.op != f.op &&
        !(g.srf is Other(_)) &&
        g.box.holds(q, 2.0 * self.eps) &&
        g.srf.dist(q).abs() <= 2.0 * self.eps
      })
    if !shallow {
      raise Ambiguous(
        "face \{f.idx} is inside the other body near \{show_point(q)}, but joined to parts that aren't",
      )
    }
  }
}

///|
/// The operations.
#derive(Eq, @debug.Debug)
pub(all) enum Op {
  /// Material of either body.
  Union
  /// Material of the first body that isn't the second's.
  Difference
  /// Material of both.
  Intersection
}

///|
/// Whether the result keeps a part, and whether turned over.
fn Op::keeps(self : Op, first : Bool, side : Side) -> Bool? {
  match (self, first, side) {
    (Union, _, Outside) => Some(false)
    (Union, true, Same) => Some(false)
    (Intersection, _, Inside) => Some(false)
    (Intersection, true, Same) => Some(false)
    (Difference, true, Outside | Opposite) => Some(false)
    (Difference, false, Inside) => Some(true)
    _ => None
  }
}
