// A boundary surface through sketch curves in loop order. Ported from the SurfaceBoundary arm of
// `crates/doc/src/eval_surface.rs`, `loop_patch`, `carries_on`, `boundary_frames` and `numbered`
// there; the geometry is `surfaces`'s `boundary_surface`, `boundary_patch` and `crowned_sheet`.
//
// Patterns and mirrors do not copy one yet.

///|
/// The stations every boundary carries where the design gives no number (`BOUNDARY_SAMPLES`).
const BOUNDARY_SAMPLES : Int32 = 25

///|
/// One side of a loop: the curve that names it, and its pieces.
priv struct LoopSide {
  id : String
  mut segs : Array[@values.Seg2]
}

///|
/// Whether `b` carries on from the end of `a` along the same line or the same circle.
fn carries_on(a : @values.Seg2, b : @values.Seg2) -> Bool {
  match (a, b) {
    (Arc(center=c, radius=r, sweep=s, ..), Arc(center=d, radius=q, sweep=t, ..)) =>
      c.dist(d) <= 1.0e-9 &&
      (r - q).abs() <= 1.0e-9 &&
      s * t > 0.0 &&
      a.end().dist(b.start()) <= 1.0e-6
    _ => {
      let (u, v) = (a.end() - a.start(), b.end() - b.start())
      let (lu, lv) = (u.len(), v.len())
      a is Line(..) &&
      b is Line(..) &&
      lu > 0.0 &&
      lv > 0.0 &&
      a.end().dist(b.start()) <= 1.0e-9 * (lu + lv) &&
      u.dot(v) > 0.0 &&
      u.cross(v).abs() <= 1.0e-9 * lu * lv
    }
  }
}

///|
/// A loop of three or four sketch curves as one patch: four give the Coons patch of opposite
/// pairs, three collapse the side opposite the first to the corner where the other two meet.
fn loop_patch(
  ss : Solved,
  curves : Array[String],
) -> @surfaces.Made raise Failure {
  let sides : Array[LoopSide] = []
  for id in curves {
    let segs = boundary_pieces(ss, id)
    if segs.is_empty() {
      raise Failure::Invalid("curve `\{id}` has no geometry to build on")
    }
    sides.push({ id, segs, })
  }
  // More than four: a side a Break cut into pieces is one side still.
  while sides.length() > 4 {
    let mut found = None
    for i in 1..<sides.length() {
      if sides[i - 1].segs.last() is Some(a) &&
        sides[i].segs is [b, ..] &&
        carries_on(a, b) {
        found = Some(i)
        break
      }
    }
    guard found is Some(i) else { break }
    let next = sides.remove(i)
    sides[i - 1].segs = [..sides[i - 1].segs, ..next.segs]
  }
  let side = (k : Int32) => {
    (
      {
        label: "curve `\{sides[k].id}`",
        source: Sketch(ss.plane, sides[k].segs),
        continuity: 0,
        strength: 1.0,
      } : @surfaces.BoundaryCurve)
  }
  let (u, v) = match sides.length() {
    4 => ([side(0), side(2)], [side(1), side(3)])
    3 => {
      // The corner the second and third curves share, whichever way each was drawn.
      let ends = (k : Int32) => {
        let segs = sides[k].segs
        [segs[0].start(), segs[segs.length() - 1].end()]
      }
      let mut best = @double.infinity
      let mut corner = @values.vec2(0.0, 0.0)
      for p in ends(1) {
        for q in ends(2) {
          let d = p.dist(q)
          if d < best {
            best = d
            corner = (p + q).scale(0.5)
          }
        }
      }
      let apex : @surfaces.BoundaryCurve = {
        label: "the corner opposite the first curve",
        source: Point(ss.plane.to_world(corner)),
        continuity: 0,
        strength: 1.0,
      }
      ([side(0), apex], [side(1), side(2)])
    }
    _ => raise Failure::Invalid("a loop patch takes three or four curves")
  }
  @surfaces.boundary_surface(u, v) catch {
    e => raise network_failure(e)
  }
}

///|
/// The exact pieces of the sketch curve `id`.
fn boundary_pieces(
  ss : Solved,
  id : String,
) -> Array[@values.Seg2] raise Failure {
  guard ss.sketch.curve_index(id) is Some(i) else {
    raise Failure::Unknown("sketch curve `\{id}`")
  }
  ss.sketch.exact_pieces(i)
}

///|
/// The stations of each curve, evenly along its length, every one leaving it square into the
/// loop, across the curve's tangent.
fn boundary_frames(
  ss : Solved,
  curves : Array[String],
  orders : Array[Int32],
  samples : Int32,
) -> Array[@surfaces.PatchBoundary] raise Failure {
  let sides = []
  for id in curves {
    let pieces = boundary_pieces(ss, id)
    if pieces.is_empty() {
      raise Failure::Invalid("curve `\{id}` has no exact geometry to build on")
    }
    let lengths = pieces.map(p => @profile.Seg2Geom::length(p))
    let total = lengths.fold(init=0.0, (a, b) => a + b)
    if !(total.is_finite() && total > 1.0e-9) {
      raise Failure::Invalid("curve `\{id}` has no length")
    }
    let points = []
    let mut used = 0.0
    let mut here = 0
    for k in 0..<samples {
      let want = total * k.to_double() / (samples - 1).max(1).to_double()
      while here + 1 < pieces.length() && used + lengths[here] < want {
        used += lengths[here]
        here += 1
      }
      let long = if lengths[here] > 1.0e-12 { lengths[here] } else { 1.0e-12 }
      let t = (want - used) / long
      let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
      points.push(ss.plane.to_world(pieces[here].point_at(t)))
    }
    sides.push(points)
  }
  // The middle of the loop, so every side leaves towards the inside of the patch.
  let mut sum = @values.vec3(0.0, 0.0, 0.0)
  let mut count = 0
  for points in sides {
    for p in points {
      sum = sum + p
    }
    count += points.length()
  }
  let centre = sum.scale(1.0 / count.max(1).to_double())
  let zero = @values.vec3(0.0, 0.0, 0.0)
  let out = []
  for k, points in sides {
    let stations : Array[@surfaces.PatchStation] = []
    for i, p in points {
      let before = if i == 0 { p } else { points[i - 1] }
      let after = if i + 1 == points.length() { p } else { points[i + 1] }
      guard @geom.Vec3Geom::normalized(after - before) is Some(tangent) else {
        raise Failure::Invalid("a boundary curve has a stationary station")
      }
      let across = centre - p
      guard @geom.Vec3Geom::normalized(
          across - tangent.scale(across.dot(tangent)),
        )
        is Some(leave) else {
        raise Failure::Invalid(
          "a boundary runs through the middle of the loop: no patch can leave it",
        )
      }
      stations.push({ p, leave, bend: zero, bend_change: zero, })
    }
    out.push(
      (
        { stations, order: orders.get(k).unwrap_or(1), } :
        @surfaces.PatchBoundary),
    )
  }
  out
}

///|
fn Run::surface_boundary_step(self : Run, f : Feature) -> Unit raise Failure {
  let curves = []
  for id in list_in(f.fields, "curves") {
    guard id is String(id) else {
      raise Failure::Invalid("damaged design: `curves` is not a list of names")
    }
    curves.push(id)
  }
  let orders = list_in(f.fields, "orders").map(o => continuity_order(Some(o)))
  let crown = match field(f.fields, "crown") {
    None => 0.0
    Some(Number(x, ..)) => x
    Some(_) => raise Failure::Invalid("damaged design: `crown` is no number")
  }
  let samples = match field(f.fields, "samples") {
    None => BOUNDARY_SAMPLES
    json =>
      match whole_number(json) {
        Some(n) => n
        None =>
          raise Failure::Invalid("damaged design: `samples` is no whole number")
      }
  }
  let sketch = whole(f.fields.get("sketch")).unwrap_or(0)
  let ss = self.sketch_for(f, sketch, live=true)
  let key = "boundary|\{f.id}|\{ss.revision}|\{plane_key(ss.plane)}|\{curves.join(",")}|\{orders.map(o => o.to_string()).join(",")}|\{bits(crown)}|\{samples}"
  let kept = self.keep(key, () => {
    let made = if curves.length() >= 3 {
      let flat = loop_patch(ss, curves)
      if crown == 0.0 {
        flat
      } else {
        @surfaces.crowned_sheet(flat.body, crown) catch {
          e => raise sheet_failure(e, "a crowned patch")
        }
      }
    } else {
      let sides = boundary_frames(ss, curves, orders, samples)
      @surfaces.boundary_patch(sides, crown, samples) catch {
        e => raise sheet_failure(e, "a boundary surface")
      }
    }
    crowned(made)
  })
  let had = self.bodies.length()
  match kept {
    Tools(tools) => self.add_sheets(f, key, tools)
    Unsure(tools) => {
      self.add_sheets(f, key, tools)
      for i in had..<self.bodies.length() {
        self.leave(i, CROWN_IN_DOUBT)
      }
    }
    _ => ()
  }
}
