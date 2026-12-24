// Associative offsets keep the ids of the curves they made while their source
// curves move. Ported from `crates/sketch/src/offset.rs`: the record of an offset
// and its upkeep. What a solve reads of one is in `offset_driven.mbt`, and placing
// its curves again in `offset_refresh.mbt`.

///|
/// An offset of a chain of lines and arcs, or of a circle.
#derive(Eq, Debug)
pub(all) struct OffsetChain {
  /// The curves it follows in order, each with whether the chain runs along it
  /// forwards.
  mut sources : Array[(String, Bool)]
  /// The curves it made: one for each source, then the rounds between them.
  mut outputs : Array[String]
  /// To the left of the way the chain runs.
  mut distance : Double
  closed : Bool
  /// The two ends of an open offset may slide along their line or arc.
  free_ends : Bool
  mut topology : OffsetTopology?
}

///|
/// A copy sharing nothing with this record.
pub fn OffsetChain::copy(self : OffsetChain) -> OffsetChain {
  {
    ..self,
    sources: self.sources.copy(),
    outputs: self.outputs.copy(),
    topology: self.topology.map(t => t.copy()),
  }
}

///|
fn OffsetChain::has_free_ends(self : OffsetChain) -> Bool {
  self.free_ends && !self.closed && self.topology is None
}

///|
/// Whether the offset made the curve `output`, or keeps that id for a corner that
/// has gone from the boundary for now.
pub fn OffsetChain::owns_output(self : OffsetChain, output : String) -> Bool {
  self.outputs.contains(output) ||
  (self.topology is Some(t) && t.roles.any(r => r.output == output))
}

///|
/// Every id the offset made or keeps.
fn OffsetChain::owned(self : OffsetChain) -> Array[String] {
  let out = self.outputs.copy()
  if self.topology is Some(t) {
    out.append(t.roles.map(r => r.output))
  }
  out
}

///|
fn OffsetChain::follows(self : OffsetChain, source : String) -> Bool {
  self.sources.any(s => s.0 == source)
}

///|
/// The curve with this id, with its index.
fn Sketch::curve_by_id(self : Sketch, id : String) -> (Int32, Curve)? {
  self.curve_index(id).map(i => (i, self.curves[i]))
}

///|
/// Each curve's first index by id, as `curve_index` finds it.
fn Sketch::curves_by_id(self : Sketch) -> Map[String, Int32] {
  let at = Map([])
  for i, c in self.curves {
    if !at.contains(c.id) {
      at[c.id] = i
    }
  }
  at
}

///|
/// The length of a string in UTF-8.
fn byte_length(s : String) -> Int32 {
  let mut n = 0
  for i in 0..<s.length() {
    let c = s[i].to_int()
    // Half of a surrogate pair stands for half of four bytes.
    n += if c < 0x80 {
      1
    } else if c < 0x800 || (c >= 0xD800 && c < 0xE000) {
      2
    } else {
      3
    }
  }
  n
}

///|
/// The signed distance of the offset that made `output` or keeps its id.
pub fn Sketch::offset_distance(self : Sketch, output : String) -> Double? {
  for o in self.offsets {
    if o.owns_output(output) {
      return Some(o.distance)
    }
  }
  for o in self.freeform_offsets {
    if o.output == output {
      return Some(o.distance)
    }
  }
  for o in self.freeform_chain_offsets {
    if o.outputs.contains(output) {
      return Some(o.distance)
    }
  }
  None
}

///|
/// The ids of the curves free-form offsets made, linked ones first.
fn Sketch::freeform_offset_outputs(self : Sketch) -> Array[String] {
  let out = self.freeform_offsets.map(o => o.output)
  self.freeform_chain_offsets.each(o => out.append(o.outputs))
  out
}

///|
/// The offset output that pins `point` in place, if any (`refresh_offsets` keeps it
/// fixed): a line or arc whose end it is, or that a corner's node is kept for, or a
/// curve of a free-form offset. Not for offsets the solve places, nor for the centres
/// arcs and circles share with their offsets.
pub fn Sketch::offset_pinned_point_curve(
  self : Sketch,
  point : Int32,
) -> String? {
  for index, offset in self.offsets {
    if self.offset_is_solved(index) {
      continue
    }
    for id in offset.outputs {
      guard self.curve_by_id(id) is Some((_, curve)) else { continue }
      let pinned = match curve.kind {
        Line(a~, b~) | Arc(a~, b~, ..) => a == point || b == point
        Circle(..) => false
        other => other.uses(point)
      }
      if pinned {
        return Some(curve.id)
      }
    }
    if offset.topology is Some(topology) && self.points.get(point) is Some(p) {
      for role in topology.roles {
        if role.start == p.id || role.end == p.id {
          return Some(role.output)
        }
      }
    }
  }
  for id in self.freeform_offset_outputs() {
    if self.curve_by_id(id) is Some((_, curve)) && curve.kind.uses(point) {
      return Some(id)
    }
  }
  None
}

///|
/// Mark in `out` every point whose `fixed` flag an offset keeps rather than a user's
/// constraint.
pub fn Sketch::mark_offset_pinned_points(
  self : Sketch,
  out : Array[Bool],
) -> Unit {
  if self.offsets.is_empty() && !self.has_freeform_offsets() {
    return
  }
  let curves = self.curves_by_id()
  let points : Map[String, Int32] = Map([])
  if self.offsets.any(o => o.topology is Some(_)) {
    for i, p in self.points {
      points[p.id] = i
    }
  }
  fn mark(p : Int32) {
    if p >= 0 && p < out.length() {
      out[p] = true
    }
  }

  for index, offset in self.offsets {
    if self.offset_is_solved(index) {
      continue
    }
    for id in offset.outputs {
      guard curves.get(id) is Some(ci) else { continue }
      match self.curves[ci].kind {
        Line(a~, b~) | Arc(a~, b~, ..) => {
          mark(a)
          mark(b)
        }
        Circle(..) => ()
        other => other.point_ids().each(mark)
      }
    }
    if offset.topology is Some(topology) {
      for role in topology.roles {
        for id in [role.start, role.end] {
          if points.get(id) is Some(p) {
            mark(p)
          }
        }
      }
    }
  }
  for id in self.freeform_offset_outputs() {
    if curves.get(id) is Some(ci) {
      self.curves[ci].kind.point_ids().each(mark)
    }
  }
}

///|
/// The ends of an annotation of the distance of the offset that made `output`: from
/// the middle of its first source straight across.
pub fn Sketch::offset_dimension_points(
  self : Sketch,
  output : String,
) -> (@values.Vec2, @values.Vec2)? {
  guard self.offset_source(output) is Some((source, forward, distance)) &&
    self.curve_by_id(source) is Some((index, curve)) else {
    return None
  }
  let segment : @values.Seg2 = match curve.kind {
    // A circle is measured on its upper half.
    Circle(c~, r~) => {
      guard self.point(c) is Some(center) else { return None }
      Arc(center~, radius=r, start=0.0, sweep=PI)
    }
    _ => {
      guard self.exact_pieces(index) is [first, ..] else { return None }
      first
    }
  }
  let p = segment.point_at(0.5)
  guard (segment.point_at(0.5001) - segment.point_at(0.4999)).normalized()
    is Some(tangent) else {
    return None
  }
  let across = tangent.perp().scale(if forward { distance } else { -distance })
  Some((p, p + across))
}

///|
/// The first source of the offset that made `output`, whether it runs forwards, and
/// the distance.
fn Sketch::offset_source(
  self : Sketch,
  output : String,
) -> (String, Bool, Double)? {
  for o in self.offsets {
    if o.owns_output(output) && o.sources is [(id, forward), ..] {
      return Some((id, forward, o.distance))
    }
  }
  for o in self.freeform_offsets {
    if o.output == output {
      return Some((o.source, o.forward, o.distance))
    }
  }
  for o in self.freeform_chain_offsets {
    if o.outputs.contains(output) && o.sources is [(id, forward), ..] {
      return Some((id, forward, o.distance))
    }
  }
  None
}

///|
/// The curves `which` are about to go: an offset that loses a curve it made is
/// over, and its other curves are free. One that loses a source stays, so that the
/// next refresh refuses the broken source; only a trimmed chain offset is over then too,
/// and its curves stay as plain geometry.
fn Sketch::prune_offsets_for_removed_curves(
  self : Sketch,
  which : Array[Int32],
) -> Unit {
  let removed : Map[String, Unit] = Map([])
  for i in which {
    if self.curves.get(i) is Some(c) {
      removed[c.id] = ()
    }
  }
  if removed.is_empty() {
    return
  }
  let released : Map[String, Unit] = Map([])
  self.offsets.retain(offset => {
    if offset.outputs.any(id => removed.contains(id)) {
      offset.owned().each(id => released[id] = ())
      false
    } else {
      true
    }
  })
  self.freeform_offsets.retain(offset => {
    if removed.contains(offset.output) {
      released[offset.output] = ()
      false
    } else {
      true
    }
  })
  self.freeform_chain_offsets.retain(offset => {
    if offset.outputs.any(id => removed.contains(id)) ||
      offset.sources.any(s => removed.contains(s.0)) {
      offset.outputs.each(id => released[id] = ())
      false
    } else {
      true
    }
  })
  self.release_offset_outputs(released)
}

///|
/// A user deletes curves (by id) that offsets follow: each such offset is over and
/// its curves stay as plain geometry. Call it before the curves go.
pub fn Sketch::release_offsets_following(
  self : Sketch,
  removed : Array[String],
) -> Unit {
  let released : Map[String, Unit] = Map([])
  self.offsets.retain(offset => {
    if removed.any(id => offset.follows(id)) {
      offset.owned().each(id => released[id] = ())
      false
    } else {
      true
    }
  })
  self.release_offset_outputs(released)
}

///|
/// Curves no offset drives any more: their distance dimension goes, and the points
/// only they use are free to move.
fn Sketch::release_offset_outputs(
  self : Sketch,
  released : Map[String, Unit],
) -> Unit {
  self.constraints.retain(c => {
    !(c.kind is OffsetDistance(output~, ..) && released.contains(output))
  })
  self.free_points_of(released)
}

///|
/// Let go of the points that only the curves `released` use.
fn Sketch::free_points_of(self : Sketch, released : Map[String, Unit]) -> Unit {
  let held = Array::make(self.points.length(), false)
  let mine = []
  for curve in self.curves {
    let points = curve.kind.point_ids()
    if released.contains(curve.id) {
      mine.append(points)
    } else {
      for p in points {
        if p >= 0 && p < held.length() {
          held[p] = true
        }
      }
    }
  }
  for p in mine {
    if p > 0 && p < held.length() && !held[p] {
      self.points[p].fixed = false
    }
  }
}
