// Trim: `remove_piece`, `release_trim_offsets` and `release_offsets` of
// `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// What a trim did.
#derive(Eq, Debug)
pub(all) struct Trimmed {
  /// The curve trimmed; its id stays with what is left of it.
  curve : String
  /// Nothing crossed it: the whole curve went.
  deleted : Bool
  /// The offset copies that became ordinary curves.
  released : Array[String]
}

///|
/// Trim curve `ci`: take away the piece around `at`, between the nearest crossings on either
/// side, points held on the curve counting too, or the whole curve without any.
pub fn trim(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Trimmed raise Refused {
  editable(sk, ci, "Trim", live=true)
  refuse_freeform(sk, ci, "trimmed")
  if sk.is_linked_curve(ci) &&
    @sketch.shape_of(sk, ci) is Some(sh) &&
    cuts_around(trim_cuts(sk, ci, sh), sh.param(sh.project(at)), sh.is_full()).is_empty() {
    // The original takes such an edge out of its link, which stays for its other edges.
    raise Refused(
      "nothing crosses `\{curve_id(sk, ci)}`, which is projected from the model: delete it instead",
    )
  }
  let ci = detach_linked(sk, ci)
  let released = release_trim_offsets(sk, ci, at)
  let curve = curve_id(sk, ci)
  let deleted = remove_piece(sk, ci, at)
  { curve, deleted, released, }
}

///|
/// The free-form curves the original cuts with its kernel's crossings, which are not ported.
fn refuse_freeform(
  sk : @sketch.Sketch,
  ci : Int32,
  what : String,
) -> Unit raise Refused {
  if sk.curves.get(ci) is Some(c) && c.kind.is_freeform() {
    raise Refused("splines, ellipses and conics cannot be \{what} here yet")
  }
}

///|
/// Remove the piece of curve `ci` around `at`. True when the whole curve went.
fn remove_piece(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Bool raise Refused {
  loosen_along(sk, ci)
  guard sk.curves.get(ci) is Some(cu) else { raise Refused("curve") }
  if cu.infinite {
    raise Refused(
      "an infinite line has no ends to trim back to: make it a normal line first",
    )
  }
  guard @sketch.shape_of(sk, ci) is Some(sh) else { raise Refused("curve") }
  let tq = sh.param(sh.project(at))
  let full = sh.is_full()
  let cuts = cuts_around(trim_cuts(sk, ci, sh), tq, full)
  if cuts.is_empty() {
    // Nothing crosses it: the whole curve goes.
    sk.remove_curves([ci])
    return true
  }
  refuse_offset_ends(sk, ci, "trim")
  // For parallel lines, any point on the output measures the same normal distance. Move an
  // endpoint witness to the surviving piece before removing its old endpoint.
  let witnesses = []
  if cu.kind is Line(a=start, b=end) {
    for dimension in sk.constraints {
      if dimension.kind is PointLineDistance(p~, l~, ..) &&
        (p == start || p == end) &&
        sk.constraints.any(c => {
          c.kind is Parallel(a~, b~) &&
          ((a == ci && b == l) || (a == l && b == ci))
        }) {
        witnesses.push(dimension.id)
      }
    }
  }
  // Points held at the middle of the trimmed line: `release_extent` drops that hold.
  let midpoints = held_midpoints(sk, ci)
  let before = if midpoints.is_empty() { None } else { Some(sk.copy()) }
  release_extent(sk, ci)
  let tangencies = endpoint_tangencies(sk, ci)
  let ts = cuts.map(c => c.parameter)
  let (pieces, pts) = split_at(sk, ci, ts)
  // The piece containing `tq`.
  let k = if full {
    if ts.length() == 2 && tq >= ts[0] && tq < ts[1] {
      0
    } else {
      1
    }
  } else {
    ts.filter(t => t <= tq).length()
  }
  // A cut on a point already held there ends the piece on that point: no second point.
  let welds = []
  for i, pi in pts {
    if hold_cut(sk, before, midpoints, pi, cuts[i]) is Some(m) {
      welds.push((pi, m))
    }
  }
  guard pieces.get(k) is Some(gone) else { raise Refused("piece") }
  // The original curve keeps its id (and constraints): swap geometry into it if needed.
  let other = pieces.filter(x => x != gone).get(0)
  let gone = if other is Some(other) && gone == ci {
    let (ka, kb) = (sk.curves[ci].kind, sk.curves[other].kind)
    sk.curves[ci].kind = kb
    sk.curves[other].kind = ka
    other
  } else {
    gone
  }
  rebind_endpoint_tangencies(sk, ci, pieces, tangencies)
  let keep = pieces.filter(x => x != gone)
  for weld in welds {
    for piece in keep {
      swap_point(sk, piece, weld.0, weld.1)
    }
  }
  rebind_attached_points(sk, ci, keep)
  tie(sk, keep)
  if ends_of(sk, ci) is Some((a, _)) {
    for dimension in sk.constraints {
      if witnesses.contains(dimension.id) &&
        dimension.kind is PointLineDistance(l~, value~, ..) {
        dimension.kind = PointLineDistance(p=a, l~, value~)
      }
    }
  }
  sk.remove_curves([gone])
  false
}

///|
/// Which family of curve an offset Trim can release: lines, or circles and arcs.
#derive(Eq)
priv enum Family {
  Straight
  Curved
}

///|
fn family(sk : @sketch.Sketch, id : String) -> Family? {
  guard sk.curve_index(id) is Some(ci) else { return None }
  match kind_of(sk, ci) {
    Some(Line(..)) => Some(Straight)
    Some(Circle(..) | Arc(..)) => Some(Curved)
    _ => None
  }
}

///|
/// Solve the sketch as it is before an offset of it is released.
fn settle(sk : @sketch.Sketch) -> Unit raise Refused {
  let report = sk.solve_with(analysis=Freedom)
  if !report.keeps_orientation() {
    raise Refused(
      report.failure(_ => "cannot release an offset with conflicting dimensions"),
    )
  }
}

///|
/// Let go of the points of released copies that no curve outside them, and no other offset,
/// pins.
fn unfix_copies(
  sk : @sketch.Sketch,
  outputs : Array[String],
  free : (Int32) -> Bool,
) -> Unit {
  for id in outputs {
    if sk.curve_index(id) is Some(ci) && sk.curves.get(ci) is Some(c) {
      for i in c.kind.point_ids() {
        if i != 0 && free(i) && sk.points.get(i) is Some(p) {
          p.fixed = false
        }
      }
    }
  }
}

///|
/// Is point `i` used by the curves `outputs` alone.
fn only_of(sk : @sketch.Sketch, outputs : Array[String], i : Int32) -> Bool {
  sk.curves.all(c => !c.kind.uses(i) || outputs.contains(c.id))
}

///|
/// Drop the distance dimensions of released free-form offset outputs and unfix points no
/// remaining offset pins.
fn release_free_offset_outputs(
  sk : @sketch.Sketch,
  outputs : Array[String],
) -> Unit {
  keep_constraints(sk, c => {
    !(c.kind is OffsetDistance(output~, ..) && outputs.contains(output))
  })
  unfix_copies(sk, outputs, i => {
    sk.points[i].link is None && sk.offset_pinned_point_curve(i) is None
  })
}

///|
/// Release an ordinary offset association at `index`, detaching any arc or circle centres it
/// shares with curves outside its outputs and unfixing its own points.
fn break_ordinary_offset(
  sk : @sketch.Sketch,
  index : Int32,
) -> Array[String] raise Refused {
  guard sk.offsets.get(index) is Some(record) else {
    raise Refused("missing offset association")
  }
  sk.offsets.remove(index) |> ignore
  let outputs = record.outputs
  let centres = []
  for id in outputs {
    if sk.curve_index(id) is Some(ci) &&
      kind_of(sk, ci) is Some(Circle(c~, ..) | Arc(c~, ..)) &&
      !centres.contains(c) {
      centres.push(c)
    }
  }
  centres.sort()
  for centre in centres {
    if centre != 0 && only_of(sk, outputs, centre) {
      continue
    }
    guard sk.point(centre) is Some(position) else {
      raise Refused("missing offset centre")
    }
    let detached = new_point(sk, position)
    for curve in sk.curves {
      if outputs.contains(curve.id) {
        match curve.kind {
          Circle(c~, r~) if c == centre => curve.kind = Circle(c=detached, r~)
          Arc(c~, a~, b~) if c == centre => curve.kind = Arc(c=detached, a~, b~)
          _ => ()
        }
      }
    }
  }
  keep_constraints(sk, c => {
    !(c.kind is OffsetDistance(output~, ..) && outputs.contains(output))
  })
  unfix_copies(sk, outputs, i => only_of(sk, outputs, i))
  outputs
}

///|
fn forget_offsets(sk : @sketch.Sketch) -> Unit {
  sk.offsets.clear()
  sk.freeform_offsets.clear()
  sk.freeform_chain_offsets.clear()
}

///|
/// Whether an offset with corner rounds still refreshes after a trial trim on `trial`.
fn round_offset_survives(
  trial : @sketch.Sketch,
  offset : @sketch.OffsetChain,
) -> Bool {
  let single = trial.copy()
  forget_offsets(single)
  single.offsets.push(offset.copy())
  keep_constraints(single, c => {
    !(c.kind is OffsetDistance(output~, ..) && !offset.owns_output(output))
  })
  single.refresh_offsets() catch {
    _ => return false
  }
  true
}

///|
fn is_line_or_arc(sk : @sketch.Sketch, id : String) -> Bool {
  sk.curve_index(id) is Some(ci) && kind_of(sk, ci) is Some(Line(..) | Arc(..))
}

///|
/// Source lines, circles and arcs and their offsets can have independent ends. The affected
/// offsets become ordinary curves before Trim, keeping their driving distance parameters as
/// point-line dimensions (lines) or nested circle-circle gaps (circles and arcs). Trimming a
/// piece of an offset's copy releases the whole copy. Trimming a source releases its offsets
/// when they are all lines or all round; a source in a chain mixing lines with arcs keeps its
/// offset, unless the trim removes the whole curve or breaks a corner round. The released
/// curves.
fn release_trim_offsets(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Array[String] raise Refused {
  guard sk.curves.get(ci) is Some(curve) else { return [] }
  if curve.infinite || sk.is_linked_curve(ci) {
    return []
  }
  let id = curve.id
  let released = []
  let mut settled = false
  fn settle_once() raise Refused {
    if !settled {
      settle(sk)
      settled = true
    }
  }

  let from_it = (sources : Array[(String, Bool)]) => sources.any(s => s.0 == id)
  if sk.freeform_chain_offsets.any(record => from_it(record.sources)) {
    settle_once()
    let gone = []
    sk.freeform_chain_offsets.retain(record => {
      if from_it(record.sources) {
        gone.append(record.outputs)
        false
      } else {
        true
      }
    })
    release_free_offset_outputs(sk, gone)
    released.append(gone)
  }
  if sk.freeform_offsets.any(record => record.source == id) {
    settle_once()
    let gone = []
    sk.freeform_offsets.retain(record => {
      if record.source == id {
        gone.push(record.output)
        false
      } else {
        true
      }
    })
    release_free_offset_outputs(sk, gone)
    released.append(gone)
  }
  // Release every convex offset with a topology that has this curve in it.
  let has_topology = () => {
    sk.offsets.any(r => {
      r.topology is Some(t) &&
      (
        t.id == id ||
        t.roles.any(role => role.output == id) ||
        from_it(r.sources) ||
        r.outputs.contains(id)
      )
    })
  }
  for _ in 0..<sk.offsets.length() {
    if !has_topology() {
      break
    }
    settle_once()
    guard asked(() => sk.break_offset_topology(id)) is Some(curves) else {
      break
    }
    released.append(curves)
  }
  // Nothing crosses the picked curve: the trim takes all of it. Clear offsets on the trial
  // copy so nested outputs can simulate their cut without `refuse_offset_ends`.
  let mut deletes = false
  let mut trial_after = None
  if sk.offsets.any(o => o.topology is None && from_it(o.sources)) {
    let trial = sk.copy()
    forget_offsets(trial)
    try {
      if remove_piece(trial, ci, at) {
        deletes = true
      } else {
        trial_after = Some(trial)
      }
    } catch {
      _ => ()
    }
  }
  // An offset with corner rounds has more outputs than sources, so it cannot become
  // one-to-one relations. It is released into free geometry when the trim removes its source
  // or detaches a corner where a round sits.
  for i = sk.offsets.length() - 1; i >= 0; i = i - 1 {
    let offset = sk.offsets[i]
    let broken = deletes ||
      (trial_after is Some(trial) && !round_offset_survives(trial, offset))
    if offset.topology is None &&
      offset.outputs.length() > offset.sources.length() &&
      from_it(offset.sources) &&
      broken {
      settle_once()
      released.append(break_ordinary_offset(sk, i))
    }
  }
  let affected = []
  for i, offset in sk.offsets {
    if offset.topology is Some(_) ||
      offset.sources.length() != offset.outputs.length() {
      continue
    }
    let one_family = offset.sources.get(0) is Some((first, _)) &&
      family(sk, first) is Some(kind) &&
      offset.sources.all(s => family(sk, s.0) == Some(kind)) &&
      offset.outputs.all(o => family(sk, o) == Some(kind))
    let of_source = from_it(offset.sources)
    let of_copy = offset.outputs.contains(id)
    let lines_and_arcs = offset.outputs.all(o => is_line_or_arc(sk, o)) &&
      offset.sources.all(s => is_line_or_arc(sk, s.0))
    if (one_family && (of_source || (of_copy && offset.sources.length() == 1))) ||
      ((of_copy || (of_source && deletes)) && lines_and_arcs) {
      affected.push(i)
    }
  }
  released.append(release_offsets(sk, affected))
  released.sort()
  released.dedup()
  released
}

///|
/// Release the offset associations at `affected` into ordinary curves that still follow
/// their sources: each line stays parallel to its source at the offset's distance, as a
/// point-line dimension, and each arc keeps its source's centre with the gap between their
/// radii dimensioned. The dimensions keep the offset's driving parameter; without one, the
/// stored distance stays a fixed distance. A corner round an inset has used up (a retired
/// role) leaves the two lines on either side meeting at a sharp corner, whose two points are
/// held together.
fn release_offsets(
  sk : @sketch.Sketch,
  affected : Array[Int32],
) -> Array[String] raise Refused {
  let affected = affected.copy()
  affected.sort()
  affected.dedup()
  if affected.is_empty() {
    return []
  }
  settle(sk)
  let released = []
  for at = affected.length() - 1; at >= 0; at = at - 1 {
    let record = sk.offsets[affected[at]]
    sk.offsets.remove(affected[at]) |> ignore
    let is_its = (c : @sketch.Constraint) => {
      c.kind is OffsetDistance(output~, ..) && record.owns_output(output)
    }
    let dimension = sk.constraints.filter(is_its).get(0)
    let value = match dimension {
      Some({ kind: OffsetDistance(value~, ..), .. }) => value.abs()
      _ => record.distance.abs()
    }
    let kept_param = match dimension {
      Some(c) if c.kind.value() is Some(v) && !(v >= 0.0) => None
      Some(c) => c.param
      None => None
    }
    keep_constraints(sk, c => !is_its(c))
    for output in record.outputs {
      if sk.curve_index(output) is None {
        raise Refused("missing offset line")
      }
    }
    unfix_copies(sk, record.outputs, i => only_of(sk, record.outputs, i))
    let pairs = []
    match record.topology {
      Some(topology) =>
        for i, role in topology.roles {
          if role.retired {
            if sk.point_index(role.start) is Some(p) &&
              sk.point_index(role.end) is Some(q) &&
              p != q {
              put_c(sk, Coincident(p~, q~))
            }
          } else if record.sources.get(i) is Some((source, _)) {
            pairs.push((source, role.output))
          }
        }
      None =>
        for i, output in record.outputs {
          if record.sources.get(i) is Some((source, _)) {
            pairs.push((source, output))
          }
        }
    }
    for i, pair in pairs {
      guard sk.curve_index(pair.0) is Some(source) else {
        raise Refused("missing offset source")
      }
      guard sk.curve_index(pair.1) is Some(target) else {
        raise Refused("missing offset line")
      }
      let kind : @sketch.ConstraintKind = match kind_of(sk, target) {
        Some(Arc(..) | Circle(..)) =>
          CircleCircleDistance(
            a=source,
            b=target,
            value~,
            circles=Nested,
            axis=Aligned,
          )
        Some(Line(a=p, ..)) => {
          let there = sk.constraints.any(c => {
            c.kind is Parallel(a~, b~) &&
            ((a == source && b == target) || (a == target && b == source))
          })
          if !there {
            put_c(sk, Parallel(a=source, b=target))
          }
          PointLineDistance(p~, l=source, value~)
        }
        _ =>
          raise Refused("only offset lines, circles and arcs can be released")
      }
      let id = asked(() => sk.add_constraint(kind, param?=kept_param))
      if dimension is Some(dimension) {
        for k, c in sk.constraints {
          if c.id == id {
            sk.constraints[k] = {
              ..dimension,
              id: if i == 0 {
                dimension.id
              } else {
                id
              },
              param: kept_param,
              kind,
            }
            break
          }
        }
      }
    }
    released.append(record.outputs)
  }
  released.sort()
  released
}
