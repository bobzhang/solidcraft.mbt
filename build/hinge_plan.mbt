// Where the slots of a living hinge go: staggered rows of slots that let a flat plate bend. Ported
// from `crates/feature-cell-grid/src/living_hinge.rs`, `living_hinge/lattice.rs` (the slots'
// lattice), `rows.rs` (a row's slots) and `plan.rs` (the area and the plate).

///|
/// What happens to the slots the edges cross.
#derive(Eq)
priv enum HingeClip {
  /// Of two rows side by side, the one whose slot is nearer the plate's edge runs out through it.
  RunOut
  Shorten
  Whole
}

///|
priv struct HingeSpec {
  slot_length : Double
  bridge : Double
  row_spacing : Double
  slot_width : Double
  margin : Double
  clip : HingeClip
}

///|
fn hinge_refused(why : String) -> Failure {
  Kernel("living hinge: \{why}")
}

///|
fn HingeSpec::check(self : HingeSpec) -> Unit raise Failure {
  for
    number in [
      ("slot_length", self.slot_length),
      ("bridge", self.bridge),
      ("row_spacing", self.row_spacing),
      ("slot_width", self.slot_width),
      ("margin", self.margin),
    ] {
    if !(@values.is_finite(number.1) && number.1.abs() <= MAX_GRID_COORD) {
      raise hinge_refused(
        "\{number.0} must be a finite length of at most \{shown(MAX_GRID_COORD)} mm",
      )
    }
  }
  let least = shown(MIN_CELL_SIZE)
  if self.slot_width < MIN_CELL_SIZE {
    raise hinge_refused("slot_width must be at least \{least} mm")
  }
  if self.bridge < MIN_CELL_SIZE {
    raise hinge_refused("bridge must be at least \{least} mm")
  }
  if self.slot_length - self.slot_width < MIN_CELL_SIZE {
    raise hinge_refused(
      "slot_length must exceed slot_width by at least \{least} mm",
    )
  }
  if self.row_spacing - self.slot_width < MIN_CELL_SIZE {
    raise hinge_refused(
      "row_spacing must exceed slot_width by at least \{least} mm",
    )
  }
  if self.margin < 0.0 {
    raise hinge_refused("margin must not be negative")
  }
}

///|
fn HingeSpec::radius(self : HingeSpec) -> Double {
  self.slot_width / 2.0
}

///|
/// The least material at the plate's edge.
fn HingeSpec::least_material(self : HingeSpec) -> Double {
  fmax(
    fmin(self.bridge / 2.0, self.row_spacing - self.slot_width),
    MIN_CELL_SIZE,
  )
}

///|
/// How far a slot's centre line keeps from the plate's edge.
fn HingeSpec::edge_reach(self : HingeSpec) -> Double {
  self.radius() + fmax(self.least_material(), self.margin)
}

///|
#derive(Eq)
priv enum SlotKind {
  Whole
  Shortened
  RunOut
}

///|
/// A slot by its centre line `[a0, a1]` on its row; one that runs out crosses the plate's edge.
priv struct HingeSlot {
  row : Int64
  v : Double
  a0 : Double
  a1 : Double
  kind : SlotKind
  crossing : Double?
}

///|
priv struct HingePlan {
  slots : Array[HingeSlot]
  left_out : Int32
}

///|
fn HingePlan::count(self : HingePlan, kind : SlotKind) -> Int32 {
  self.slots.filter(s => s.kind == kind).length()
}

///|
/// The slots' lattice: rows `spacing` apart, each half a pitch from its neighbours.
priv struct HingeLattice {
  u_c : Double
  v_c : Double
  shift : Double
  pitch : Double
  spacing : Double
  half_line : Double
  first : Int64
  last : Int64
}

///|
fn check_hinge_box(b : GridBox) -> Unit raise Failure {
  if ![b.x0, b.x1, b.y0, b.y1].all(x => x.abs() <= MAX_GRID_COORD) {
    raise hinge_refused(
      "the area: it must lie within \{shown(MAX_GRID_COORD)} mm of the origin",
    )
  }
  if !(b.x0 < b.x1 && b.y0 < b.y1) {
    raise hinge_refused("the area: it has no area")
  }
}

///|
/// The lattice centred on the area.
fn HingeLattice::centred(
  spec : HingeSpec,
  b : GridBox,
) -> HingeLattice raise Failure {
  check_hinge_box(b)
  let fit = ((b.y1 - b.y0 - spec.slot_width - 2.0 * spec.margin) /
  spec.row_spacing).floor()
  let n = if fit >= 0.0 { fit + 1.0 } else { 1.0 }
  let centre = @values.vec2((b.x0 + b.x1) / 2.0, (b.y0 + b.y1) / 2.0)
  HingeLattice::build(spec, b, centre, (n - 1.0) / 2.0)
}

///|
/// The lattice with a slot centred on the anchor.
fn HingeLattice::anchored(
  spec : HingeSpec,
  b : GridBox,
  anchor : @values.Vec2,
) -> HingeLattice raise Failure {
  check_hinge_box(b)
  if !(anchor.x.abs() <= MAX_GRID_COORD && anchor.y.abs() <= MAX_GRID_COORD) {
    raise hinge_refused(
      "the anchor must lie within \{shown(MAX_GRID_COORD)} mm of the origin",
    )
  }
  HingeLattice::build(spec, b, anchor, 0.0)
}

///|
fn HingeLattice::build(
  spec : HingeSpec,
  b : GridBox,
  centre : @values.Vec2,
  shift : Double,
) -> HingeLattice raise Failure {
  spec.check()
  let s = spec.row_spacing
  let pitch = spec.slot_length + spec.bridge
  let bound = ((b.y1 - b.y0) / s + 2.0) * ((b.x1 - b.x0) / pitch + 2.0)
  if bound.is_nan() || bound > MAX_LATTICE_CELLS.to_double() {
    let slots = if @values.is_finite(bound) {
      bound.to_uint64()
    } else {
      18446744073709551615
    }
    raise hinge_refused(
      "the area reaches \{slots} lattice slots, more than the \{MAX_LATTICE_CELLS} allowed: use longer slots or a smaller area",
    )
  }
  {
    u_c: centre.x,
    v_c: centre.y,
    shift,
    pitch,
    spacing: s,
    half_line: (spec.slot_length - spec.slot_width) / 2.0,
    first: ((b.y0 - centre.y) / s + shift).floor().to_int64() + 1,
    last: ((b.y1 - centre.y) / s + shift).ceil().to_int64() - 1,
  }
}

///|
/// How many rows row `k` is from the middle.
fn HingeLattice::t(self : HingeLattice, k : Int64) -> Double {
  k.to_double() - self.shift
}

///|
fn HingeLattice::row_v(self : HingeLattice, k : Int64) -> Double {
  self.v_c + self.spacing * self.t(k)
}

///|
fn HingeLattice::centre(self : HingeLattice, k : Int64, j : Int64) -> Double {
  self.u_c + self.pitch * (j.to_double() + self.t(k) / 2.0)
}

///|
/// The slots of a row whose centre lines meet `[lo, hi]`: the first and the last.
fn HingeLattice::slots_meeting(
  self : HingeLattice,
  k : Int64,
  lo : Double,
  hi : Double,
) -> (Int64, Int64) {
  let half = self.t(k) / 2.0
  (
    ((lo - self.u_c - self.half_line) / self.pitch - half).ceil().to_int64(),
    ((hi - self.u_c + self.half_line) / self.pitch - half).floor().to_int64(),
  )
}

///|
/// How far the centre of the row's slot over `x` is from it, where one is over it.
fn HingeLattice::to_centre(
  self : HingeLattice,
  k : Int64,
  x : Double,
) -> Double? {
  let (j0, j1) = self.slots_meeting(k, x, x)
  let mut best : Double? = None
  for j in j0..<=j1 {
    let d = (self.centre(k, j) - x).abs()
    if best is None || (best is Some(b) && d < b) {
      best = Some(d)
    }
  }
  best
}

///|
/// The same at a neighbouring row's end on the same chain that is nearest to `x`.
fn HingeLattice::neighbour(
  self : HingeLattice,
  k : Int64,
  low : Bool,
  x : Double,
  chain : Int32?,
  spans : Array[RowSpan],
) -> Double {
  let mut end : Double? = None
  for s in spans {
    let (at, open, own) = if low {
      (s.lo, s.lo_open, s.lo_chain)
    } else {
      (s.hi, s.hi_open, s.hi_chain)
    }
    if open &&
      (chain is None || own is None || own == chain) &&
      (match end {
        Some(e) => (at - x).abs() < (e - x).abs()
        None => true
      }) {
      end = Some(at)
    }
  }
  match end {
    Some(e) => self.to_centre(k, e).unwrap_or(@double.infinity)
    None => @double.infinity
  }
}

///|
/// What one slot does at the plate's edge.
#derive(Eq)
priv enum HingeClaim {
  /// Slot `j` runs out through the low or the high end of a span.
  Run(Int64, Int32, Bool)
  /// Slot `j` is one piece through the air between a span and the next.
  Through(Int64, Int32)
}

///|
fn HingeClaim::slot(self : HingeClaim) -> Int64 {
  match self {
    Run(j, _, _) | Through(j, _) => j
  }
}

///|
/// A row's claims, one for a slot at most: it never runs out at both ends of one span, which would
/// cut that material loose.
fn HingeLattice::claims(
  self : HingeLattice,
  spec : HingeSpec,
  k : Int64,
  row : (Int64) -> Array[RowSpan],
) -> Array[HingeClaim] {
  if spec.clip != RunOut {
    return []
  }
  // The row runs out where its slot is nearer the edge than both neighbours', the even one on a tie.
  let runs_out = (low : Bool, x : Double, chain : Int32?) => {
    guard self.to_centre(k, x) is Some(own) else { return false }
    [k - 1, k + 1].all(n => {
      let other = self.neighbour(n, low, x, chain, row(n))
      own < other || (own == other && k % 2 == 0)
    })
  }
  let all : Array[(Int64, Int32, Bool, Double)] = []
  for i, span in row(k) {
    let (j0, j1) = self.slots_meeting(k, span.lo, span.hi)
    for j in j0..<=j1 {
      let c = self.centre(k, j)
      let holds = (x : Double) => {
        c - self.half_line <= x && x <= c + self.half_line
      }
      if span.lo_open &&
        holds(span.lo) &&
        runs_out(true, span.lo, span.lo_chain) {
        all.push((j, i, true, (c - span.lo).abs()))
      }
      if span.hi_open &&
        holds(span.hi) &&
        runs_out(false, span.hi, span.hi_chain) {
        all.push((j, i, false, (c - span.hi).abs()))
      }
    }
  }
  stable_sort(all, (a, b) => a.0.compare(b.0))
  let out = []
  let mut from = 0
  while from < all.length() {
    let j = all[from].0
    let mut to = from
    while to < all.length() && all[to].0 == j {
      to += 1
    }
    let group = all[from:to].to_owned()
    from = to
    // A hole: the high end of one span and the low end of the next.
    let mut hole : (Int32, Double)? = None
    for a in group {
      guard !a.2 &&
        group.iter().find_first(b => b.2 && b.1 == a.1 + 1) is Some(b) else {
        continue
      }
      let d = fmin(a.3, b.3)
      if hole is None || (hole is Some((_, least)) && d < least) {
        hole = Some((a.1, d))
      }
    }
    if hole is Some((i, _)) {
      out.push(HingeClaim::Through(j, i))
      continue
    }
    let mut best = group[0]
    for a in group {
      if a.3 < best.3 {
        best = a
      }
    }
    out.push(Run(j, best.1, best.2))
  }
  out
}

///|
/// Slot `j` of row `k` in one stretch of material.
fn HingeLattice::slot_in(
  self : HingeLattice,
  spec : HingeSpec,
  k : Int64,
  j : Int64,
  span : RowSpan,
  run_lo : Bool,
  run_hi : Bool,
) -> HingeSlot? {
  let open = spec.edge_reach()
  let closed = spec.radius() + spec.margin
  let c = self.centre(k, j)
  let (a0, a1) = (c - self.half_line, c + self.half_line)
  let lo_limit = span.lo + (if span.lo_open { open } else { closed })
  let hi_limit = span.hi - (if span.hi_open { open } else { closed })
  let mut b0 = a0
  let mut b1 = a1
  let mut changed = false
  if run_lo {
    b0 = span.lo - open
  } else if a0 < lo_limit - GRID_GRAZE {
    b0 = lo_limit
    changed = true
  }
  if run_hi {
    b1 = span.hi + open
  } else if a1 > hi_limit + GRID_GRAZE {
    b1 = hi_limit
    changed = true
  }
  if b1 < b0 {
    return None
  }
  let (kind, crossing) : (SlotKind, Double?) = if run_lo {
    (RunOut, Some(span.lo))
  } else if run_hi {
    (RunOut, Some(span.hi))
  } else if changed {
    (Shortened, None)
  } else {
    (Whole, None)
  }
  Some({ row: k, v: self.row_v(k), a0: b0, a1: b1, kind, crossing, })
}

///|
/// The slot's pieces outside the zone. The parts of the zone about the points `own` do not count.
fn HingeSlot::cut_by(
  self : HingeSlot,
  zone : Array[Reach],
  own : Array[Double],
) -> Array[HingeSlot] {
  let rest = zone.filter(r => !own.any(x => r.0 < x && x < r.1))
  outside_zone(self.a0, self.a1, rest).map(piece => {
    let (a0, a1) = piece
    let same = (a0 - self.a0).abs() <= GRID_GRAZE &&
      (a1 - self.a1).abs() <= GRID_GRAZE
    let crossing = self.crossing.filter(x => a0 <= x && x <= a1)
    let kind : SlotKind = if crossing is Some(_) {
      RunOut
    } else if same {
      self.kind
    } else {
      Shortened
    }
    { ..self, a0, a1, kind, crossing, }
  })
}

///|
/// The end of a slot that is in the air: whether it is the low one.
fn HingeSlot::air_end(self : HingeSlot) -> Bool? {
  self.crossing.map(x => (x - self.a0).abs() < (x - self.a1).abs())
}

///|
/// Pulls neighbouring pieces of a row apart to the least material between them.
fn pull_apart(spec : HingeSpec, pieces : Array[HingeSlot]) -> Unit {
  let least = spec.least_material()
  for i in 1..<pieces.length() {
    let (p, q) = (pieces[i - 1], pieces[i])
    if p.air_end() is Some(false) || q.air_end() is Some(true) {
      continue
    }
    let short = least - (q.a0 - p.a1 - spec.slot_width)
    if short > GRID_GRAZE {
      let kind = (s : HingeSlot) => {
        if s.kind is Whole {
          SlotKind::Shortened
        } else {
          s.kind
        }
      }
      pieces[i - 1] = { ..p, a1: p.a1 - short / 2.0, kind: kind(p), }
      pieces[i] = { ..q, a0: q.a0 + short / 2.0, kind: kind(q), }
    }
  }
}

///|
/// Whether a piece is cut: one shorter than the bridge inside the material is not.
fn HingeSpec::keeps(self : HingeSpec, slot : HingeSlot) -> Bool {
  if (self.clip is Whole && !(slot.kind is Whole)) || slot.a1 < slot.a0 {
    return false
  }
  let r = self.radius()
  let inside = match (slot.air_end(), slot.crossing) {
    (Some(true), Some(x)) => slot.a1 - x + r
    (Some(false), Some(x)) => x - slot.a0 + r
    _ => slot.a1 - slot.a0 + self.slot_width
  }
  inside >= fmin(self.bridge, self.slot_length) - GRID_GRAZE
}

///|
/// The slots of every row, from its spans and the zone it keeps out of.
fn HingeLattice::plan_rows(
  self : HingeLattice,
  spec : HingeSpec,
  spans : (Double) -> Array[RowSpan],
  zone : (Double) -> Array[Reach],
) -> HingePlan {
  let all : Array[Array[RowSpan]] = []
  for k in self.first..<=self.last {
    all.push(spans(self.row_v(k)))
  }
  let row = (k : Int64) => {
    if k < self.first || k > self.last {
      []
    } else {
      all.get((k - self.first).to_int()).unwrap_or([])
    }
  }
  let slots = []
  let mut left_out = 0
  for k in self.first..<=self.last {
    let pieces : Array[HingeSlot] = []
    let keep_out = zone(self.row_v(k))
    let claims = self.claims(spec, k, row)
    let own_spans = row(k)
    for i, span in own_spans {
      let (j0, j1) = self.slots_meeting(k, span.lo, span.hi)
      for j in j0..<=j1 {
        let claim = claims.iter().find_first(c => c.slot() == j)
        let (planned, own) = match claim {
          // Planned with the span before, through the hole.
          Some(Through(_, h)) if h + 1 == i => continue
          Some(Through(_, h)) if h == i => {
            let next = own_spans.get(i + 1).unwrap_or(span)
            let merged = {
              ..span,
              hi: next.hi,
              hi_open: next.hi_open,
              hi_chain: next.hi_chain,
            }
            (self.slot_in(spec, k, j, merged, false, false), [span.hi, next.lo])
          }
          _ => {
            let run = (low : Bool) => claim == Some(Run(j, i, low))
            let slot = self.slot_in(spec, k, j, span, run(true), run(false))
            let own : Array[Double] = match slot {
              Some({ crossing: Some(x), .. }) => [x]
              _ => []
            }
            (slot, own)
          }
        }
        let cut = match planned {
          Some(slot) => slot.cut_by(keep_out, own)
          None => []
        }
        if cut.is_empty() {
          left_out += 1
        }
        pieces.append(cut)
      }
    }
    stable_sort(pieces, (a, b) => a.a0.compare(b.a0))
    pull_apart(spec, pieces)
    for piece in pieces {
      if spec.keeps(piece) {
        slots.push(piece)
      } else {
        left_out += 1
      }
    }
  }
  { slots, left_out, }
}

///|
/// The box of the loops in the frame; an empty one is upside down.
fn hinge_box(loops : Array[Array[HingeEdge]]) -> GridBox {
  let points = []
  for ring in loops {
    for e in ring {
      match e {
        Line(a, b) | Chord(a, b) => points.append([a, b])
        Arc(center~, radius~, start~, sweep~) => {
          points.push(arc_place(center, radius, start))
          points.push(arc_place(center, radius, start + sweep))
          for quarter in 0..<4 {
            let a = quarter.to_double() * (HALF_TURN / 2.0)
            if arc_sweeps(start, sweep, a) {
              points.push(arc_place(center, radius, a))
            }
          }
        }
      }
    }
  }
  GridBox::of_points(points).unwrap_or({
    x0: @double.infinity,
    y0: @double.infinity,
    x1: @double.neg_infinity,
    y1: @double.neg_infinity,
  })
}

///|
/// A point of the sketch in the hinge's frame.
fn hinge_point(p : @values.Vec2, angle : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(angle)
  @values.vec2(p.x * c + p.y * s, p.y * c - p.x * s)
}

///|
/// A loop of the sketch in the hinge's frame, other curves than lines and arcs by their chords.
fn hinge_loop(ring : @values.Loop2, angle : Double) -> Array[HingeEdge]? {
  let at = (p : @values.Vec2) => hinge_point(p, angle)
  let out = []
  for seg in ring.segs {
    match seg {
      Line(a~, b~) => out.push(HingeEdge::Line(at(a), at(b)))
      Arc(center~, radius~, start~, sweep~) =>
        out.push(Arc(center=at(center), radius~, start=start - angle, sweep~))
      _ => {
        guard flatten_curve(seg, GRID_CHORD) is Some(points) else {
          return None
        }
        for k in 0..<(points.length() - 1) {
          out.push(Chord(at(points[k]), at(points[k + 1])))
        }
      }
    }
  }
  // Both edges at an arc's end must agree on which side of a row it lies.
  let snapped = (edge : HingeEdge, last : Bool, to : @values.Vec2) => {
    let moved = (p : @values.Vec2) => {
      if apart2(p, to) <= HINGE_ON_EDGE {
        to
      } else {
        p
      }
    }
    match (edge, last) {
      (Line(a, b), true) => HingeEdge::Line(a, moved(b))
      (Line(a, b), false) => Line(moved(a), b)
      (Chord(a, b), true) => Chord(a, moved(b))
      (Chord(a, b), false) => Chord(moved(a), b)
      (Arc(..), _) => edge
    }
  }
  let n = out.length()
  for i in 0..<n {
    if out[i] is Arc(center~, radius~, start~, sweep~) {
      let (prev, next) = (ring_prev(i, n), ring_next(i, n))
      out[prev] = snapped(out[prev], true, arc_place(center, radius, start))
      out[next] = snapped(
        out[next],
        false,
        arc_place(center, radius, start + sweep),
      )
    }
  }
  Some(out)
}

///|
fn HingeEdge::distance(self : HingeEdge, p : @values.Vec2) -> Double {
  match self {
    Line(a, b) | Chord(a, b) => {
      let d = b - a
      let len2 = d.x * d.x + d.y * d.y
      let t = if len2 > 0.0 {
        (((p.x - a.x) * d.x + (p.y - a.y) * d.y) / len2).clamp(min=0.0, max=1.0)
      } else {
        0.0
      }
      @det.hypot(p.x - a.x - t * d.x, p.y - a.y - t * d.y)
    }
    Arc(center~, radius~, start~, sweep~) => {
      let d = p - center
      if arc_sweeps(start, sweep, @det.atan2(d.y, d.x)) {
        (@det.hypot(d.x, d.y) - radius).abs()
      } else {
        fmin(
          apart2(p, arc_place(center, radius, start)),
          apart2(p, arc_place(center, radius, start + sweep)),
        )
      }
    }
  }
}

///|
/// The area's edges inside the plate, not on its boundary.
fn closed_edges(
  field : Array[Array[HingeEdge]],
  plate : Array[Array[HingeEdge]],
) -> Array[HingeEdge] {
  let on_plate = (p : @values.Vec2) => {
    plate.any(ring => ring.any(e => e.distance(p) <= HINGE_ON_EDGE))
  }
  let out = []
  for ring in field {
    for edge in ring {
      let probes = match edge {
        Line(a, b) | Chord(a, b) =>
          [a, @values.vec2((a.x + b.x) / 2.0, (a.y + b.y) / 2.0), b]
        Arc(center~, radius~, start~, sweep~) =>
          [start, start + sweep / 2.0, start + sweep].map(a => {
            arc_place(center, radius, a)
          })
      }
      if !probes.all(on_plate) {
        out.push(edge)
      }
    }
  }
  out
}

///|
/// The slots over the area in the plate, both in the hinge's frame.
fn HingeSpec::plan(
  self : HingeSpec,
  field : Array[Array[HingeEdge]],
  plate : Array[Array[HingeEdge]],
  anchor : @values.Vec2?,
) -> HingePlan raise Failure {
  self.check()
  if plate.all(ring => ring.is_empty()) {
    raise hinge_refused("the plate: it has no edges")
  }
  let closed = closed_edges(field, plate)
  let b = hinge_box(field)
  let lattice = match anchor {
    Some(a) => HingeLattice::anchored(self, b, a)
    None => HingeLattice::centred(self, b)
  }
  let rho = self.edge_reach()
  let closed_reach = self.radius() + self.margin
  lattice.plan_rows(
    self,
    v => {
      clean_ends(
        row_spans(field, plate, v),
        plate,
        closed,
        v,
        rho,
        closed_reach,
      )
    },
    v => row_zone(plate, closed, v, rho, closed_reach),
  )
}

///|
/// The slots over loops of the sketch, along `angle` (`plan_living_hinge`).
fn HingeSpec::plan_loops(
  self : HingeSpec,
  field : Array[@values.Loop2],
  plate : Array[@values.Loop2],
  angle : Double,
  anchor : @values.Vec2?,
) -> HingePlan raise Failure {
  let placed = fn(
    loops : Array[@values.Loop2],
    what : String,
  ) -> Array[Array[HingeEdge]] raise Failure {
    let out = []
    for ring in loops {
      guard hinge_loop(ring, angle) is Some(edges) else {
        raise hinge_refused(
          "the \{what}: a curve of it cannot be followed by chords",
        )
      }
      out.push(edges)
    }
    out
  }
  let area = placed(field, "area")
  let plate = placed(plate, "plate")
  self.plan(area, plate, anchor.map(a => hinge_point(a, angle)))
}

///|
/// The outline of a slot in the hinge's frame.
fn HingeSlot::region(self : HingeSlot, width : Double) -> @values.Region2 {
  let r = width / 2.0
  let (a0, a1, v) = (self.a0, self.a1, self.v)
  let quarter = HALF_TURN / 2.0
  {
    outer: {
      segs: [
        Line(a=@values.vec2(a0, v - r), b=@values.vec2(a1, v - r)),
        Arc(
          center=@values.vec2(a1, v),
          radius=r,
          start=-quarter,
          sweep=HALF_TURN,
        ),
        Line(a=@values.vec2(a1, v + r), b=@values.vec2(a0, v + r)),
        Arc(
          center=@values.vec2(a0, v),
          radius=r,
          start=quarter,
          sweep=HALF_TURN,
        ),
      ],
    },
    holes: [],
  }
}
