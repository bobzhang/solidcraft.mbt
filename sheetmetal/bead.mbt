// Formed beads: a rib pressed into one flat panel along a straight centreline, the sheet's
// thickness kept. Ported from crates/feature-sheet-metal/src/flat/bead.rs and
// crates/doc/src/sheet_surface_bead.rs. In a bead's own frame x runs across (0 on the
// centreline), y along it (0 at its start) and z out of the face it stands out of (the other face
// is at -t). Each skin is the lower of two profiles, one across and one along; the creases where
// they meet are cubic chains.

///|
/// The narrowest a bead's crown, and the shortest its crown line, may be (mm).
const MIN_CROWN : Double = 1.0e-3

///|
/// The smallest inner radius of a bead's bends (mm).
const MIN_BEAD_RADIUS : Double = 1.0e-3

///|
/// How far a traced crease may stand off the two faces it joins (mm).
const CREASE_TOL : Double = 1.0e-7

///|
/// How far one traced at the most pieces may still be off before the bead is refused (mm).
const CREASE_REFUSED : Double = 1.0e-4

///|
const MAX_CREASE_PIECES : Int32 = 512

///|
/// The least a bend of a bead may rise across its arc (mm).
const MIN_BEND_RISE : Double = 1.0e-6

///|
/// How near two outlines may come and still be apart where no distance is asked (mm).
const CONTACT_TOL : Double = 1.0e-9

///|
/// The flanks' angle where a design gives none: 45 degrees.
pub const FLANKS_45 : Double = 0.7853981633974483

///|
pub const MAX_BEADS : Int32 = 200

///|
/// A bead's sizes: how high it stands, its width between the flanks' virtual sharps on the face,
/// its flanks' angle in radians, its bends' inner radii and how long each end ramps.
pub(all) struct BeadShape {
  depth : Double
  width : Double
  angle : Double
  base_radius : Double
  crown_radius : Double
  end_length : Double
}

///|
/// A bead of the sheet: its centreline in its panel's chart, and whether it stands out of the
/// panel's far face, not of the sheet's surface. `names` holds what goes before and after a face's
/// role in its name.
priv struct Bead {
  names : (String, String)
  panel : Int32
  a : @values.Vec2
  b : @values.Vec2
  far : Bool
  shape : BeadShape
}

///|
/// One piece of a profile in (u, h): u from the footprint's edge inward.
priv enum Rise {
  Slope(u0~ : Double, h0~ : Double, u1~ : Double, h1~ : Double)
  /// Its centre, radius, and the angles it runs between.
  Curve(cu~ : Double, ch~ : Double, r~ : Double, a0~ : Double, a1~ : Double)
}

///|
fn Rise::at(self : Rise, s : Double) -> (Double, Double) {
  match self {
    Slope(u0~, h0~, u1~, h1~) => (u0 + (u1 - u0) * s, h0 + (h1 - h0) * s)
    Curve(cu~, ch~, r~, a0~, a1~) => {
      let a = a0 + (a1 - a0) * s
      (cu + r * @det.cos(a), ch + r * @det.sin(a))
    }
  }
}

///|
/// The angle of an arc at height `h`, on the side of the circle the arc runs on.
fn angle_at(
  ch : Double,
  r : Double,
  a0 : Double,
  a1 : Double,
  h : Double,
) -> Double {
  let x = fmax(-1.0, fmin(1.0, (h - ch) / r))
  if @det.cos((a0 + a1) / 2.0) >= 0.0 {
    @det.asin(x)
  } else {
    PI - @det.asin(x)
  }
}

///|
/// u at height `h`.
fn Rise::u_at(self : Rise, h : Double) -> Double {
  match self {
    Slope(u0~, h0~, u1~, h1~) => u0 + (h - h0) * (u1 - u0) / (h1 - h0)
    Curve(cu~, ch~, r~, a0~, a1~) =>
      cu + r * @det.cos(angle_at(ch, r, a0, a1, h))
  }
}

///|
/// The tangent at `s`, of any length, the way `s` runs.
fn Rise::tangent(self : Rise, s : Double) -> (Double, Double) {
  match self {
    Slope(u0~, h0~, u1~, h1~) => (u1 - u0, h1 - h0)
    Curve(r~, a0~, a1~, ..) => {
      let a = a0 + (a1 - a0) * s
      let k = r * (a1 - a0)
      (-@det.sin(a) * k, @det.cos(a) * k)
    }
  }
}

///|
/// One skin's profile, from the footprint's edge (u = 0) to the crown: the base bend, the flank
/// and the crown bend.
priv struct Profile {
  rises : (Rise, Rise, Rise)
  base : Double
  top : Double
  top_u : Double
}

///|
fn Profile::new(
  angle : Double,
  s : BeadShape,
  t : Double,
  raised : Bool,
) -> Profile {
  let (depth, rb, rc) = (s.depth, s.base_radius, s.crown_radius)
  let ro = rc + t
  let half = @det.tan(angle / 2.0)
  let uc = rb * half + depth / @det.tan(angle) + ro * half
  let (r_base, r_crown, base, top) = if raised {
    (rb, ro, 0.0, depth)
  } else {
    (rb + t, rc, -t, depth - t)
  }
  let (sin, cos) = @det.sin_cos(angle)
  let (bu, bh) = (r_base * sin, rb - r_base * cos)
  let (cu, ch) = (uc - r_crown * sin, depth - ro + r_crown * cos)
  let quarter = PI / 2.0
  {
    rises: (
      Curve(cu=0.0, ch=rb, r=r_base, a0=-quarter, a1=-quarter + angle),
      Slope(u0=bu, h0=bh, u1=cu, h1=ch),
      Curve(cu=uc, ch=depth - ro, r=r_crown, a0=quarter + angle, a1=quarter),
    ),
    base,
    top,
    top_u: uc,
  }
}

///|
/// The heights where the pieces meet, from the base to the top.
fn Profile::breaks(self : Profile) -> (Double, Double, Double, Double) {
  (self.base, self.rises.1.at(0.0).1, self.rises.2.at(0.0).1, self.top)
}

///|
/// The piece that holds the heights from `h` up.
fn Profile::piece(self : Profile, h : Double) -> Rise {
  let (_, b1, b2, _) = self.breaks()
  if h < b1 - 1.0e-12 {
    self.rises.0
  } else if h < b2 - 1.0e-12 {
    self.rises.1
  } else {
    self.rises.2
  }
}

///|
/// A bead's numbers, worked out for a sheet `t` thick.
priv struct BeadPlan {
  t : Double
  length : Double
  /// Across and along the centreline, in the panel's chart.
  ex : @values.Vec2
  ey : @values.Vec2
  /// Half the footprint's width, and how far it runs past each end.
  half : Double
  past : Double
  /// Across and along, the raised skin's then the one's under it.
  across : (Profile, Profile)
  along : (Profile, Profile)
}

///|
fn degrees(a : Double) -> Double {
  a * (180.0 / PI)
}

///|
fn Bead::plan(self : Bead, t : Double) -> BeadPlan raise SheetError {
  let s = self.shape
  let d = self.b - self.a
  let length = d.dot2(d).sqrt()
  guard [
      s.depth,
      s.width,
      s.angle,
      s.base_radius,
      s.crown_radius,
      s.end_length,
      length,
      t,
    ].all(v => v.is_finite()) &&
    t > 0.0 else {
    raise Refused("a bead needs finite sizes on a sheet of positive thickness")
  }
  guard length > 1.0e-6 else {
    raise Refused("a bead's centreline has no length")
  }
  guard s.depth > 0.0 && s.width > 0.0 && s.end_length > 0.0 else {
    raise Refused(
      "a bead needs a depth, a width and an end length above 0 (depth \{s.depth}, width \{s.width}, end length \{s.end_length})",
    )
  }
  guard s.angle > 1.0e-3 && s.angle < PI / 2.0 - 1.0e-3 else {
    raise Refused(
      "a bead's flanks need an angle between 0° and 90° (got \{decimals(degrees(s.angle), 3)}°)",
    )
  }
  guard s.base_radius >= MIN_BEAD_RADIUS && s.crown_radius >= MIN_BEAD_RADIUS else {
    raise Refused("a bead's radii must be at least \{MIN_BEAD_RADIUS} mm")
  }
  let (alpha, beta) = (s.angle, @det.atan(s.depth / s.end_length))
  let (rb, rc) = (s.base_radius, s.crown_radius)
  let gentlest = fmin(rb, rc) * (1.0 - @det.cos(fmin(alpha, beta)))
  guard gentlest >= MIN_BEND_RISE else {
    raise Refused(
      "a bead's gentlest bend rises only \{gentlest} mm, too little to build: make its flanks or its end ramps steeper, or its radii larger",
    )
  }
  let ro = rc + t
  let rise = (a : Double) => (rb + ro) * (1.0 - @det.cos(a))
  guard s.depth > rise(alpha) + 1.0e-6 else {
    raise Refused(
      "a bead \{s.depth} deep is too shallow for its radii at \{decimals(degrees(alpha), 3)}°: at least \{decimals(rise(alpha) + 1.0e-6, 4)} deep, or smaller radii",
    )
  }
  guard s.depth > rise(beta) + 1.0e-6 else {
    raise Refused(
      "a bead \{s.depth} deep is too shallow for its radii on its end ramps (\{decimals(degrees(beta), 3)}°): lengthen the end length or make the radii smaller",
    )
  }
  let half = (a : Double) => @det.tan(a / 2.0)
  let crown = s.width / 2.0 - s.depth / @det.tan(alpha) - ro * half(alpha)
  guard crown >= MIN_CROWN / 2.0 else {
    let least = 2.0 * (s.depth / @det.tan(alpha) + ro * half(alpha)) + MIN_CROWN
    raise Refused(
      "a bead \{s.width} wide leaves no crown at \{decimals(degrees(alpha), 3)}°, \{s.depth} deep: at least \{decimals(least, 4)} wide",
    )
  }
  let ramp = s.end_length + ro * half(beta)
  guard length - 2.0 * ramp >= MIN_CROWN else {
    raise Refused(
      "a bead \{decimals(length, 4)} long is too short for its two end ramps: at least \{decimals(2.0 * ramp + MIN_CROWN, 4)}",
    )
  }
  let ey = d.scale(1.0 / length)
  {
    t,
    length,
    ex: v2(ey.y, -ey.x),
    ey,
    half: s.width / 2.0 + rb * half(alpha),
    past: rb * half(beta),
    across: (Profile::new(alpha, s, t, true), Profile::new(alpha, s, t, false)),
    along: (Profile::new(beta, s, t, true), Profile::new(beta, s, t, false)),
  }
}

///|
/// The footprint in the panel's chart, counter-clockwise.
fn BeadPlan::footprint(self : BeadPlan, b : Bead) -> Array[@values.Seg2] {
  let at = (x : Double, y : Double) => b.a + self.ex.scale(x) + self.ey.scale(y)
  let (x, y0, y1) = (self.half, -self.past, self.length + self.past)
  let (c0, c1, c2, c3) = (at(-x, y0), at(x, y0), at(x, y1), at(-x, y1))
  [Line(a=c0, b=c1), Line(a=c1, b=c2), Line(a=c2, b=c3), Line(a=c3, b=c0)]
}

///|
/// What the parameter along a crease is: the angle two like bends share, an arc's angle, else the
/// height.
priv enum Crease {
  Shared(r~ : Double, ch~ : Double, cp~ : Double, cq~ : Double)
  ByAcross
  ByAlong
  ByHeight
}

///|
/// The crease at the left of the start, of one skin, between two heights: its cubic chain's
/// control points.
fn BeadPlan::crease(
  self : BeadPlan,
  p : Profile,
  q : Profile,
  h0 : Double,
  h1 : Double,
) -> Array[@values.Vec3] raise SheetError {
  let mid = (h0 + h1) / 2.0
  let (sp, sq) = (p.piece(mid), q.piece(mid))
  let by = match (sp, sq) {
    (Curve(cu=cp, ch~, r~, ..), Curve(cu=cq, ch=chq, r=rq, ..)) if (r - rq).abs() <
      1.0e-12 &&
      (ch - chq).abs() < 1.0e-12 => Shared(r~, ch~, cp~, cq~)
    (_, Curve(..)) => ByAlong
    (Curve(..), _) => ByAcross
    _ => ByHeight
  }
  let point = (s : Double) => {
    let (u, v, h) = match (by, sp, sq) {
      (Shared(r~, ch~, cp~, cq~), _, _) =>
        (cp + r * @det.cos(s), cq + r * @det.cos(s), ch + r * @det.sin(s))
      (ByAcross, Curve(cu~, ch~, r~, ..), _) => {
        let h = ch + r * @det.sin(s)
        (cu + r * @det.cos(s), sq.u_at(h), h)
      }
      (ByAlong, _, Curve(cu~, ch~, r~, ..)) => {
        let h = ch + r * @det.sin(s)
        (sp.u_at(h), cu + r * @det.cos(s), h)
      }
      _ => (sp.u_at(s), sq.u_at(s), s)
    }
    v3(-self.half + u, -self.past + v, h)
  }
  let from = (h : Double) => {
    match (by, sp, sq) {
      (Shared(..) | ByAcross, Curve(ch~, r~, a0~, a1~, ..), _)
      | (ByAlong, _, Curve(ch~, r~, a0~, a1~, ..)) => angle_at(ch, r, a0, a1, h)
      _ => h
    }
  }
  let (s0, s1) = (from(h0), from(h1))
  let delta = fmax((s1 - s0).abs(), 1.0e-12) * 1.0e-5
  let rate = (s : Double) => {
    (point(s + delta) - point(s - delta)).scale(0.5 / delta)
  }
  let mut n = 2
  for ;; {
    let at_ = (k : Double) => s0 + (s1 - s0) * k / n.to_double()
    let chain = []
    let mut worst = 0.0
    for k in 0..<n {
      let (a, b) = (at_(k.to_double()), at_(k.to_double() + 1.0))
      let (pa, pb) = (point(a), point(b))
      let step = (b - a) / 3.0
      let (ca, cb) = (pa + rate(a).scale(step), pb - rate(b).scale(step))
      if k == 0 {
        chain.push(pa)
      }
      chain.append([ca, cb, pb])
      for j in 1..<4 {
        let u = j.to_double() / 4.0
        let v = 1.0 - u
        let on = pa.scale(v * v * v) +
          ca.scale(3.0 * v * v * u) +
          cb.scale(3.0 * v * u * u) +
          pb.scale(u * u * u)
        let off = on.dist(point(at_(k.to_double() + u)))
        worst = if off.is_nan() { @double.infinity } else { fmax(worst, off) }
      }
    }
    if worst <= CREASE_TOL || n >= MAX_CREASE_PIECES {
      guard worst <= CREASE_REFUSED else {
        raise Refused(
          "a bead's crease could not be traced (off by \{worst} mm)",
        )
      }
      return chain
    }
    n = if n * 2 < MAX_CREASE_PIECES { n * 2 } else { MAX_CREASE_PIECES }
  }
}

///|
/// An edge of a bead's face: straight, or a crease's chain.
priv enum FormEdge {
  Direct(@values.Vec3, @values.Vec3)
  Chain(Array[@values.Vec3])
}

///|
/// A face of a bead in its frame: its edges, each with whether it is run as given, the
/// cylinder it lies on (none: a plane), a way out of the metal, and its role.
priv struct FormFace {
  edges : Array[(FormEdge, Bool)]
  round : (Axis, Double)?
  out : @values.Vec3
  role : String
}

///|
fn edge_points(e : (FormEdge, Bool)) -> Array[@values.Vec3] {
  match e.0 {
    Direct(a, b) => [if e.1 { a } else { b }]
    Chain(c) => {
      let c = if e.1 { c.copy() } else { c.rev() }
      ignore(c.pop())
      c
    }
  }
}

///|
/// A loop's area vector.
fn newell(l : Array[(FormEdge, Bool)]) -> @values.Vec3 raise SheetError {
  let ps = []
  for e in l {
    ps.append(edge_points(e))
  }
  let mut n = v3(0.0, 0.0, 0.0)
  for i, p in ps {
    let q = if i + 1 < ps.length() { at(ps, i + 1) } else { at(ps, 0) }
    n = n +
      v3(
        (p.y - q.y) * (p.z + q.z),
        (p.z - q.z) * (p.x + q.x),
        (p.x - q.x) * (p.y + q.y),
      )
  }
  n
}

///|
/// One skin's 13 faces. `left`: whether the side at -x is the centreline's left; `side` ends the
/// roles.
fn BeadPlan::skin(
  self : BeadPlan,
  raised : Bool,
  left : Bool,
  side : String,
) -> Array[FormFace] raise SheetError {
  let (p, q, outward) = if raised {
    (self.across.0, self.along.0, 1.0)
  } else {
    (self.across.1, self.along.1, -1.0)
  }
  let (pb, qb) = (p.breaks(), q.breaks())
  let all = [pb.0, pb.1, pb.2, pb.3, qb.0, qb.1, qb.2, qb.3]
  all.sort()
  let heights : Array[Double] = []
  for h in all {
    if !(heights.last() is Some(x) && (h - x).abs() < 1.0e-9) {
      heights.push(h)
    }
  }
  let top = heights.length() - 1
  guard top >= 1 else { raise Broken("a bead of no height") }
  // the crease at the left of the start, by the heights, and its corners
  let creases = []
  for k in 0..<top {
    creases.push(self.crease(p, q, at(heights, k), at(heights, k + 1)))
  }
  let corners = [v3(-self.half, -self.past, p.base)]
  for k in 1..<top {
    corners.push(at(at(creases, k), 0))
  }
  corners.push(v3(-self.half + p.top_u, -self.past + q.top_u, p.top))
  // the same at corner `c`: 0 left start, 1 right start, 2 left end, 3 right end
  let mirrored = (p : @values.Vec3, c : Int32) => {
    v3(
      if c % 2 == 1 {
        -p.x
      } else {
        p.x
      },
      if c >= 2 {
        self.length - p.y
      } else {
        p.y
      },
      p.z,
    )
  }
  let vert = (c : Int32, j : Int32) => mirrored(at(corners, j), c)
  let crease = (c : Int32, j : Int32) => {
    let chain = at(creases, j).map(p => mirrored(p, c))
    put(chain, 0, vert(c, j))
    put(chain, chain.length() - 1, vert(c, j + 1))
    Chain(chain)
  }
  let index = (h : Double) => {
    heights.search_by(x => (x - h).abs() < 1.0e-9).unwrap_or(0)
  }
  // between two corners' creases, from one height to another
  let band = (cs : Int32, ce : Int32, j0 : Int32, j1 : Int32) => {
    let edges = [(Direct(vert(cs, j0), vert(ce, j0)), true)]
    for j in j0..<j1 {
      edges.push((crease(ce, j), true))
    }
    edges.push((Direct(vert(ce, j1), vert(cs, j1)), true))
    for j = j1 - 1; j >= j0; j = j - 1 {
      edges.push((crease(cs, j), false))
    }
    edges
  }
  let faces : Array[FormFace] = []
  let push = (
    edges : Array[(FormEdge, Bool)],
    round : (Axis, Double)?,
    out : @values.Vec3,
    role : String,
  ) => {
    let edges = if newell(edges).dot(out) < 0.0 {
      edges.rev().map(e => (e.0, !e.1))
    } else {
      edges
    }
    faces.push({ edges, round, out, role: role + "." + side, })
  }
  // the cylinder of an arc in the plane through `o` along `x` and z
  let cylinder = (s : Rise, o : (Double) -> @values.Vec3, x : @values.Vec3) => {
    match s {
      Slope(..) => None
      Curve(cu~, ch~, r~, a0~, a1~) => {
        let (sin, cos) = @det.sin_cos(fmin(a0, a1))
        let z = v3(0.0, 0.0, 1.0)
        Some(
          (
            (
              {
                o: o(cu) + z.scale(ch),
                x: x.scale(cos) + z.scale(sin),
                y: x.scale(-sin) + z.scale(cos),
                r,
              } : Axis),
            (a1 - a0).abs(),
          ),
        )
      }
    }
  }
  let bend = ["base_bend", "", "crown_bend"]
  let pieces = [
    (p.rises.0, q.rises.0, pb.0, pb.1, qb.0, qb.1),
    (p.rises.1, q.rises.1, pb.1, pb.2, qb.1, qb.2),
    (p.rises.2, q.rises.2, pb.2, pb.3, qb.2, qb.3),
  ]
  for k, piece in pieces {
    let (sp, sq, p0, p1, q0, q1) = piece
    for i in 0..<2 {
      let sign = if i == 0 { 1.0 } else { -1.0 }
      let (du, dh) = sp.tangent(0.5)
      push(
        band(i, i + 2, index(p0), index(p1)),
        cylinder(
          sp,
          u => v3(sign * (-self.half + u), 0.0, 0.0),
          v3(sign, 0.0, 0.0),
        ),
        v3(-dh * sign, 0.0, du).scale(outward),
        (if (i == 0) == left { "left." } else { "right." }) +
        (if k == 1 { "flank" } else { at(bend, k) }),
      )
    }
    for i in 0..<2 {
      let sign = if i == 0 { 1.0 } else { -1.0 }
      let y = (v : Double) => {
        if i == 0 {
          -self.past + v
        } else {
          self.length + self.past - v
        }
      }
      let (dv, dh) = sq.tangent(0.5)
      push(
        band(2 * i, 2 * i + 1, index(q0), index(q1)),
        cylinder(sq, v => v3(0.0, y(v), 0.0), v3(0.0, sign, 0.0)),
        v3(0.0, -dh * sign, dv).scale(outward),
        (if i == 0 { "start." } else { "end." }) +
        (if k == 1 { "ramp" } else { at(bend, k) }),
      )
    }
  }
  push(
    [
      (Direct(vert(0, top), vert(1, top)), true),
      (Direct(vert(1, top), vert(3, top)), true),
      (Direct(vert(3, top), vert(2, top)), true),
      (Direct(vert(2, top), vert(0, top)), true),
    ],
    None,
    v3(0.0, 0.0, outward),
    "crown",
  )
  faces
}

///|
/// Where the bead's frame lies in space, its panel's chart lying at `place`.
fn Bead::frame(
  self : Bead,
  plan : BeadPlan,
  place : @geom.Rigid3,
) -> @geom.Rigid3 {
  let x = placed_way(place, plan.ex)
  {
    x: if self.far {
      x
    } else {
      -x
    },
    y: placed_way(place, plan.ey),
    z: if self.far {
      place.z
    } else {
      -place.z
    },
    shift: placed(place, self.a, if self.far { plan.t } else { 0.0 }),
  }
}

///|
/// Adds the bead's faces to the folded sheet's, its panel's chart lying at `place`, and gives
/// their roles.
fn Net::form(
  self : Net,
  bead : Bead,
  t : Double,
  place : @geom.Rigid3,
) -> Array[String] raise SheetError {
  let plan = bead.plan(t)
  let frame = bead.frame(plan, place)
  // -x is the chart's `ex` side unless the bead stands out of the far face, and that side is the
  // centreline's left, seen from the sheet's surface
  let left = !bead.far
  let roles = []
  for raised in [true, false] {
    let side = if raised != bead.far { "top" } else { "bottom" }
    for f in plan.skin(raised, left, side) {
      self.formed(f, frame)
      roles.push(f.role)
    }
  }
  roles
}

///|
/// The chain as a spline's knots and points, its pieces alike in length.
fn chain_spline(
  chain : Array[@values.Vec3],
) -> (Array[Double], Array[@values.Vec3]) raise SheetError {
  let n = (chain.length() - 1) / 3
  let knots = [0.0, 0.0]
  let points = []
  for k in 0..<=n {
    let x = k.to_double() / n.to_double()
    knots.append([x, x])
    if k == 0 {
      points.push(at(chain, 0))
    }
    if k < n {
      points.append([at(chain, 3 * k + 1), at(chain, 3 * k + 2)])
    } else {
      points.push(at(chain, 3 * n))
    }
  }
  knots.append([1.0, 1.0])
  (knots, points)
}

///|
/// The edge along a crease, and whether it runs the way the chain does.
fn Net::chained_edge(
  self : Net,
  chain : Array[@values.Vec3],
) -> (Int32, Bool) raise SheetError {
  let n = (chain.length() - 1) / 3
  let (a, b) = (
    self.vertex(at(chain, 0)),
    self.vertex(at(chain, chain.length() - 1)),
  )
  guard a != b else { raise NotCovered("an edge of no length") }
  let middle = at(chain, n / 2 * 3)
  if self.find(a, b, middle) is Some(found) {
    return found
  }
  let (knots, points) = chain_spline(chain)
  self.edges.push({
    curve: Spline(knots~, points~),
    nurbs: None,
    interval: (0.0, 1.0),
    ends: (a, b),
    middle,
    tolerance: 1.0e-6,
  })
  (self.edges.length() - 1, true)
}

///|
/// Adds a bead's face, given in the bead's frame.
fn Net::formed(
  self : Net,
  f : FormFace,
  frame : @geom.Rigid3,
) -> Unit raise SheetError {
  // the surface's origin and axes, and its trims' points and rates
  let first = f.edges.iter().find_first(e => e.0 is Direct(_, _))
  guard first is Some((Direct(a, b), ahead)) else {
    raise Broken("a bead's face with no straight edge")
  }
  let out = unit_of(f.out)
  let (o, x, y) = match f.round {
    Some((axis, _)) => (axis.o, axis.x, axis.y)
    None => {
      let x = unit_of(if ahead { b - a } else { a - b })
      (a, x, out.cross(x))
    }
  }
  let z = x.cross(y)
  let onto = (p : @values.Vec3) => {
    let q = p - o
    match f.round {
      None => v2(q.dot(x), q.dot(y))
      Some((_, sweep)) => {
        let turn = @det.atan2(q.dot(y), q.dot(x))
        v2(arc_param(sweep, fmax(0.0, fmin(sweep, turn))), q.dot(z))
      }
    }
  }
  let rate = (p : @values.Vec3, d : @values.Vec3) => {
    match f.round {
      None => v2(d.dot(x), d.dot(y))
      Some((_, sweep)) => {
        let q = p - o
        let (qx, qy) = (q.dot(x), q.dot(y))
        let turn = fmax(0.0, fmin(sweep, @det.atan2(qy, qx)))
        let swing = (qx * d.dot(y) - qy * d.dot(x)) / (qx * qx + qy * qy)
        v2(arc_param_rate(sweep, turn) * swing, d.dot(z))
      }
    }
  }
  let uses : Array[NUse] = []
  let into = (p : @values.Vec3) => frame.point(p)
  for e in f.edges {
    match e.0 {
      Direct(a, b) => {
        let (edge, forward) = self.line(into(a), into(b))
        let (pa, pb) = (onto(a), onto(b))
        // along the axis exactly
        let pb = if f.round is None { pb } else { v2(pa.x, pb.y) }
        let (pa, pb) = if forward { (pa, pb) } else { (pb, pa) }
        uses.push({
          edge,
          forward: forward == e.1,
          pcurve: uv_line(pa, pb, at(self.edges, edge).interval),
        })
      }
      Chain(chain) => {
        let (edge, forward) = self.chained_edge(chain.map(into))
        guard forward else { raise Broken("a bead's crease run both ways") }
        let n = (chain.length() - 1) / 3
        let stops = Array::makei(n + 1, k => k.to_double() / n.to_double())
        let points = []
        for k in 0..<=n {
          let p = at(chain, 3 * k)
          let d = if k < n {
            at(chain, 3 * k + 1) - p
          } else {
            p - at(chain, 3 * k - 1)
          }
          points.push((onto(p), rate(p, d.scale(3.0 * n.to_double()))))
        }
        let mut k = -1
        let curve = hermite(
          stops,
          _ => {
            k += 1
            points.get(k).unwrap_or((v2(0.0, 0.0), v2(0.0, 0.0)))
          },
          (p : @values.Vec2, d, k) => p + d.scale(k),
        )
        uses.push({
          edge,
          forward: e.1,
          pcurve: Spline(knots=curve.0, points=curve.1),
        })
      }
    }
  }
  match f.round {
    None =>
      self.faces.push({
        surface: Plane(
          origin=into(o),
          u_axis=frame.vector(x),
          v_axis=frame.vector(y),
        ),
        nurbs: None,
        domain: uv_box([uses]),
        loops: [uses],
        forward: true,
      })
    Some((axis, sweep)) => {
      // whether the metal lies inside the cylinder
      let half = @det.sin_cos(sweep / 2.0)
      let forward = (x.scale(half.1) + y.scale(half.0)).dot(out) > 0.0
      let loops = if forward { [uses] } else { turned([uses]) }
      let (_, (v0, v1)) = uv_box(loops)
      let (o, x, y, z) = (
        into(o),
        frame.vector(x),
        frame.vector(y),
        frame.vector(z),
      )
      let form = arc_form(o, x, y, axis.r, sweep)
      let moved = (p : @geom.HPoint, v : Double) => {
        let d = z.scale(v * p.w)
        ({ x: p.x + d.x, y: p.y + d.y, z: p.z + d.z, w: p.w, } : @geom.HPoint)
      }
      self.faces.push({
        surface: Cylinder(
          frame={ origin: o, x_axis: x, y_axis: y, },
          radius=axis.r,
        ),
        nurbs: Some(
          RationalSpline(
            u_knots=form.knots,
            v_knots=[v0, v0, v1, v1],
            homogeneous=form.points.map(p => [moved(p, v0), moved(p, v1)]),
          ),
        ),
        domain: ((0.0, sweep), (v0, v1)),
        loops,
        forward,
      })
    }
  }
}

///|
/// How near `p` comes to the arc.
fn off_arc(
  p : @values.Vec2,
  center : @values.Vec2,
  radius : Double,
  ends : (@values.Vec2, @values.Vec2),
  start : Double,
  sweep : Double,
) -> Double {
  if p.dist2(center) > 0.0 && in_sweep(p - center, start, sweep, 0.0) {
    (p.dist2(center) - radius).abs()
  } else {
    fmin(p.dist2(ends.0), p.dist2(ends.1))
  }
}

///|
/// How near the stretch from `a` to `b` comes to the edge `s`.
fn stretch_gap(
  a : @values.Vec2,
  b : @values.Vec2,
  s : @values.Seg2,
) -> Double raise SheetError {
  if !meetings(Line(a~, b~), s).is_empty() {
    return 0.0
  }
  let (p, q) = (s.start(), s.end())
  let near = fmin(from_stretch(p, a, b), from_stretch(q, a, b))
  match s {
    Line(a=c, b=d) =>
      fmin(near, fmin(from_stretch(a, c, d), from_stretch(b, c, d)))
    Arc(center~, radius~, start~, sweep~) => {
      let off = p => {
        off_arc(p, center, radius, (s.start(), s.end()), start, sweep)
      }
      let near = fmin(near, fmin(off(a), off(b)))
      // the arc's point nearest the line, where it is square to it
      let n = way2(a, b).left()
      let mut near = near
      for w in [n, -n] {
        if in_sweep(w, start, sweep, 0.0) {
          near = fmin(near, from_stretch(center + w.scale(radius), a, b))
        }
      }
      near
    }
    _ => raise NotCovered("a bead beside a sheet's edge with a spline in it")
  }
}

///|
/// Where a bead's footprint lies against an outline on its panel.
priv enum Against {
  Clear
  Meets
  Inside
  Around
}

///|
/// Where the footprint `foot` lies against the outline `l`, coming within `near` of it counting
/// as meeting it.
fn footprint_against(
  foot : Array[@values.Seg2],
  l : Array[@values.Seg2],
  near : Double,
) -> Against raise SheetError {
  let tol = fmax(near, CONTACT_TOL)
  for f in foot {
    for s in l {
      if stretch_gap(f.start(), f.end(), s) <= tol {
        return Meets
      }
    }
  }
  let holds = (by : Array[@values.Seg2], segs : Array[@values.Seg2]) => {
    let r : @values.Region2 = { outer: { segs: by, }, holes: [], }
    segs.get(0) is Some(s) && r.holds(s.start())
  }
  if holds(l, foot) {
    Inside
  } else if holds(foot, l) {
    Around
  } else {
    Clear
  }
}

///|
/// Refuses the bead unless its footprint lies wholly on one piece of its panel's flat, clear of
/// everything on it. `margin`: how near it may come before a note says so.
fn Sheet::check_bead(
  self : Sheet,
  b : Bead,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  pockets : Array[Footprint],
  margin : Double?,
  notes : Array[String],
) -> Unit raise SheetError {
  let t = self.rule.thickness
  let foot = b.plan(t).footprint(b)
  let back = at(flat.places, b.panel).inverse()
  let panels : Array[Array[@values.Seg2]] = []
  let obstacles : Array[(String, Array[@values.Seg2])] = []
  for p in pieces {
    match p.0 {
      OfZone(_) | TabOf(..) =>
        obstacles.push(("a bend", carried(back, p.1).outer.segs))
      OfPanel(i) if i == b.panel => {
        let r = carried(back, p.1)
        for h in r.holes {
          obstacles.push(("a cut-out", h.segs))
        }
        panels.push(r.outer.segs)
      }
      OfPanel(_) => ()
    }
  }
  for c in self.cuts {
    if c.panel == b.panel {
      obstacles.push(("a cut-out", c.region.outer.segs))
    }
  }
  for o in self.beads {
    if o.panel == b.panel && !(o.a == b.a && o.b == b.b && o.far == b.far) {
      obstacles.push(("another bead", o.plan(t).footprint(o)))
    }
  }
  let hits = (near : Double) => {
    for r in panels {
      if footprint_against(foot, r, near) is Meets {
        return Some("the sheet's edge")
      }
    }
    for x in obstacles {
      if !(footprint_against(foot, x.1, near) is Clear) {
        return Some(x.0)
      }
    }
    for p in pockets {
      if p.panel != b.panel {
        continue
      }
      let what = if p.what == "a pocket" { "a recess" } else { p.what }
      // its floor's edges, in no order: held in it, or round it
      let xs = p.edges.map(s => s.start())
      let (lo, hi) = box_of(xs)
      for f in foot {
        for s in p.edges {
          if stretch_gap(f.start(), f.end(), s) <= fmax(near, CONTACT_TOL) {
            return Some(what)
          }
        }
        let q = f.start()
        if q.x > lo.x && q.x < hi.x && q.y > lo.y && q.y < hi.y {
          raise SheetError::NotCovered("a bead beside or in a pocket")
        }
      }
      let r : @values.Region2 = { outer: { segs: foot, }, holes: [], }
      if xs.any(x => r.holds(x)) {
        return Some(what)
      }
    }
    None
  }
  if hits(0.0) is Some(what) {
    raise Refused("a bead's footprint meets \{what}")
  }
  guard panels.any(r => footprint_against(foot, r, 0.0) is Inside) else {
    raise Refused("a bead must lie on the material of one panel")
  }
  if margin is Some(m) {
    let s = b.shape
    if hits(m) is Some(what) {
      notes.push("a bead lies within \{m} mm of \{what}")
    }
    if s.depth > s.width / 3.0 + 1.0e-9 {
      notes.push(
        "a bead \{s.depth} deep is deeper than a third of its width (\{decimals(s.width / 3.0, 4)})",
      )
    }
    if s.depth > 3.0 * t + 1.0e-9 {
      notes.push(
        "a bead \{s.depth} deep is deeper than 3 × the sheet's thickness (\{decimals(3.0 * t, 4)})",
      )
    }
  }
}

///|
/// The planar panel with the stretch from `a` to `b`, drawn on a plane, on one of its faces: its
/// ends in the panel's chart, and whether that is the panel's far face.
fn Sheet::bead_line(
  self : Sheet,
  plane : @values.Plane,
  a : @values.Vec3,
  b : @values.Vec3,
) -> (Int32, @values.Vec2, @values.Vec2, Bool) raise SheetError {
  let t = self.rule.thickness
  let places = self.places()
  let normal = plane.normal()
  for i, panel in self.panels {
    let place = at(places, i)
    if !(place.z.cross(normal).len() <= 1.0e-6) {
      continue
    }
    let inverse = place.inverse()
    let depth = inverse.point(plane.origin).z
    let far = (depth - t).abs() < 1.0e-6
    if !(depth.abs() < 1.0e-6 || far) {
      continue
    }
    let (p, q) = (inverse.point(a), inverse.point(b))
    let (p, q) = (v2(p.x, p.y), v2(q.x, q.y))
    let r = panel.region
    if r.holds(p) &&
      r.holds(q) &&
      edges_of(r).all(s => {
        known_seg(s)
        meetings(Line(a=p, b=q), s).is_empty()
      }) {
      return (i, p, q, far)
    }
  }
  raise Refused(
    "a bead's centreline must lie on a face of a planar panel of the sheet",
  )
}

///|
/// Whether a stretch drawn on a plane lies on a face of one of the sheet's planar panels.
pub fn Sheet::takes_bead(
  self : Sheet,
  plane : @values.Plane,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Bool raise SheetError {
  self.refuse_wound()
  ignore(self.bead_line(plane, a, b)) catch {
    Refused(_) => return false
    e => raise e
  }
  true
}

///|
/// The sheet with a bead along each of `lines` (its curve's name and its ends), drawn on `plane`.
/// Each stands out of the face it is drawn on, or with `flip` out of the other. `margin`: how near
/// it may come to an edge or a bend before a note says so (none: three times the thickness).
/// `pockets`: what is cut into the panels and not through them.
pub fn Sheet::bead(
  self : Sheet,
  plane : @values.Plane,
  lines : Array[(String, @values.Vec3, @values.Vec3)],
  shape : BeadShape,
  margin? : Double,
  flip~ : Bool = false,
  pockets~ : Array[Footprint] = [],
  feature~ : String,
) -> Made raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before adding beads")
  }
  guard self.beads.length() + lines.length() <= MAX_BEADS else {
    raise Refused("a sheet takes at most \{MAX_BEADS} beads")
  }
  let t = self.rule.thickness
  let sheet = { ..self.settle().0, beads: self.beads.copy(), }
  let flat = sheet.flat()
  let pieces = flat.pieces()
  let notes = []
  for l in lines {
    let (panel, a, b, far) = sheet.bead_line(plane, l.1, l.2)
    let bead : Bead = {
      names: (feature + ":", ":" + l.0),
      panel,
      a,
      b,
      far: far != flip,
      shape,
    }
    let said = []
    sheet.check_bead(
      bead,
      flat,
      pieces,
      pockets,
      Some(margin.unwrap_or(3.0 * t)),
      said,
    )
    sheet.beads.push(bead)
    for n in said {
      if notes.last() != Some(n) {
        notes.push(n)
      }
    }
  }
  sheet.built(feature, if notes.is_empty() { [] } else { [notes.join("; ")] })
}

///|
/// The angle of the flanks of a bead `depth` high and `width` wide that leaves a crown
/// `crown_width` wide between the flanks' virtual sharps, in radians.
pub fn bead_flank_angle(
  depth : Double,
  width : Double,
  crown_width : Double,
) -> Double raise SheetError {
  guard depth.is_finite() &&
    width.is_finite() &&
    crown_width.is_finite() &&
    crown_width >= 0.0 &&
    crown_width < width else {
    raise Refused(
      "a bead's crown width (\{crown_width}) must be at least 0 and less than its width (\{width})",
    )
  }
  @det.atan(depth / ((width - crown_width) / 2.0))
}
