// New in this port, not ported: blends of part of a boss's or a hole's rim, where what stands on the
// flat face reaches over the rim, and of part of the valley round a post, where the flat face it
// meets ends across it. SolidCraft stops the band at the walls that stand there, and flush with the
// flat face's other sides (found from its app's volumes); the original's blend executives
// (solidcore-blend) trim it with those faces. Here what the blend takes off or adds is turned round
// the rim's axis, cut by the flat face's column, and taken from the body or put on it. to_walls.mbt
// has it for straight edges.

///|
/// An edge of the flat face as it runs round it, with whether it is a piece of the rim, and which.
priv struct FlatSide {
  seg : @values.Seg2
  rim : Bool
  edge : Int32
}

///|
fn flat_dot(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn flat_length(a : @values.Vec2) -> Double {
  flat_dot(a, a).sqrt()
}

///|
fn FlatSide::from(self : FlatSide) -> @values.Vec2 {
  match self.seg {
    Line(a~, ..) => a
    Arc(center~, radius~, start~, ..) =>
      center + v2(@det.cos(start), @det.sin(start)).scale(radius)
    _ => @values.vec2_zero
  }
}

///|
fn FlatSide::to(self : FlatSide) -> @values.Vec2 {
  match self.seg {
    Line(b~, ..) => b
    Arc(center~, radius~, start~, sweep~) =>
      center +
      v2(@det.cos(start + sweep), @det.sin(start + sweep)).scale(radius)
    _ => @values.vec2_zero
  }
}

///|
/// Where the side is `far` from the origin next: gone on past its end (`last`) or its start, or
/// `within` it, back from there. It must not run along the rim for long.
fn FlatSide::carried_to(
  self : FlatSide,
  far : Double,
  last : Bool,
  within~ : Bool = false,
) -> @values.Vec2 raise DressError {
  let no = () => NotCovered("a wall that doesn't leave the rim it ends")
  let (p, back) = if last {
    (self.to(), self.from())
  } else {
    (self.from(), self.to())
  }
  let q = match self.seg {
    Line(..) => {
      let d = p - back
      let long = flat_length(d)
      guard long > 1.0e-9 else { raise no() }
      let d = d.scale((if within { -1.0 } else { 1.0 }) / long)
      let k = flat_dot(p, d)
      let rest = k * k + far * far - flat_dot(p, p)
      guard rest > 0.0 else { raise no() }
      let (t, u) = (-k - rest.sqrt(), -k + rest.sqrt())
      let t = if t > 1.0e-9 { t } else { u }
      guard t > 1.0e-9 && (!within || t < long) else { raise no() }
      p + d.scale(t)
    }
    Arc(center~, radius~, sweep~, ..) => {
      // the two places the circles have in common
      let away = flat_length(center)
      guard away > 1.0e-9 else { raise no() }
      let along = (far * far - radius * radius + away * away) / (2.0 * away)
      let rest = far * far - along * along
      guard rest > 0.0 else { raise no() }
      let u = center.scale(1.0 / away)
      let w = v2(-u.y, u.x).scale(rest.sqrt())
      let from = p - center
      let on = (if last { 1.0 } else { -1.0 }) *
        (if within { -1.0 } else { 1.0 }) *
        sweep
      let turn = (q : @values.Vec2) => {
        let to = q - center
        let d = @det.atan2(from.x * to.y - from.y * to.x, flat_dot(from, to))
        let d = if on < 0.0 { -d } else { d }
        if d < 0.0 {
          d + 2.0 * PI
        } else {
          d
        }
      }
      let (a, b) = (u.scale(along) + w, u.scale(along) - w)
      let q = if turn(a) < turn(b) { a } else { b }
      guard !within || turn(q) < sweep.abs() else { raise no() }
      q
    }
    _ => raise no()
  }
  guard flat_length(q - p) < 20.0 * (far - flat_length(p)).abs() else {
    raise no()
  }
  q
}

///|
/// How far round the origin the side leaves its end (`last`) or start on the way across a band
/// from `near` to `far` from the origin.
fn FlatSide::strays(
  self : FlatSide,
  near : Double,
  far : Double,
  last : Bool,
) -> Double raise DressError {
  let p = if last { self.to() } else { self.from() }
  let away = (q : @values.Vec2) => {
    @det.atan2(p.x * q.y - p.y * q.x, flat_dot(p, q)).abs()
  }
  fmax(
    away(self.carried_to(far, last)),
    away(self.carried_to(near, last, within=true)),
  )
}

///|
/// The uses of the loop `l` of the face `flat` about `q` that a wall's own seam alone parts: arcs
/// of one circle with the same wall past them, in their order.
fn Draft::foot_of(
  self : Draft,
  flat : Int32,
  l : Array[DUse],
  q : DUse,
) -> Array[DUse] raise DressError {
  let e = at(self.edges, q.edge)
  guard e.curve is Circle(..) && place_of(l, u => u.edge == q.edge) is Some(k) else {
    return [q]
  }
  let past = (i : Int32) => {
    let (a, b) = self.edge_faces(i)
    if a == flat {
      b
    } else {
      a
    }
  }
  let wall = past(q.edge)
  let on = (i : Int32) => {
    past(i) == wall &&
    at(self.edges, i).curve is Circle(..) &&
    self.on_circle(q.edge, at(self.edges, i).middle()) &&
    self.on_circle(q.edge, at(self.vertices, at(self.edges, i).ends.0).point)
  }
  let n = l.length()
  let mut from = k
  let mut count = 1
  while count < n && on(at(l, (from + n - 1) % n).edge) {
    from = (from + n - 1) % n
    count += 1
  }
  while count < n && on(at(l, (from + count) % n).edge) {
    count += 1
  }
  Array::makei(count, i => at(l, (from + i) % n))
}

///|
/// The body with the picked pieces `cuts` of one rim blended up to the walls that end them.
/// `overlap`: how far what is turned reaches past the body, to the blend's size.
fn blend_rim_to_walls(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  overlap~ : Double = 0.1,
) -> Dressed raise DressError {
  let no = () => NotCovered("a rim that isn't cut off at walls")
  let draft = Draft::hollow(body)
  guard cuts.get(0) is Some(first) &&
    at(draft.edges, first.1).curve is Circle(radius~, ..) else {
    raise no()
  }
  // a ridge, or the valley round a post's foot or in a pocket
  guard draft.convex(first.1) is Some(ridge) else { raise no() }
  let mut flat = -1
  let mut size : Cut? = None
  let mut known : @brep.Surface? = None
  let walls : Array[Int32] = []
  let rim = cuts.map(c => c.1)
  for c in cuts {
    guard draft.convex(c.1) == Some(ridge) &&
      draft.on_circle(first.1, at(draft.edges, c.1).middle()) &&
      draft.on_circle(
        first.1,
        at(draft.vertices, at(draft.edges, c.1).ends.0).point,
      ) else {
      raise no()
    }
    let (a, b) = draft.edge_faces(c.1)
    // a chamfer's first distance is on the edge's first face
    let (f, w, cut) = if at(draft.faces, a).surface is Plane(..) {
      (a, b, c.2)
    } else {
      (
        b,
        a,
        match c.2 {
          Flat(x, y) => Cut::Flat(y, x)
          Round(r) => Cut::Round(r)
        },
      )
    }
    guard (flat < 0 || flat == f) &&
      (size is None || (size is Some(s) && same_cut(s, cut))) else {
      raise no()
    }
    flat = f
    size = Some(cut)
    let s = at(draft.faces, w).surface
    guard s is Cylinder(..) else { raise no() }
    if known is Some(k) {
      guard one_round_wall(k, s) else { raise no() }
    }
    known = Some(s)
    if !walls.contains(w) {
      walls.push(w)
    }
  }
  guard size is Some(size) && known is Some(Cylinder(frame~, ..)) else {
    raise no()
  }
  let (o, up) = draft.flat_face(flat)
  let axis = frame.x_axis.cross(frame.y_axis)
  guard axis.cross(up).len() < 1.0e-9 else { raise no() }
  let center = frame.origin + axis.scale((o - frame.origin).dot(axis))
  let point = at(draft.edges, first.1).middle()
  guard ((point - center).len() - radius).abs() < 1.0e-6 else { raise no() }
  // which way from the rim the face lies: 1 towards the axis, as at a boss's rim, or -1
  let out = draft.normal_of(at(walls, 0), first.1).dot(unit_of(point - center))
  guard out.abs() > 1.0e-3 else { raise no() }
  let sign = if (out > 0.0) == ridge { 1.0 } else { -1.0 }
  let (wide, deep) = match size {
    Round(r) => (r, r)
    Flat(a, b) => (a, b)
  }
  guard wide > 1.0e-6 && deep > 1.0e-6 && radius - wide > 1.0e-3 * radius else {
    raise too_large()
  }
  let gap = overlap * fmin(fmax(wide, deep), radius)
  // how far into the face a place is from the rim
  let into = (p : @values.Vec2) => sign * (radius - flat_length(p))
  let (x, _) = draft.rim_seam(rim, walls, center, up) catch {
    // (in several stretches: from the middle of one)
    _ => (unit_of(point - center), false)
  }
  // the flat face's outline, the rim's pieces a little further out
  let y = up.cross(x)
  let on = (p : @values.Vec3) => v2((p - center).dot(x), (p - center).dot(y))
  let mut ring : Int32? = None
  let loops = at(draft.faces, flat).loops
  for k, l in loops {
    if l.iter().any(q => rim.contains(q.edge)) {
      guard ring is None else { raise no() }
      ring = Some(k)
    }
  }
  guard ring is Some(ring) else { raise no() }
  let sides : Array[FlatSide] = []
  // pieces of the rim that keep their edge
  let kept : Array[Int32] = []
  // where round the rim's axis walls end on the band's way
  let corners : Array[Double] = []
  for k, l in loops {
    for q in l {
      let e = at(draft.edges, q.edge)
      let mine = rim.contains(q.edge)
      let same = !mine &&
        e.curve is Circle(..) &&
        draft.on_circle(first.1, e.middle()) &&
        draft.on_circle(first.1, at(draft.vertices, e.ends.0).point)
      // the arcs of a wall's foot that its own seam alone parts are read as one
      let whole = if mine || same { [q] } else { draft.foot_of(flat, l, q) }
      if same {
        guard k == ring && e.ends.0 != e.ends.1 else { raise no() }
        kept.push(q.edge)
      } else if !mine {
        // the band meets walls alone that stand square on the face
        let mut furthest = -@double.infinity
        let mut nearest = @double.infinity
        let (t0, t1) = e.interval
        for q in whole {
          let e = at(draft.edges, q.edge)
          let (t0, t1) = e.interval
          for i in 0..<=64 {
            let t = t0 + (t1 - t0) * i.to_double() / 64.0
            let r = into(on(curve_at(e.nurbs.unwrap_or(e.curve), t).0))
            furthest = fmax(furthest, r)
            nearest = fmin(nearest, r)
          }
        }
        if nearest < wide + 1.0e-6 {
          guard k == ring && (!ridge || draft.convex(q.edge) == Some(false)) else {
            raise no()
          }
          // (under a corner of the walls that stands on the band without reaching the rim, the
          // app's band goes on)
          if !(furthest > wide + 1.0e-6) ||
            ![
              at(whole, 0).start(draft),
              at(whole, whole.length() - 1).end(draft),
            ]
            .iter()
            .all(v => {
              let r = into(on(draft.vertices[v].point))
              r > wide + 1.0e-6 || r.abs() < 1.0e-6
            }) {
            // (finer than the 0.01 the bands keep clear of them)
            let place = (t : Double) => {
              on(curve_at(e.nurbs.unwrap_or(e.curve), t).0)
            }
            let mut long = 0.0
            for i in 0..<64 {
              let step = (t1 - t0) / 64.0
              long += flat_length(
                place(t0 + step * (i + 1).to_double()) -
                place(t0 + step * i.to_double()),
              )
            }
            let steps = 64.0 + long / (0.002 * (radius - wide))
            guard steps < 1.0e5 else { raise no() }
            let steps = steps.to_int()
            for i in 0..<=steps {
              let t = t0 + (t1 - t0) * i.to_double() / steps.to_double()
              let p = place(t)
              if into(p) < wide + 0.1 * gap {
                corners.push(@det.atan2(p.y, p.x))
              }
            }
          }
          let (f, g) = draft.edge_faces(q.edge)
          let wall = if f == flat { g } else { f }
          let square = match (at(draft.faces, wall).surface, e.curve) {
            (Plane(..), Line(..)) =>
              draft.flat_face(wall).1.dot(up).abs() < 1.0e-9
            (Cylinder(frame=own, ..), Circle(..)) =>
              own.x_axis.cross(own.y_axis).cross(up).len() < 1.0e-9
            _ => false
          }
          guard square else { raise no() }
        }
      }
      if k == ring && at(whole, 0).edge == q.edge {
        let last = at(whole, whole.length() - 1)
        let a = on(at(draft.vertices, q.start(draft)).point)
        let b = on(at(draft.vertices, last.end(draft)).point)
        let seg : @values.Seg2 = match e.curve {
          Line(..) => Line(a~, b~)
          Circle(frame=own, radius=r) => {
            let c = on(own.origin)
            let turn = (p : @values.Vec2) => @det.atan2(p.y - c.y, p.x - c.x)
            let round = 2.0 * PI
            let ahead = (d : Double) => if d < 0.0 { d + round } else { d }
            let mut sweep = 0.0
            for q in whole {
              guard q.start(draft) != q.end(draft) else { raise no() }
              let s = turn(on(at(draft.vertices, q.start(draft)).point))
              let m = turn(on(at(draft.edges, q.edge).middle()))
              let t = turn(on(at(draft.vertices, q.end(draft)).point))
              let (half, all) = (ahead(m - s), ahead(t - s))
              sweep += if half < all { all } else { all - round }
            }
            guard sweep.abs() < round else { raise no() }
            Arc(center=c, radius=r, start=turn(a), sweep~)
          }
          _ => raise no()
        }
        sides.push({ seg, rim: mine, edge: q.edge, })
      }
    }
  }
  guard sides.iter().any(s => !s.rim) &&
    (corners.is_empty() || !kept.is_empty()) else {
    raise no()
  }
  let out = radius + sign * 2.0 * gap
  let count = sides.length()
  let corner = (i : Int32) => {
    // between the side `i` and the next
    let (a, b) = (at(sides, i), at(sides, (i + 1) % count))
    match (a.rim, b.rim) {
      (false, false) => a.to()
      (false, true) => a.carried_to(out, true)
      (true, false) => b.carried_to(out, false)
      (true, true) => a.to().scale(out / flat_length(a.to()))
    }
  }
  let segs : Array[@values.Seg2] = []
  for i, s in sides {
    let a = corner((i + count - 1) % count)
    let b = corner(i)
    segs.push(
      match s.seg {
        Line(..) => Line(a~, b~)
        Arc(center=own, radius=r, sweep~, ..) => {
          let start = @det.atan2(a.y - own.y, a.x - own.x)
          let end = @det.atan2(b.y - own.y, b.x - own.x)
          let mut turn = end - start
          for _ in 0..<2 {
            if turn - sweep > PI {
              turn -= 2.0 * PI
            } else if sweep - turn > PI {
              turn += 2.0 * PI
            }
          }
          guard turn * sweep > 0.0 else { raise no() }
          if s.rim {
            Arc(center=@values.vec2_zero, radius=out, start~, sweep=turn)
          } else {
            Arc(center=own, radius=r, start~, sweep=turn)
          }
        }
        seg => seg
      },
    )
  }
  // the loops of the face the others lie in: its own outline, or a wide one round a hole's
  let mut widest = 0.0
  let mut outer = -1
  for k, l in loops {
    let ((a, b), (c, d)) = around([l])
    if b - a + d - c > widest {
      widest = b - a + d - c
      outer = k
    }
  }
  let region : @values.Region2 = if outer == ring {
    { outer: { segs, }, holes: [], }
  } else {
    let mut far = 0.0
    for s in sides {
      far = fmax(far, flat_length(s.from()))
      if s.seg is Arc(center~, radius~, ..) {
        far = fmax(far, flat_length(center) + radius)
      }
    }
    {
      outer: {
        segs: [
          Arc(
            center=@values.vec2_zero,
            radius=2.0 * far + 4.0 * (wide + gap),
            start=0.0,
            sweep=2.0 * PI,
          ),
        ],
      },
      holes: [{ segs, }],
    }
  }
  let column = @extrude.extrude_region(
    { origin: center, x, y, },
    region,
    if ridge {
      -(deep + 2.0 * gap)
    } else {
      -2.0 * gap
    },
    if ridge {
      2.0 * gap
    } else {
      deep + 2.0 * gap
    },
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the walls of a blend: \{m}")
  }
  // the section, out from the axis and down from the face
  let inner = radius - sign * wide
  let past = radius + sign * gap
  let side : @values.Seg2 = match size {
    Round(r) =>
      Arc(center=v2(inner, r), radius=r, start=-0.5 * PI, sweep=sign * 0.5 * PI)
    Flat(_, _) => Line(a=v2(inner, 0.0), b=v2(radius, deep))
  }
  let turned = (from : Double, sweep : Double) => {
    // (turned about the way out of the body, or into it)
    let from = if ridge { from } else { from + sweep }
    let toward = x.scale(@det.cos(from)) + y.scale(@det.sin(from))
    @primitives.revolve_region(
      { origin: center, x: toward, y: if ridge { -up } else { up }, },
      {
        outer: {
          segs: [
            side,
            Line(a=v2(radius, deep), b=v2(past, deep)),
            Line(a=v2(past, deep), b=v2(past, -gap)),
            Line(a=v2(past, -gap), b=v2(inner, -gap)),
            Line(a=v2(inner, -gap), b=v2(inner, 0.0)),
          ],
        },
        holes: [],
      },
      @values.vec2_zero,
      v2(0.0, 1.0),
      sweep,
    ) catch {
      e => raise NotCovered(e.message())
    }
  }
  let whole = turned(0.0, 2.0 * PI)
  let (tool, _) = combined(whole.brep, column.brep, Intersection)
  // what it is to take off or add
  let circle = (r : Double) => {
    let all : @values.Loop2 = {
      segs: [Arc(center=@values.vec2_zero, radius=r, start=0.0, sweep=2.0 * PI)],
    }
    all
  }
  let bar = @extrude.extrude_region(
    { origin: center, x, y, },
    if sign > 0.0 {
      { outer: circle(radius), holes: [], }
    } else {
      { outer: circle(radius + wide + gap), holes: [circle(radius)], }
    },
    if ridge {
      -(deep + gap)
    } else {
      0.0
    },
    if ridge {
      0.0
    } else {
      deep + gap
    },
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the walls of a blend: \{m}")
  }
  let due_of = tool => {
    Draft::reading(combined(tool, bar.brep, Intersection).0).measure().0
  }
  let mut due = if kept.is_empty() { due_of(tool) } else { 0.0 }
  // each piece of the rim has its own band, as in the original
  let mut made = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  for i, s in sides {
    guard s.rim && s.seg is Arc(start~, sweep~, ..) else { continue }
    let before = at(sides, (i + count - 1) % count)
    let next = at(sides, (i + 1) % count)
    let less = if before.rim {
      0.0
    } else {
      before.strays(inner, out, true) + 1.0e-3
    }
    let more = if next.rim {
      0.0
    } else {
      next.strays(inner, out, false) + 1.0e-3
    }
    guard sweep.abs() + less + more < 2.0 * PI - 0.01 else { raise no() }
    let (start, sweep) = if sweep > 0.0 {
      (start - less, sweep + less + more)
    } else {
      (start + sweep - more, less + more - sweep)
    }
    // clear of walls that end on its way
    for a in corners {
      let ahead = a - start - ((a - start) / (2.0 * PI)).floor() * 2.0 * PI
      guard ahead > sweep + 0.01 && ahead < 2.0 * PI - 0.01 else { raise no() }
    }
    // clear of the pieces that stay as they are
    for r in sides {
      if kept.contains(r.edge) && r.seg is Arc(start=from, sweep=way, ..) {
        let low = if way < 0.0 { from + way } else { from }
        let ahead = low -
          start -
          ((low - start) / (2.0 * PI)).floor() * 2.0 * PI
        guard ahead > sweep && ahead + way.abs() < 2.0 * PI else { raise no() }
      }
    }
    let piece = turned(start, sweep)
    let (tool, origins) = combined(piece.brep, column.brep, Intersection)
    if !kept.is_empty() {
      due += due_of(tool)
    }
    // of the tool's faces, the band, and the ends where the next band begins
    let kinds = origins.map(o => {
      match o {
        [(0, i), ..] =>
          match piece.origins.get(i) {
            Some(Segment(segments~, ..)) =>
              if segments.contains(0) {
                1
              } else {
                0
              }
            _ => 2
          }
        _ => 0
      }
    })
    let mut pick = -1
    for c in cuts {
      if c.1 == s.edge {
        pick = c.0
      }
    }
    let (solid, from) = combined(
      made,
      tool,
      if ridge {
        Difference
      } else {
        Union
      },
    )
    let old = faces
    faces = []
    let mut bands = 0
    for o in from {
      match o {
        [(0, i), ..] => faces.push(at(old, i))
        [(1, k), ..] =>
          match at(kinds, k) {
            1 => {
              faces.push(Blend(edge=s.edge, pick~))
              bands += 1
            }
            2 => faces.push(Corner(-1))
            // in the plane of a wall, below its foot
            _ => {
              let mut wall : Int32? = None
              for f in at(origins, k) {
                if f.0 == 1 &&
                  column.origins.get(f.1) is Some(Side(loop_~, segments~)) &&
                  loop_ == (if outer == ring { 0 } else { 1 }) &&
                  segments.get(0) is Some(n) &&
                  !at(sides, n).rim {
                  let (f, g) = draft.edge_faces(at(sides, n).edge)
                  wall = Some(if f == flat { g } else { f })
                }
              }
              guard wall is Some(w) else {
                raise NotCovered("a band that shows beside its walls")
              }
              faces.push(Operand(w))
            }
          }
        _ => raise Broken("a face of no origin")
      }
    }
    guard bands == 1 else { raise no() }
    made = solid
  }
  guard !faces.contains(Corner(-1)) else { raise no() }
  let (before, _) = draft.measure()
  let after = Draft::of(made)
  let (now, _) = after.measure()
  // it takes off that alone, and all of it, or adds it
  let change = if ridge { before - now } else { now - before }
  guard (change - due).abs() <= 1.0e-9 * before &&
    @boolean.material_regions(made).length() ==
    @boolean.material_regions(body).length() else {
    raise no()
  }
  // each a rolled ball of its own
  let made = if size is Round(_) {
    let own = made.faces.copy()
    for i, f in faces {
      if f is Blend(edge~, ..) {
        own[i] = { ..at(own, i), surface: draft.rolled(edge, after, i), }
      }
    }
    { ..made, faces: own, }
  } else {
    made
  }
  after.check_joined()
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning, }
}

///|
/// The same with the seam of the rim's wall out of the way where it cuts off a piece no longer than
/// the blend reaches: SolidCraft has it in the middle of the rest of the rim then, and one band
/// instead of two ("Which pieces" in solidcore-blend/src/blend/seam_pieces.rs).
fn blend_rim_seamless(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let plain = (b, c) => {
    blend_rim_to_walls(b, c, warning) catch {
      // (a wall that begins just inside the rim is shorter than the overlap)
      NotCovered("a band that shows beside its walls") =>
        blend_rim_to_walls(b, c, warning, overlap=0.01)
      e => raise e
    }
  }
  let draft = Draft::hollow(body)
  // (those beside one flat face after those beside another)
  let mut flat : Int32? = None
  let near : Array[(Int32, Int32, Cut)] = []
  let rest : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    let (a, b) = draft.edge_faces(c.1)
    let f = if at(draft.faces, a).surface is Plane(..) { a } else { b }
    if flat.unwrap_or(f) == f {
      flat = Some(f)
      near.push(c)
    } else {
      rest.push(c)
    }
  }
  if !rest.is_empty() {
    let first = blend_rim_seamless(body, near, warning)
    let now = Draft::hollow(first.body)
    let here = rest.map(c => {
      let old = at(draft.edges, c.1)
      let ends = [
        at(draft.vertices, old.ends.0).point,
        at(draft.vertices, old.ends.1).point,
      ]
      let mut found : Int32? = None
      for i, e in now.edges {
        // (as it was from end to end)
        if (e.middle() - old.middle()).len() < 1.0e-9 &&
          [e.ends.0, e.ends.1]
          .iter()
          .all(v => {
            ends.iter().any(p => (p - at(now.vertices, v).point).len() < 1.0e-9)
          }) {
          found = Some(i)
        }
      }
      guard found is Some(edge) else {
        raise NotCovered("a rim another blend of the same feature changes")
      }
      (c.0, edge, c.2)
    })
    let last = blend_rim_seamless(first.body, here, warning)
    let faces : Array[FaceFrom] = []
    for f in last.faces {
      faces.push(
        match f {
          Operand(i) => at(first.faces, i)
          Blend(edge~, pick~) => {
            guard place_of(here, h => h.1 == edge) is Some(k) else {
              raise Broken("a blend without its edge")
            }
            Blend(edge=at(rest, k).1, pick~)
          }
          other => other
        },
      )
    }
    return { ..last, faces, }
  }
  let mut short = false
  for f in draft.faces {
    guard f.surface is Cylinder(..) && f.own_seam() is Some(seam) else {
      continue
    }
    for v in [seam.start(draft), seam.end(draft)] {
      let here = cuts.filter(c => {
        let ends = draft.edges[c.1].ends
        ends.0 == v || ends.1 == v
      })
      if here.length() != 2 {
        continue
      }
      for c in here {
        let e = at(draft.edges, c.1)
        guard e.curve is Circle(radius~, ..) else { continue }
        let a = at(draft.vertices, e.ends.0).point
        let half = 0.5 * (at(draft.vertices, e.ends.1).point - a).len()
        // (the shorter way round: one that is longer than half the rim is no short piece)
        let angle = 2.0 * @det.asin(fmin(half / radius, 1.0))
        let bends_on = (e.middle() - a).len() > half * 2.0
        let reach = match c.2 {
          Round(r) => r
          Flat(a, b) => fmax(a, b)
        }
        if !bends_on && radius * angle <= reach {
          short = true
        }
      }
    }
  }
  if short {
    blend_seam_away(body, cuts, warning, plain, further=false, beside_too=false) catch {
      _ => plain(body, cuts)
    }
  } else {
    plain(body, cuts)
  }
}
