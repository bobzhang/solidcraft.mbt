// What the Inspect commands say of the bodies, for the page.

///|
/// `{"command", ...}` with the command's own parameters, bodies by the titles they have in the
/// browser: `mass` (`bodies`), `part_properties` and `assembly_mass` (weighing.mbt), `interference` (`bodies`, `against`, `skip_within`) or
/// `clearance` (those and `clearance`, `min_volume`, `tolerance`, `nearest`). Or `{"error"}`.
/// `continuity`, `minimum_radius`, `isocurve` and `curvature_comb` take their faces and edges as
/// `{"body", "face"}` and `{"body", "edge"}`, by the numbers they have in `mesh`; see
/// inspecting_faces.mbt. `interference` and `clearance` also take `ignore_threads`, and
/// `interference` `threads_from_drill`; `threads` takes `bodies`; `overhang` takes `body`,
/// `direction` (three numbers), `angle` and `angle_tolerance_deg`. The others are in files of their
/// own: `hole_stacks` in holes.mbt, `compare` in comparing.mbt, `thickness` and `machinability` in
/// those of their names, `socket_reach` and `tolerance_stack` in fits.mbt, `parameter_sweep` and
/// `parameter_variants` in sweeps.mbt.
/// `not_final` lists the bodies asked about, or all, that lack a step of the design,
/// and `not_built` (`{"step", "why"}`) the steps that are not built, also beside an error.
#export_name("inspect")
pub fn inspect(asked : String) -> String {
  let answer = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(asked) is Object(fields) &&
      fields.get("command") is Some(String(command)) else {
      raise Unfit("`command` must say what to look at")
    }
    let answer = match command {
      "mass" => mass(s.model, fields)
      "part_properties" => part_properties(s, fields)
      "assembly_mass" => assembly_mass(s.model)
      "interference" => interference(s.model, fields)
      "clearance" => clearance(s.model, fields)
      "free_occurrences" => free_occurrences(s.model, fields)
      "sweep_clearance" => sweep_clearance(s.model, fields)
      "fastener_rationalize" => fastener_rationalize(s.model, fields)
      "continuity" => continuity(s, fields)
      "minimum_radius" => minimum_radius(s, fields)
      "isocurve" => isocurve(s, fields)
      "control_net" => control_nets(s, fields)
      "control_net_check" => control_net_check(s, fields)
      "curvature_comb" => curvature_comb(s, fields)
      "hole_stacks" => hole_stacks(s.model, fields)
      "holes" => hole_table(s.model, fields)
      "face_kernel_info" => face_kernel_info(s, fields)
      "surface_types" => surface_types(s)
      "compare" => compare(s, fields)
      "threads" => threads_listed(s.model, fields)
      "overhang" => overhang(s.model, fields)
      "thickness" => thickness(s.model, fields)
      "machinability" => machinability(s.model, fields)
      "socket_reach" => socket_reach(s.model, fields)
      "tolerance_stack" => tolerance_stack(s, fields)
      "drawn_lengths" => drawn_lengths(s)
      "parameter_sweep" => parameter_sweep(s.model, fields)
      "parameter_variants" => parameter_variants(s.model, fields)
      "silhouette" => silhouette(s, fields)
      "points" => place_points(s, fields)
      _ => raise Unfit("there is no such command: \{command}")
    }
    // Asked of one list against another, the bodies of both.
    let names = match (titles(fields, "bodies"), titles(fields, "against")) {
      (Some(a), Some(b)) if !a.is_empty() && !b.is_empty() => [..a, ..b]
      (Some(a), None) => a
      _ => []
    }
    let missing = @inspect.unfinished(s.model, names)
    if answer is Object(answer) && !missing.is_empty() {
      answer["not_final"] = reasons(missing)
    }
    answer
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  // Bodies such a step makes are not among those asked about.
  if session.val is Some(s) && answer is Object(answer) {
    let steps = @inspect.unbuilt(s.model)
    if !steps.is_empty() {
      answer["not_built"] = Json::array(
        steps.map(step => {
          "step": Json::string(step.0),
          "why": Json::string(sentence(step.1)),
        }),
      )
    }
  }
  answer.stringify()
}

///|
fn titles(
  fields : Map[String, Json],
  key : String,
) -> Array[String]? raise Unfit {
  match fields.get(key) {
    None | Some(Null) => None
    Some(Array(list)) =>
      Some(
        list.map(item => {
          guard item is String(name) else {
            raise Unfit("`\{key}` must be the names of bodies")
          }
          name
        }),
      )
    _ => raise Unfit("`\{key}` must be the names of bodies")
  }
}

///|
fn number_or(
  fields : Map[String, Json],
  key : String,
  usual : Double,
) -> Double raise Unfit {
  match fields.get(key) {
    None | Some(Null) => usual
    Some(Number(x, ..)) => x
    _ => raise Unfit("`\{key}` must be a number")
  }
}

///|
fn asked_bodies(fields : Map[String, Json]) -> @inspect.Among raise Unfit {
  {
    bodies: titles(fields, "bodies").unwrap_or([]),
    against: titles(fields, "against"),
    skip_within: match fields.get("skip_within") {
      None | Some(Null) => None
      Some(String("occurrence")) => Some(Occurrence)
      Some(String("component")) => Some(Component)
      _ => raise Unfit("`skip_within` must be occurrence or component")
    },
  }
}

///|
/// The bodies to compare. With `unchosen` nobody chose `bodies`, they are those in sight: the
/// envelopes of components are then left out, as they are where no bodies are named.
fn asked_among(
  model : @build.Model,
  fields : Map[String, Json],
) -> @inspect.Among raise {
  let among = asked_bodies(fields)
  if !flag_in(fields, "unchosen") || flag_in(fields, "envelopes") {
    return among
  }
  let made = model.envelopes()
  if made.is_empty() {
    return among
  }
  let boxes = Set::from_iter(
    model.bodies().iter().filter(b => made.contains(b.name)).map(b => b.title),
  )
  let bodies = among.bodies.filter(title => !boxes.contains(title))
  if bodies.is_empty() && !among.bodies.is_empty() {
    raise Unfit("Only envelopes of components are shown.")
  }
  { ..among, bodies, }
}

///|
fn point_json(p : @values.Vec3) -> Json {
  [p.x, p.y, p.z]
}

///|
fn reasons(list : Array[(String, String)]) -> Json {
  Json::array(
    list.map(item => {
      "body": Json::string(item.0),
      "why": Json::string(item.1),
    }),
  )
}

///|
fn mass(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let m = @inspect.masses(model, names=titles(fields, "bodies").unwrap_or([]))
  let rows = (t : Array[Array[Double]]) => {
    Json::array(t.map(row => Json::array(row.map(x => Json::number(x)))))
  }
  let answer : Map[String, Json] = {
    "volume": Json::number(m.volume),
    "mass": Json::number(m.mass),
    "center": point_json(m.centre),
    "skipped": reasons(m.skipped),
    "no_inertia": reasons(m.no_inertia),
  }
  if m.inertia is Some(inertia) {
    answer["inertia"] = rows(inertia)
  }
  if m.principal is Some((moments, axes)) {
    answer["principal_moments"] = Json::array(moments.map(x => Json::number(x)))
    answer["principal_axes"] = Json::array(axes.map(point_json))
  }
  answer["bodies"] = Json::array(
    m.bodies.map(b => {
      let body : Map[String, Json] = {
        "body": Json::string(b.title),
        "material": Json::string(b.material),
        "density": Json::number(b.density),
        "volume": Json::number(b.volume),
        "mass": Json::number(b.mass),
        "center": point_json(b.centre),
      }
      if b.inertia is Some(inertia) {
        body["inertia"] = rows(inertia)
      }
      Json::object(body)
    }),
  )
  Json::object(answer)
}

///|
fn overlap_json(o : @inspect.Overlap) -> Map[String, Json] {
  {
    "a": Json::string(o.a),
    "b": Json::string(o.b),
    "volume": Json::number(o.volume),
    "area": Json::number(o.area),
    "min": point_json(o.lo),
    "max": point_json(o.hi),
    "center": point_json(o.centre),
  }
}

///|
fn unchecked_json(list : Array[@inspect.Unchecked]) -> Json {
  Json::array(
    list.map(u => {
      let item : Map[String, Json] = {
        "a": Json::string(u.a),
        "why": Json::string(u.why),
      }
      if u.b is Some(b) {
        item["b"] = Json::string(b)
      }
      if u.distance is Some((distance, exact)) {
        item["distance"] = Json::number(distance)
        item["exact"] = Json::boolean(exact)
      }
      Json::object(item)
    }),
  )
}

///|
fn interference(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let found = @inspect.interference(
    model,
    among=asked_among(model, fields),
    threads={
      ignore: flag_in(fields, "ignore_threads"),
      from_drill: flag_in(fields, "threads_from_drill"),
    },
    envelopes=flag_in(fields, "envelopes"),
  )
  let overlaps = []
  for i, o in found.overlaps {
    let item = overlap_json(o)
    if found.intended[i] is Some(why) {
      item["intended"] = Json::string(why)
    }
    overlaps.push(Json::object(item))
  }
  let answer : Map[String, Json] = {
    "overlaps": Json::array(overlaps),
    "unchecked": unchecked_json(found.unchecked),
    "bodies": Json::number(found.bodies.to_double()),
    "pairs": Json::number(found.pairs.to_double()),
    "below": Json::number(found.below.to_double()),
    "left_out": Json::number(found.left_out.to_double()),
    "threads": threading_json(found.threads),
  }
  if found.note is Some(note) {
    answer["note"] = Json::string(note)
  }
  Json::object(answer)
}

///|
fn flag_in(fields : Map[String, Json], name : String) -> Bool raise {
  match fields.get(name) {
    None | Some(Null | False) => false
    Some(True) => true
    _ => raise Unfit("`\{name}` must be true or false")
  }
}

///|
/// The turns from which a cut thread makes comparing its body slow.
const LONG_THREAD : Double = 10.0

///|
/// `threads`: those on the bodies (`bodies`, or all), noted or cut (`modeled`), each running from
/// `start` to `end` along `axis` from `origin`. `unsure` lists the bodies that may have others.
/// `slow` is a sentence where long cut threads will make `interference` and `clearance` slow.
fn threads_listed(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  let asked = asked_bodies(fields).bodies
  let shown = model.bodies()
  for title in asked {
    if !shown.any(b => b.title == title) {
      raise Unfit("There is no body \{title}.")
    }
  }
  let threads = []
  let unsure = []
  let long = []
  for b in shown {
    if !asked.is_empty() && !asked.contains(b.title) {
      continue
    }
    for t in b.threads {
      let item : Map[String, Json] = {
        "body": Json::string(b.title),
        "feature": Json::number(t.feature.to_double()),
        "thread": Json::string(t.designation),
        "series": Json::string(t.series.name()),
        "major": Json::number(t.major),
        "radius": Json::number(t.crest),
        "pitch": Json::number(t.pitch),
        "starts": Json::number(t.starts.to_double()),
        "hand": hand_json(t.hand),
        "internal": Json::boolean(t.internal),
        "modeled": Json::boolean(t.modeled),
        "origin": point_json(t.origin),
        "axis": point_json(t.axis),
        "start": Json::number(t.start),
        "end": Json::number(t.end),
      }
      if t.class is Some(class) {
        item["class"] = Json::string(class)
      }
      threads.push(Json::object(item))
    }
    if b.threads
      .iter()
      .any(t => t.modeled && t.end - t.start >= LONG_THREAD * t.pitch) {
      long.push(b.title)
    }
    if b.threads_doubt is Some(why) {
      unsure.push(
        Json::object({ "body": Json::string(b.title), "why": Json::string(why) }),
      )
    }
  }
  let answer : Map[String, Json] = {
    "threads": Json::array(threads),
    "unsure": Json::array(unsure),
  }
  if !long.is_empty() {
    answer["slow"] = Json::string(
      "Comparing bodies with long cut threads can take a minute or more: \{long.join(", ")}.",
    )
  }
  Json::object(answer)
}

///|
fn hand_json(hand : @build.Hand) -> Json {
  Json::string(
    match hand {
      RightHand => "right"
      LeftHand => "left"
      BothHands => "both"
    },
  )
}

///|
/// What threads say of the pairs found: `engaged` (a screw in a hole tapped with its thread),
/// `wrong_hand` (all but the hand agrees), `assumed` (a screw in a plain hole of its drill's size)
/// and `unsure` (a thread not known here may explain the pair).
fn threading_json(found : @inspect.Threading) -> Json {
  {
    "engaged": Json::array(
      found.engaged.map(e => {
        "screw": Json::string(e.screw),
        "hole": Json::string(e.hole),
        "thread": Json::string(e.designation),
        "length": Json::number(e.length),
      }),
    ),
    "wrong_hand": Json::array(
      found.wrong_hand.map(e => {
        "screw": Json::string(e.screw),
        "hole": Json::string(e.hole),
        "thread": Json::string(e.designation),
        "screw_hand": hand_json(e.screw_hand),
        "hole_hand": hand_json(e.hole_hand),
        "length": Json::number(e.length),
      }),
    ),
    "assumed": Json::array(
      found.assumed.map(e => {
        "screw": Json::string(e.screw),
        "hole": Json::string(e.hole),
        "thread": Json::string(e.designation),
        "diameter": Json::number(e.diameter),
        "drills": Json::array([
          Json::number(e.drills.0),
          Json::number(e.drills.1),
        ]),
        "length": Json::number(e.length),
        "volume": Json::number(e.volume),
      }),
    ),
    "unsure": Json::array(
      found.unsure.map(u => {
        "a": Json::string(u.0),
        "b": Json::string(u.1),
        "why": Json::string(u.2),
      }),
    ),
  }
}

///|
/// The pairs of bodies from which measuring them all is said to take long.
const MANY_PAIRS : Int32 = 1000

///|
/// With `estimate` only how many `pairs` there are to measure, at least, and `slow`, a sentence
/// where those are many.
fn clearance(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let nearest = number_or(fields, "nearest", 0.0)
  guard nearest >= 0.0 && nearest <= 1000.0 else {
    raise Unfit("`nearest` must be a number from 0 to 1000")
  }
  if flag_in(fields, "estimate") {
    let pairs = @inspect.clearance_pairs(
      model,
      among=asked_among(model, fields),
      gap=number_or(fields, "clearance", 0.0),
      nearest=nearest.to_int(),
      envelopes=flag_in(fields, "envelopes"),
    )
    let answer : Map[String, Json] = {
      "pairs": Json::number(pairs.to_double()),
    }
    if pairs >= MANY_PAIRS {
      answer["slow"] = Json::string(
        "At least \{pairs} pairs of bodies have to be measured: that can take minutes. You can stop it.",
      )
    }
    return Json::object(answer)
  }
  let found = @inspect.clearance(
    model,
    among=asked_among(model, fields),
    gap=number_or(fields, "clearance", 0.0),
    least=number_or(fields, "min_volume", 0.01),
    touching=number_or(fields, "tolerance", 1.0e-6),
    nearest=nearest.to_int(),
    ignore_threads=flag_in(fields, "ignore_threads"),
    envelopes=flag_in(fields, "envelopes"),
  )
  let answer : Map[String, Json] = {
    "overlaps": Json::array(
      found.overlaps.map(o => Json::object(overlap_json(o))),
    ),
    "near": Json::array(
      found.near.map(n => {
        "a": Json::string(n.a),
        "b": Json::string(n.b),
        "distance": Json::number(n.distance),
        "from": point_json(n.from),
        "to": point_json(n.to),
        "overlap": Json::number(n.overlap),
        "exact": Json::boolean(n.exact),
      }),
    ),
    "intended": Json::array(
      found.intended.map(i => {
        let item : Map[String, Json] = {
          "a": Json::string(i.a),
          "b": Json::string(i.b),
          "why": Json::string(i.why),
        }
        if i.volume is Some(volume) {
          item["volume"] = Json::number(volume)
        }
        if i.distance is Some(distance) {
          item["distance"] = Json::number(distance)
        }
        Json::object(item)
      }),
    ),
    "nearest": Json::array(
      found.nearest.map(list => {
        "body": Json::string(list.0),
        "to": Json::array(
          list.1.map(n => {
            "body": Json::string(n.0),
            "distance": Json::number(n.1),
          }),
        ),
      }),
    ),
    "unchecked": unchecked_json(found.unchecked),
    "bodies": Json::number(found.bodies.to_double()),
    "pairs": Json::number(found.pairs.to_double()),
    "threads": threading_json(found.threads),
    "left_out": Json::number(found.left_out.to_double()),
  }
  if found.note is Some(note) {
    answer["note"] = Json::string(note)
  }
  Json::object(answer)
}

///|
fn overhang(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let direction = match fields.get("direction") {
    None | Some(Null) => @values.vec3(0.0, 0.0, 1.0)
    Some([Number(x, ..), Number(y, ..), Number(z, ..)]) => @values.vec3(x, y, z)
    _ => raise Unfit("`direction` must be three numbers")
  }
  let body = match fields.get("body") {
    None | Some(Null) => None
    Some(String(title)) => Some(title)
    _ => raise Unfit("`body` must be the name of a body")
  }
  let found = @inspect.overhangs(
    model,
    body?,
    direction~,
    angle=number_or(fields, "angle", 45.0),
    tolerance=number_or(fields, "angle_tolerance_deg", 0.0),
  )
  let answer : Map[String, Json] = {
    "direction": point_json(found.direction),
    "angle_limit": Json::number(found.limit()),
    "area": Json::number(found.area),
    "faces": Json::array(
      found.faces.map(f => {
        "body": Json::string(f.0),
        "face": Json::number(f.1.face.to_double()),
        "area": Json::number(f.1.area),
        "steepest_angle": Json::number(f.1.steepest),
        "steepest_at": point_json(f.1.steepest_at),
        "lowest_at": point_json(f.1.lowest_at),
      }),
    ),
    // The numbers above are complete only when this list is empty.
    "unchecked": Json::array(
      found.unchecked.map(u => {
        let item : Map[String, Json] = {
          "body": Json::string(u.0),
          "why": Json::string(u.2),
        }
        if u.1 is Some(face) {
          item["face"] = Json::number(face.to_double())
        }
        Json::object(item)
      }),
    ),
  }
  if found.plate is Some(plate) {
    answer["plate"] = Json::number(plate)
  }
  Json::object(answer)
}
