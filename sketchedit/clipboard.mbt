// Copying parts of a sketch into another or the same one, from
// `crates/engine/src/cmd/sketch_clipboard.rs`.

///|
/// What a copy takes along.
pub(all) struct Taken {
  curves : Int32
  /// Points no copied curve has.
  points : Int32
  texts : Int32
  /// Constraints and dimensions.
  constraints : Array[String]
  /// The middle of what is copied, as drawn, and its larger side.
  center : @values.Vec2
  extent : Double
}

///|
/// What came in.
pub(all) struct Pasted {
  curves : Array[String]
  /// Points no pasted curve has.
  points : Array[String]
  /// Each constraint's id where it was copied and here.
  constraints : Array[(String, String)]
}

///|
priv struct Clip {
  curves : Array[Int32]
  lone : Array[Int32]
  texts : Array[String]
  /// Each constraint with its kind there, over the curves and points there.
  constraints : Array[(@sketch.Constraint, @sketch.ConstraintKind)]
  /// The equalities of a copied curve with one left behind.
  outside : Array[(String, String)]
  groups : Array[(@sketch.SketchGroup, Array[String])]
}

///|
/// What copying these curves and points, by id, takes along: guides of splines, whole texts,
/// and the constraints that hold only among them. `whole` is a copy of all of the sketch, which
/// keeps its fixes and what ties it to the origin; its offsets come as the curves they made.
fn clip_of(
  sk : @sketch.Sketch,
  ids : Array[String],
  whole~ : Bool = false,
) -> (Clip, Set[Int32]) raise Refused {
  let (picked, dots) = entities(sk, ids)
  let is_text = (link : String?) => {
    link is Some(id) && sk.link(id) is Some({ kind: Text, .. })
  }
  let cs : Array[Int32] = []
  let texts : Array[String] = []
  let had : Set[Int32] = Set([])
  for c in picked {
    let curve = sk.curves[c]
    if is_text(curve.link) {
      if curve.link is Some(id) && !texts.contains(id) {
        texts.push(id)
      }
    } else if !had.contains(c) {
      had.insert(c)
      cs.push(c)
    }
  }
  let splines : Set[String] = Set([])
  for c in cs {
    if sk.curves[c] is { kind: Spline(..), id, .. } {
      splines.insert(id)
    }
  }
  for i, c in sk.curves {
    if c.spline_guide_owner() is Some(owner) &&
      splines.contains(owner) &&
      !had.contains(i) {
      had.insert(i)
      cs.push(i)
    }
  }
  let points : Set[Int32] = Set([])
  if whole {
    points.insert(0)
  }
  for c in cs {
    for p in sk.curves[c].kind.point_ids() {
      points.insert(p)
    }
  }
  let lone = []
  for p in dots {
    if is_text(sk.points[p].link) {
      if sk.points[p].link is Some(id) && !texts.contains(id) {
        texts.push(id)
      }
    } else if !points.contains(p) {
      points.insert(p)
      lone.push(p)
    }
  }
  let names = Set::from_array(ids_of(sk, cs))
  let offsets = sk.offsets_among(if whole { Set([]) } else { names })
  let groups = sk.groups
    .filter(g => !g.curves.is_empty() && g.curves.all(id => names.contains(id)))
    .map(g => (g, sk.would_hold(g)))
  let constraints = []
  let outside = []
  for c in sk.constraints {
    let stays = match c.kind {
      PatternPoint(..) | PatternRadius(..) | PatternSpacing(..) => true
      Fix(..) => !whole
      OffsetDistance(output~, ..) => !offsets.owns_output(output)
      _ => false
    }
    if stays {
      continue
    }
    // One a group holds comes as it would drive once let go; of a group copied in part, only
    // where it holds.
    let kind = match sk.held_kind_now(c.id) {
      Some(kind) => {
        if !groups.any(g => g.1.contains(c.id)) &&
          sk.kind_residual(kind) > @sketch.CONSISTENT {
          continue
        }
        kind
      }
      None => c.kind
    }
    let among = kind.remap(
      p => if points.contains(p) { Some(p) } else { None },
      k => if had.contains(k) { Some(k) } else { None },
    )
    if among is Some(_) {
      constraints.push((c, kind))
    } else if c.kind is Equal(a~, b~) && had.contains(a) != had.contains(b) {
      outside.push((sk.curves[a].id, sk.curves[b].id))
    }
  }
  ({ curves: cs, lone, texts, constraints, outside, groups, }, points)
}

///|
/// The curves a text made.
fn curves_of_text(sk : @sketch.Sketch, id : String) -> Array[Int32] {
  let out = []
  for i, c in sk.curves {
    if c.link is Some(link) && link == id {
      out.push(i)
    }
  }
  out
}

///|
/// What copying these curves and points, by id, takes along.
pub fn copied(sk : @sketch.Sketch, ids : Array[String]) -> Taken raise Refused {
  let (clip, _) = clip_of(sk, ids)
  let mut low = @values.vec2(@double.infinity, @double.infinity)
  let mut high = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  let add = (q : @values.Vec2) => {
    low = @values.vec2(least(low.x, q.x), least(low.y, q.y))
    high = @values.vec2(most(high.x, q.x), most(high.y, q.y))
  }
  let letters = clip.texts.map(t => curves_of_text(sk, t)).flatten()
  for c in [..clip.curves, ..letters] {
    if sk.curves[c].kind.is_freeform() || sk.curves[c].kind is Conic(..) {
      sk.polyline(c).each(add)
    } else {
      for piece in sk.exact_pieces(c) {
        @profile.Seg2Geom::polyline(piece, 1.0e-3).each(add)
      }
    }
  }
  for p in clip.lone {
    add(sk.points[p].pos)
  }
  if !(low.x <= high.x) {
    raise Refused("nothing to copy")
  }
  {
    curves: clip.curves.length() + letters.length(),
    points: clip.lone.length(),
    texts: clip.texts.length(),
    constraints: clip.constraints.map(c => c.0.id),
    center: (low + high).scale(0.5),
    extent: most(high.x - low.x, high.y - low.y),
  }
}

///|
/// How far a copy lands from its original in the same sketch: a tenth of its size, rounded up
/// to 1, 2 or 5 times a power of ten, and at least 1 mm.
pub fn paste_step(extent : Double) -> Double {
  let want = most(extent * 0.1, 1.0)
  let mut power = 1.0
  while power * 10.0 <= want {
    power *= 10.0
  }
  for k in [1.0, 2.0, 5.0, 10.0] {
    if k * power >= want - 1.0e-9 {
      return k * power
    }
  }
  want
}

///|
/// Where a copy goes, seen from the sketch it was made in.
pub(all) enum Kin {
  /// The same one: equalities with curves left behind hold for the copy too.
  SameSketch
  SameDesign
  /// Texts keep their words and numbers, and forget the parameters that gave them.
  OtherDesign
}

///|
/// Add to `sk` a copy of the curves and points `ids` of the sketch `from`, moved by `by`.
/// Dimensions keep their value; their expressions are the caller's.
pub fn paste(
  sk : @sketch.Sketch,
  from : @sketch.Sketch,
  ids : Array[String],
  by : @values.Vec2,
  kin~ : Kin = SameDesign,
) -> Pasted raise Refused {
  let (clip, _) = clip_of(from, ids)
  add_clip(sk, from, clip, by, kin, whole=false)
}

///|
/// Give `sk` a copy of all that `from` holds instead of what it has. New curves and points get
/// ids the old ones never had.
pub fn replace_contents(
  sk : @sketch.Sketch,
  from : @sketch.Sketch,
  kin~ : Kin = SameDesign,
) -> Pasted raise Refused {
  let ids = [
    ..from.curves.map(c => c.id),
    ..from.points.filter(p => p.id != "origin").map(p => p.id),
  ]
  let clip : Clip = if ids.is_empty() {
    {
      curves: [],
      lone: [],
      texts: [],
      constraints: [],
      outside: [],
      groups: [],
    }
  } else {
    clip_of(from, ids, whole=true).0
  }
  sk.points.retain(p => p.id == "origin")
  sk.curves.clear()
  sk.constraints.clear()
  sk.patterns.clear()
  sk.groups.clear()
  sk.links.clear()
  sk.offsets.clear()
  sk.freeform_offsets.clear()
  sk.freeform_chain_offsets.clear()
  sk.wires.clear()
  sk.wire_constraints.clear()
  sk.equations.clear()
  add_clip(sk, from, clip, @values.vec2(0.0, 0.0), kin, whole=true)
}

///|
fn add_clip(
  sk : @sketch.Sketch,
  from : @sketch.Sketch,
  clip : Clip,
  by : @values.Vec2,
  kin : Kin,
  whole~ : Bool,
) -> Pasted raise Refused {
  let letters = clip.texts.map(t => curves_of_text(from, t))
  let coming = letters.fold(init=clip.curves.length(), (n, l) => n + l.length())
  if sk.curves.length() + coming > @sketch.max_curves() {
    raise Refused(words(TooLarge))
  }
  paste_clip(sk, from, clip, letters, by, kin, whole~) catch {
    e => raise Refused(words(e))
  }
}

///|
fn paste_clip(
  sk : @sketch.Sketch,
  from : @sketch.Sketch,
  clip : Clip,
  letters : Array[Array[Int32]],
  by : @values.Vec2,
  kin : Kin,
  whole~ : Bool,
) -> Pasted raise @sketch.SketchError {
  let points : Map[Int32, Int32] = Map([])
  if whole {
    points[0] = 0
  }
  let curves : Map[Int32, Int32] = Map([])
  let ids : Map[String, String] = Map([])
  let bring = (p : Int32) => {
    if !points.contains(p) {
      let n = sk.add_point(from.points[p].pos + by)
      points[p] = n
      ids[from.points[p].id] = sk.points[n].id
    }
  }
  let put = (c : Int32) => {
    let kind = from.curves[c].kind
    for p in kind.point_ids() {
      bring(p)
    }
    let n = sk.add_curve(kind.map_points(p => points.get(p).unwrap_or(p)))
    curves[c] = n
    ids[from.curves[c].id] = sk.curves[n].id
    sk.curves[n]
  }
  let made = []
  for c in clip.curves {
    let old = from.curves[c]
    let curve = put(c)
    curve.construction = old.construction
    curve.centerline = old.centerline
    curve.reversed = old.reversed
    curve.infinite = old.infinite
    made.push(curve.id)
  }
  // A guide's spline may come after it.
  let owner = (id : String?) => id.bind(id => ids.get(id))
  for c in clip.curves {
    let old = from.curves[c]
    let curve = sk.curves[curves[c]]
    curve.spline_handle_of = owner(old.spline_handle_of)
    curve.spline_control_polygon_of = owner(old.spline_control_polygon_of)
  }
  for p in clip.lone {
    bring(p)
  }
  let lone = clip.lone.map(p => sk.points[points[p]].id)
  // Before the constraints: an offset's dimension is refused without the offset.
  if !whole {
    sk.add_copied_offsets(
      from.offsets_among(
        Set::from_array(clip.curves.map(c => from.curves[c].id)),
      ),
      ids,
    )
  }
  let constraints = []
  let ours : Map[String, String] = Map([])
  for one in clip.constraints {
    let (old, kind) = one
    guard kind.remap(p => points.get(p), c => curves.get(c)) is Some(kind) else {
      continue
    }
    let kind = match kind {
      OffsetDistance(output~, value~, reverse~) =>
        @sketch.ConstraintKind::OffsetDistance(
          output=ids.get(output).unwrap_or(output),
          value~,
          reverse~,
        )
      _ => kind
    }
    let id = sk.add_constraint(kind)
    if sk.constraints.last() is Some(c) && c.id == id {
      c.driven = old.driven
      c.text = old.text
      c.tolerance = old.tolerance
      c.role = old.role
      c.count = old.count
    }
    ours[old.id] = id
    constraints.push((old.id, id))
  }
  if kin is SameSketch {
    for pair in clip.outside {
      let (a, b) = pair
      let here = (id : String) => {
        match ids.get(id) {
          Some(copy) => sk.curve_index(copy)
          None => sk.curve_index(id)
        }
      }
      if here(a) is Some(a) && here(b) is Some(b) {
        sk.add_constraint(Equal(a~, b~)) |> ignore
      }
    }
  }
  for one in clip.groups {
    let (group, held) = one
    let members = group.curves.filter_map(id => ids.get(id))
    let new = match ids.get(group.axis) {
      Some(axis) =>
        sk.make_group_on(members, axis, group.scale, name?=group.name)
      None => sk.make_group(members, group.scale, name?=group.name)
    }
    sk.set_group_held(new.group, held.filter_map(id => ours.get(id)))
    if group.show_held {
      sk.set_group_show_held(new.group, true) |> ignore
    }
  }
  for i, text in clip.texts {
    let link = sk.add_link(text_moved(from, text, by, ids, kin))
    for c in letters[i] {
      let old = from.curves[c]
      let curve = put(c)
      curve.construction = old.construction
      curve.reversed = old.reversed
      curve.link = Some(link)
      for p in curve.kind.point_ids() {
        sk.points[p].link = Some(link)
        sk.points[p].fixed = true
      }
      made.push(curve.id)
    }
  }
  { curves: made, points: lone, constraints, }
}

///|
/// The text `id` of `from` as files have it, moved by `by`. It no longer follows what gave the
/// place of the original.
fn text_moved(
  from : @sketch.Sketch,
  id : String,
  by : @values.Vec2,
  ids : Map[String, String],
  kin : Kin,
) -> Map[String, Json] raise @sketch.SketchError {
  let mut found = None
  if from.to_json() is Object({ "links": Array(links), .. }) {
    for link in links {
      if link is Object({ "id": String(name), .. } as link) && name == id {
        found = Some(link)
      }
    }
  }
  guard found is Some({ "source": Object(source), .. } as link) &&
    source.get("at") is Some(Array([Number(x, ..), Number(y, ..)])) else {
    raise Unknown(id)
  }
  let source = source.copy()
  source["at"] = Json::array([Json::number(x + by.x), Json::number(y + by.y)])
  if source.get("style") is Some(Object({ "path": String(path), .. } as style)) {
    guard ids.get(path) is Some(path) else {
      raise Invalid(
        "This port can't copy a text without the curve it runs along yet",
      )
    }
    let style = style.copy()
    style["path"] = Json::string(path)
    source["style"] = Json::object(style)
  }
  if kin is OtherDesign {
    source.remove("exprs")
  } else if source.get("exprs") is Some(Object(exprs)) {
    let exprs = exprs.copy()
    exprs.remove("x")
    exprs.remove("y")
    if exprs.is_empty() {
      source.remove("exprs")
    } else {
      source["exprs"] = Json::object(exprs)
    }
  }
  let link = link.copy()
  link["source"] = Json::object(source)
  link
}

///|
fn least(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}
