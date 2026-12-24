// What a solve reads of an offset: its distance is held or measured, and its curves
// stay one offset of their sources. Ported from `DrivenOffset` and its neighbours in
// `crates/sketch/src/offset.rs`.

///|
/// How a piece of a driven offset meets the piece before it.
priv enum Join {
  /// Its start is its own: an open chain's start, or an end of a round.
  Open
  /// It starts where the piece before ends, and their sources meet at a corner.
  Corner
  /// It starts where the piece before ends, and their sources meet tangent.
  Tangential
}

///|
/// What a piece of a driven offset runs along.
priv enum RunsOn {
  ALine
  AnArc
  ACircle
}

///|
/// One piece of a driven offset, by point and curve index.
priv struct DrivenPiece {
  on : RunsOn
  source : Int32
  output : Int32
  forward : Bool
  /// The source's ends, the way the chain runs.
  from : Int32
  to : Int32
  /// The output's ends, the way the chain runs.
  start : Int32
  end : Int32
  mut join : Join
  /// Its end is its own, not the next piece's start.
  mut open_end : Bool
}

///|
/// The solver measures the signed distance at the first start and holds all other
/// ends at that distance. Unshared ends lie on the source normals unless the two
/// outer ends are free. At a tangent join the common normal replaces one distance
/// equation, because the crossing there is a double root.
priv struct DrivenOffset {
  pieces : Array[DrivenPiece]
  free_ends : Bool
  /// The signed distance to hold, or none for a driven (measured) distance.
  held : Double?
}

///|
/// The points and the curves the rows read.
fn DrivenOffset::reads(self : DrivenOffset) -> (Array[Int32], Array[Int32]) {
  let points = []
  let curves = []
  for p in self.pieces {
    curves.push(p.source)
    if p.on is ACircle {
      curves.push(p.output)
    } else {
      points.push(p.start)
      points.push(p.end)
    }
  }
  (points, curves)
}

///|
/// The signed distance, as `OffsetChain::distance` holds it.
fn DrivenOffset::distance(self : DrivenOffset, s : State) -> Double? {
  match self.pieces {
    [first, ..] => Some(first.signed(s, s.p(first.start)))
    [] => None
  }
}

///|
fn DrivenOffset::rows(
  self : DrivenOffset,
  s : State,
  out : Array[Double],
) -> Unit {
  let n = self.pieces.length()
  if n == 0 || self.pieces[0].on is ACircle {
    return
  }
  let first = self.pieces[0]
  let d = first.signed(s, s.p(first.start))
  if self.held is Some(held) {
    out.push(d - held)
  }
  for i, piece in self.pieces {
    let before = self.pieces[(i + n - 1) % n]
    let start = s.p(piece.start)
    // Only the two outer ends slide. A round inside the chain also has unshared
    // ends, which must stay on the source normals.
    if i != 0 || !self.free_ends {
      out.push(
        match piece.join {
          Open => piece.normal(s, start, false)
          Corner => before.signed(s, start) - d
          Tangential => before.normal(s, start, true)
        },
      )
    }
    if i != 0 {
      out.push(piece.signed(s, start) - d)
    }
    if piece.open_end {
      let end = s.p(piece.end)
      if i + 1 != n || !self.free_ends {
        out.push(piece.normal(s, end, true))
      }
      out.push(piece.signed(s, end) - d)
    }
  }
}

///|
/// How far `q` lies from the source, the way the offset's distance counts.
fn DrivenPiece::signed(
  self : DrivenPiece,
  s : State,
  q : @values.Vec2,
) -> Double {
  match self.on {
    ALine => {
      let a = s.p(self.from)
      let u = (s.p(self.to) - a).normalized().unwrap_or(@values.vec2_x)
      (q - a).dot(u.perp())
    }
    AnArc => {
      let (c, r) = s.round(self.source)
      if self.forward {
        r - q.dist(c)
      } else {
        q.dist(c) - r
      }
    }
    ACircle => s.round(self.source).1 - s.round(self.output).1
  }
}

///|
/// How far `q` lies off the source's normal at its start, or at its end.
fn DrivenPiece::normal(
  self : DrivenPiece,
  s : State,
  q : @values.Vec2,
  end : Bool,
) -> Double {
  let at = s.p(if end { self.to } else { self.from })
  match self.on {
    ALine => {
      let along = s.p(self.to) - s.p(self.from)
      (q - at).dot(along.normalized().unwrap_or(@values.vec2_x))
    }
    AnArc => {
      let c = s.round(self.source).0
      (at - c).normalized().unwrap_or(@values.vec2_x).cross(q - c)
    }
    ACircle => 0.0
  }
}

///|
/// The source's direction at its start or at its end, the way the chain runs.
fn DrivenPiece::tangent(
  self : DrivenPiece,
  sk : Sketch,
  end : Bool,
) -> @values.Vec2? {
  guard (sk.point(self.from), sk.point(self.to)) is (Some(from), Some(to)) else {
    return None
  }
  match self.on {
    ALine => (to - from).normalized()
    AnArc => {
      guard sk.center(self.source) is Some(c) &&
        ((if end { to } else { from }) - c).normalized() is Some(out) else {
        return None
      }
      Some(if self.forward { out.perp() } else { -out.perp() })
    }
    ACircle => None
  }
}

///|
/// The offsets the solve reads, with their indices in `offsets`. A driven distance is
/// unknown. Free ends and dimensions on the outputs keep the stored distance, even
/// where its driving dimension has been deleted.
fn Sketch::driven_offsets(self : Sketch) -> Array[(Int32, DrivenOffset)] {
  let out = []
  for i, offset in self.offsets {
    if self.offset_is_driven(i) {
      if self.driven_offset(i) is Some(o) {
        out.push((i, o))
      }
    } else if self.offset_needs_held_distance(i) &&
      self.driven_offset(i) is Some(o) {
      out.push((i, { ..o, held: Some(offset.distance), }))
    }
  }
  out
}

///|
/// Whether offset `index` has a driven dimension.
fn Sketch::offset_is_driven(self : Sketch, index : Int32) -> Bool {
  guard self.offsets.get(index) is Some(offset) else { return false }
  self.constraints.any(c => {
    c.driven &&
    c.kind is OffsetDistance(output~, ..) &&
    offset.owns_output(output)
  })
}

///|
/// Open offsets with free ends, and offsets dimensioned on their own geometry (such
/// as the length of a side), need the solve to place their curves while it holds the
/// distance.
fn Sketch::offset_needs_held_distance(self : Sketch, index : Int32) -> Bool {
  guard self.offsets.get(index) is Some(offset) && offset.topology is None else {
    return false
  }
  fn is_output(curve : Curve) -> Bool {
    offset.outputs.contains(curve.id)
  }

  fn is_own(curve : Curve) -> Bool {
    is_output(curve) || offset.follows(curve.id)
  }

  fn has_end(own : (Curve) -> Bool, p : Int32) -> Bool {
    self.curves.any(curve => {
      curve.kind is (Line(a~, b~) | Arc(a~, b~, ..)) &&
      (a == p || b == p) &&
      own(curve)
    })
  }

  // The dimension is the offset's own: it reads an output, and everything it reads is
  // an output or a source of this offset (a side's length, the gap between two
  // sides). One that reads other geometry too moves that geometry against the outputs
  // held in place, and leaves the sources as drawn.
  fn reads(kind : ConstraintKind) -> Bool {
    let (points, curves) = kind.indices()
    (
      curves.any(k => self.curves.get(k) is Some(c) && is_output(c)) ||
      points.any(p => has_end(is_output, p))
    ) &&
    curves.all(k => self.curves.get(k) is Some(c) && is_own(c)) &&
    points.all(p => has_end(is_own, p))
  }

  let needs_solve = offset.has_free_ends() ||
    self.constraints.any(c => {
      !c.driven &&
      c.kind.value() is Some(_) &&
      !(c.kind is OffsetDistance(..)) &&
      reads(c.kind)
    })
  needs_solve &&
  self.driven_offset(index) is Some(o) &&
  o.pieces.all(p => !(p.on is ACircle))
}

///|
/// Whether the solve reads offset `index`: its curves are unknowns, not held in
/// place.
fn Sketch::offset_is_solved(self : Sketch, index : Int32) -> Bool {
  self.offset_is_driven(index) || self.offset_needs_held_distance(index)
}

///|
/// Offset `index` as a solve reads it: `None` unless each source is a line, an arc or
/// a lone circle with its output of the same kind round the same centre.
fn Sketch::driven_offset(self : Sketch, index : Int32) -> DrivenOffset? {
  guard self.offsets.get(index) is Some(offset) && offset.topology is None else {
    return None
  }
  let n = offset.sources.length()
  let curve_at = self.curves_by_id()
  let pieces : Array[DrivenPiece] = []
  for i, entry in offset.sources {
    let (id, forward) = entry
    guard offset.outputs.get(i) is Some(output) else { break }
    guard curve_at.get(id) is Some(source) &&
      curve_at.get(output) is Some(output) else {
      return None
    }
    fn order(a : Int32, b : Int32) {
      if forward {
        (a, b)
      } else {
        (b, a)
      }
    }

    let (on, (from, to), (start, end)) = match
      (self.curves[source].kind, self.curves[output].kind) {
      (Line(a~, b~), Line(a=s, b=e)) => (ALine, order(a, b), (s, e))
      (Arc(c~, a~, b~), Arc(c=oc, a=s, b=e)) if c == oc =>
        (AnArc, order(a, b), order(s, e))
      (Circle(c~, ..), Circle(c=oc, ..)) if c == oc && n == 1 =>
        (ACircle, (c, c), (c, c))
      _ => return None
    }
    pieces.push({
      on,
      source,
      output,
      forward,
      from,
      to,
      start,
      end,
      join: Open,
      open_end: true,
    })
  }
  if pieces.length() != n || pieces.any(p => p.on is ACircle) {
    return Some({ pieces, free_ends: false, held: None, })
  }
  for i, piece in pieces {
    if i == 0 && !offset.closed {
      continue
    }
    let before = pieces[(i + n - 1) % n]
    if before.end != piece.start {
      continue
    }
    piece.join = match
      (before.tangent(self, true), piece.tangent(self, false)) {
      (Some(u), Some(v)) if u.dot(v) > 0.0 && u.cross(v).abs() < 1.0e-6 =>
        Tangential
      _ => Corner
    }
    before.open_end = false
  }
  Some({ pieces, free_ends: offset.has_free_ends(), held: None, })
}

///|
/// The signed distance of the offset that made `output`, measured where things stand;
/// `None` for one no solve can read.
fn State::offset_distance(self : State, output : String) -> Double? {
  let sk = self.sk
  guard sk.offsets.search_by(o => o.owns_output(output)) is Some(index) &&
    sk.driven_offset(index) is Some(offset) else {
    return None
  }
  offset.distance(self)
}

///|
/// A driven offset's next refresh starts from the distance it was solved for.
fn Sketch::keep_driven_distances(self : Sketch) -> Unit {
  if self.offsets.is_empty() {
    return
  }
  for c in self.constraints {
    if c
      is { driven: true, kind: OffsetDistance(output~, value~, reverse~), .. } &&
      @values.is_finite(value) &&
      value.abs() > 1.0e-9 {
      for o in self.offsets {
        if o.owns_output(output) {
          o.distance = if reverse { -value } else { value }
          break
        }
      }
    }
  }
}

///|
/// A Parallel between an offset line and the source it follows. The offset keeps them
/// parallel already, and its points are held during a solve, so solving it would only
/// pin the source to the output's direction.
fn Sketch::follows_its_source(self : Sketch, kind : ConstraintKind) -> Bool {
  guard !self.offsets.is_empty() &&
    kind is Parallel(a~, b~) &&
    self.curves.get(a) is Some({ id: a, .. }) &&
    self.curves.get(b) is Some({ id: b, .. }) else {
    return false
  }
  for o in self.offsets {
    for i, entry in o.sources {
      let source = entry.0
      let output = match o.topology {
        Some(t) => t.roles.get(i).map(r => r.output)
        None => o.outputs.get(i)
      }
      if output is Some(output) &&
        ((source == a && output == b) || (source == b && output == a)) {
        return true
      }
    }
  }
  false
}

///|
/// An arc an offset made round its source's own centre. Its ends are held while the
/// sketch solves, so its own condition, both ends as far from the centre, would only
/// tie that centre (and the source with it) to the held ends. The source's own arc
/// keeps the centre, and the offset is made again from the source after the solve.
fn Sketch::offset_arc_follows_source(self : Sketch, curve : Int32) -> Bool {
  guard !self.offsets.is_empty() &&
    self.curves.get(curve) is Some({ id, kind: Arc(c=centre, ..), .. }) else {
    return false
  }
  fn output(id : String) {
    self.offsets.any(o => o.owns_output(id))
  }

  if !output(id) {
    return false
  }
  for k, other in self.curves {
    if k != curve && other.kind.uses(centre) && !output(other.id) {
      return true
    }
  }
  false
}

///|
/// A circle an offset made. The offset sets its radius from the source's after the
/// solve, so the solve holds it.
fn Sketch::offset_circle_follows_source(self : Sketch, curve : Int32) -> Bool {
  guard !self.offsets.is_empty() &&
    self.curves.get(curve) is Some({ id, kind: Circle(..), .. }) &&
    self.offsets.search_by(o => o.owns_output(id)) is Some(i) else {
    return false
  }
  !self.offset_is_driven(i)
}
