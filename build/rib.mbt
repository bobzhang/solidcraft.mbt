// Ribs and webs: walls run from sketch curves to the bodies. Ported from `rib_walls`,
// `rib_tool`, `rib_tool_normal`, `exact_rib_outline`, `extend_rib_ends`, `fitted_rib_tool` and
// `trim_rib_to_next_face` of `crates/doc/src/eval_more.rs`, and for a wall along the sketch's
// normal `chain_wall` of `crates/sketch/src/thin.rs`, of lines and arcs whose offsets meet as
// they are or in one mitre.

///|
extend @values.Vec2 with @geom.Vec2Geom::{lerp, normalized, perp}

///|
/// What a rib is asked for.
priv struct RibAsk {
  thickness : Double
  depth : Double?
  flip : Bool
  run_on : Bool
  whole_curves : Bool
  symmetric : Bool
  draft : Double
  /// The draft's own direction.
  pull : @values.Vec3?
}

///|
fn Run::rib_step(self : Run, f : Feature) -> Unit raise Failure {
  let ss = self.sketch_for(f, whole(f.fields.get("sketch")).unwrap_or(0))
  let thickness = self.length_of(f, "thickness")
  if !(thickness > 0.0) {
    raise Invalid("the rib thickness must be positive")
  }
  let draft = if field(f.fields, "draft") is Some(_) {
    self.value_of(f.fields, "draft", Angle)
  } else {
    0.0
  }
  if !@values.is_finite(draft) || draft.abs() >= HALF_TURN / 2.0 {
    raise Invalid("the rib draft angle must be between −90° and 90°")
  }
  let pull = if field(f.fields, "pull") is Some(_) {
    Some(vector_in(f.fields, "pull"))
  } else {
    None
  }
  let depth = if field(f.fields, "depth") is Some(_) {
    let d = self.length_of(f, "depth")
    if !(d > 0.0) {
      raise Invalid("the rib depth must be positive")
    }
    Some(d)
  } else {
    None
  }
  let curves = texts_in(f, "curves")
  if curves.is_empty() || curves.length() > 1000 {
    raise Invalid("a rib needs 1…1000 sketch curves")
  }
  let ask = {
    thickness,
    depth,
    flip: is_on(f.fields, "flip"),
    run_on: is_on(f.fields, "extend"),
    whole_curves: is_on(f.fields, "whole_curves"),
    symmetric: is_on(f.fields, "symmetric"),
    draft,
    pull,
  }
  let supports = self.supports(f)
  let groups = if is_on(f.fields, "web") {
    curves.map(c => [c])
  } else if goes_as_listed(ss, curves) {
    [curves]
  } else {
    [chain_in_order(ss, curves)]
  }
  let walls = groups.map(ids => {
    if is_on(f.fields, "normal") {
      rib_along_normal(supports, ss, ids, ask)
    } else {
      rib_in_plane(supports, ss, ids, ask)
    }
  })
  let key = "rib|\{f.id}|\{walls.map(t => brep_key(t.brep)).join("|")}"
  if is_on(f.fields, "new_body") {
    self.apply_ready(
      f,
      [self.fitted_walls(f, key, walls, curves)],
      "new_body",
      [],
      [],
    )
  } else {
    self.apply(f, key, walls, "join", [])
  }
  // A copy is built again against the bodies where it stands.
  self.sources.remove(f.id)
}

///|
fn texts_in(f : Feature, name : String) -> Array[String] raise Failure {
  list_in(f.fields, name).map(json => {
    guard json is String(s) else { raise Failure::Invalid("bad `\{name}`") }
    s
  })
}

///|
/// The walls cut to where the bodies begin, as one tool (`fitted_rib_tool`).
fn Run::fitted_walls(
  self : Run,
  f : Feature,
  key : String,
  walls : Array[Tool],
  curves : Array[String],
) -> Operand raise Failure {
  let own = "\{f.name} wall"
  let fitted = walls.mapi((k, wall) => {
    let mut shape = self.one("\{key}|wall|\{k}", () => {
      Shape::new(Some(wall.brep), made_names(wall.roles, f.id))
    })
    for body in self.bodies {
      guard body.shape.brep is Some(brep) else { continue }
      let by = self.seen_from(f, body)
      let support = Operand::{
        brep,
        names: body.shape.faces,
        key: "body\{body.shape.revision}",
        trace: None,
      }.at(by)
      if outer_box(support.brep).apart(outer_box(wall.brep)) {
        continue
      }
      shape = self.after_boolean(f, own, shape, support, Cut)
      if shape.brep is None {
        let along = match curves.get(k) {
          Some(id) => " along `\{id}`"
          None => ""
        }
        raise Failure::Invalid(
          "the wall\{along} lies entirely inside the part after trimming to \{body.name}",
        )
      }
    }
    shape
  })
  guard fitted is [first, .. rest] else {
    raise Invalid("the rib made no solid")
  }
  let mut whole = first
  for next in rest {
    guard next.brep is Some(brep) else { continue }
    whole = self.after_boolean(
      f,
      own,
      whole,
      { brep, names: next.faces, key: "wall\{next.revision}", trace: None, },
      Join,
    )
  }
  guard whole.brep is Some(brep) else { raise Invalid("the rib made no solid") }
  {
    brep,
    names: whole.faces,
    key: "\{key}|fitted|\{whole.revision}",
    trace: None,
  }
}

///|
/// The pieces of the curves end to end in the order listed, each curve run the way the chain
/// goes, with the place in `ids` of the curve each is from (`sample_chain`).
fn rib_chain(
  ss : Solved,
  ids : Array[String],
) -> Array[(@values.Seg2, Int32)] raise Failure {
  let curves = []
  for k, id in ids {
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Failure::Unknown("curve `\{id}`")
    }
    let pieces = drawn_pieces(ss.sketch, i)
    if !pieces.is_empty() {
      curves.push((k, pieces))
    }
  }
  let ends = (pieces : Array[@values.Seg2]) => {
    (pieces[0].start(), pieces[pieces.length() - 1].end())
  }
  let chain = []
  for n, curve in curves {
    let (k, pieces) = curve
    let (start, end) = ends(pieces)
    let at = chain.last().map((p : (@values.Seg2, Int32)) => p.0.end())
    let back = match at {
      Some(at) => end.dist(at) < start.dist(at)
      None =>
        match curves.get(n + 1) {
          Some((_, next)) => {
            let (s, e) = ends(next)
            start.dist(s) < 1.0e-6 || start.dist(e) < 1.0e-6
          }
          None => false
        }
    }
    let run = if back { pieces.rev().map(s => s.reversed()) } else { pieces }
    if at is Some(at) && run[0].start().dist(at) > ZONE {
      raise Failure::Invalid("the rib curves are not connected end to end")
    }
    chain.append(run.map(s => (s, k)))
  }
  if chain.is_empty() {
    raise Failure::Invalid("no curves")
  }
  chain
}

///|
fn goes_as_listed(ss : Solved, ids : Array[String]) -> Bool {
  try rib_chain(ss, ids) catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// The curves in the order of the open chain they make, from the first listed that has a free
/// end; as listed when they make none (`chain_order`).
fn chain_in_order(
  ss : Solved,
  ids : Array[String],
) -> Array[String] raise Failure {
  let ends = []
  for id in ids {
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Failure::Unknown("curve `\{id}`")
    }
    let pieces = drawn_pieces(ss.sketch, i)
    guard pieces is [first, ..] && pieces is [.., last] else { return ids }
    ends.push((id, first.start(), last.end()))
  }
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) < ZONE
  let joined = (p, skip) => {
    let mut any = false
    for k, e in ends {
      if k != skip && (near(e.1, p) || near(e.2, p)) {
        any = true
      }
    }
    any
  }
  let taken = Array::make(ends.length(), false)
  let order = []
  let mut at = None
  for k, e in ends {
    if !joined(e.1, k) {
      at = Some((k, e.2))
      break
    }
    if !joined(e.2, k) {
      at = Some((k, e.1))
      break
    }
  }
  while at is Some((k, p)) {
    taken[k] = true
    order.push(ends[k].0)
    at = None
    for n, e in ends {
      if taken[n] {
        continue
      }
      if near(e.1, p) {
        at = Some((n, e.2))
        break
      }
      if near(e.2, p) {
        at = Some((n, e.1))
        break
      }
    }
  }
  if order.length() == ids.length() {
    order
  } else {
    ids
  }
}

///|
/// The chain as one polyline.
fn chain_points(chain : Array[(@values.Seg2, Int32)]) -> Array[@values.Vec2] {
  let points = [chain[0].0.start()]
  for piece in chain {
    let n = if piece.0 is Line(_) { 1 } else { 24 }
    for k in 1..<=n {
      points.push(piece.0.point_at(k.to_double() / n.to_double()))
    }
  }
  points
}

///|
fn polyline_length(points : Array[@values.Vec2]) -> Double {
  let mut length = 0.0
  for i in 1..<points.length() {
    length += points[i - 1].dist(points[i])
  }
  length
}

///|
/// The point `d` along a polyline.
fn along_polyline(points : Array[@values.Vec2], d : Double) -> @values.Vec2 {
  let mut left = fmax(d, 0.0)
  for i in 1..<points.length() {
    let l = points[i - 1].dist(points[i])
    if left <= l && l > 0.0 {
      return points[i - 1].lerp(points[i], left / l)
    }
    left -= l
  }
  points[points.length() - 1]
}

///|
/// Where the wall runs in the sketch plane from each point of the curves, across it by `n`.
priv struct RibReach {
  beams : Beams
  lift : (@values.Vec2, Double) -> @values.Vec3
  thickness : Double
  depth : Double?
  limit : Double
  overlap : Double
  tol : Double
}

///|
/// Of what rays across the wall's thickness meet, on its faces and between them, how far the
/// flat end goes: to where the furthest begins and on into the material, never past where the
/// nearest ends (`across`). `None` where no ray meets a body.
fn RibReach::meets(
  self : RibReach,
  q : @values.Vec2,
  limit : Double,
) -> ((Double, Double), Double, Double)? {
  // Where one runs in a face, which begins or ends first can hang on the last digit: all are
  // then met as the original meets them.
  let flush = [-0.5, -0.25, 0.0, 0.25, 0.5].any(k => {
    self.beams.runs_in_face((self.lift)(q, k * self.thickness))
  })
  let entry = k => {
    let from = (self.lift)(q, k * self.thickness)
    if flush {
      mesh_entry(self.beams.meshes, from, self.beams.dir, limit, self.tol)
    } else {
      self.beams.entry(from, limit, self.tol)
    }
  }
  let centre = entry(0.0)
  let mut nearest = centre
  let mut far = -@double.infinity
  let mut leaves = @double.infinity
  for hit in [entry(-0.5), entry(-0.25), entry(0.25), entry(0.5), centre] {
    guard hit is Some((h, out)) else { continue }
    far = fmax(far, h)
    leaves = fmin(leaves, out)
    if centre is None && !(nearest is Some((g, _)) && g <= h) {
      nearest = Some((h, out))
    }
  }
  nearest.map(hit => (hit, far, leaves))
}

///|
fn RibReach::into(
  self : RibReach,
  met : ((Double, Double), Double, Double),
) -> Double raise Failure {
  let ((h, out), far, leaves) = met
  let onward = far + fmin(self.overlap, 0.5 * (leaves - far))
  let halfway = h + fmin(self.overlap, 0.5 * (out - h))
  // Where one ray leaves just where another goes in, the last digit says which it is.
  if (far - leaves).abs() <= 1.0e-3 * self.tol &&
    (onward - halfway).abs() > self.tol {
    raise NotCovered(
      "a rib along a face of a body, half in it and half beside it,",
    )
  }
  if far < leaves {
    onward
  } else {
    halfway
  }
}

///|
fn RibReach::across(self : RibReach, q : @values.Vec2) -> Double? raise Failure {
  guard self.meets(q, self.limit) is Some(met) else { return self.depth }
  if self.depth is Some(d) && met.1 >= d {
    return Some(d)
  }
  Some(self.into(met))
}

///|
/// The wall in the sketch plane, from the curves toward the bodies (`rib_tool`).
fn rib_in_plane(
  supports : Supports,
  ss : Solved,
  ids : Array[String],
  ask : RibAsk,
) -> Tool raise Failure {
  let chain = rib_chain(ss, ids)
  let mut points = chain_points(chain)
  let drawn = (points[0], points[points.length() - 1])
  let t = ask.thickness
  let normal = ss.plane.normal()
  let reach = supports.reach
  let tol = 1.0e-7 * (1.0 + reach)
  let lift = (q : @values.Vec2, off : Double) => {
    ss.plane.to_world(q) + normal.scale(off)
  }
  let beams = (d : @values.Vec2) => {
    supports.beams(
      ss.plane.dir_to_world(d),
      normal,
      at=ss.plane.origin,
      within=t,
    )
  }
  if ask.run_on {
    points = run_on(supports, points, t, lift)
  }
  let start = points[0]
  let end = points[points.length() - 1]
  guard (end - start).normalized() is Some(chord) else {
    raise Failure::Invalid("a closed or zero-length rib curve")
  }
  let length = polyline_length(points)
  let samples = clamped(
    (length / fmax(fmin(t, length) * 0.25, length / 400.0)).ceil(),
    2,
    400,
  )
  let along = Array::makei(samples + 1, k => {
    along_polyline(points, length * k.to_double() / samples.to_double())
  })
  let far_limit = reach * 2.0 + 1.0
  let mut n = chord.perp()
  let probe = (side : Beams) => {
    let mut reached = 0
    let mut nearest = @double.infinity
    let stride = clamped(along.length().to_double() / 24.0, 1, 400)
    for k = 0; k < along.length(); k = k + stride {
      if side.entry(lift(along[k], 0.0), far_limit, tol) is Some((h, _)) {
        reached += 1
        nearest = fmin(nearest, h)
      }
    }
    (reached, nearest)
  }
  let left = beams(n)
  let right = beams(-n)
  let ahead = probe(left)
  let behind = probe(right)
  let turned = behind.0 > ahead.0 || (behind.0 == ahead.0 && behind.1 < ahead.1)
  let toward_right = if ask.flip { !turned } else { turned }
  if toward_right {
    n = -n
  }
  let made = {
    let down = if ask.symmetric && ask.flip { n } else { -n }
    let middle = ss.plane.to_world(drawn.0.lerp(drawn.1, 0.5))
    (outline : @values.Loop2) => {
      let l = wound(outline)
      if ask.draft == 0.0 {
        return rib_tool(ss, l, -t / 2.0, t / 2.0)
      }
      let pull = ask.pull.unwrap_or(ss.plane.dir_to_world(down))
      let lean = leaning(middle, pull, normal, t, ask.draft)
      let round = outline_points(ss.plane, l)
      let half = lean.widest(round) + t
      lean.cut(rib_tool(ss, l, -half, half), round, ("start", "end"))
    }
  }
  let limit = ask.depth.unwrap_or(far_limit)
  let step = fmax(fmin(limit, far_limit) / 400.0, 1.0e-3)
  let overlap = fmin(fmax(length / samples.to_double() * 2.0, step * 2.0), t)
  let going = (beams : Beams) => {
    beams,
    lift,
    thickness: t,
    depth: ask.depth,
    limit,
    overlap,
    tol,
  }
  let nudge = length / samples.to_double() * 0.01
  let run_side = (side : RibReach) => {
    let wall : Array[(@values.Vec2, Double)] = []
    for i, q in along {
      let from = if i == 0 {
        along_polyline(points, nudge)
      } else if i == samples {
        along_polyline(points, length - nudge)
      } else {
        q
      }
      guard side.across(from) is Some(h) else { return None }
      if ask.run_on &&
        wall.last() is Some((q0, h0)) &&
        (h - h0).abs() > fmax(q0.dist(q), tol) {
        // The run jumps between two samples where a run-on end meets the wall.
        let mut lo = 0.0
        let mut hi = 1.0
        let mut h_lo = h0
        let mut h_hi = h
        for _ in 0..<12 {
          let m = 0.5 * (lo + hi)
          guard side.across(q0.lerp(q, m)) is Some(hm) else { break }
          if (hm - h0).abs() < (hm - h).abs() {
            lo = m
            h_lo = hm
          } else {
            hi = m
            h_hi = hm
          }
        }
        if (h_hi - h_lo).abs() > 0.5 * (h - h0).abs() {
          let at = q0.lerp(q, 0.5 * (lo + hi))
          wall.push((at, h_lo))
          wall.push((at, h_hi))
        }
      }
      wall.push((q, h))
    }
    Some(wall)
  }
  let (front, rear) = if toward_right { (right, left) } else { (left, right) }
  let ahead = run_side(going(front))
  let behind = if ask.symmetric { run_side(going(rear)) } else { None }
  let facing_none = "the rib curves do not face a body (give a depth)"
  let moved = (wall : Array[(@values.Vec2, Double)], n : @values.Vec2) => {
    wall.map(p => p.0 + n.scale(p.1))
  }
  if ahead is Some(a) && behind is Some(b) {
    let outline = [..moved(a, n), ..moved(b, -n).rev()]
    return made(@values.Loop2::polygon(outline))
  }
  let (n, wall, side) = match (ahead, behind) {
    (Some(wall), _) => (n, wall, going(front))
    (None, Some(wall)) => (-n, wall, going(rear))
    (None, None) => raise Failure::Invalid(facing_none)
  }
  // The ends run straight across the plane: where the curve ends on a wall not square to it,
  // the outline follows that wall down.
  let fill = (tip : @values.Vec2, h : Double, dir : @values.Vec2) => {
    let out = []
    if h <= tol {
      return out
    }
    let onward = { ..side, beams: beams(dir), }
    let beside = tip + n.scale(fmax(nudge, tol))
    let touches = onward.beams.inside(lift(beside, 0.0)) ||
      onward.beams.entry(
        lift(beside - dir.scale(nudge), 0.0),
        nudge + 0.25 * overlap,
        tol,
      )
      is Some(_)
    if !touches {
      return out
    }
    for i in 0..<16 {
      let p = if i == 0 {
        beside
      } else {
        tip + n.scale(h * i.to_double() / 16.0)
      }
      guard onward.meets(p, 2.0 * h) is Some(met) else { continue }
      // A point already in the body across the whole thickness adds none.
      if met.1 <= tol {
        continue
      }
      out.push(p + dir.scale(onward.into(met)))
    }
    out
  }
  let (dir0, dir1) = end_directions(along, chord)
  let (q0, h0) = wall[0]
  let (q1, h1) = wall[wall.length() - 1]
  let fills = (fill(q0, h0, dir0), fill(q1, h1, dir1))
  if ask.whole_curves &&
    exact_rib_outline(chain, points, wall, n, tol, fills) is Some(outline) {
    return made({ segs: outline, })
  }
  let near = []
  for p in wall {
    if !(near.last() is Some(q) && p.0.dist(q) <= tol) {
      near.push(p.0)
    }
  }
  let outline = [..near, ..fills.1, ..moved(wall, n).rev(), ..fills.0.rev()]
  made(@values.Loop2::polygon(outline))
}

///|
fn clamped(x : Double, lo : Int32, hi : Int32) -> Int32 {
  if !(x > lo.to_double()) {
    lo
  } else if x >= hi.to_double() {
    hi
  } else {
    x.to_int()
  }
}

///|
/// The loop counter-clockwise.
fn wound(l : @values.Loop2) -> @values.Loop2 {
  if l.is_ccw() {
    l
  } else {
    l.reversed()
  }
}

///|
/// The directions leaving a run of points at its two ends.
fn end_directions(
  points : Array[@values.Vec2],
  chord : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  let n = points.length()
  if n < 2 {
    return (-chord, chord)
  }
  (
    (points[0] - points[1]).normalized().unwrap_or(-chord),
    (points[n - 1] - points[n - 2]).normalized().unwrap_or(chord),
  )
}

///|
/// Points along a line, in or on the bodies or outside them, decided on the exact faces
/// (`classify_point`: a point within a body's tolerance of its faces is on it).
priv struct Placed {
  bodies : Array[@brep.Brep]
  at : (Double) -> @values.Vec3
  /// Stretches of the line that no face comes near, each wholly in the bodies or outside.
  known : Array[(Double, Double, Bool)]
}

///|
fn Placed::new(supports : Supports, at : (Double) -> @values.Vec3) -> Placed {
  { bodies: supports.breps, at, known: [], }
}

///|
fn Placed::solid(self : Placed, d : Double) -> Bool raise Failure {
  for span in self.known {
    if span.0 < d && d < span.1 {
      return span.2
    }
  }
  let p = (self.at)(d)
  let mut clear = @double.infinity
  let mut inside = false
  for brep in self.bodies {
    let band = fmax(brep.tolerance, 1.0e-5)
    for far in face_distances(brep, p) {
      clear = fmin(clear, far - band)
    }
    if !(clear > 0.0) {
      return true
    }
    let holds = (p : @values.Vec3) => {
      @boolean.contains(brep, [p]) catch {
        Ambiguous(_) => []
        e =>
          raise Failure::NotCovered(
            "a rib's end run on to a body (\{e.message()})",
          )
      }
    }
    let mut own = holds(p)
    if own.is_empty() {
      // Off the face, but nearer it than `contains` tells sides: asked further off it.
      let gap = (p : @values.Vec3) => {
        face_distances(brep, p).fold(init=@double.infinity, fmin)
      }
      let (back, on) = ((self.at)(d - 5.0e-5), (self.at)(d + 5.0e-5))
      own = holds(if gap(back) > gap(on) { back } else { on })
      if own.is_empty() {
        return true
      }
    }
    inside = inside || own.get(0) is Some(true)
  }
  self.known.push((d - clear, d + clear, inside))
  inside
}

///|
/// The curves' open ends run on in their own direction until both faces of the wall are in
/// the material (`extend_rib_ends`). An end on or in a body, or facing none, stays.
fn run_on(
  supports : Supports,
  points : Array[@values.Vec2],
  t : Double,
  lift : (@values.Vec2, Double) -> @values.Vec3,
) -> Array[@values.Vec2] raise Failure {
  let step = fmax(supports.reach / 200.0, 1.0e-3)
  let n = points.length()
  let tip = (p : @values.Vec2, q : @values.Vec2) => {
    guard (p - q).normalized() is Some(dir) else { return None }
    let middle = Placed::new(supports, d => lift(p + dir.scale(d), 0.0))
    if middle.solid(0.0) {
      return None
    }
    let mut first = None
    for k in 1..<=200 {
      if middle.solid(k.to_double() * step) {
        first = Some(k.to_double())
        break
      }
    }
    guard first is Some(k) else { return None }
    // Between the last point outside and the first inside.
    let mut lo = (k - 1.0) * step
    let mut hi = k * step
    for _ in 0..<30 {
      let m = 0.5 * (lo + hi)
      if middle.solid(m) {
        hi = m
      } else {
        lo = m
      }
    }
    let one = Placed::new(supports, d => lift(p + dir.scale(d), 0.5 * t))
    let other = Placed::new(supports, d => lift(p + dir.scale(d), -0.5 * t))
    let mut h = hi + t * 0.05
    for i in 0..<=20 {
      let d = hi + t * i.to_double() / 20.0
      if one.solid(d) && other.solid(d) {
        h = d + t * 0.05
        break
      }
      h = d
    }
    Some(p + dir.scale(h))
  }
  let out = points.copy()
  if tip(points[0], points[1]) is Some(p) {
    out.insert(0, p)
  }
  if tip(points[n - 1], points[n - 2]) is Some(p) {
    out.push(p)
  }
  out
}

///|
/// The outline with its side along the curves the curves' own pieces, and its far side the
/// same pieces where every sample reached the same distance (`exact_rib_outline`).
fn exact_rib_outline(
  chain : Array[(@values.Seg2, Int32)],
  points : Array[@values.Vec2],
  wall : Array[(@values.Vec2, Double)],
  n : @values.Vec2,
  tol : Double,
  fills : (Array[@values.Vec2], Array[@values.Vec2]),
) -> Array[@values.Seg2]? {
  let near = chain.map(p => p.0)
  let tip0 = points[0]
  let tip1 = points[points.length() - 1]
  let first = near[0].start()
  let last = near[near.length() - 1].end()
  if tip0.dist(first) > tol {
    near.insert(0, @values.Seg2::Line(a=tip0, b=first))
  }
  if tip1.dist(last) > tol {
    near.push(@values.Seg2::Line(a=last, b=tip1))
  }
  let h0 = wall[0].1
  let h1 = wall[wall.length() - 1].1
  let far0 = tip0 + n.scale(h0)
  let far1 = tip1 + n.scale(h1)
  let outline = near.copy()
  let lines = (points : Array[@values.Vec2]) => {
    for i in 1..<points.length() {
      outline.push(@values.Seg2::Line(a=points[i - 1], b=points[i]))
    }
  }
  lines([tip1, ..fills.1, far1])
  if wall.all(p => (p.1 - h0).abs() <= tol) {
    for seg in near.rev() {
      outline.push(moved_seg(seg, n.scale(h0)).reversed())
    }
  } else {
    let back = []
    for p in wall.rev() {
      let q = p.0 + n.scale(p.1)
      if !(back.last() is Some(before) && q.dist(before) <= tol) {
        back.push(q)
      }
    }
    lines(back)
  }
  lines([far0, ..fills.0.rev(), tip0])
  outline.retain(seg => !(seg is Line(_)) || seg.start().dist(seg.end()) > tol)
  Some(outline)
}

///|
fn moved_seg(seg : @values.Seg2, d : @values.Vec2) -> @values.Seg2 {
  match seg {
    Line(a~, b~) => Line(a=a + d, b=b + d)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=center + d, radius~, start~, sweep~)
    Cubic(p0~, p1~, p2~, p3~) =>
      Cubic(p0=p0 + d, p1=p1 + d, p2=p2 + d, p3=p3 + d)
    Conic(a~, apex~, b~, w~) => Conic(a=a + d, apex=apex + d, b=b + d, w~)
    Bezier(p) => Bezier(p.map(q => q + d))
  }
}

///|
/// The two faces of a drafted wall, `half` apart from its middle plane where they cross the
/// neutral plane through `at`, square to `pull`, and nearer it by `slope` along `pull`.
priv struct Leaning {
  at : @values.Vec3
  pull : @values.Vec3
  across : @values.Vec3
  half : Double
  slope : Double
}

///|
fn leaning(
  at : @values.Vec3,
  pull : @values.Vec3,
  across : @values.Vec3,
  t : Double,
  angle : Double,
) -> Leaning raise Failure {
  guard pull.normalized() is Some(pull) else {
    raise Invalid("the rib draft needs a pull direction")
  }
  if pull.dot(across).abs() > 1.0e-9 {
    raise NotCovered("a rib with a draft pulled across its wall")
  }
  { at, pull, across, half: t / 2.0, slope: @det.tan(angle), }
}

///|
/// The furthest either face gets from the middle beside the points.
fn Leaning::widest(self : Leaning, points : Array[@values.Vec3]) -> Double {
  let mut widest = self.half
  for p in points {
    widest = fmax(widest, self.half - (p - self.at).dot(self.pull) * self.slope)
  }
  widest
}

///|
/// Points around a loop.
fn outline_points(
  plane : @values.Plane,
  l : @values.Loop2,
) -> Array[@values.Vec3] {
  let out = []
  for s in l.segs {
    let n = if s is Line(_) { 1 } else { 24 }
    for k in 0..<n {
      out.push(plane.to_world(s.point_at(k.to_double() / n.to_double())))
    }
  }
  out
}

///|
/// `block`, a wall wider than its two faces, cut down to them; `names` are theirs, across the
/// wall from its low side, and `points` run round it.
fn Leaning::cut(
  self : Leaning,
  block : Tool,
  points : Array[@values.Vec3],
  names : (String, String),
) -> Tool raise Failure {
  let size = finite_box(block.brep)
  let mut reach = 1.0
  for x in [size.lo.x, size.hi.x] {
    for y in [size.lo.y, size.hi.y] {
      for z in [size.lo.z, size.hi.z] {
        reach = fmax(reach, (@values.vec3(x, y, z) - self.at).len())
      }
    }
  }
  reach += 1.0
  let mut lo = @double.infinity
  let mut hi = -@double.infinity
  for p in points {
    let s = (p - self.at).dot(self.pull)
    lo = fmin(lo, s)
    hi = fmax(hi, s)
  }
  let room = 0.1 * (hi - lo) + self.half
  let bounds = (
    self.half - (lo - room) * self.slope,
    self.half - (hi + room) * self.slope,
  )
  if !(self.half - hi * self.slope > 1.0e-6) ||
    !(self.half - lo * self.slope > 1.0e-6) {
    raise NotCovered("a rib whose draft narrows it to nothing")
  }
  // Where the faces would meet within the room, the section stops short of it.
  let apex = self.half / self.slope
  let ends = if self.slope > 0.0 && !(bounds.1 > 0.0) {
    (lo - room, 0.5 * (hi + apex))
  } else if self.slope < 0.0 && !(bounds.0 > 0.0) {
    (0.5 * (lo + apex), hi + room)
  } else {
    (lo - room, hi + room)
  }
  let width = (s : Double) => self.half - s * self.slope
  let plane = plastic_plane("rib draft", self.at, self.pull, self.across)
  let section = @values.Loop2::polygon([
    @values.vec2(ends.0, -width(ends.0)),
    @values.vec2(ends.1, -width(ends.1)),
    @values.vec2(ends.1, width(ends.1)),
    @values.vec2(ends.0, width(ends.0)),
  ])
  let prism = @extrude.extrude_region(
    plane,
    { outer: section, holes: [], },
    -reach,
    reach,
  ) catch {
    e => raise extrude_failure(e)
  }
  guard boolean_brep(block.brep, prism.brep, Intersect) is Some((brep, from)) else {
    raise Invalid("the rib made no solid")
  }
  let roles = from.map(sources => {
    let out = []
    for source in sources {
      let own = if source.0 == 0 {
        block.roles.get(source.1).unwrap_or([])
      } else {
        match prism.origins.get(source.1) {
          Some(Side(segments=[0], ..)) => [names.0]
          Some(Side(segments=[2], ..)) => [names.1]
          _ => []
        }
      }
      for role in own {
        if !out.contains(role) {
          out.push(role)
        }
      }
    }
    out
  })
  { brep, roles, prism: None, }
}

///|
/// The prism over the outline, its sides named by the curves they lie on, its ends `start` and
/// `end`.
fn rib_tool(
  ss : Solved,
  outline : @values.Loop2,
  lo : Double,
  hi : Double,
) -> Tool raise Failure {
  extruded(ss, { outer: outline, holes: [], }, {
    lo,
    hi,
    caps: ("start", "end"),
    cap_synonyms: ([], []),
    lean: None,
    beside: None,
  })
}

///|
/// How a ray that runs in a face of a body is met.
priv enum FlushRay {
  AsMeshed
  JustInside
  JustOutside
}

///|
/// The wall along the sketch's normal: the curves' band run to the bodies (`rib_tool_normal`).
fn rib_along_normal(
  supports : Supports,
  ss : Solved,
  ids : Array[String],
  ask : RibAsk,
) -> Tool raise Failure {
  let chain = rib_chain(ss, ids)
  let points = chain_points(chain)
  let t = ask.thickness
  let length = polyline_length(points)
  if !(length > 1.0e-9) {
    raise Failure::Invalid("a zero-length rib curve")
  }
  let samples = clamped((length / fmax(t * 0.5, length / 400.0)).ceil(), 2, 400)
  let normal = ss.plane.normal()
  let reach = supports.reach
  let tol = 1.0e-7 * (1.0 + reach)
  let limit = reach * 2.0 + 1.0
  let step = fmax(limit / 400.0, 1.0e-3)
  // A ray in a face of a body is met as the original meets it, or as one just beside it is.
  let hits = (sign : Double, flush : FlushRay) => {
    let dir = normal.scale(sign)
    let beams = supports.beams(
      dir,
      ss.plane.dir_to_world(@values.vec2(1.0, 0.0)),
      at=ss.plane.origin,
      within=@double.infinity,
    )
    let found = []
    for k in 0..<=samples {
      let q = ss.plane.to_world(
        along_polyline(points, length * k.to_double() / samples.to_double()),
      )
      let met = if flush is AsMeshed || !beams.runs_in_face(q) {
        beams.entry(q, limit, tol)
      } else {
        beams.entry_beside(q, limit, tol, flush is JustInside)
      }
      if met is Some((h, out)) {
        found.push((q, h, out))
      }
    }
    found
  }
  // To the furthest entry, and on into its material at most half way through it.
  let run = (reached : Array[(@values.Vec3, Double, Double)]) => {
    if ask.depth is Some(_) {
      return ask.depth
    }
    let mut far = None
    for r in reached {
      if !(far is Some((h, _)) && r.1 < h) {
        far = Some((r.1, r.2))
      }
    }
    far.map(p => p.0 + fmin(fmax(t * 0.5, step), 0.5 * (p.1 - p.0)))
  }
  let no_body = "the rib curves do not face a body along the sketch normal (give a depth)"
  let probes_of = (
    reached : Array[(@values.Vec3, Double, Double)],
    sign : Double,
  ) => {
    if ask.depth is Some(_) {
      return []
    }
    reached
    .filter(r => r.1 > tol)
    .map(r => r.0 + normal.scale(sign * 0.5 * r.1))
  }
  let decided = (flush : FlushRay) => {
    let front = hits(1.0, flush)
    let back = hits(-1.0, flush)
    if ask.symmetric {
      let or_none = (h : Double?, other : Array[_]) => {
        if h is None && !other.is_empty() {
          Some(0.0)
        } else {
          h
        }
      }
      guard or_none(run(front), back) is Some(up) &&
        or_none(run(back), front) is Some(down) else {
        raise Failure::Invalid(no_body)
      }
      (-down, up, [..probes_of(front, 1.0), ..probes_of(back, -1.0)])
    } else {
      let up = (back.length() > front.length()) == ask.flip
      let reached = if up { front } else { back }
      guard run(reached) is Some(h) else { raise Failure::Invalid(no_body) }
      if up {
        (0.0, h, probes_of(front, 1.0))
      } else {
        (-h, 0.0, probes_of(back, -1.0))
      }
    }
  }
  let (lo, hi, probes) = decided(AsMeshed)
  let same = (flush : FlushRay) => {
    let other = decided(flush) catch { _ => return false }
    (other.0 - lo).abs() <= 1.0e-6 && (other.1 - hi).abs() <= 1.0e-6
  }
  // Which way a ray in a face goes hangs on the last digit: it is only sure where that does
  // not change how far the wall runs, or along an axis, where nothing is rounded.
  let along_axis = [normal.x, normal.y, normal.z].any(c => c.abs() == 1.0)
  let (inside, outside) = (same(JustInside), same(JustOutside))
  if !(inside && outside) && !(along_axis && (inside || outside)) {
    raise Failure::NotCovered(
      "a rib along the normal whose curve runs flush with a face of a body",
    )
  }
  let pull = ask.pull.unwrap_or(if lo == 0.0 { -normal } else { normal })
  // One straight wall is cut down to its two faces, any other's faces are drafted.
  let lean = if ask.draft != 0.0 &&
    chain is [(Line(a~, b~), _)] &&
    (b - a).normalized() is Some(u) {
    Some(
      leaning(
        ss.plane.to_world(a),
        pull,
        ss.plane.dir_to_world(u.perp()),
        t,
        ask.draft,
      ),
    )
  } else {
    None
  }
  let ends = [
    ..points.map(p => ss.plane.to_world(p) + normal.scale(lo)),
    ..points.map(p => ss.plane.to_world(p) + normal.scale(hi)),
  ]
  let half = match lean {
    None => t / 2.0
    Some(lean) => lean.widest(ends) + t
  }
  let (band, roles) = curve_band(chain, ids, half)
  let made = @extrude.extrude_region(
    ss.plane,
    { outer: band, holes: [], },
    lo,
    hi,
  ) catch {
    e => raise extrude_failure(e)
  }
  let tool = {
    brep: made.brep,
    roles: made.origins.map(origin => {
      match origin {
        StartCap => ["start"]
        EndCap => ["end"]
        Side(segments~, ..) => {
          let names = []
          for s in segments {
            if roles.get(s) is Some(Some(role)) && !names.contains(role) {
              names.push(role)
            }
          }
          names
        }
      }
    }),
    prism: None,
  }
  let tool = match lean {
    None =>
      if ask.draft == 0.0 {
        tool
      } else {
        let faces = []
        for i, row in tool.roles {
          if row.any(r => r.has_prefix("wall:")) {
            faces.push(i)
          }
        }
        let made = @faces.draft_faces(
          tool.brep,
          faces,
          ss.plane.origin,
          pull,
          pull,
          ask.draft,
        ) catch {
          e => raise faces_failure(e, "drafting the rib:")
        }
        {
          brep: made.body,
          roles: made.faces.map(from => {
            match from {
              [i, ..] => tool.roles.get(i).unwrap_or([])
              [] => []
            }
          }),
          prism: None,
        }
      }
    Some(lean) => {
      let own = "wall:\{ids[chain[0].1]}"
      let bare = {
        ..tool,
        roles: tool.roles.map(row => {
          if row.any(r => r.has_prefix("wall:")) {
            []
          } else {
            row
          }
        }),
      }
      lean.cut(bare, ends, ("\{own}:right", "\{own}:left"))
    }
  }
  trimmed_to_next_face(supports, tool, probes)
}

///|
/// The wall without what stands past the bodies' outer faces: where the bodies part it, the
/// lumps between the curves and the first face (`trim_rib_to_next_face`).
fn trimmed_to_next_face(
  supports : Supports,
  tool : Tool,
  probes : Array[@values.Vec3],
) -> Tool raise Failure {
  if probes.is_empty() {
    return tool
  }
  let mut rest = tool
  for body in supports.breps {
    if outer_box(body).apart(outer_box(rest.brep)) {
      continue
    }
    guard boolean_brep(rest.brep, body, Cut) is Some((made, origins)) else {
      return tool
    }
    let before = rest.roles
    rest = {
      brep: made,
      roles: origins.map(from => {
        let names = []
        for source in from {
          if source.0 == 0 {
            for role in before.get(source.1).unwrap_or([]) {
              if !names.contains(role) {
                names.push(role)
              }
            }
          }
        }
        names
      }),
      prism: None,
    }
  }
  let failed = (e : @boolean.BooleanError) => {
    Failure::NotCovered("a rib past the face it meets (\{e.message()})")
  }
  let lumps = @boolean.lumps(rest.brep) catch { e => raise failed(e) }
  if lumps.length() <= 1 {
    return tool
  }
  let regions = @boolean.material_regions(rest.brep)
  let kept = []
  for k, lump in lumps {
    let mut inside = false
    for p in probes {
      // A probe on the lump's surface is not inside it.
      let held = @boolean.contains(lump.brep, [p]) catch {
        Ambiguous(_) => [false]
        e => raise failed(e)
      }
      if held is [true] {
        inside = true
        break
      }
    }
    if inside {
      kept.push(regions[k])
    }
  }
  if kept.is_empty() || kept.length() == lumps.length() {
    return tool
  }
  let part = @boolean.part(rest.brep, kept) catch { e => raise failed(e) }
  {
    brep: part.brep,
    roles: part.faces.map(i => rest.roles.get(i).unwrap_or([])),
    prism: None,
  }
}

///|
/// The band `half` to each side of the chain, counter-clockwise with square ends, and what the
/// wall over each of its pieces is called. Its sides are the pieces' own offsets, which meet at a
/// tangent joint and else are cut or run on to where they cross.
fn curve_band(
  chain : Array[(@values.Seg2, Int32)],
  ids : Array[String],
  half : Double,
) -> (@values.Loop2, Array[String?]) raise Failure {
  let refused = "a rib along the normal of curves that don't offset into one simple band"
  if chain[0].0.start().dist(chain[chain.length() - 1].0.end()) <= 1.0e-6 {
    raise Failure::NotCovered("a rib along the normal of closed curves")
  }
  let side = (d : Double) => {
    let moved = chain.map(p => {
      match p.0 {
        Line(a~, b~) => {
          guard (b - a).normalized() is Some(u) else {
            raise Failure::NotCovered(refused)
          }
          let by = u.perp().scale(d)
          @values.Seg2::Line(a=a + by, b=b + by)
        }
        Arc(center~, radius~, start~, sweep~) => {
          let r = if sweep > 0.0 { radius - d } else { radius + d }
          if !(r > 1.0e-6) {
            raise Failure::NotCovered(refused)
          }
          Arc(center~, radius=r, start~, sweep~)
        }
        _ =>
          raise Failure::NotCovered(
            "a rib along the normal of a free-form curve",
          )
      }
    })
    for i in 1..<moved.length() {
      let a = moved[i - 1]
      let b = moved[i]
      if a.end().dist(b.start()) <= 1.0e-6 {
        if a is Line(a=p, ..) {
          moved[i - 1] = Line(a=p, b=b.start())
        } else if b is Line(b=q, ..) {
          moved[i] = Line(a=a.end(), b=q)
        }
        continue
      }
      // Two lines at a corner meet where they cross; an arc at one is left alone.
      guard a is Line(a=p, b=pe) && b is Line(a=qs, b=q) else {
        raise Failure::NotCovered(refused)
      }
      let u = pe - p
      let v = q - qs
      let turn = u.cross(v)
      guard turn != 0.0 else { raise Failure::NotCovered(refused) }
      let s = (qs - p).cross(v) / turn
      let w = (qs - p).cross(u) / turn
      let x = p + u.scale(s)
      if !(s > 0.0 && w < 1.0) || x.dist(chain[i].0.start()) > 4.0 * half {
        raise Failure::NotCovered(refused)
      }
      moved[i - 1] = Line(a=p, b=x)
      moved[i] = Line(a=x, b=q)
    }
    moved
  }
  let left = side(half)
  let right = side(-half)
  let n = chain.length()
  let segs = right.copy()
  let roles = chain.map(p => Some("wall:\{ids[p.1]}:right"))
  segs.push(Line(a=right[n - 1].end(), b=left[n - 1].end()))
  roles.push(None)
  for i in 0..<n {
    segs.push(left[n - 1 - i].reversed())
    roles.push(Some("wall:\{ids[chain[n - 1 - i].1]}:left"))
  }
  segs.push(Line(a=left[0].start(), b=right[0].start()))
  roles.push(None)
  // A band that crosses itself is the union's to build.
  let shape = segs.map(s => {
    let steps = if s is Line(_) { 1 } else { 24 }
    Array::makei(steps + 1, k => s.point_at(k.to_double() / steps.to_double()))
  })
  for i in 0..<shape.length() {
    for j in (i + 2)..<shape.length() {
      if i == 0 && j == shape.length() - 1 {
        continue
      }
      for a in 1..<shape[i].length() {
        for b in 1..<shape[j].length() {
          if chords_cross(
              shape[i][a - 1],
              shape[i][a],
              shape[j][b - 1],
              shape[j][b],
            ) {
            raise Failure::NotCovered(refused)
          }
        }
      }
    }
  }
  ({ segs, }, roles)
}

///|
fn chords_cross(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q - p).cross(r - p) >= 0.0
  }
  side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b)
}
