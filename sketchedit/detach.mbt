///|
/// Take the end `p` of curve `c` off the others it is shared with or tied to, as
/// `sketch.detach_point` of `crates/engine/src/cmd/sketch.rs` does without an offset: the
/// curve gets a point of its own there. The point it ends at now.
pub fn detach_point(
  sk : @sketch.Sketch,
  c : Int32,
  p : Int32,
) -> Int32 raise Refused {
  let curve = sk.curves[c]
  guard curve.kind.uses(p) else {
    raise Refused("That curve has no end at this point.")
  }
  if sk.is_linked_curve(c) {
    raise Refused("Break the link of this curve first.")
  }
  if sk.group_refusal(curve.id) is Some(why) {
    raise Refused(why)
  }
  if sk.offsets.any(o => o.outputs.contains(curve.id)) ||
    sk.is_freeform_offset_output(curve.id) {
    raise Refused(
      "This curve is part of an offset: delete the offset's size first.",
    )
  }
  let point = sk.points[p]
  let shared = sk.curves.iter().filter(c => c.kind.uses(p)).count()
  let kept = p == 0 ||
    point.fixed ||
    point.link is Some(_) ||
    point.exprs is Some(_)
  if shared > 1 || kept {
    if sk.constraints.any(k => {
        k.kind is Symmetric(p=a, q=b, ..) && (a == p || b == p)
      }) {
      raise Refused("This port can't take a mirrored corner apart yet.")
    }
    let own = asked(() => sk.add_point(point.pos))
    curve.kind = curve.kind.map_points(q => if q == p { own } else { q })
    return own
  }
  let tied = (k : @sketch.Constraint) => {
    k.kind is Coincident(p=a, q=b) && (a == p || b == p)
  }
  if !sk.constraints.any(tied) {
    raise Refused("Nothing else is joined to that point.")
  }
  sk.constraints.retain(k => !tied(k))
  p
}
