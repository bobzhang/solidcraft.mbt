// The sketches as they lie in the design: which of them the view draws, in what colour, and where
// their lines run.

///|
/// The sketches a step builds on, so that they need not be drawn any more: as SolidCraft hides them.
/// A hole snapped to a single point leaves its sketch as it is.
fn consumed_sketches(s : Session) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  for f in list_of(s.model.setting("features")) {
    guard f is Object({ "type": String(kind), .. } as f) else { continue }
    let used = match kind {
      "extrude"
      | "revolve"
      | "cell_grid"
      | "living_hinge"
      | "sheet_base"
      | "sheet_contour"
      | "sheet_tab"
      | "sheet_bead"
      | "sheet_perforate" => f.get("sketch")
      "sheet_flange" => f.get("profile")
      "hole" =>
        match f.get("points") {
          Some(Object({ "single": True, .. })) => None
          Some(Object({ "sketch": id, .. })) => Some(id)
          _ => None
        }
      _ => None
    }
    if used is Some(Number(_, ..) as id) {
      out.insert(file_id(id))
    }
  }
  out
}

///|
/// Whether the sketch `id`, step `index` of the design, is drawn.
fn sketch_shown(s : Session, id : UInt64, used : Set[UInt64]) -> Bool {
  let fields = match s.model.setting("visibility") {
    Some(Object(fields)) => fields
    _ => Map([])
  }
  let has = (list : String) => {
    listed(fields, list).iter().any(x => file_id(x) == id)
  }
  if has("hidden_sketches") ||
    listed(fields, "hidden_folders").contains(Json::string("c0/sketches")) {
    return false
  }
  has("shown_sketches") || !used.contains(id)
}

///|
/// A plane of a component's frame where it lies in the design: at the place being worked in, or the
/// first the component was put in.
fn in_design(component : UInt64, plane : @values.Plane) -> @values.Plane {
  guard component != 0 && session.val is Some(s) else { return plane }
  let places = list_of(s.model.setting("occurrences"))
  let field = (o : Json, name : String) => {
    match o {
      Object(o) => o.get(name).map_or(0UL, file_id)
      _ => 0UL
    }
  }
  let mut here = plane
  let mut inside = component
  let path = if s.active.component == component {
    s.active.path.copy()
  } else {
    []
  }
  for _ in 0..<64 {
    guard inside != 0 else { break }
    let own = path.pop()
    let place = places
      .iter()
      .find_first(o => {
        match own {
          Some(id) => field(o, "id") == id
          None => field(o, "component") == inside
        }
      })
    guard place is Some(Object(o) as place) else { break }
    if o.get("transform") is Some(Array(m)) {
      let column = (i : Int32) => {
        m
        .get(i)
        .bind(c => {
          match c {
            Array([x, y, z, ..]) => vec(Some([x, y, z]))
            _ => None
          }
        })
      }
      if (column(0), column(1), column(2), column(3))
        is (Some(x), Some(y), Some(z), Some(t)) {
        let turned = (v : @values.Vec3) => {
          x.scale(v.x) + y.scale(v.y) + z.scale(v.z)
        }
        here = {
          origin: turned(here.origin) + t,
          x: turned(here.x),
          y: turned(here.y),
        }
      }
    }
    inside = field(place, "parent")
  }
  here
}

///|
/// `{"sketches": [{"id", "component", "shown", "color"?, "lines"?}]}`: every sketch before the
/// marker, with its lines in the world, `{"soft", "path"}` each, when it is shown or its id is
/// `also`. The one right before a marker that stands inside the history is always shown.
#export_name("sketch_lines")
pub fn sketch_lines(also : String) -> String {
  guard session.val is Some(s) else { return "{\"sketches\":[]}" }
  let used = consumed_sketches(s)
  let steps = s.model.features()
  let inside = s.model.setting("marker") is Some(Number(_, ..))
  let hidden = match s.model.setting("visibility") {
    Some(Object(fields)) => listed(fields, "hidden_sketches")
    _ => []
  }
  let out = []
  for i, f in steps {
    guard i < s.model.marker() else { break }
    guard f.outcome is Sketch(plane~, ..) else { continue }
    let last = inside &&
      i == s.model.marker() - 1 &&
      !hidden.iter().any(x => file_id(x) == f.id)
    let shown = last || sketch_shown(s, f.id, used)
    let one : Map[String, Json] = {
      "id": Json::number(f.id.to_double(), repr="\{f.id}"),
      "component": Json::number(f.component.to_double(), repr="\{f.component}"),
      "shown": Json::boolean(shown),
    }
    guard s.model.design.sketches.search_by(k => k.id == f.id) is Some(index) else {
      continue
    }
    if shown || f.id.to_string() == also {
      // As it was solved for the build, else solved here.
      let sk = match s.model.sketch_now(f.id) {
        Some(sk) => sk
        None => sketch_now(s, index) catch { _ => continue }
      }
      let plane = in_design(f.component, plane)
      if sk.view.color is Some((r, g, b)) {
        one["color"] = [whole(r.to_int()), whole(g.to_int()), whole(b.to_int())]
      }
      let (gone, _) = unseen(sk)
      one["lines"] = Json::array(
        sk.curves
        .mapi((i, c) => (i, c))
        .filter(c => !gone[c.0])
        .map(c => {
          let (i, c) = c
          let path = path_of(sk, i).map(p => {
            point(plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y))
          })
          Json::object({
            "soft": Json::boolean(c.construction || c.centerline),
            "path": Json::array(path),
          })
        }),
      )
    }
    out.push(Json::object(one))
  }
  Json::object({ "sketches": Json::array(out) }).stringify()
}

///|
/// `{"ids", "show"}` draws sketches in the view or not; `{"id", "color": [r, g, b] or null}` gives
/// one a colour of its own.
#export_name("sketch_look")
pub fn sketch_look(text : String) -> String {
  changed(shapes=false, solve=false, s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    if asked.get("id") is Some(id) {
      let id = file_id(id)
      guard s.model.design.sketches.search_by(k => k.id == id) is Some(index) else {
        raise Unfit("The sketch is not there any more.")
      }
      let color = match asked.get("color") {
        Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) =>
          Some(
            (r.to_int().to_byte(), g.to_int().to_byte(), b.to_int().to_byte()),
          )
        _ => None
      }
      let sketch = s.model.design.sketch(index).sketch
      sketch.view.color = color
      s.model.design.write_sketch(index, sketch, Map([])) |> ignore
      return
    }
    let root = s.model.design.root()
    let fields = visibility_of(root)
    let used = consumed_sketches(s)
    let show = asked.get("show") is Some(True)
    let hidden = listed(fields, "hidden_sketches")
    let shown = listed(fields, "shown_sketches")
    for id in list_of(asked.get("ids")) {
      let same = (x : Json) => file_id(x) == file_id(id)
      let whole = Json::number(file_id(id).to_double(), repr="\{file_id(id)}")
      if show {
        hidden.retain(x => !same(x))
        if used.contains(file_id(id)) && !shown.iter().any(same) {
          shown.push(whole)
        }
      } else {
        shown.retain(x => !same(x))
        if !hidden.iter().any(same) {
          hidden.push(whole)
        }
      }
    }
    fields["hidden_sketches"] = Json::array(hidden)
    fields["shown_sketches"] = Json::array(shown)
    root["visibility"] = Json::object(fields)
    s.model.design.take_root(root)
  })
}
