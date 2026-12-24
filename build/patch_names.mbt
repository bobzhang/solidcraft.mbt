// The edges of older patches of 3D sketch loops, by their present numbers. Ported from
// `crates/doc/src/format/v99/patch-3d-loop-arc-names.rs`: up to 0.69.0 a patch had an edge for
// each sample of an arc, and later features saved the edges they were picked on by their numbers
// among those. The original rewrites the design when it is opened; here each feature is rewritten
// as it is come to, from the same bodies. Names kept outside the timeline are left alone.

///|
/// The farthest an old edge's ends lie from the edge that replaced it (mm).
const RENAME_REACH : Double = 1.0e-5

///|
/// Edges within 2 degrees run on into each other.
const CURVE_CHAIN : Double = 0.03490658503988659

///|
/// An edge number in a saved name: `F2:face:0~57`, whole or inside the name of the face that
/// feature `maker` made on that edge. It starts at `at`.
priv struct Numbered {
  maker : UInt64?
  number : String
  at : Int32
}

///|
/// What an edge of the sampled sheet is on the exact one: its number, empty when it is the only
/// edge, and whether its tangent chain takes more now than it did.
priv struct Renumbered {
  number : String
  runs_on : Bool
}

///|
/// An exact sheet a patch makes, by the middles of its edges, and what the sampled one's edges
/// are on it.
priv struct OldSheet {
  middles : Array[@values.Vec3]
  now : Map[String, Renumbered]
}

///|
/// Which of a patch's sheets a feature was given, as they were made: among the bodies it names,
/// and among all.
priv struct Given {
  sheets : Array[(Bool, Bool)]
  /// It names a sheet of the patch that was changed since.
  changed : Bool
}

///|
/// A patch of 3D loops that older versions sampled.
priv struct OldPatch {
  id : UInt64
  component : UInt64
  sheets : Array[OldSheet]
  given : Map[UInt64, Given]
}

///|
/// The numbered edges of a patch in `s`, `stem` being `F2:face:0~`. An edge shared with another
/// face is numbered among those alone, and is none of them.
fn numbered(s : String, stem : String) -> Array[Numbered] {
  let out = []
  let mut from = 0
  while s[from:].find(stem) is Some(found) {
    let start = from + found
    let at = start + stem.length()
    let mut end = at
    while s.get(end) is Some(c) && c >= '0' && c <= '9' {
      end += 1
    }
    from = at
    if end == at {
      continue
    }
    let number = s[at:end].to_owned()
    let before = s[:start]
    let after = s[end:]
    if before.is_empty() && after.is_empty() {
      out.push({ maker: None, number, at, })
    } else if after.has_prefix(")") &&
      before.strip_suffix("(") is Some(role) &&
      role.rev_split_once(":") is Some((head, _)) &&
      last_word(head) is [.. "F", .. id] &&
      all_digits(id) {
      let maker = @string.parse_uint64(id) catch { _ => continue }
      out.push({ maker: Some(maker), number, at, })
    }
  }
  out
}

///|
/// What follows the last character of `s` that is no letter or digit.
fn last_word(s : StringView) -> StringView {
  let mut from = s.length()
  while from > 0 &&
        s.get(from - 1) is Some(c) &&
        (
          (c >= '0' && c <= '9') ||
          (c >= 'a' && c <= 'z') ||
          (c >= 'A' && c <= 'Z')
        ) {
    from -= 1
  }
  s[from:]
}

///|
/// `json` with every text that can name an edge or a face as `f` has it. A vertex's number reads
/// the same and counts corners, so names kept as vertices are left alone.
fn with_texts(json : Json, f : (String) -> String) -> Json {
  match json {
    String(s) => Json::string(f(s))
    Array(items) => Json::array(items.map(item => with_texts(item, f)))
    Object(fields) => {
      let out = Map([])
      for k, value in fields {
        out[k] = if k.contains("vert") { value } else { with_texts(value, f) }
      }
      Json::object(out)
    }
    json => json
  }
}

///|
/// Whether `name`, holding the edge number `n` of patch `F<id>`, runs along the sheet's outline:
/// the edge itself, the side a feature raised on it, or that side's edge with the sheet or its
/// offset.
fn along_outline(name : String, n : Numbered, id : UInt64) -> Bool {
  let sheet = "F\{id}:face:0"
  match name.split_once("|") {
    None => true
    Some((a, b)) => {
      let other = if n.at < a.length() { b } else { a }
      other.to_owned() == sheet || other.has_suffix("(\{sheet})")
    }
  }
}

///|
/// The unit way out of an edge at one of its ends.
fn leaving(edge : @brep.Edge, vertex : Int32) -> @values.Vec3? {
  let (t0, t1) = edge.interval
  let (at, near) = if edge.vertices.0 == vertex {
    (t0, t0 + (t1 - t0) * 1.0e-6)
  } else {
    (t1, t1 - (t1 - t0) * 1.0e-6)
  }
  let d = curve_point(edge, near) - curve_point(edge, at)
  let l = d.len()
  if l > 0.0 {
    Some(d.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// The edges at `vertex` that continue `edge` smoothly there.
fn continuing(brep : @brep.Brep, edge : Int32, vertex : Int32) -> Array[Int32] {
  guard brep.edges.get(edge) is Some(e) && leaving(e, vertex) is Some(a) else {
    return []
  }
  let out = []
  for i, f in brep.edges {
    if i != edge &&
      f.vertices.0 != f.vertices.1 &&
      (f.vertices.0 == vertex || f.vertices.1 == vertex) &&
      leaving(f, vertex) is Some(b) &&
      @det.atan2(a.cross(b).len(), -a.dot(b)) < CURVE_CHAIN {
      out.push(i)
    }
  }
  out
}

///|
/// The edge and all that continue it, end to end, until they branch (`curve_chain`).
fn curve_chain(brep : @brep.Brep, edge : Int32) -> Array[Int32] {
  let out = [edge]
  let mut next = 0
  while out.get(next) is Some(e) {
    next += 1
    guard brep.edges.get(e) is Some(rec) && rec.vertices.0 != rec.vertices.1 else {
      continue
    }
    for v in [rec.vertices.0, rec.vertices.1] {
      if continuing(brep, e, v) is [one] && !out.contains(one) {
        out.push(one)
      }
    }
  }
  out
}

///|
/// The edges a blend of `edge` runs on to (`blend_chain`), `None` where that isn't plain: at a
/// vertex of three edges, two of them in line on a face of both, the third keeps the other two
/// faces smooth, so the corner stays open and to the same side.
fn blend_chain(brep : @brep.Brep, edge : Int32) -> Array[Int32]? {
  let out = [edge]
  let mut next = 0
  while out.get(next) is Some(e) {
    next += 1
    guard brep.edges.get(e) is Some(rec) else { return None }
    if rec.vertices.0 == rec.vertices.1 {
      continue
    }
    for v in [rec.vertices.0, rec.vertices.1] {
      match continuing(brep, e, v) {
        [] => ()
        [one] => {
          guard brep.edges.get(one) is Some(other) else { return None }
          let around = brep.edges
            .iter()
            .filter(x => x.vertices.0 == v || x.vertices.1 == v)
            .count()
          let sides = used_faces(rec)
          let beyond = used_faces(other)
          guard around == 3 &&
            sides.length() == 2 &&
            beyond.length() == 2 &&
            sides.any(f => beyond.contains(f)) else {
            return None
          }
          if !out.contains(one) {
            out.push(one)
          }
        }
        _ => return None
      }
    }
  }
  Some(out)
}

///|
fn edge_middles(brep : @brep.Brep) -> Array[@values.Vec3] {
  brep.edges.map(edge => {
    let (a, b) = edge.interval
    curve_point(edge, a + (b - a) * 0.5)
  })
}

///|
/// The exact sheet of loop `now` for patch `id`, with what the edges of the sampled one `then_`
/// are on it (`renumbered`).
fn old_sheet(
  id : UInt64,
  now : SpaceProfile,
  then_ : SpaceProfile,
) -> OldSheet? {
  let sheet = (p : SpaceProfile) => {
    Some(@surfaces.patch(p.plane, p.region).body) catch {
      _ => None
    }
  }
  guard sheet(now) is Some(new) && sheet(then_) is Some(old) else {
    return None
  }
  let face = [FaceName::unverified("F\{id}:face:0")]
  let stem = "F\{id}:face:0~"
  let number = (name : String) => {
    match name.strip_prefix(stem) {
      Some(rest) => rest.to_owned()
      None => ""
    }
  }
  let new_names = edge_names(new, face)
  let places = old.edges.map(edge => {
    guard old.vertices.get(edge.vertices.0) is Some(a) &&
      old.vertices.get(edge.vertices.1) is Some(b) else {
      return None
    }
    let middle = (a.point + b.point).scale(0.5)
    let mut best : (Double, Int32)? = None
    for i, on in new.edges {
      if edge_distance(on, a.point) <= RENAME_REACH &&
        edge_distance(on, b.point) <= RENAME_REACH {
        let d = edge_distance(on, middle)
        if !(best is Some((least, _)) && least <= d) {
          best = Some((d, i))
        }
      }
    }
    best.map(b => b.1)
  })
  let chains : Map[Int32, Array[Int32]] = Map([])
  let map = Map([])
  for e, name in edge_names(old, face) {
    guard number(name) is old_number && old_number != "" else { continue }
    guard places.get(e) is Some(Some(on)) && new_names.get(on) is Some(name) else {
      continue
    }
    let now = chains.get_or_init(on, () => curve_chain(new, on))
    let runs_on = now.length() > 1 &&
      ({
        let then_ = curve_chain(old, e)
        let mut more = false
        for k, place in places {
          if place is Some(p) && now.contains(p) && !then_.contains(k) {
            more = true
            break
          }
        }
        more
      })
    map[old_number] = { number: number(name), runs_on, }
  }
  Some({ middles: edge_middles(new), now: map, })
}

///|
/// Whether the design's patches already took the exact arcs: it is of format 99, or lists a
/// change that came after them.
fn Document::patches_exactly(self : Document) -> Bool {
  self.format >= 99 ||
  list_in(self.root, "format_pending").any(name => {
    name is String("corner-join-miter")
  })
}

///|
/// Notes that patch `f` of an older design made `loops` of its sketch.
fn Run::note_old_patch(
  self : Run,
  f : Feature,
  ss : Solved,
  loops : Array[Int32],
) -> Unit {
  if loops.is_empty() || self.document.patches_exactly() {
    return
  }
  let now = space_profiles(ss.sketch, ss.plane)
  let then_ = space_profiles(ss.sketch, ss.plane, sampled=true)
  let sheets = []
  for i in loops {
    guard now.get(i) is Some(a) &&
      then_.get(i) is Some(b) &&
      a.curves == b.curves &&
      old_sheet(f.id, a, b) is Some(sheet) else {
      return
    }
    sheets.push(sheet)
  }
  self.old_patches.push({
    id: f.id,
    component: f.component,
    sheets,
    given: Map([]),
  })
}

///|
/// The names of the bodies a feature works on (`bodies_of`).
fn Feature::bodies_blended(self : Feature) -> Array[String] {
  [
    ..list_in(self.fields, "bodies"),
    ..self.fields.get("body").map_or([], b => [b]),
  ].filter_map(name => if name is String(s) { Some(s) } else { None })
}

///|
/// What feature `f`, about to be worked out, is given of the older patches' sheets.
fn Run::note_given(self : Run, f : Feature) -> Unit {
  let names = f.bodies_blended()
  for patch in self.old_patches {
    let own = self.bodies
      .filter(b => b.component == patch.component)
      .map(b => (names.contains(b.name), b))
    let middles = own.map(b => {
      match b.1.shape.brep {
        Some(brep) if brep.edges.length() <= 4096 => edge_middles(brep)
        _ => []
      }
    })
    let whole = "F\{patch.id}:face:0"
    let sheets = patch.sheets.map(sheet => {
      let mut named = false
      let mut any = false
      for k, points in middles {
        if points.length() == sheet.middles.length() &&
          points.all(p => sheet.middles.any(q => (p - q).len() <= RENAME_REACH)) {
          any = true
          named = named || own[k].0
        }
      }
      (named, any)
    })
    patch.given[f.id] = {
      sheets,
      changed: own.any(b => {
        b.0 && b.1.shape.faces.any(face => face.name == whole)
      }),
    }
  }
}

///|
/// What the edge picked for feature `on` by its old number is now. Of loops patched together
/// the one whose sheet that feature works on counts, or all of them when it names no such sheet.
fn OldPatch::now(self : OldPatch, on : UInt64, number : String) -> Renumbered? {
  guard self.given.get(on) is Some(given) else { return None }
  let by_name = given.sheets.any(s => s.0)
  // It works on the patch's sheet, which a feature changed.
  if !by_name && given.changed {
    return None
  }
  let mut found : Renumbered? = None
  for k, sheet in self.sheets {
    guard given.sheets.get(k) is Some((named, any)) else { return None }
    if by_name && !named {
      continue
    }
    guard sheet.now.get(number) is Some(new) else { continue }
    if !(if by_name { named } else { any }) {
      return None
    }
    if found is Some(f) && !(f.number == new.number && f.runs_on == new.runs_on) {
      return None
    }
    found = Some(new)
  }
  found
}

///|
/// `f` with the edges of older patches by their present numbers, and a blend picked on some of
/// them kept to the edges it blended.
fn Run::renumbered(self : Run, f : Feature) -> Feature raise Failure {
  if self.old_patches.is_empty() {
    return f
  }
  self.note_given(f)
  let mut fields = f.fields
  let short_edges = Set([])
  let short_faces = Set([])
  for patch in self.old_patches {
    let stem = "F\{patch.id}:face:0~"
    if f.kind is ("fillet" | "chamfer") &&
      !(f.fields.get("tangent_chain") is Some(False)) {
      for pair in [("edge_names", short_edges), ("face_names", short_faces)] {
        for k, name in list_in(fields, pair.0) {
          if name is String(name) &&
            numbered(name, stem) is [n] &&
            along_outline(name, n, patch.id) &&
            patch.now(n.maker.unwrap_or(f.id), n.number) is Some(now) &&
            now.runs_on {
            pair.1.insert(k)
          }
        }
      }
    }
    let rewrite = (s : String) => {
      let mut out = s
      let found = numbered(s, stem)
      // From the end, so the places before stay where they are.
      for i = found.length() - 1; i >= 0; i = i - 1 {
        let n = found[i]
        if patch.now(n.maker.unwrap_or(f.id), n.number) is Some(now) {
          // An edge that is the only one now has no number, nor the mark before it.
          let from = if now.number == "" { n.at - 1 } else { n.at }
          out = "\{out[:from]}\{now.number}\{out[n.at + n.number.length():]}"
        }
      }
      out
    }
    let next = Map([])
    for k, json in fields {
      next[k] = if k == "name" || k.contains("vert") {
        json
      } else {
        with_texts(json, rewrite)
      }
    }
    fields = next
  }
  let g = { ..f, fields, }
  if short_edges.is_empty() && short_faces.is_empty() {
    return g
  }
  self.kept_to_its_edges(g, short_edges, short_faces)
}

///|
/// Blend `f` without its tangent chain, and with the edges that the chains of its other picks
/// take, those in `edges` and `faces` having stopped short (`stay`).
fn Run::kept_to_its_edges(
  self : Run,
  f : Feature,
  edges : Set[Int32],
  faces : Set[Int32],
) -> Feature raise Failure {
  let fields = f.fields.copy()
  fields["tangent_chain"] = Json::boolean(false)
  let edge_names = list_in(fields, "edge_names")
  let face_names = list_in(fields, "face_names")
  if edges.length() == edge_names.length() &&
    faces.length() == face_names.length() {
    return { ..f, fields, }
  }
  let points = list_in(fields, "edges").copy()
  let names = edge_names.copy()
  let more = self.others_chains(f, edges, faces)
  // Whether more edges can be added, each blended as the picked ones are.
  let takes_more = match field(fields, "style") {
    Some(Object(style)) =>
      style.get("type") is Some(String("constant" | "chord" | "curvature"))
    _ => field(fields, "distance2") is None && field(fields, "angle") is None
  }
  if more.is_empty() || takes_more {
    for one in more {
      let (p, name) = one
      points.push(
        Json::array([Json::number(p.x), Json::number(p.y), Json::number(p.z)]),
      )
      names.push(Json::string(name))
    }
    if !more.is_empty() {
      fields.remove("edge_refs")
    }
  } else {
    // A name nothing has: the step says it lost an edge and asks for it.
    points.push(
      Json::array([Json::number(0.0), Json::number(0.0), Json::number(0.0)]),
    )
    names.push(Json::string("F\{f.id}:lost-tangent-chain"))
    fields.remove("edge_refs")
  }
  fields["edges"] = Json::array(points)
  fields["edge_names"] = Json::array(names)
  { ..f, fields, }
}

///|
/// The middle and the name of each edge that the chains of a blend's other picks also take.
fn Run::others_chains(
  self : Run,
  f : Feature,
  edges : Set[Int32],
  faces : Set[Int32],
) -> Array[(@values.Vec3, String)] raise Failure {
  let what = "the edges an older blend beside a patch ran on to"
  let edge_names = list_in(f.fields, "edge_names")
  let face_names = list_in(f.fields, "face_names")
  let on = f.bodies_blended()
  let out = []
  let mut edges_found = 0
  let mut faces_found = 0
  for body in self.bodies {
    if !on.is_empty() && !on.contains(body.name) {
      continue
    }
    guard body.component == f.component &&
      EdgeTable::of(body.shape) is Some(table) else {
      raise NotCovered(what)
    }
    let taken = []
    let seeds = []
    for k, name in edge_names {
      guard name is String(name) else { continue }
      if table.names.search(name) is Some(e) {
        edges_found += 1
        taken.push(e)
        if !edges.contains(k) {
          seeds.push(e)
        }
      }
    }
    // A picked face stands for its boundary.
    for i, face in table.faces {
      let mut at = None
      for k, name in face_names {
        if name is String(name) && name == face.name {
          at = Some(k)
          break
        }
      }
      guard at is Some(k) else { continue }
      faces_found += 1
      for e, sides in table.sides {
        if sides.contains(i) {
          taken.push(e)
          if !faces.contains(k) {
            seeds.push(e)
          }
        }
      }
    }
    for e in seeds {
      guard blend_chain(table.brep, e) is Some(chain) else {
        raise NotCovered(what)
      }
      for more in chain {
        if !taken.contains(more) {
          taken.push(more)
          out.push((table.middle(more), table.names[more]))
        }
      }
    }
  }
  if edges_found != edge_names.length() || faces_found != face_names.length() {
    raise NotCovered(what)
  }
  out
}
