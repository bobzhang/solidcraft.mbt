// The swept turn of two rounds, ported from solidcore-blend's blend_corner/swept.rs (not
// SMLib's: a fork's): two rounds of one radius that turn at a sharp straight side edge, square to
// both on a flat face, end on their own sections, and the corner's face is that section turned
// about the side edge: a torus whose tube goes through its axis. Which corners are swept is as
// `classify_swept` says; the others are mitred, as the original's `Turn::Auto` does.

///|
/// Whether the rounds `strip` and `other` turn at vertex `v` about the side edge `side`.
fn Draft::sweeps_at(
  self : Draft,
  strip : Strip,
  other : Strip,
  side : Int32,
) -> Bool raise DressError {
  guard strip.cut is Round(r) &&
    other.cut is Round(q) &&
    strip.smooth is None &&
    other.smooth is None &&
    strip.concave == other.concave else {
    return false
  }
  guard self.convex(side) is Some(out) && out == strip.concave else {
    return false
  }
  guard (r - q).abs() <= 1.0e-9 else {
    // the original takes radii within its tolerance as one
    guard (r - q).abs() > 1.0e-4 else {
      raise NotCovered("rounds of almost one radius at one corner")
    }
    return false
  }
  let e = at(self.edges, side)
  guard e.curve is Line(start~, end~) else { return false }
  guard strip.arc is None &&
    other.arc is None &&
    strip.bent is None &&
    other.bent is None else {
    raise NotCovered("a swept turn of rounds along arcs")
  }
  let axis = unit_of(end - start)
  let off = fmax(axis.dot(strip.d).abs(), axis.dot(other.d).abs())
  guard off <= 1.0e-9 else {
    // square within the original's tolerance, but not here
    guard off * r > 1.0e-4 else {
      raise NotCovered("a swept turn at a side edge that is almost square")
    }
    return false
  }
  self.faces[shared(strip.faces, other.faces)].surface is Plane(..)
}

///|
/// The edge along the flat face and the face of the turn at the vertex point `corner`: `ends`,
/// its two rounds, each with which of its ends is there; `normal`, the flat face's. With them
/// the volume between the turn and the corner, and the space it takes.
fn Draft::swept_turn(
  self : Draft,
  v : Int32,
  corner : @values.Vec3,
  between : Int32,
  rounds : ((Strip, Int32), (Strip, Int32)),
  beside : Array[Int32],
  tolerance : Double,
) -> (Int32, DFace, Double, Taken) raise DressError {
  let (_, normal) = self.flat_face(between)
  let out = (s : Strip) => s.side_values(s.side_of(between)).1
  let turned = out(rounds.0.0).cross(out(rounds.1.0)).dot(normal)
  // so that the net faces out of the body
  let ((a, i), (b, j)) = if turned > 0.0 {
    rounds
  } else {
    (rounds.1, rounds.0)
  }
  guard a.cut is Round(r) else { raise Broken("a swept chamfer") }
  let (x, y) = (out(a), out(b))
  let angle = @det.atan2(x.cross(y).len(), x.dot(y))
  let k = @det.cos(0.5 * angle)
  guard k > 1.0e-2 && angle > 1.0e-3 else {
    raise NotCovered("a swept turn of next to nothing or half round")
  }
  let up = if a.concave { normal } else { -normal }
  let h = 0.5.sqrt()
  let row = (dir : @values.Vec3, w : Double) => {
    let place = (p : @values.Vec3, w : Double) => {
      let q : @geom.HPoint = { x: p.x * w, y: p.y * w, z: p.z * w, w, }
      q
    }
    [
      place(corner + dir.scale(r), w),
      place(corner, w * h),
      place(corner + up.scale(r), w),
    ]
  }
  let middle = (x + y).scale(0.5 / (k * k))
  let net = [row(x, 1.0), row(middle, k), row(y, 1.0)]
  let flat_point = (s : Strip, e : Int32) => {
    let ends = at(s.ends, e).vertices
    if s.side_of(between) == 0 {
      ends.0
    } else {
      ends.1
    }
  }
  let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let across = self.edge({
    curve: Circle(
      frame={ origin: corner, x_axis: x, y_axis: normal.cross(x), },
      radius=r,
    ),
    nurbs: Some(RationalSpline(knots~, homogeneous=net.map(l => l[0]))),
    interval: (0.0, 1.0),
    ends: (flat_point(a, i), flat_point(b, j)),
    tolerance,
  })
  let one = (0.0, 1.0)
  // a round's end section, from the flat face to the side edge or back
  let section = (s : Strip, e : Int32, u : Double, away : Bool) => {
    let end = at(s.ends, e)
    let runs = end.outward == (s.side_of(between) == 0)
    let interval = at(self.edges, end.edge).interval
    let (from, to) = if runs { (0.0, 1.0) } else { (1.0, 0.0) }
    let use_ : DUse = {
      edge: end.edge,
      forward: runs == away,
      pcurve: straight2(interval, v2(u, from), v2(u, to)),
    }
    use_
  }
  let face : DFace = {
    // the original's torus is a ring; this one, whose tube goes through its axis, is a spline
    surface: RationalSpline(u_knots=knots, v_knots=knots, homogeneous=net),
    nurbs: None,
    domain: (one, one),
    loops: [
      [
        {
          edge: across,
          forward: true,
          pcurve: straight2(one, v2(0.0, 0.0), v2(1.0, 0.0)),
        },
        section(b, j, 1.0, true),
        section(a, i, 0.0, false),
      ],
    ],
    forward: true,
    from: Corner(v),
  }
  // the section's area times the way of its middle, by Pappus
  let volume = angle * r * r * r * (5.0 / 6.0 - 0.25 * PI)
  let whole = rim_taken(
    corner,
    normal,
    x,
    0.0,
    x.scale(r),
    up.scale(r),
    (x + up).scale(r),
    r,
    beside,
  )
  let (t0, t1) = (normal.cross(x), normal.cross(y))
  let depth = (q : @values.Vec3) => {
    let p = q - corner
    let d = (whole.depth)(q)
    fmax(d, fmax(-p.dot(t0), p.dot(t1)))
  }
  (across, face, volume, { ..whole, depth, })
}

///|
/// The body with the picked edges rounded at one radius, their turns swept where the original
/// sweeps them (`turns_to_sweep` says whether there may be any). Where that does not build, the
/// original mitres them all, and this does not say which it is.
pub fn fillet_swept(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  blend_size(
    radius, "fillet: the size", "fillet: the size must be positive and finite",
  )
  let draft = Draft::hollow(body)
  let (edges, warning) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain {
    chain_of(draft, edges, past_creases=true)
  } else {
    edges
  }
  let cuts : Array[(Int32, Int32, Cut)] = edges.map(e => {
    (e.0, e.1, Round(radius))
  })
  blend_edges(body, cuts, warning, sweep=true) catch {
    _ => raise NotCovered("a fillet that sweeps its turns")
  }
}
