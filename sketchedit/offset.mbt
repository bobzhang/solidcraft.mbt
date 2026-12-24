// Offsetting curves and chains of curves, from `offset` and what it calls in
// `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// The most offsets one behind the other.
const MAX_INSTANCES : Int32 = 100

///|
/// One side of an offset.
pub struct OffsetSide {
  /// Signed: positive to the left of the way the chain is walked.
  distance : Double
  /// The curves made, by id.
  curves : Array[String]
  /// The constraints added with them; the last is the distance dimension.
  constraints : Array[String]
  /// The id of the association of a rounded outline's offset.
  association : String?
  /// 1 for the offset of the picks, 2 for the offset of that one, and so on.
  instance : Int32
  /// Driven by the second distance; else by the first. The dimensions of one distance share
  /// one parameter in the original.
  second : Bool
}

///|
/// An offset piece: a shape walked in chain direction, offset to the left.
priv enum Piece {
  Straight(@values.Vec2, @values.Vec2)
  /// Centre point, centre, radius, start, end (walk direction), anticlockwise.
  Bent(Int32, @values.Vec2, Double, @values.Vec2, @values.Vec2, Bool)
}

///|
fn offset_piece(
  sk : @sketch.Sketch,
  c : Int32,
  forward : Bool,
  d : Double,
) -> Piece? {
  match kind_of(sk, c) {
    Some(Line(a~, b~)) => {
      guard sk.point(a) is Some(p) && sk.point(b) is Some(q) else {
        return None
      }
      let (p, q) = if forward { (p, q) } else { (q, p) }
      guard (q - p).normalized() is Some(u) else { return None }
      let n = u.perp()
      Some(Straight(p + n.scale(d), q + n.scale(d)))
    }
    Some(Arc(c=ci, a~, b~)) => {
      guard sk.point(ci) is Some(cc) &&
        sk.point(a) is Some(pa) &&
        sk.point(b) is Some(pb) else {
        return None
      }
      let r = cc.dist(pa)
      // Walking anticlockwise, left is toward the centre.
      let nr = if forward { r - d } else { r + d }
      if nr <= 1.0e-9 {
        return None
      }
      let at = (q : @values.Vec2) => {
        cc + (q - cc).normalized().unwrap_or(@values.vec2_x).scale(nr)
      }
      let (s, e) = if forward { (at(pa), at(pb)) } else { (at(pb), at(pa)) }
      Some(Bent(ci, cc, nr, s, e, forward))
    }
    _ => None
  }
}

///|
fn Piece::shape(self : Piece) -> @sketch.Shape {
  match self {
    Straight(a, b) => Line(a~, b~)
    Bent(_, c, r, _, _, _) => Round(c~, r~, start=0.0, sweep=TAU)
  }
}

///|
fn Piece::start(self : Piece) -> @values.Vec2 {
  match self {
    Straight(a, _) => a
    Bent(_, _, _, s, _, _) => s
  }
}

///|
fn Piece::end(self : Piece) -> @values.Vec2 {
  match self {
    Straight(_, b) => b
    Bent(_, _, _, _, e, _) => e
  }
}

///|
/// Where two pieces' curves cross, nearest to `guess` first.
fn Piece::meet(
  self : Piece,
  other : Piece,
  guess : @values.Vec2,
) -> @values.Vec2? {
  let mut best : @values.Vec2? = None
  for p in @sketch.intersections(self.shape(), other.shape()) {
    if best is Some(b) && total_cmp(p.dist(guess), b.dist(guess)) >= 0 {
      continue
    }
    best = Some(p)
  }
  best
}

///|
/// The sources of a chain piece for piece, by id.
fn sources_of(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
) -> Array[(String, Bool)] {
  order.map(x => (curve_id(sk, x.0), x.1))
}

///|
/// The walked chain without the straight pieces its offset at `d` has no room for: a line whose
/// two neighbours' copies meet before its own copy starts. One goes at a time, and what is left
/// is looked at again. An outline too small as a whole keeps all its pieces, to be refused.
fn without_overrun_lines(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
  closed : Bool,
  d : Double,
) -> Array[(Int32, Bool)] {
  let order = order.copy()
  while true {
    let n = order.length()
    // A closed outline keeps three pieces, an open chain two.
    if n <= (if closed { 3 } else { 2 }) {
      break
    }
    let pieces = order.filter_map(x => offset_piece(sk, x.0, x.1, d))
    if pieces.length() != n {
      break
    }
    let meet = (i : Int32, j : Int32) => {
      let (x, y) = (pieces[i], pieces[j])
      let (e, s0) = (x.end(), y.start())
      if e.dist(s0) < TOL * 10.0 {
        Some(e)
      } else {
        x.meet(y, (e + s0).scale(0.5))
      }
    }
    let before = k => {
      if k > 0 {
        Some(k - 1)
      } else if closed {
        Some(n - 1)
      } else {
        None
      }
    }
    let after = k => {
      if k + 1 < n {
        Some(k + 1)
      } else if closed {
        Some(0)
      } else {
        None
      }
    }
    // Whether line `k`'s copy is run over: its joints come out reversed, or meet.
    let overrun = k => {
      pieces[k] is Straight(a, b) &&
      before(k) is Some(i) &&
      after(k) is Some(j) &&
      meet(i, k) is Some(ja) &&
      meet(k, j) is Some(jb) &&
      (jb - ja).dot(b - a) <= TOL * a.dist(b)
    }
    let mut gone = -1
    for k in 0..<n {
      if before(k) is Some(i) &&
        after(k) is Some(j) &&
        overrun(k) &&
        !overrun(i) &&
        !overrun(j) &&
        i != j &&
        !@sketch.intersections(pieces[i].shape(), pieces[j].shape()).is_empty() {
        gone = k
        break
      }
    }
    if gone < 0 {
      break
    }
    order.remove(gone) |> ignore
  }
  order
}

///|
const CHANGED : String = "the offset chain changed while it was built"

///|
/// What one side of an offset made, before its distance dimension.
priv struct Made {
  distance : Double
  curves : Array[String]
  constraints : Array[String]
  association : String?
}

///|
/// One side of a rounded convex outline: kept as an association whose corner arcs go and come.
fn convex_side(
  sk : @sketch.Sketch,
  sources : Array[(String, Bool)],
  d : Double,
) -> Made raise Refused {
  let created = asked(() => sk.add_convex_offset(sources, d))
  let constraints = []
  let mut roles = None
  for offset in sk.offsets {
    if offset.topology is Some(t) && t.id == created.association {
      roles = Some(t.roles)
    }
  }
  guard roles is Some(roles) else {
    raise Refused("new offset association is missing")
  }
  for i in 0..<sources.length().min(roles.length()) {
    if roles[i].kind is Line {
      guard sk.curve_index(sources[i].0) is Some(a) else {
        raise Refused("offset source line vanished")
      }
      guard sk.curve_index(roles[i].output) is Some(b) else {
        raise Refused("offset output line vanished")
      }
      constraints.push(add_c(sk, Parallel(a~, b~)))
    }
  }
  {
    distance: d,
    curves: created.curves,
    constraints,
    association: Some(created.association),
  }
}

///|
/// Build one side of a chain's offset at the signed distance `d`.
fn offset_side(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
  closed : Bool,
  convex : Bool,
  d : Double,
) -> Made raise Refused {
  if convex {
    return convex_side(sk, sources_of(sk, order), d)
  }
  // The lines the offset has no room for go first: the offset is of what is left.
  let order = without_overrun_lines(sk, order, closed, d)
  let sources = sources_of(sk, order)
  let pieces = []
  for x in order {
    guard offset_piece(sk, x.0, x.1, d) is Some(piece) else {
      raise Refused("the offset collapses an arc")
    }
    pieces.push(piece)
  }
  let n = pieces.length()
  if n == 0 {
    raise Refused("no curves")
  }
  // The point where source `k` ends, when source `l` starts there too.
  let touch = (k : Int32, l : Int32) => {
    let ends = i => {
      ends_of(sk, order[i].0).map(e => if order[i].1 { e } else { (e.1, e.0) })
    }
    guard ends(k) is Some((_, end)) && ends(l) is Some((start, _)) else {
      return None
    }
    if at_point(sk, end).dist(at_point(sk, start)) < TOL {
      Some(end)
    } else {
      None
    }
  }
  // Between consecutive pieces: where the first ends, where the second starts, and the point
  // their sources touch at when a round joins them: copies that no longer meet there are joined
  // by an arc of the offset distance about it.
  let joint = (k : Int32, l : Int32) => {
    let (x, y) = (pieces[k], pieces[l])
    let (e, s0) = (x.end(), y.start())
    if e.dist(s0) < TOL * 10.0 {
      return (e, e, None)
    }
    let guess = (e + s0).scale(0.5)
    match (x.meet(y, guess), touch(k, l)) {
      (Some(p), _) => (p, p, None)
      (None, Some(t)) => (e, s0, Some(t))
      (None, None) => (guess, guess, None)
    }
  }
  let joints = []
  if closed {
    joints.push(joint(n - 1, 0))
  } else {
    joints.push((pieces[0].start(), pieces[0].start(), None))
  }
  for k in 0..<(n - 1) {
    joints.push(joint(k, k + 1))
  }
  if !closed {
    joints.push((pieces[n - 1].end(), pieces[n - 1].end(), None))
  }
  let after = k => if closed { (k + 1) % n } else { k + 1 }
  // A straight piece whose joints come out reversed (or meet) was overrun by its neighbours.
  for k, piece in pieces {
    if piece is Straight(a, b) {
      let (ja, jb) = (joints[k].1, joints[after(k)].0)
      if (jb - ja).dot(b - a) <= TOL * a.dist(b) {
        raise Refused(
          "the offset is larger than the shape allows (the offset curves would cross)",
        )
      }
    }
  }
  let pts = []
  for j in joints {
    let end = new_point(sk, j.0)
    pts.push((end, if j.2 is Some(_) { new_point(sk, j.1) } else { end }))
  }
  let made = []
  let constraints = []
  for k, piece in pieces {
    let (pa, pb) = (pts[k].1, pts[after(k)].0)
    match piece {
      Straight(_) => {
        let l = asked(() => sk.add_line_pts(pa, pb))
        constraints.push(add_c(sk, Parallel(a=order[k].0, b=l)))
        made.push(l)
      }
      Bent(ci, cc, _, _, _, ccw) => {
        let (pa, pb) = if ccw { (pa, pb) } else { (pb, pa) }
        let (qa, qb) = (at_point(sk, pa), at_point(sk, pb))
        made.push(asked(() => sk.add_arc(cc, qa, qb, c=ci, a=pa, b=pb)))
      }
    }
  }
  // The rounds come after the copies of the sources, which keep the sources' order.
  for i, j in joints {
    if j.2 is Some(t) {
      guard sk.point(t) is Some(centre) else { raise Refused(CHANGED) }
      let (pe, ps) = pts[i]
      made.push(
        asked(() => {
          if d < 0.0 {
            sk.add_arc(centre, j.0, j.1, c=t, a=pe, b=ps)
          } else {
            sk.add_arc(centre, j.1, j.0, c=t, a=ps, b=pe)
          }
        }),
      )
    }
  }
  let outputs = ids_of(sk, made)
  sk.offsets.push({
    sources,
    outputs: outputs.copy(),
    distance: d,
    closed,
    free_ends: false,
    topology: None,
  })
  asked(() => sk.refresh_offsets())
  { distance: d, curves: outputs, constraints, association: None, }
}

///|
/// How one connected group is offset.
priv struct Options {
  side : @values.Vec2?
  /// `side` is the caller's point, read against the whole chain; else a later instance's step
  /// past the first curve, read off that curve.
  side_of_chain : Bool
  chain : Bool
  distance : Double
  symmetric : Bool
  distance2 : Double?
}

///|
/// The signed distances an offset runs at, the primary side first.
fn Options::runs(self : Options, d : Double) -> Array[Double] {
  match self {
    { symmetric: true, .. } => [d.abs(), -d.abs()]
    { distance2: Some(second), .. } => [d, -second * signum(d)]
    _ => [d]
  }
}

///|
/// Circles offset on their own, concentrically.
fn offset_circle(
  sk : @sketch.Sketch,
  first : Int32,
  c : Int32,
  r : Double,
  options : Options,
) -> Array[Made] raise Refused {
  let cc = at_point(sk, c)
  let source = curve_id(sk, first)
  let d0 = options.distance
  let grow = match options.side {
    Some(q) => q.dist(cc) > r
    None => d0 < 0.0
  }
  let radii = match options {
    { symmetric: true, .. } => [r - d0.abs(), r + d0.abs()]
    { distance2: Some(second), .. } if grow => [r + d0.abs(), r - second]
    { distance2: Some(second), .. } => [r - d0.abs(), r + second]
    _ if grow => [r + d0.abs()]
    _ => [r - d0.abs()]
  }
  let sides = []
  for nr in radii {
    if nr <= 1.0e-9 {
      raise Refused("the offset circle would have no size")
    }
    let ci = asked(() => sk.add_circle(cc, nr, c~))
    let outputs = ids_of(sk, [ci])
    sk.offsets.push({
      sources: [(source, true)],
      outputs: outputs.copy(),
      distance: r - nr,
      closed: true,
      free_ends: false,
      topology: None,
    })
    sides.push({
      distance: r - nr,
      curves: outputs,
      constraints: [],
      association: None,
    })
  }
  sides
}

///|
/// The signed distance toward the point `q`.
fn distance_toward(
  sk : @sketch.Sketch,
  walk : Walk,
  first : Int32,
  q : @values.Vec2,
  options : Options,
) -> Double {
  let d = options.distance.abs()
  // A chain of lines and arcs answers for itself; other chains ask the first curve.
  let chained = if options.side_of_chain && walk.order.length() > 1 {
    chain_side(sk, walk.order, walk.closed, q)
  } else {
    None
  }
  let forward = !walk.order.any(x => x.0 == first && !x.1)
  let left = match chained {
    Some(_) as left => left
    None =>
      match kind_of(sk, first) {
        Some(Line(a~, b~)) => {
          let (a, b) = (at_point(sk, a), at_point(sk, b))
          let (from, along) = if forward { (a, b - a) } else { (b, a - b) }
          Some(along.x * (q - from).y - along.y * (q - from).x >= 0.0)
        }
        Some(Arc(c~, a~, ..)) => {
          let (c, a) = (at_point(sk, c), at_point(sk, a))
          // Followed forwards an arc turns anticlockwise, its centre on the left.
          Some((q.dist(c) <= c.dist(a)) == forward)
        }
        _ => None
      }
  }
  let toward = match left {
    Some(left) => left
    None => {
      // Another curve: the nearer of its two plain offsets, from its samples.
      let dist = (dd : Double) => {
        let poly = sk.polyline(first)
        if !forward {
          poly.rev_in_place()
        }
        let n = poly.length()
        let pts = []
        for i in 0..<n {
          let (a, b) = (poly[(i - 1).max(0)], poly[(i + 1).min(n - 1)])
          if (b - a).normalized() is Some(t) {
            pts.push(poly[i] + t.perp().scale(dd))
          }
        }
        if pts.length() < 2 {
          return @double.max_value
        }
        let mut best = @double.infinity
        for i in 1..<pts.length() {
          let (a, b) = (pts[i - 1], pts[i])
          let t = if (b - a).len2() > 0.0 {
            clamp01((q - a).dot(b - a) / (b - a).len2())
          } else {
            0.0
          }
          best = fmin(best, q.dist(a + (b - a).scale(t)))
        }
        best
      }
      dist(d) <= dist(-d)
    }
  }
  if toward {
    d
  } else {
    -d
  }
}

///|
/// Offset a chain with a free-form curve: one linked offset, or the trimmed parallel boundary,
/// kept with the sources it was made from.
fn offset_freeform(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
  d : Double,
) -> Made raise Refused {
  let curves = match order {
    [(source, forward)] =>
      match asked(() => sk.offset_freeform(source, forward, d)) {
        Linked(output) => [output]
        Unlinked(curves) => {
          asked(() => sk.record_freeform_chain_offset(order, curves, d))
          curves
        }
      }
    _ => {
      let curves = asked(() => sk.offset_freeform_chain(order, d))
      asked(() => sk.record_freeform_chain_offset(order, curves, d))
      curves
    }
  }
  {
    distance: d,
    curves: ids_of(sk, curves),
    constraints: [],
    association: None,
  }
}

///|
/// Build every side of one connected group of sources. The pool is frozen before any output is
/// made. Also the picks that are used up without being sources: the strays a closed chain leaves
/// alone and the lines it had no room for.
fn offset_group(
  sk : @sketch.Sketch,
  ids : Array[String],
  selection : Array[Int32],
  eligible : Set[String],
  options : Options,
) -> (Array[Made], Array[String]) raise Refused {
  asked(() => sk.refresh_offsets())
  let sel = indices_of(sk, ids)
  guard sel is [first, ..] else { raise Refused("no curves") }
  if sk.offsets.any(offset => {
      offset.topology is Some(t) &&
      t.roles.any(role => role.retired) &&
      t.roles.any(role => !role.retired && ids.contains(role.output))
    }) {
    raise Refused(
      "offsets of a boundary with retired corner arcs are not supported yet; break its offset association to use the current fixed topology",
    )
  }
  if kind_of(sk, first) is Some(Circle(c~, r~)) {
    return (offset_circle(sk, first, c, r, options), [])
  }
  let pool = offset_pool(sk, first, sel, eligible, options.chain)
  let walk = walk_chain(sk, first, pool, sel)
  let { order, closed, strays, } = walk
  let strays = strays.map(i => curve_id(sk, i))
  let d = match options.side {
    Some(q) => distance_toward(sk, walk, first, q, options)
    None =>
      tangent_matched_distance(
        sk,
        order,
        selection,
        eligible,
        options.chain,
        options.distance,
      )
  }
  let runs = options.runs(d)
  let sides = []
  if order.any(x => @sketch.shape_of(sk, x.0) is None) {
    for dd in runs {
      sides.push(offset_freeform(sk, order, dd))
    }
    return (sides, strays)
  }
  let sources = sources_of(sk, order)
  let convex = closed && asked(() => sk.convex_offset_supported(sources))
  for dd in runs {
    sides.push(offset_side(sk, order, closed, convex, dd))
  }
  // Every curve of the walk is spoken for, a line the offset left out too.
  for source in sources {
    if ids.contains(source.0) {
      strays.push(source.0)
    }
  }
  (sides, strays)
}

///|
fn indices_of(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> Array[Int32] raise Refused {
  let out = []
  for id in ids {
    guard sk.curve_index(id) is Some(i) else {
      raise Refused("unknown curve `\{id}`")
    }
    out.push(i)
  }
  out
}

///|
/// The curves that the offset a curve belongs to was made from.
fn offset_sources(sk : @sketch.Sketch, output : String) -> Array[String]? {
  for o in sk.offsets {
    if o.owns_output(output) {
      return Some(o.sources.map(s => s.0))
    }
  }
  for o in sk.freeform_offsets {
    if o.output == output {
      return Some([o.source])
    }
  }
  for o in sk.freeform_chain_offsets {
    if o.outputs.contains(output) {
      return Some(o.sources.map(s => s.0))
    }
  }
  None
}

///|
/// One rung of an offset ladder: the offsets of `ids`, infinite where the sources are, with a
/// driving dimension on each side. Also the picks it used up.
fn offset_rung(
  sk : @sketch.Sketch,
  ids : Array[String],
  selection : Array[Int32],
  eligible : Set[String],
  options : Options,
) -> (Array[Made], Array[String]) raise Refused {
  let (group, strays) = offset_group(sk, ids, selection, eligible, options)
  guard group is [{ curves: [output, ..], .. }, ..] else {
    raise Refused("offset produced no curves")
  }
  guard offset_sources(sk, output) is Some(sources) else {
    raise Refused("offset association is missing")
  }
  let infinite = sources.all(id => {
    sk.curve_index(id) is Some(c) &&
    sk.curves.get(c) is Some({ infinite: true, .. })
  })
  if infinite {
    for side in group {
      for id in side.curves {
        if sk.curve_index(id) is Some(c) &&
          sk.curves.get(c) is Some(curve) &&
          curve.kind is Line(..) {
          curve.infinite = true
          curve.construction = true
        }
      }
    }
  }
  for side in group {
    guard side.curves is [output, ..] else {
      raise Refused("offset produced no curves")
    }
    side.constraints.push(
      add_c(
        sk,
        OffsetDistance(
          output~,
          value=side.distance.abs(),
          reverse=side.distance < 0.0,
        ),
      ),
    )
  }
  (group, [..sources, ..strays])
}

///|
/// Where the next instance of an offset belongs: one more step the way the rung went, or half
/// way to the centre of an arc smaller than the step. `None` leaves the side to the sign.
fn offset_beyond(sk : @sketch.Sketch, rung : Array[String]) -> @values.Vec2? {
  guard rung is [id, ..] && sk.curve_index(id) is Some(index) else {
    return None
  }
  let kind = kind_of(sk, index)
  if kind is Some(Circle(..)) {
    return None
  }
  guard sk.offset_dimension_points(id) is Some((from, to)) else { return None }
  if from.dist(to) <= TOL {
    return None
  }
  let step = to - from
  if kind is Some(Arc(c~, ..)) && sk.point(c) is Some(centre) {
    let r = to.dist(centre)
    if step.dot(centre - to) > 0.0 && step.len() >= r * 0.5 {
      return step.normalized().map(u => to + u.scale(r * 0.5))
    }
  }
  Some(to + step)
}

///|
/// Offset curves. A picked curve takes the chain it is part of with it, unless `chain` is off.
///
/// A positive `distance` goes to the left of the way the chain is walked, which is the way its
/// first picked curve was drawn; `side` is a point to offset toward instead. `symmetric` offsets
/// both ways, `second` is another distance the other way. `instances` stand one behind the other,
/// each that far from the one before it. The offsets follow their sources and their distance
/// dimension.
pub fn offset(
  sk : @sketch.Sketch,
  ids : Array[String],
  distance : Double,
  side? : @values.Vec2,
  chain~ : Bool = true,
  symmetric~ : Bool = false,
  second? : Double,
  instances~ : Int32 = 1,
  free_ends~ : Bool = false,
  construction~ : Bool = false,
) -> Array[OffsetSide] raise Refused {
  if ids.is_empty() || ids.length() > 500 {
    raise Refused("`curves` must list 1…500 curves")
  }
  let fits = (d : Double) => d.abs() > 1.0e-9 && d.abs() <= @sketch.MAX_COORD
  if !fits(distance) {
    raise Refused(
      "`distance` must be a finite nonzero length within the sketch bounds",
    )
  }
  if second is Some(d) && !(d > 0.0 && fits(d)) {
    raise Refused(
      "`distance2` must be a positive length within the sketch bounds",
    )
  }
  if symmetric && second is Some(_) {
    raise Refused("give `distance2` or `symmetric`, not both")
  }
  if symmetric && side is Some(_) {
    raise Refused(
      "`symmetric` offsets both sides, so `side` has no side left to pick: drop one of them",
    )
  }
  if instances < 1 || instances > MAX_INSTANCES {
    raise Refused(
      "`instances` must be a whole number from 1 to \{MAX_INSTANCES}, or an expression for one",
    )
  }
  for id in ids {
    if sk.group_refusal(id) is Some(why) {
      raise Refused(why)
    }
  }
  asked(() => sk.refresh_offsets())
  indices_of(sk, ids) |> ignore
  let report = resolve(sk)
  if !report.keeps_orientation() {
    raise Refused(
      report.failure(_ => "solve existing constraints before offsetting"),
    )
  }
  asked(() => sk.refresh_offsets())
  let eligible = Set(sk.curves.map(c => c.id))
  let first_offset = sk.offsets.length()
  let selection = indices_of(sk, ids)
  let pending = ids.copy()
  let sides : Array[OffsetSide] = []
  while !pending.is_empty() {
    let (rung, sources) = offset_rung(sk, pending, selection, eligible, {
      side,
      side_of_chain: true,
      chain,
      distance,
      symmetric,
      distance2: second,
    })
    let mut rung = rung.mapi((i, made) => (made, i == 1 && second is Some(_)))
    let keep = (rung : Array[(Made, Bool)], instance : Int32) => {
      for x in rung {
        let { distance, curves, constraints, association, } = x.0
        sides.push({
          distance,
          curves,
          constraints,
          association,
          instance,
          second: x.1,
        })
      }
    }
    keep(rung, 1)
    for instance in 2..<=instances {
      let next = []
      for x in rung {
        let (last, second) = x
        // One side at a time from here, the way the rung before went.
        let (made, _) = offset_rung(sk, last.curves, selection, eligible, {
          side: offset_beyond(sk, last.curves),
          side_of_chain: false,
          chain: false,
          distance: last.distance,
          symmetric: false,
          distance2: None,
        }) catch {
          Refused(why) =>
            raise Refused("instance \{instance} of \{instances}: \{why}")
        }
        for m in made {
          next.push((m, second))
        }
      }
      keep(next, instance)
      rung = next
    }
    let before = pending.length()
    pending.retain(id => !sources.contains(id))
    if pending.length() == before {
      raise Refused("offset did not consume its source selection")
    }
  }
  if free_ends {
    for i in first_offset..<sk.offsets.length() {
      let o = sk.offsets[i]
      sk.offsets[i] = { ..o, free_ends: !o.closed, }
    }
  }
  asked(() => sk.refresh_offsets())
  if construction {
    let made = Set([])
    for side in sides {
      for id in side.curves {
        made.insert(id)
      }
    }
    for c in sk.curves {
      if made.contains(c.id) {
        c.construction = true
      }
    }
    // A corner arc that a smaller distance brings back takes its role's flags.
    for o in sk.offsets {
      if o.topology is Some(t) && t.roles.any(r => made.contains(r.output)) {
        for i, r in t.roles {
          t.roles[i] = { ..r, flags: { ..r.flags, construction: true, }, }
        }
      }
    }
  }
  sides
}

///|
/// Make an offset ordinary curves again, where they are: its distance dimension goes and its
/// points are free. `output` is one of its curves. The curves it let go.
pub fn break_offset(
  sk : @sketch.Sketch,
  output : String,
) -> Array[String] raise Refused {
  let linked = sk.freeform_offsets.search_by(o => o.output == output)
  let chain = sk.freeform_chain_offsets.search_by(o => {
    o.outputs.contains(output)
  })
  if linked is None &&
    chain is None &&
    !sk.offsets.any(o => {
      o.owns_output(output) || (o.topology is Some(t) && t.id == output)
    }) {
    raise Refused("curve is not an offset output")
  }
  let report = resolve(sk)
  if !report.keeps_orientation() {
    raise Refused(
      report.failure(_ => "cannot break an offset with conflicting dimensions"),
    )
  }
  if asked(() => sk.break_offset_topology(output)) is Some(curves) {
    return curves
  }
  if sk.offsets.search_by(o => o.topology is None && o.owns_output(output))
    is Some(index) {
    return break_ordinary_offset(sk, index)
  }
  let outputs = match (chain, linked) {
    (Some(i), _) => sk.freeform_chain_offsets.remove(i).outputs
    (_, Some(i)) => [sk.freeform_offsets.remove(i).output]
    _ => []
  }
  keep_constraints(sk, c => {
    !(c.kind is OffsetDistance(output~, ..) && outputs.contains(output))
  })
  unfix_copies(sk, outputs, _ => true)
  outputs
}
