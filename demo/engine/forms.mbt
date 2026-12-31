// Forms: freeform bodies shaped by pulling the points, edges and faces of a coarse net. One is
// worked on at a time, beside the design, with a history of its own. Ported from
// `crates/engine/src/cmd/forms_prototype.rs`, and its selection from `crates/ui-egui`.

///|
/// The Form being worked on.
priv struct Sculpt {
  form : @forms.Form
  /// What a drag began with.
  mut pull : Pull?
  /// The bodies of its last check, until it changes.
  mut made : Array[@formsteps.Finished]
  mut made_at : Int32
  /// The Forms beside it as they are drawn, by their number.
  beside : Map[Int32, @forms.SurfacePreview]
  /// It was kept before and brought back, so it is work even without steps to undo.
  brought : Bool
}

///|
/// The points that a drag moves, as they were, and how much each follows.
priv struct Pull {
  ids : Array[Int32]
  from : Array[@values.Vec3]
  weights : Array[Double]
  /// The points of the net and not those on the surface.
  net : Bool
  /// What is extruded instead, where that is asked for.
  extruded : (Array[Int32], Array[(Int32, Int32)])?
  mut begun : Bool
}

///|
let sculpt : Ref[Sculpt?] = Ref(None)

///|
/// Work on the Form: `{do, …}`. Answers how it is now, or `{"error"}`, and then it is as before.
#export_name("form")
pub fn form(text : String) -> String {
  try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    work_on_form(s, asked).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
fn work_on_form(s : Session, asked : Map[String, Json]) -> Json raise {
  let work = typed(asked, "do")
  if work == "new" {
    let next = @forms.Form::new(
      @forms.Definition::of(primitive_asked(s, asked)),
      levels=whole_or(asked, "levels", 3),
    )
    result_asked(next, asked)
    match sculpt.val {
      Some(w) => {
        guard !w.form.has_preview() else {
          raise Unfit("Apply or cancel the tool first.")
        }
        guard w.form.history().0 == 0 && !w.brought else {
          raise Unfit(
            "The Form has been changed. Close it to begin another, or undo the changes.",
          )
        }
        w.form.replace(next)
        w.form.set_levels(next.levels())
        w.form.set_result(next.definition().result)
        w.pull = None
      }
      None =>
        sculpt.val = Some({
          form: next,
          pull: None,
          made: [],
          made_at: -1,
          beside: Map([]),
          brought: false,
        })
    }
    return form_told()
  }
  if work == "restore" {
    guard sculpt.val is None else {
      raise Unfit("Another Form is being worked on.")
    }
    return form_restored(asked)
  }
  if work == "look" {
    return form_told()
  }
  guard sculpt.val is Some(w) else { raise Unfit("Start a Form first.") }
  let form = w.form
  match work {
    "close" => {
      sculpt.val = None
      return form_told()
    }
    "levels" => form.set_levels(whole_or(asked, "levels", 3))
    "undo" => form.step_history(false)
    "redo" => form.step_history(true)
    "result" => result_asked(form, asked)
    "parameters" => {
      let was = form.definition().parameters
      let next = primitive_asked(s, asked)
      @formsteps.resize(form, { ..next, kind: was.kind, path: was.path, })
    }
    "symmetry" =>
      form.set_symmetry(
        match asked.get("axis") {
          Some(Number(axis, ..)) => Some(axis.to_int())
          _ => None
        },
      )
    "freeze" =>
      form.freeze(
        if flag_in(asked, "all") {
          None
        } else {
          Some(picked_of(asked))
        },
        flag_in(asked, "on"),
      )
    "begin" => form.begin_tool()
    "apply" => form.apply_tool()
    "cancel" => form.cancel_tool()
    "preview" => {
      let mut report = Json::null()
      form.preview_tool(f => {
        report = use_on_form(s, f, asked) catch {
          @forms.FormError(_) as e => raise e
          e => raise @forms.FormError(reason(e))
        }
      })
      return form_told(report~)
    }
    "tool" => return form_told(report=use_on_form(s, form, asked))
    "hold" => {
      w.pull = Some(pull_asked(s, form, asked))
      return Json::object({ "held": Json::boolean(true) })
    }
    "pull" => {
      guard w.pull is Some(pull) else { raise Unfit("Nothing is held.") }
      pulled(s, form, pull, asked)
      return if pull.extruded is Some(_) {
        form_told()
      } else {
        Json::object({ "held": Json::boolean(true) })
      }
    }
    "drop" => w.pull = None
    "leave" => {
      if w.pull is Some({ begun: true, .. }) {
        form.step_history(false)
      }
      w.pull = None
    }
    "unweld" => {
      let made = @formsteps.unweld_parts(
        form,
        edges_of(asked.get("edges")),
        separate=!flag_in(asked, "together"),
        name="Unwelded Form",
      )
      return form_told(
        report=match made {
          Some(id) => whole(id)
          None => Json::null()
        },
      )
    }
    "sew" => {
      guard edges_of(asked.get("first")) is [first] &&
        edges_of(asked.get("second")) is [second] else {
        raise Unfit("Choose an opening of each Form.")
      }
      form.weld_part(whole_or(asked, "part", -1), first, second)
      w.beside.remove(whole_or(asked, "part", -1))
    }
    "soft" => {
      let pull = pull_asked(s, form, asked)
      return Json::object({
        "ids": whole_numbers(pull.ids),
        "weights": Json::array(pull.weights.map(x => Json::number(x))),
      })
    }
    "check" => return form_checked(s, w, asked)
    "kept" => return form_kept(form)
    _ => raise Unfit("The page asks for something the engine doesn't have.")
  }
  form_told()
}

///|
fn result_asked(form : @forms.Form, asked : Map[String, Json]) -> Unit {
  match typed(asked, "result") {
    "solid" => form.set_result(Some(Solid))
    "surface" => form.set_result(Some(Surface))
    "either" => form.set_result(None)
    _ => ()
  }
}

///|
/// The dimensions typed for a primitive.
fn primitive_asked(
  s : Session,
  asked : Map[String, Json],
) -> @forms.Parameters raise {
  let size = (key : String, i : Int32, usual : Double) => {
    match list_of(asked.get(key)).get(i) {
      Some(String(text)) if text.trim() != "" => value_as(s, text, Length)
      Some(Number(x, ..)) => x
      _ => usual
    }
  }
  let count = (i : Int32) => {
    let n = match list_of(asked.get("segments")).get(i) {
      Some(String(text)) if text.trim() != "" => value_as(s, text, Unitless)
      Some(Number(x, ..)) => x
      _ => 2.0
    }
    guard n == n.round() && n >= 1.0 && n <= 64.0 else {
      raise Unfit("The segments are whole numbers from 1 to 64.")
    }
    n.to_int()
  }
  let kind = typed(asked, "kind")
  @forms.Parameters::new(
    if kind == "" {
      "box"
    } else {
      kind
    },
    dimensions=(
      size("dimensions", 0, 40.0),
      size("dimensions", 1, 40.0),
      size("dimensions", 2, 40.0),
    ),
    segments=(count(0), count(1), count(2)),
    radii=(size("radii", 0, 20.0), size("radii", 1, 8.0)),
    path=list_of(asked.get("path")).filter_map(p => vec(Some(p))),
  )
}

///|
fn numbers_of(value : Json?) -> Array[Int32] {
  list_of(value).filter_map(n => {
    match n {
      Number(x, ..) => Some(x.to_int())
      _ => None
    }
  })
}

///|
fn edges_of(value : Json?) -> Array[(Int32, Int32)] {
  list_of(value).filter_map(e => {
    match e {
      Array([Number(a, ..), Number(b, ..)]) => Some((a.to_int(), b.to_int()))
      _ => None
    }
  })
}

///|
fn picked_of(asked : Map[String, Json]) -> @forms.Picked {
  @forms.Picked::new(
    vertices=numbers_of(asked.get("vertices")),
    edges=edges_of(asked.get("edges")),
    faces=numbers_of(asked.get("faces")),
  )
}

///|
/// All points of what is picked, each once and in order.
fn points_picked(
  form : @forms.Form,
  asked : Map[String, Json],
) -> Array[Int32] raise Unfit {
  let picked = picked_of(asked)
  let faces = form.faces()
  let out = picked.vertices.copy()
  // The points of an edge or a face that follow from others go along by themselves.
  let own = (i : Int32) => if form.is_control(i) { out.push(i) }
  for edge in picked.edges {
    own(edge.0)
    own(edge.1)
  }
  for f in picked.faces {
    guard faces.get(f) is Some(corners) else {
      raise Unfit("That face is not there any more.")
    }
    for i in corners {
      own(i)
    }
  }
  let count = form.points().length()
  out.sort()
  out.dedup()
  guard out.iter().all(i => i >= 0 && i < count) else {
    raise Unfit("That point is not there any more.")
  }
  out
}

///|
/// Take hold of what is picked.
fn pull_asked(
  s : Session,
  form : @forms.Form,
  asked : Map[String, Json],
) -> Pull raise {
  let ids = points_picked(form, asked)
  if ids.is_empty() {
    raise Unfit("Click a point, an edge or a face first.")
  }
  if flag_in(asked, "extrude") {
    let picked = picked_of(asked)
    let what = if !picked.faces.is_empty() {
      (picked.faces, [])
    } else {
      ([], picked.edges)
    }
    if what.0.is_empty() && what.1.is_empty() {
      raise Unfit("Pick faces, or edges of an opening, to extrude them.")
    }
    return {
      ids,
      from: [],
      weights: [],
      net: false,
      extruded: Some(what),
      begun: false,
    }
  }
  if asked.get("soft") is Some(Object(soft)) {
    let (ids, weights) = soft_points(
      form,
      ids,
      value_as(s, typed(soft, "radius"), Length),
      whole_or(soft, "falloff", 0),
    )
    let points = form.surface_points()
    return {
      ids,
      from: ids.map(i => points[i]),
      weights,
      net: false,
      extruded: None,
      begun: false,
    }
  }
  let all = form.points()
  let net = flag_in(asked, "net") || ids.length() == all.length()
  let points = if net { all } else { form.surface_points() }
  {
    ids,
    from: ids.map(i => points[i]),
    weights: ids.map(_ => 1.0),
    net,
    extruded: None,
    begun: false,
  }
}

///|
/// The most points a soft selection moves.
const MOST_SOFT : Int32 = 256

///|
/// The points that follow a soft selection with how much each does: less with the way along the
/// edges, nothing from `radius` on. Of points that are copies of each other one is given.
fn soft_points(
  form : @forms.Form,
  picked : Array[Int32],
  radius : Double,
  falloff : Int32,
) -> (Array[Int32], Array[Double]) raise {
  guard radius >= 1.0e-6 && radius <= 1.0e5 else {
    raise Unfit("The radius of a soft selection is from 0.000001 to 100000 mm.")
  }
  let definition = form.definition()
  let points = form.surface_points()
  let near : Array[Array[(Int32, Double)]] = Array::makei(points.length(), _ => {
    []
  })
  let used = Array::make(points.length(), false)
  for face in definition.cage.faces {
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      let d = points[a] - points[b]
      let far = (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
      near[a].push((b, far))
      near[b].push((a, far))
      used[a] = true
    }
  }
  for i in definition.frozen {
    used[i] = false
  }
  let ways = Array::make(points.length(), 1.0e300)
  let mut open = picked.filter(i => used[i])
  for i in open {
    ways[i] = 0.0
  }
  // The edges are few: what became nearer is looked at again until nothing does.
  while !open.is_empty() {
    let next = []
    for i in open {
      for step in near[i] {
        let far = ways[i] + step.1
        if far < radius && far < ways[step.0] {
          ways[step.0] = far
          next.push(step.0)
        }
      }
    }
    open = next
  }
  let weight = (i : Int32) => {
    if !used[i] || !(ways[i] < radius) {
      return 0.0
    }
    let t = ways[i] / radius
    match falloff {
      1 => 1.0 - t
      2 => (1.0 - t) * (1.0 - t)
      _ => 1.0 - t * t * (3.0 - 2.0 * t)
    }
  }
  let ids = []
  let weights = []
  let picked = Map::from_array(picked.map(i => (i, ())))
  for i in 0..<points.length() {
    let own = weight(i)
    if definition.symmetry is Some(symmetry) {
      // The strongest of the copies speaks for all: one that was picked first, then the first.
      let mut best = own
      let mut first = i
      for j in symmetry.orbit(i) {
        let other = weight(j)
        if other > best ||
          (
            other == best &&
            (
              (picked.contains(j) && !picked.contains(first)) ||
              (picked.contains(j) == picked.contains(first) && j < first)
            )
          ) {
          best = other
          first = j
        }
      }
      if first != i {
        continue
      }
    }
    if own > 0.0 {
      ids.push(i)
      weights.push(own)
    }
  }
  if ids.is_empty() {
    raise Unfit("Pick a point, an edge or a face that can move.")
  }
  if ids.length() > MOST_SOFT {
    raise Unfit(
      "The soft selection reaches \{ids.length()} points, and at most \{MOST_SOFT} can move so. Make its radius smaller.",
    )
  }
  (ids, weights)
}

///|
/// What is held moves by `move`, after it was turned and scaled about `pivot` along `axes`: all of
/// it counted from where the drag began.
fn pulled(
  s : Session,
  form : @forms.Form,
  pull : Pull,
  asked : Map[String, Json],
) -> Unit raise {
  let three = (key : String, kind : @expr.Kind, usual : Double) => {
    let one = (i : Int32) => {
      match list_of(asked.get(key)).get(i) {
        Some(Number(x, ..)) => x
        Some(String(text)) if text.trim() != "" => value_as(s, text, kind)
        _ => usual
      }
    }
    [one(0), one(1), one(2)]
  }
  let axes = match list_of(asked.get("axes")).map(a => vec(Some(a))) {
    [Some(x), Some(y), Some(z)] => [x, y, z]
    _ =>
      [
        @values.vec3(1.0, 0.0, 0.0),
        @values.vec3(0.0, 1.0, 0.0),
        @values.vec3(0.0, 0.0, 1.0),
      ]
  }
  let lengths = three("move", Length, 0.0)
  let by = axes[0].scale(lengths[0]) +
    axes[1].scale(lengths[1]) +
    axes[2].scale(lengths[2])
  guard by.is_finite() else { raise Unfit("That is not a size.") }
  if pull.extruded is Some((faces, edges)) {
    let first = !pull.begun
    @formsteps.edit(form, form => {
      form.drag_extrusion(faces, edges, by, checkpoint=first, surface=true)
    })
    pull.begun = true
    return
  }
  let turns = three("turn", Angle, 0.0)
  let factors = three("scale", Unitless, 1.0)
  guard factors.iter().all(x => x > 0.0) else {
    raise Unfit("A scale is more than 0.")
  }
  let pivot = match vec(asked.get("pivot")) {
    Some(p) => p
    None => {
      let mut sum = @values.vec3(0.0, 0.0, 0.0)
      for p in pull.from {
        sum = sum + p
      }
      sum.scale(1.0 / pull.from.length().to_double())
    }
  }
  let dot = (a : @values.Vec3, b : @values.Vec3) => {
    a.x * b.x + a.y * b.y + a.z * b.z
  }
  let to = pull.from.mapi((i, p) => {
    let weight = pull.weights[i]
    let mut q = p
    if factors.iter().any(x => x != 1.0) {
      q = pivot
      for k, axis in axes {
        let factor = if weight == 1.0 {
          factors[k]
        } else {
          1.0 + (factors[k] - 1.0) * weight
        }
        q = q + axis.scale(dot(p - pivot, axis) * factor)
      }
    }
    for k, axis in axes {
      if turns[k] != 0.0 {
        q = @geom.Matrix::rotation(pivot, axis, turns[k] * weight).apply_point(
          q,
        )
      }
    }
    q + by.scale(weight)
  })
  let first = !pull.begun
  @formsteps.edit(form, form => {
    if pull.net {
      form.set_points(pull.ids, to, checkpoint=first)
    } else {
      form.set_surface_points(pull.ids, to, checkpoint=first)
    }
  })
  pull.begun = true
}

///|
/// Which way faces look together, outwards; None where they cancel out.
fn faces_look(form : @forms.Form, faces : Array[Int32]) -> @values.Vec3? {
  let points = form.surface_points()
  let all = form.faces()
  let mut n = @values.vec3(0.0, 0.0, 0.0)
  for f in faces {
    guard all.get(f) is Some(face) else { continue }
    for i, a in face {
      let p = points[a]
      let q = points[face[(i + 1) % face.length()]]
      n = n +
        @values.vec3(
          (p.y - q.y) * (p.z + q.z),
          (p.z - q.z) * (p.x + q.x),
          (p.x - q.x) * (p.y + q.y),
        )
    }
  }
  let l = (n.x * n.x + n.y * n.y + n.z * n.z).sqrt()
  if l > 1.0e-9 {
    Some(n.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// Use a tool on the Form, as `{tool, faces, edges, vertices, …}` asks. What it has to tell.
fn use_on_form(
  s : Session,
  form : @forms.Form,
  asked : Map[String, Json],
) -> Json raise {
  let picked = picked_of(asked)
  let length = (key : String) => {
    let text = typed(asked, key)
    if text.trim() == "" {
      raise Unfit("How far is missing.")
    }
    value_as(s, text, Length)
  }
  let along = () => {
    let far = length("distance")
    let way = match vec(asked.get("way")) {
      Some(v) => v
      None =>
        match faces_look(form, picked.faces) {
          Some(n) => n
          None =>
            raise Unfit(
              "These faces look every way. Choose the direction to extrude them in.",
            )
        }
    }
    way.scale(far)
  }
  let need = (there : Bool, what : String) => {
    if !there {
      raise Unfit("Pick \{what} first.")
    }
  }
  let sharp = () => value_as(s, typed(asked, "sharpness"), Unitless)
  let surface = flag_in(asked, "surface")
  // Its body has to be possible still.
  let use_it = (tool : @forms.Tool, picked : @forms.Picked) => {
    @formsteps.use_tool(form, tool, picked)
  }
  // As by dragging: the surface comes to lie as far away as was asked, not only its points.
  let extrude = (faces : Array[Int32], edges : Array[(Int32, Int32)]) => {
    let by = along()
    @formsteps.edit(form, form => {
      form.drag_extrusion(faces, edges, by, checkpoint=true, surface=true)
    })
  }
  match typed(asked, "tool") {
    "extrude_faces" => {
      need(!picked.faces.is_empty(), "faces")
      extrude(picked.faces, [])
    }
    "extrude_edges" => {
      need(!picked.edges.is_empty(), "edges of an opening")
      extrude([], picked.edges)
    }
    "delete_faces" => {
      need(!picked.faces.is_empty(), "faces")
      use_it(DeleteFaces, @forms.Picked::new(faces=picked.faces))
    }
    "delete_edges" => {
      need(
        !picked.edges.is_empty() || !picked.vertices.is_empty(),
        "edges or points",
      )
      use_it(
        DeleteEdges,
        @forms.Picked::new(vertices=picked.vertices, edges=picked.edges),
      )
    }
    "fill_hole" => {
      if typed(asked, "fill") == "new_cap" {
        use_it(NewCap, picked)
        return Json::null()
      }
      let mode : @forms.FillMode = match typed(asked, "fill") {
        "single" => Single
        "minimal" => Minimal
        "star" => Star
        _ => Automatic
      }
      use_it(FillHole(mode), picked)
    }
    "erase_and_fill" => {
      need(!picked.faces.is_empty(), "faces")
      use_it(EraseAndFill, @forms.Picked::new(faces=picked.faces))
    }
    "bridge" => use_it(Bridge, picked)
    "collapse" => {
      let points = points_picked(form, asked)
      need(points.length() == 2, "two points or one edge")
      use_it(Weld, @forms.Picked::new(vertices=points))
    }
    "unweld" => use_it(Unweld, picked)
    "thicken" =>
      use_it(
        Thicken(length("distance"), flag_in(asked, "sharp")),
        @forms.Picked::new(),
      )
    "crease" => {
      need(
        !picked.edges.is_empty() || !picked.vertices.is_empty(),
        "edges or points",
      )
      use_it(Crease(sharp()), picked)
    }
    "uncrease" => {
      need(
        !picked.edges.is_empty() || !picked.vertices.is_empty(),
        "edges or points",
      )
      use_it(Crease(0.0), picked)
    }
    "loop" => {
      guard picked.edges is [edge] else {
        raise Unfit("Click the edge that the new loop goes across.")
      }
      let share = value_as(s, typed(asked, "share"), Unitless)
      let mut made = []
      @formsteps.edit(form, form => made = form.insert_loop(edge, share))
      return edges_told(made)
    }
    "refine" => {
      need(!picked.faces.is_empty(), "faces")
      let parts = (key : String) => {
        let n = value_as(s, typed(asked, key), Unitless)
        guard n == 1.0 || n == 2.0 || n == 4.0 || n == 8.0 || n == 16.0 else {
          raise Unfit("A face is divided into 1, 2, 4, 8 or 16.")
        }
        n.to_int()
      }
      let counts = (parts("u"), parts("v"))
      if counts == (1, 1) {
        raise Unfit("One by one leaves the faces as they are.")
      }
      @formsteps.edit(form, form => form.refine(picked.faces, counts))
    }
    "path" => {
      let places = list_of(asked.get("places")).filter_map(place => {
        guard place is Object(place) &&
          numbers_of(place.get("edge")) is [a, b] &&
          place.get("share") is Some(Number(share, ..)) else {
          return None
        }
        Some(((a, b), share))
      })
      if places.length() < 2 {
        raise Unfit(
          "Click two edges or more, each across a face from the last.",
        )
      }
      @formsteps.edit(form, form => form.insert_points(places))
    }
    "dissolve" => {
      need(
        !picked.edges.is_empty() || !picked.vertices.is_empty(),
        "edges or points",
      )
      use_it(
        Dissolve,
        @forms.Picked::new(vertices=picked.vertices, edges=picked.edges),
      )
    }
    "flatten" | "straighten" as tool =>
      form.project(
        points_picked(form, asked),
        if tool == "flatten" {
          Plane
        } else {
          Line
        },
        surface~,
        direction?=vec(asked.get("way")),
        origin?=vec(asked.get("pivot")),
      )
    "smooth" => {
      let ids = points_picked(form, asked)
      let points = if asked.get("soft") is Some(Object(soft)) && !ids.is_empty() {
        let (ids, weights) = soft_points(
          form,
          ids,
          value_as(s, typed(soft, "radius"), Length),
          whole_or(soft, "falloff", 0),
        )
        ids.mapi((k, i) => (i, weights[k]))
      } else {
        ids.map(i => (i, 1.0))
      }
      let strength = value_as(s, typed(asked, "strength"), Unitless)
      let times = value_as(s, typed(asked, "times"), Unitless)
      guard times == times.round() && times >= 1.0 && times <= 100.0 else {
        raise Unfit("It is done 1 to 100 times.")
      }
      form.smooth(
        points,
        if typed(asked, "mode") == "even_out" {
          EvenOut
        } else {
          Smooth
        },
        surface~,
        strength~,
        iterations=times.to_int(),
      )
    }
    "mirror" => {
      let (at, normal) = match vec(asked.get("normal")) {
        Some(normal) =>
          (
            vec(asked.get("point")).unwrap_or(@values.vec3(0.0, 0.0, 0.0)),
            normal,
          )
        None => form.own_axis(whole_or(asked, "axis", 0))
      }
      let keep : @forms.MirrorKeep = match typed(asked, "keep") {
        "negative" => Negative
        "average" => Average
        _ => Positive
      }
      return copies_told(form.make_symmetric(at, normal, keep))
    }
    "circular" => {
      let (at, way) = match vec(asked.get("direction")) {
        Some(way) =>
          (vec(asked.get("point")).unwrap_or(@values.vec3(0.0, 0.0, 0.0)), way)
        None => form.own_axis(whole_or(asked, "axis", 2))
      }
      let sectors = value_as(s, typed(asked, "sectors"), Unitless)
      guard sectors == sectors.round() && sectors >= 2.0 && sectors <= 64.0 else {
        raise Unfit("The sectors are a whole number from 2 to 64.")
      }
      let keep : @forms.CircularKeep = if typed(asked, "keep") == "sector" {
        guard points_picked(form, asked) is [i] else {
          raise Unfit(
            "Pick one point of the Form, off the axis: the sector round it is kept.",
          )
        }
        Sector(i)
      } else {
        Average
      }
      return copies_told(form.make_circular(at, way, sectors.to_int(), keep))
    }
    _ => raise Unfit("This port can't do that to a Form yet.")
  }
  Json::null()
}

///|
fn edges_told(edges : Array[(Int32, Int32)]) -> Json {
  Json::array(edges.map(e => whole_numbers([e.0, e.1])))
}

///|
fn copies_told(report : @forms.SymmetryReport) -> Json {
  Json::object({
    "groups": whole(report.groups),
    "fixed": whole(report.fixed),
    "moved": whole(report.moved),
    "largest": Json::number(report.largest_move),
    "mismatched": whole(report.mismatched),
    "deviation": Json::number(report.deviation),
  })
}

///|
fn openings_told(d : @forms.Definition) -> Json {
  let rings = try {
    let cage = match d.hierarchy {
      Some(finer) => finer.logical(d.cage)
      None => d.cage
    }
    cage.boundary_loops()
  } catch {
    _ => []
  }
  Json::array(rings.map(ring => whole_numbers(ring)))
}

///|
fn bound_points(form : @forms.Form) -> Array[Int32] {
  let out = []
  if form.definition().hierarchy is Some(_) {
    for face in form.faces() {
      for i in face {
        if !form.is_control(i) {
          out.push(i)
        }
      }
    }
  }
  out.sort()
  out.dedup()
  out
}

///|
/// All that is needed to bring the Form back later, without its history.
fn form_kept(form : @forms.Form) -> Json raise {
  guard !form.has_preview() else {
    raise Unfit("Apply or cancel the tool first.")
  }
  Json::object({
    "levels": whole(form.levels()),
    "definition": form.definition().to_json(),
    "parts": Json::array(
      form
      .parts()
      .map(part => {
        Json::object({
          "name": Json::string(part.name),
          "definition": part.definition.to_json(),
        })
      }),
    ),
  })
}

///|
/// The Form of `form_kept` again.
fn form_restored(asked : Map[String, Json]) -> Json raise {
  guard asked.get("kept")
    is Some(Object({ "definition": definition, .. } as kept)) else {
    raise Unfit("There is no Form in what was kept.")
  }
  let (shape, said) = @forms.Definition::of_json(definition).opened()
  let form = @forms.Form::new(shape, levels=whole_or(kept, "levels", 3))
  if kept.get("parts") is Some(Array(parts)) {
    for part in parts {
      guard part is Object({ "name": String(name), "definition": other, .. }) else {
        raise Unfit("A Form beside the one that was kept can't be read.")
      }
      ignore(form.add_part(name, @forms.Definition::of_json(other)))
    }
  }
  sculpt.val = Some({
    form,
    pull: None,
    made: [],
    made_at: -1,
    beside: Map([]),
    brought: true,
  })
  form_told(
    report=match said {
      Some(text) => Json::string(text)
      None => Json::null()
    },
  )
}

///|
/// How the Form is now.
fn form_told(report~ : Json = Json::null()) -> Json {
  guard sculpt.val is Some(w) else {
    return Json::object({ "active": Json::boolean(false) })
  }
  let form = w.form
  let d = form.definition()
  let p = d.parameters
  let (undo, redo) = form.history()
  let out : Map[String, Json] = {
    "active": Json::boolean(true),
    "report": report,
    "kind": Json::string(p.kind),
    "dimensions": Json::array(
      [p.dimensions.0, p.dimensions.1, p.dimensions.2].map(x => Json::number(x)),
    ),
    "segments": whole_numbers([p.segments.0, p.segments.1, p.segments.2]),
    "radii": Json::array([p.radii.0, p.radii.1].map(x => Json::number(x))),
    "sculpted": Json::boolean(
      d.hierarchy is Some(_) || ((p.build() != d.cage) catch { _ => true }),
    ),
    "levels": whole(form.levels()),
    "undo": whole(undo),
    "redo": whole(redo),
    "preview": Json::boolean(form.has_preview()),
    "worked": Json::boolean(w.brought || undo > 0 || redo > 0),
    "revision": whole(form.revision()),
    "closed": Json::boolean(d.is_closed() catch { _ => false }),
    "result": Json::string(
      match d.result {
        Some(Solid) => "solid"
        Some(Surface) => "surface"
        None => "either"
      },
    ),
    "frozen": whole_numbers(d.frozen),
    "points": whole(form.points().length()),
    // One without points is no longer there; the numbers of the others stay.
    "faces": Json::array(form.faces().map(face => whole_numbers(face))),
    "refined": Json::boolean(d.hierarchy is Some(_)),
    // Points that follow from others, and can't be picked.
    "bound": whole_numbers(bound_points(form)),
    "creases": Json::array(
      d.cage.edge_creases.map(c => {
        Json::array([whole(c.a), whole(c.b), Json::number(c.sharpness)])
      }),
    ),
    "corners": Json::array(
      d.cage.vertex_creases.map(c => {
        Json::array([whole(c.vertex), Json::number(c.sharpness)])
      }),
    ),
    "openings": openings_told(d),
    "extruded": edges_told(form.extruded_edges()),
    "parts": Json::array(
      form
      .parts()
      .map(part => {
        Json::object({
          "id": whole(part.id),
          "name": Json::string(part.name),
          "openings": openings_told(part.definition),
        })
      }),
    ),
  }
  if d.symmetry is Some(symmetry) {
    let told : Map[String, Json] = Map([])
    if symmetry.own_plane() is Some(axis) {
      told["own"] = whole(axis)
    }
    if form.symmetry_plane() is Some((at, normal)) {
      told["plane"] = Json::array([point(at), point(normal)])
    }
    if form.symmetry_axis() is Some((at, way, sectors)) {
      told["axis"] = Json::array([point(at), point(way)])
      told["sectors"] = whole(sectors)
    }
    out["symmetry"] = Json::object(told)
  }
  Json::object(out)
}

///|
/// The finished bodies of the Form, with `tolerance`: how close they are, whether they are solid
/// and what there is to say of them.
fn form_checked(
  s : Session,
  w : Sculpt,
  asked : Map[String, Json],
) -> Json raise {
  let tolerance = match typed(asked, "tolerance") {
    text if text.trim() != "" => value_as(s, text, Length)
    _ => @formsteps.FINISH_TOLERANCE
  }
  guard tolerance >= 1.0e-6 && tolerance <= 1.0 else {
    raise Unfit("The tolerance is from 0.000001 to 1 mm.")
  }
  w.made = @formsteps.finish(w.form, tolerance~)
  w.made_at = w.form.revision()
  let bodies = w.made.map(one => {
    let told : Map[String, Json] = {
      "name": match one.name {
        Some(name) => Json::string(name)
        None => Json::null()
      },
      "solid": Json::boolean(one.made.solid),
      "deviation": Json::number(one.made.sampled_deviation),
      "patches": whole(one.made.root_surfaces),
      "faces": whole(one.made.body.faces.length()),
      "note": match one.note {
        Some(note) => Json::string(sentence(note))
        None => Json::null()
      },
    }
    try {
      let found = @tess.measure(one.made.body)
      told["min"] = point(found.min)
      told["max"] = point(found.max)
      told["area"] = Json::number(found.area)
      if one.made.solid {
        told["volume"] = Json::number(found.volume)
      }
    } catch {
      _ => ()
    }
    Json::object(told)
  })
  Json::object({
    "tolerance": Json::number(tolerance),
    "bodies": Json::array(bodies),
  })
}

///|
/// The finished bodies of the last check as a STEP file.
#export_name("form_step")
pub fn form_step() -> String {
  exported_size.val = 0
  try {
    guard sculpt.val is Some(w) &&
      !w.made.is_empty() &&
      w.made_at == w.form.revision() else {
      raise Unfit("The Form has changed. Check it again first.")
    }
    let parts = w.made.map(one => {
      @step.Part::new(one.name.unwrap_or("Form"), one.made.body)
    })
    let text = @step.write(parts) catch { e => raise Unfit(e.message()) }
    put(@utf8.encode(text))
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// Put the Form, or with `part` one of those beside it, in the memory for the page: a mesh as
/// `mesh` gives it, with the edges of the net on the surface; then how many points it has, whose
/// ends the edges are, the points of the net and those on the surface.
#export_name("form_drawn")
pub fn form_drawn(part : Int32) -> Int32 {
  guard sculpt.val is Some(w) else { return 0 }
  let (surface, points, on) = if part < 0 {
    let surface = w.form.surface()
    (surface, w.form.points(), surface.vertices)
  } else {
    let surface = match w.beside.get(part) {
      Some(known) => known
      None => {
        guard w.form.parts().iter().find_first(p => p.id == part) is Some(found) else {
          return 0
        }
        let made = @forms.Form::new(found.definition, levels=w.form.levels()).surface() catch {
          _ => return 0
        }
        w.beside[part] = made
        made
      }
    }
    (surface, [], [])
  }
  let mesh = surface.mesh
  // A point where faces meet is a vertex of each.
  let vertices : Array[(Int32, Int32)] = []
  let last = Array::make(mesh.positions.length(), -1)
  let corners = []
  for t, triangle in mesh.triangles {
    let face = mesh.tri_face[t].reinterpret_as_int()
    for p in [triangle.0, triangle.1, triangle.2] {
      let p = p.reinterpret_as_int()
      if last[p] < 0 || vertices[last[p]].1 != face {
        last[p] = vertices.length()
        vertices.push((p, face))
      }
      corners.push(last[p])
    }
  }
  let mut segments = 0
  for line in surface.boundaries {
    segments += Int32::max(line.1.length() - 1, 0)
  }
  let size = 12 +
    vertices.length() * 28 +
    corners.length() * 4 +
    segments * 28 +
    8 +
    surface.boundaries.length() * 8 +
    (points.length() + on.length()) * 12
  guard reserve(size) else { return 0 }
  let out = Writer::{ at: 0, }
  let put = (p : @values.Vec3) => {
    out.float(p.x)
    out.float(p.y)
    out.float(p.z)
  }
  out.int(vertices.length())
  out.int(corners.length() / 3)
  out.int(segments)
  for v in vertices {
    put(mesh.positions[v.0])
  }
  for v in vertices {
    put(mesh.normals[v.0])
  }
  for v in vertices {
    out.int(v.1)
  }
  for c in corners {
    out.int(c)
  }
  for line in surface.boundaries {
    for i in 1..<line.1.length() {
      put(line.1[i - 1])
      put(line.1[i])
    }
  }
  for e, line in surface.boundaries {
    for _ in 1..<line.1.length() {
      out.int(e)
    }
  }
  out.int(surface.boundaries.length())
  out.int(points.length())
  for line in surface.boundaries {
    out.int(line.0.0)
    out.int(line.0.1)
  }
  for p in points {
    put(p)
  }
  for p in on {
    put(p)
  }
  size
}
