// Which curves the commands take: `curve_by_id`, `refuse_unlive`, `detach_linked`,
// `refuse_offset_ends` of `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// Is it the hidden source of pieces already cut from it.
fn is_cut_source(sk : @sketch.Sketch, ci : Int32) -> Bool {
  sk.cut_sources().get(ci).unwrap_or(false)
}

///|
/// Why a linked curve cannot be cut live: it is text or a free-form curve, or it is the
/// hidden source of pieces already cut from it. (A lost link shows only when the model is
/// built, which the caller sees to.)
fn refuse_unlive(sk : @sketch.Sketch, ci : Int32) -> Unit raise Refused {
  guard sk.curves.get(ci) is Some(curve) else { return }
  let id = curve.id
  if sk.is_text_curve(ci) {
    raise Refused("`\{id}` is text from a link: use Break Link on it first")
  }
  if curve.kind.is_freeform() || curve.kind is Conic(..) {
    raise Refused(
      "`\{id}` is a projected spline, ellipse or conic, which cannot be cut live yet: use Break Link on it first",
    )
  }
  if is_cut_source(sk, ci) {
    let pieces = sk.curves
      .filter(c => c.cut_from is Some(from) && from == id)
      .map(c => c.id)
    raise Refused(
      "`\{id}` is projected from the model and already cut into \{pieces.join(", ")}: edit those pieces",
    )
  }
}

///|
/// Curve `ci` as a command that changes its ends takes it. With `live` a projected
/// (linked) curve will do, since a copy of it is cut; else `action` names the command.
fn editable(
  sk : @sketch.Sketch,
  ci : Int32,
  action : String,
  live~ : Bool = false,
) -> Unit raise Refused {
  guard sk.curves.get(ci) is Some(curve) else {
    raise Refused("unknown curve `\{ci}`")
  }
  let id = curve.id
  if sk.is_control_polygon_segment(ci) {
    raise Refused("control polygon sides cannot be trimmed, split, or extended")
  }
  if curve.spline_handle_of is Some(_) {
    raise Refused(
      "spline tangent construction lines cannot be trimmed, split, or extended",
    )
  }
  if sk.is_linked_curve(ci) {
    if live {
      refuse_unlive(sk, ci)
    } else {
      raise Refused(
        "`\{id}` is projected from the model — use Break Link on it, then \{action} again",
      )
    }
  }
  if sk.is_freeform_offset_output(id) ||
    sk.offsets.any(offset => {
      offset.topology is Some(topology) &&
      topology.roles.any(role => role.output == id)
    }) {
    raise Refused("break the offset association before editing its output")
  }
  if sk.group_refusal(id) is Some(why) {
    raise Refused(why)
  }
}

///|
/// Trim and extend refuse an offset's output: its ends are recomputed from its source
/// curves on every solve, so a new end there would be pulled straight back.
fn refuse_offset_ends(
  sk : @sketch.Sketch,
  ci : Int32,
  what : String,
) -> Unit raise Refused {
  let id = curve_id(sk, ci)
  if sk.offset_distance(id) is Some(_) {
    raise Refused(
      "`\{id}` is an offset, and its ends follow its source curves: \{what} the source curves instead, or break the offset association first",
    )
  }
}

///|
/// Make a projected (linked) curve live-cuttable: it stays whole in its link, as hidden
/// construction, and a sketch-owned copy of it takes its place, tied to it by ordinary
/// constraints, so the commands run on the copy as on any curve and the pieces follow the
/// link when it rebuilds. The copy's index, or `ci` itself for a curve that is not linked.
fn detach_linked(sk : @sketch.Sketch, ci : Int32) -> Int32 raise Refused {
  if !sk.is_linked_curve(ci) {
    return ci
  }
  refuse_unlive(sk, ci)
  guard sk.curves.get(ci) is Some(src) else { raise Refused("curve") }
  let joins = []
  fn copied(p : Int32) -> Int32 raise Refused {
    guard sk.point(p) is Some(at) else {
      raise Refused("the projected curve's point is missing")
    }
    let n = new_point(sk, at)
    joins.push((n, p))
    n
  }

  let (kind, prefix, line) = match src.kind {
    Line(a~, b~) => {
      let a = copied(a)
      let b = copied(b)
      (@sketch.CurveKind::Line(a~, b~), "l", true)
    }
    Arc(c~, a~, b~) => {
      let c = copied(c)
      let a = copied(a)
      let b = copied(b)
      (Arc(c~, a~, b~), "a", false)
    }
    Circle(c~, r~) => (Circle(c=copied(c), r~), "c", false)
    _ => raise Refused("not supported yet for ellipses, splines and conics")
  }
  let id = asked(() => sk.fresh(prefix))
  let copy = {
    ..@sketch.Curve::of(id, kind),
    construction: src.construction,
    reversed: src.reversed,
    centerline: src.centerline,
    cut_from: Some(src.id),
  }
  sk.curves.push(copy)
  let at = sk.curves.length() - 1
  for pair in joins {
    put_c(sk, Coincident(p=pair.0, q=pair.1))
  }
  // A line stays on the source's line and an arc or circle on its circle, whatever later
  // cuts take away of the ends tied above.
  put_c(sk, if line { Collinear(a=at, b=ci) } else { Equal(a=at, b=ci) })
  // The source no longer joins profiles or shows: its pieces stand for it.
  src.construction = true
  at
}
