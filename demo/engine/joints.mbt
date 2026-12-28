// Joints for the page (parts/joints.js): what a click means as a side of a joint, the list of
// joints and how the parts stand by them, and the changes. Lengths go as typed or in mm, angles
// in degrees.

///|
/// The reason of a joint that can't be made or moved, for a person.
fn unjointed(e : Error) -> Error {
  match e {
    @joints.NotCovered(why) => Unfit("This port can't do that yet: \{why}.")
    @joints.Invalid(why) | @joints.Expression(why) => Unfit(sentence(why))
    @joints.Unknown(what) => Unfit("There is no \{what}.")
    e => e
  }
}

///|
/// A question about the open design's joints; its answer, or `{"error": …}`.
fn jointed(ask : (Session) -> Json raise) -> String {
  let answer = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    ask(s)
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// A change of joints at the end of the history, one step for undo: what the page should say of it,
/// or why not.
fn joint_change(act : (Session) -> Json raise) -> String {
  let mut said = Json::null()
  let mut looked_at = None
  let why = changed(
    s => {
      looked_at = Some(s.model.marker())
      s.model.set_marker(s.model.features().length())
      said = act(s)
    },
    solve=false,
  )
  if why == "" {
    said.stringify()
  } else {
    // Refused, the page stays where it was in the history.
    if looked_at is Some(at) && session.val is Some(s) {
      s.model.set_marker(at)
    }
    Json::object({ "error": Json::string(why) }).stringify()
  }
}

///|
/// The same only for the page to show, until `untry`.
fn joint_try(act : (Session) -> Unit raise) -> String {
  tried(
    s => {
      s.model.set_marker(s.model.features().length())
      act(s)
    },
    solve=false,
  )
}

///|
/// The part a body stands for where only its occurrence tells: 0 for the design's own bodies.
fn part_of(b : @build.Shown) -> UInt64 raise Unfit {
  match b.path {
    [] => 0
    [occurrence] => occurrence
    _ =>
      raise Unfit(
        "This port can't do that yet: this with a part inside a component.",
      )
  }
}

///|
/// What a click is as a side: the part, by the occurrences it is placed through, and its place
/// on it.
fn side_pick(
  s : Session,
  picked : Json?,
) -> (Array[UInt64], @build.PartPick, String) raise {
  let (b, brep) = body_of(s, picked)
  let path = b.path
  guard picked is Some(Object(hit)) && vec(hit.get("point")) is Some(at) else {
    raise Unfit("Click a face or an edge of a part.")
  }
  let face = match hit.get("face") {
    Some(Number(i, ..)) => brep.faces.get(i.to_int())
    _ => None
  }
  if hit.get("edge") is Some(Number(i, ..)) &&
    brep.edges.get(i.to_int()) is Some(edge) {
    match edge.curve {
      Circle(frame~, ..) =>
        return (path, OnCircle(frame.origin, z=None, x=None), "a round edge")
      Line(..) => {
        let from = brep.vertices[edge.vertices.0].point
        let to = brep.vertices[edge.vertices.1].point
        let on = if hit.get("face") is Some(Number(f, ..)) &&
          edge.uses.iter().any(u => u.face == f.to_int()) &&
          face is Some({ surface: Plane(..) | PlaneThrough(..), .. }) {
          Some(on_plane(face, at))
        } else {
          None
        }
        // Near an end it is that corner.
        let long = (to - from).len()
        let corner = if (at - from).len() < long / 6.0 {
          Some(from)
        } else if (at - to).len() < long / 6.0 {
          Some(to)
        } else {
          None
        }
        return (
          path,
          OnEdge((from + to).scale(0.5), on~, corner~, z=None),
          if corner is Some(_) {
            "a corner"
          } else {
            "an edge"
          },
        )
      }
      _ => ()
    }
  }
  match face {
    Some({ surface: Plane(..) | PlaneThrough(..), .. }) =>
      (path, OnFace(on_plane(face, at), x=None), "a flat face")
    Some({ surface: Cylinder(..) | Cone(..), .. }) =>
      (path, OnFace(at, x=None), "a round face")
    Some(_) =>
      raise Unfit(
        "This port can't do that yet: a joint on a curved face that isn't round.",
      )
    None => raise Unfit("Click a face or an edge of a part.")
  }
}

///|
/// The point of a flat face's plane under a point of its mesh.
fn on_plane(face : @brep.Face?, at : @values.Vec3) -> @values.Vec3 {
  let (origin, u, v) = match face {
    Some({ surface: Plane(origin~, u_axis~, v_axis~), .. }) =>
      (origin, u_axis, v_axis)
    Some({ surface: PlaneThrough(origin~, u_point~, v_point~), .. }) =>
      (origin, u_point - origin, v_point - origin)
    _ => return at
  }
  let n = cross(u, v)
  at - n.scale(dot(at - origin, n) / dot(n, n))
}

///|
/// The named origin a side stands for, `{"named": name}`, where it is one.
fn named_side(s : Session, picked : Json?) -> @joints.Origin? raise {
  guard picked is Some(Object({ "named": String(name), .. })) else {
    return None
  }
  let all = s.model.joint_origins() catch { e => raise unjointed(e) }
  guard all.iter().find_first(o => o.name == name) is Some(o) else {
    raise Unfit("There is no joint origin named \{name}.")
  }
  Some(o.origin)
}

///|
/// The origin a click is kept as, or the named one asked for.
fn side_of(
  s : Session,
  picked : Json?,
  constraint : Bool,
) -> @joints.Origin raise {
  if named_side(s, picked) is Some(origin) {
    return origin
  }
  let (path, pick, _) = side_pick(s, picked)
  let pick : @build.JointPick = match path {
    [] => Geometry(0, pick)
    [occurrence] => Geometry(occurrence, pick)
    _ => OnCopy(path, pick)
  }
  try {
    if constraint {
      s.model.constraint_side(pick)
    } else {
      s.model.joint_side(pick)
    }
  } catch {
    e => raise unjointed(e)
  }
}

///|
/// Where a click would hold a joint: `at` and the way out of the part, in the world, with the
/// words for it; or `{"error": …}`.
#export_name("joint_side")
pub fn joint_side(picked : String) -> String {
  jointed(s => {
    let picked = @json.parse(picked)
    let o = side_of(s, Some(picked), false)
    let (path, what) = if picked is Object({ "named": String(name), .. }) {
      (if o.occurrence == 0 { [] } else { [..o.inside, o.occurrence] }, name)
    } else {
      let (path, _, what) = side_pick(s, Some(picked))
      (path, what)
    }
    try {
      let setting = s.model.joint_setting()
      let m = setting.world(o.occurrence).times(setting.origin_frame(o))
      Json::object({
        "at": point(m.axis(3)),
        "out": point(m.axis(2)),
        "what": Json::string(what),
        "part": Json::string(copy_name(setting, path)),
        // The part by the occurrences it is placed through: two copies are two parts.
        "path": Json::array(path.map(whole_id)),
      })
    } catch {
      e => raise unjointed(e)
    }
  })
}

///|
fn part_name(setting : @joints.Setting, occurrence : UInt64) -> String {
  match setting.parts.iter().find_first(p => p.id == occurrence) {
    Some(p) => p.name
    None => "the design itself"
  }
}

///|
fn whole_id(id : UInt64) -> Json {
  Json::number(id.to_double())
}

///|
/// The part at the end of `path`, with the occurrences it is in where those are there more than
/// once: "Arm:1 in Unit:2". An occurrence alone is the first copy of what it is in.
fn copy_name(setting : @joints.Setting, path : Array[UInt64]) -> String {
  let find = (id : UInt64) => setting.parts.iter().find_first(p => p.id == id)
  let path = path.copy()
  while path.get(0) is Some(top) &&
        find(top) is Some({ parent, .. }) &&
        parent != 0 &&
        path.length() < 100 &&
        setting.parts.iter().find_first(p => p.component == parent)
        is Some(above) {
    path.insert(0, above.id)
  }
  let mut name = part_name(setting, path.last().unwrap_or(0))
  for i = path.length() - 2; i >= 0; i = i - 1 {
    if find(path[i]) is Some(above) &&
      setting.parts.iter().filter(p => p.component == above.component).count() >
      1 {
      name = "\{name} in \{above.name}"
    }
  }
  name
}

///|
/// The named origins as `{"all": [{name, part, frame, at, problem}]}`: whether robot exports write
/// it as a frame, and where it is in the world, or why that can't be told.
#export_name("joint_origins")
pub fn joint_origins() -> String {
  jointed(s => {
    try {
      let setting = s.model.joint_setting()
      let all = s.model.joint_origins()
      let rows = all.map(o => {
        let place = o.origin
        let row : Map[String, Json] = {
          "name": Json::string(o.name),
          "frame": Json::boolean(o.export_frame),
          "part": Json::string(
            copy_name(
              setting,
              if place.occurrence == 0 {
                []
              } else {
                [..place.inside, place.occurrence]
              },
            ),
          ),
        }
        try {
          let m = setting
            .world(place.occurrence)
            .times(setting.origin_frame(place))
          row["at"] = point(m.axis(3))
        } catch {
          e => row["problem"] = Json::string(sentence(e.message()))
        }
        Json::object(row)
      })
      { "all": Json::array(rows) }
    } catch {
      e => raise unjointed(e)
    }
  })
}

///|
/// Changes the named origins: `{"act": "name", "side", "name"}` keeps a side under a name and
/// answers `{name}`; `{"act": "frame", "name", "on"}`; `{"act": "delete", "name"}`.
#export_name("joint_origin")
pub fn joint_origin(text : String) -> String {
  joint_change(s => {
    guard @json.parse(text) is Object({ "act": String(act), .. } as asked) else {
      raise Unfit("The tool gave no change.")
    }
    let name = text_of(asked.get("name"))
    try {
      match act {
        "name" => {
          let made = s.model.name_joint_origin(
            side_of(s, asked.get("side"), false),
            name?=if name.trim() == "" { None } else { Some(name) },
          )
          { "name": Json::string(made) }
        }
        "frame" => {
          s.model.frame_joint_origin(name, asked.get("on") is Some(True))
          Json::object({})
        }
        "delete" => {
          s.model.delete_joint_origins([name])
          Json::object({})
        }
        _ => raise Unfit("There is no such change of a joint origin.")
      }
    } catch {
      e => raise unjointed(e)
    }
  })
}

///|
/// The rules that two clicks fit, the likeliest first.
#export_name("joint_rules")
pub fn joint_rules(a : String, b : String) -> String {
  jointed(s => {
    let a = side_of(s, Some(@json.parse(a)), true)
    let b = side_of(s, Some(@json.parse(b)), true)
    let rules = @joints.constraints_fitting(a, b) catch {
      e => raise unjointed(e)
    }
    { "rules": Json::array(rules.map(r => Json::string(r.name()))) }
  })
}

///|
/// Text the person typed, where there is any.
fn entry(asked : Map[String, Json], name : String) -> String? {
  match asked.get(name) {
    Some(String(t)) if t.trim() != "" => Some(t)
    _ => None
  }
}

///|
/// Makes the joint `text` describes: `a` and `b` as clicked, its `kind` or its `rule`, and what
/// was typed.
fn make_joint(s : Session, text : String) -> Json raise {
  guard @json.parse(text) is Object(asked) else {
    raise Unfit("The tool gave no joint.")
  }
  let rule = match asked.get("rule") {
    Some(String(r)) => @joints.Constraint::parse(r)
    _ => None
  }
  let a = side_of(s, asked.get("a"), rule is Some(_))
  let b = side_of(s, asked.get("b"), rule is Some(_))
  let made = try {
    if rule is Some(rule) {
      s.model.constrain({
        ..@joints.NewConstraint::new(rule, a, b),
        name: entry(asked, "name"),
        offset: entry(asked, "offset"),
        angle: entry(asked, "angle"),
        flip: asked.get("flip") is Some(True),
      })
    } else {
      guard asked.get("kind") is Some(String(kind)) &&
        @joints.Kind::parse(kind) is Some(kind) else {
        raise @joints.JointError::Invalid("Choose what the joint lets move.")
      }
      if asked.get("still") is Some(True) {
        if !(a.inside.is_empty() && b.inside.is_empty()) {
          raise @joints.NotCovered(
            "leaving a part where it is in a component that is there more than once",
          )
        }
        // The place it turns about: the round one of the two, otherwise the second.
        let round = side => {
          let picked = asked.get(side)
          !(picked is Some(Object({ "named": String(_), .. }))) &&
          side_pick(s, picked).2 is ("a round edge" | "a round face")
        }
        s.model.create_joint_as_built(
          kind,
          a.occurrence,
          b.occurrence,
          at=if round("a") && !round("b") { a } else { b },
          name?=entry(asked, "name"),
        )
      } else {
        s.model.create_joint({
          ..@joints.NewJoint::new(kind, a, b),
          name: entry(asked, "name"),
          offset: entry(asked, "offset"),
          angle: entry(asked, "angle"),
          flip: asked.get("flip") is Some(True),
        })
      }
    }
  } catch {
    e => raise unjointed(e)
  }
  joint_told(s, made.joint, made.warnings)
}

///|
/// What is told of a joint made or changed, and whether a link's update may put it elsewhere.
fn joint_told(s : Session, joint : UInt64, warnings : Array[String]) -> Json {
  let warnings = [..warnings, ..@components.numbered_face_notes(s.model, joint)]
  {
    "joint": Json::number(joint.to_double()),
    "notes": Json::array(warnings.map(w => Json::string(sentence(w)))),
  }
}

///|
#export_name("joint_make")
pub fn joint_make(text : String) -> String {
  joint_change(s => make_joint(s, text))
}

///|
#export_name("joint_try_make")
pub fn joint_try_make(text : String) -> String {
  joint_try(s => make_joint(s, text) |> ignore)
}

///|
/// Moves the parts along value `index` of a joint.
fn drive(
  s : Session,
  id : Double,
  index : Int32,
  to : String,
) -> @joints.Moved raise {
  s.model.drive_joint(id.to_uint64(), Index(index, to)) catch {
    e => raise unjointed(e)
  }
}

///|
/// What stopped a drive, in words.
fn stopped(moved : @joints.Moved) -> Array[Json] {
  let said = []
  let say = (text : String) => {
    let text = match text.find(" (joint.") {
      Some(at) => text[:at].to_owned()
      None => text
    }
    let text = sentence(text)
    if !said.contains(text) {
      said.push(text)
    }
  }
  if moved.held.is_empty() {
    moved.warnings.each(say)
  }
  moved.held.each(h => say(h.why))
  if moved.reason is Some(why) {
    say(why)
  }
  said.map(text => Json::string(text))
}

///|
/// Without the digits that only rounding made.
fn in_short(value : Double) -> Double {
  (value * 1.0e6).round() / 1.0e6 + 0.0
}

///|
#export_name("joint_drive")
pub fn joint_drive(id : Double, index : Int32, to : String) -> String {
  joint_change(s => {
    let moved = drive(s, id, index, to)
    { "joint": Json::number(id), "notes": Json::array(stopped(moved)) }
  })
}

///|
#export_name("joint_try_drive")
pub fn joint_try_drive(id : Double, index : Int32, to : String) -> String {
  joint_try(s => drive(s, id, index, to) |> ignore)
}

///|
/// Sets both limits of a value, or takes them away when both are "".
#export_name("joint_limit")
pub fn joint_limit(
  id : Double,
  index : Int32,
  from : String,
  to : String,
) -> String {
  joint_change(s => {
    let limits = if from == "" && to == "" {
      None
    } else if from == "" || to == "" {
      raise Unfit("A limit needs both ends.")
    } else {
      Some((from, to))
    }
    let made = s.model.limit_joint(id.to_uint64(), index, limits) catch {
      e => raise unjointed(e)
    }
    joint_told(s, made.joint, made.warnings)
  })
}

///|
/// Changes what `text` gives of a joint: `name`, `kind`, `rule`, `offset`, `angle`, `flip`,
/// `suppressed`, and a new side `a` or `b`.
#export_name("joint_edit")
pub fn joint_edit(id : Double, text : String) -> String {
  joint_change(s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("The tool gave no change.")
    }
    let id = id.to_uint64()
    let flag = (name : String) => {
      match asked.get(name) {
        Some(True) => Some(true)
        Some(False) => Some(false)
        _ => None
      }
    }
    let side = (name : String) => {
      match asked.get(name) {
        Some(Object(_)) => Some(side_of(s, asked.get(name), false))
        _ => None
      }
    }
    let rule = match asked.get("rule") {
      Some(String(r)) => @joints.Constraint::parse(r)
      _ => None
    }
    let kind = match asked.get("kind") {
      Some(String(k)) => @joints.Kind::parse(k)
      _ => None
    }
    let (a, b) = (side("a"), side("b"))
    let made = try {
      if rule is Some(_) {
        s.model.edit_constraint(id, {
          ..@joints.ConstraintChange::none(),
          rule,
          name: entry(asked, "name"),
          offset: entry(asked, "offset"),
          angle: entry(asked, "angle"),
        })
      } else {
        s.model.edit_joint(id, {
          ..@joints.Change::none(),
          kind,
          a,
          b,
          name: entry(asked, "name"),
          offset: entry(asked, "offset"),
          angle: entry(asked, "angle"),
          flip: flag("flip"),
          suppressed: flag("suppressed"),
        })
      }
    } catch {
      e => raise unjointed(e)
    }
    joint_told(s, made.joint, made.warnings)
  })
}

///|
#export_name("joint_delete")
pub fn joint_delete(id : Double) -> String {
  joint_change(s => {
    (s.model.delete_joints([id.to_uint64()]) |> ignore) catch {
      e => raise unjointed(e)
    }
    Json::object(Map([]))
  })
}

///|
/// The joints with their values, the sides that hold them, what doesn't hold, and the freedom
/// each part has left.
#export_name("joint_list")
pub fn joint_list() -> String {
  jointed(s => {
    let assembly = s.model.joints() catch { e => raise unjointed(e) }
    if assembly.joints.is_empty() && assembly.rigid_groups.is_empty() {
      return { "joints": [], "links": [], "groups": [] }
    }
    // The joints are listed even where they can't be solved.
    let mut note : Json = Json::null()
    let found = try {
      let setting = s.model.joint_setting()
      Some((setting, setting.solve(assembly)))
    } catch {
      e => {
        note = Json::string(reason(unjointed(e)))
        None
      }
    }
    let part = (o : @joints.Origin) => {
      match found {
        Some((setting, _)) => copy_name(setting, [o.occurrence, ..o.inside])
        None => ""
      }
    }
    let at = assembly.joint_values()
    let joints = assembly.joints.map(j => {
      // With what they follow.
      let now = at.get(j.id).unwrap_or(j.values)
      let values = Array::makei(j.kind.count(), i => {
        let turn = j.kind.is_angle(i)
        let shown = (v : Double) => {
          Json::number(in_short(if turn { v * 180.0 / @math.PI } else { v }))
        }
        let (low, high) = match j.limits.get(i) {
          Some(Some((low, high))) => (shown(low), shown(high))
          _ => (Json::null(), Json::null())
        }
        Json::object({
          "name": Json::string(j.kind.dofs()[i]),
          "turn": Json::boolean(turn),
          "value": shown(now.get(i).unwrap_or(0.0)),
          "low": low,
          "high": high,
        })
      })
      let out : Map[String, Json] = {
        "id": Json::number(j.id.to_double()),
        "name": Json::string(j.name),
        "kind": Json::string(j.kind.name()),
        "suppressed": Json::boolean(j.suppressed),
        "flip": Json::boolean(j.flip),
        "offset": Json::string(
          j.exprs.offset.unwrap_or("\{in_short(j.offset)} mm"),
        ),
        "angle": Json::string(
          j.exprs.angle.unwrap_or("\{in_short(j.angle * 180.0 / @math.PI)} deg"),
        ),
        "a": Json::string(part(j.a)),
        "b": Json::string(part(j.b)),
        "values": Json::array(values),
      }
      if j.constraint is Some(rule) {
        out["rule"] = Json::string(rule.name())
      }
      if found is Some((_, solution)) {
        for all in [solution.errors, solution.conflicts] {
          if all.iter().find_first(r => r.joint == j.id) is Some(r) &&
            !out.contains("problem") {
            out["problem"] = Json::string(sentence(r.why))
          }
        }
        if solution.loops.iter().find_first(l => l.joint == j.id) is Some(l) {
          out["problem"] = Json::string(sentence(l.message))
        }
      }
      Json::object(out)
    })
    let free = match found {
      Some((setting, solution)) =>
        solution.dof
        .to_array()
        .filter(d => d.0 != 0)
        .map(d => {
          Json::object({
            "part": Json::string(part_name(setting, d.0)),
            "free": whole(d.1),
          })
        })
      None => []
    }
    let (links, groups) = together(assembly, found.map(f => f.0))
    {
      "joints": Json::array(joints),
      "links": links,
      "groups": groups,
      "free": Json::array(free),
      "note": note,
    }
  })
}

///|
/// A number as typed, with the arithmetic of a formula but no parameters.
fn plain_number(text : String?) -> Double raise Unfit {
  guard text is Some(text) else { raise Unfit("Give the ratio.") }
  @expr.eval_with(text, _ => raise @expr.ExprError("")).v catch {
    _ => raise Unfit("The ratio is a number, such as 2 or -1/3.")
  }
}

///|
/// The size of a gear, a pinion or a screw: typed, or the round face that was clicked.
fn coupling_size(s : Session, given : Json?) -> @joints.Size raise {
  match given {
    Some(String(text)) if text.trim() != "" => Expression(text)
    Some(Object(hit) as picked) => {
      let (b, brep) = body_of(s, Some(picked))
      guard vec(hit.get("point")) is Some(at) &&
        hit.get("face") is Some(Number(i, ..)) &&
        brep.faces.get(i.to_int())
        is Some({ surface: Cylinder(..) | Cone(..), .. }) else {
        raise Unfit("Click a round face.")
      }
      s.model.round_size(part_of(b), at) catch {
        e => raise unjointed(e)
      }
    }
    _ => raise Unfit("Give the size, or click a round face for it.")
  }
}

///|
/// What a cam is asked with: `outline`, a sketch's id or a click on an edge of the cam, `follower`,
/// `ra`, a roller's radius, `tip`, a click on what touches the cam, and `reverse`.
fn cam_asked(
  s : Session,
  asked : Map[String, Json],
) -> @joints.NewCoupling raise {
  let profile = match asked.get("outline") {
    Some(Number(id, ..)) =>
      s.model.cam_sketch(id.to_uint64()) catch {
        e => raise unjointed(e)
      }
    Some(Object({ "edge": Number(i, ..), .. }) as picked) => {
      let (b, brep) = body_of(s, Some(picked))
      guard brep.edges.get(i.to_int()) is Some(edge) else {
        raise Unfit("Click an edge of the cam.")
      }
      let on = @tess.curve_points(edge.parameters(), edge.interval, {
        chord: 0.1,
        angle: Some(0.5),
      })
      // The middle of a straight edge has no point of its own.
      let at = match on {
        [a, b] => (a + b).scale(0.5)
        _ => on[on.length() / 2]
      }
      s.model.cam_edges(part_of(b), [at]) catch {
        e => raise unjointed(e)
      }
    }
    _ => raise Unfit("Choose the cam's sketch, or click an edge of the cam.")
  }
  let follower : @joints.Follower = match asked.get("follower") {
    Some(String("roller")) => Roller(coupling_size(s, asked.get("ra")))
    Some(String("flat")) => Flat
    _ => Knife
  }
  let tip = match asked.get("tip") {
    Some(Object(_) as picked) => Some(side_of(s, Some(picked), false))
    _ => None
  }
  Cam(
    profile=Some(profile),
    follower=Some(follower),
    tip~,
    flip=Some(asked.get("reverse") is Some(True)),
  )
}

///|
/// Makes two joints move together: `what` is `link`, `gears`, `rack`, `screw` or `cam`, with the
/// joints `a` and `b` by their ids.
fn couple(s : Session, text : String) -> Json raise {
  guard @json.parse(text)
    is Object({ "a": Number(a, ..), "b": Number(b, ..), .. } as asked) else {
    raise Unfit("Choose both joints.")
  }
  let (a, b) = (a.to_uint64(), b.to_uint64())
  let index = (name : String) => {
    match asked.get(name) {
      Some(Number(i, ..)) => i.to_int()
      _ => 0
    }
  }
  let size = (name : String) => Some(coupling_size(s, asked.get(name)))
  let coupling : @joints.NewCoupling? = match asked.get("what") {
    Some(String("gears")) =>
      Some(
        Gears(
          ra=size("ra"),
          rb=size("rb"),
          internal=asked.get("internal") is Some(True),
        ),
      )
    Some(String("rack")) => Some(Rack(radius=size("ra")))
    Some(String("screw")) => Some(Thread(pitch=size("ra")))
    Some(String("cam")) => Some(cam_asked(s, asked))
    _ => None
  }
  let made = try {
    match coupling {
      Some(coupling) =>
        s.model.couple_joints(
          a,
          b,
          coupling,
          reverse=asked.get("reverse") is Some(True),
        )
      None =>
        s.model.link_joints(
          (a, index("ia")),
          (b, index("ib")),
          plain_number(entry(asked, "ratio")),
          offset?=entry(asked, "offset"),
        )
    }
  } catch {
    e => raise unjointed(e)
  }
  let notes = made.placed.solution.loops.map(l => {
    Json::string(sentence(l.message))
  })
  if made.ride is Some({ travel: Some((lo, hi)), .. }) {
    let turns = made.placed.written.assembly.joint(b)
      is Some({ kind: Revolute, .. })
    let unit = if turns { "deg" } else { "mm" }
    notes.push(
      Json::string(
        "Over a turn of the cam it goes from \{in_short(lo)} to \{in_short(hi)} \{unit}.",
      ),
    )
  }
  { "ratio": Json::number(in_short(made.ratio)), "notes": Json::array(notes) }
}

///|
#export_name("joint_couple")
pub fn joint_couple(text : String) -> String {
  joint_change(s => couple(s, text))
}

///|
#export_name("joint_try_couple")
pub fn joint_try_couple(text : String) -> String {
  joint_try(s => couple(s, text) |> ignore)
}

///|
/// Lets the two joints of link `index` move apart again.
#export_name("joint_uncouple")
pub fn joint_uncouple(index : Int32) -> String {
  joint_change(s => {
    (s.model.delete_link(index) |> ignore) catch {
      e => raise unjointed(e)
    }
    Json::object(Map([]))
  })
}

///|
/// Holds the parts of the picked bodies together as they stand.
#export_name("joint_group")
pub fn joint_group(picked : String) -> String {
  joint_change(s => {
    guard @json.parse(picked) is Array(keys) else {
      raise Unfit("Click the parts to hold together.")
    }
    let parts = []
    for key in keys {
      guard s.shown.iter().find_first(b => Json::string(b.key) == key)
        is Some(b) else {
        raise Unfit("The picked body is not there any more.")
      }
      let part = part_of(b)
      if !parts.contains(part) {
        parts.push(part)
      }
    }
    if parts.length() < 2 {
      raise Unfit("Click at least two parts.")
    }
    (s.model.group_rigidly(parts) |> ignore) catch {
      e => raise unjointed(e)
    }
    Json::object(Map([]))
  })
}

///|
/// What holds joints or parts together besides the joints: the links, in words the panel can
/// use, and the names of the rigid groups with their parts.
fn together(
  assembly : @joints.Assembly,
  setting : @joints.Setting?,
) -> (Json, Json) {
  let links = assembly.links.map(l => {
    let side = (id : UInt64, i : Int32) => {
      match assembly.joint(id) {
        Some(j) =>
          (j.name, j.kind.dofs().get(i).unwrap_or(""), j.kind.is_angle(i))
        None => ("", "", false)
      }
    }
    let (a, b) = (side(l.a, l.ia), side(l.b, l.ib))
    let turn = 180.0 / @math.PI
    let ratio = l.ratio *
      (if b.2 { turn } else { 1.0 }) /
      (if a.2 { turn } else { 1.0 })
    Json::object({
      "what": Json::string(
        match l.coupling {
          Some(Gear(..)) => "gears"
          Some(RackPinion(..)) => "rack"
          Some(Screw(..)) => "screw"
          Some(Cam(_)) => "cam"
          None => "link"
        },
      ),
      "a": Json::string(a.0),
      "b": Json::string(b.0),
      "from": Json::string(a.1),
      "to": Json::string(b.1),
      "ratio": Json::number(in_short(ratio)),
    })
  })
  let groups = assembly.rigid_groups.map(g => {
    Json::object({
      "name": Json::string(g.name),
      "parts": Json::array(
        g.members.map(m => {
          Json::string(
            match setting {
              Some(setting) => part_name(setting, m)
              None => ""
            },
          )
        }),
      ),
    })
  })
  (Json::array(links), Json::array(groups))
}

///|
fn stop_said(stop : @limits.Stop) -> String {
  match stop {
    Contact(a~, b~, ..) => "\{a} meets \{b}"
    Loop => "the joints around can't follow farther"
    Limit => "another limit is reached"
    Turn => "nothing is met within a turn"
    Range => "nothing is met"
    Budget => "clear up to there; the search took too long to go on"
  }
}

///|
/// Moves a value of a joint from where it is toward `to` until parts meet: `stop` is where it
/// stops and `by` what stops it there, both null when it gets there. The parts stay there with
/// `keep`; without it the design is only read, and `gap` is the least room on the way, with the
/// two parts and the value there.
fn sweep(
  s : Session,
  id : Double,
  index : Int32,
  to : String,
  keep : Bool,
) -> Map[String, Json] raise {
  let id = id.to_uint64()
  let assembly = s.model.joints() catch { e => raise unjointed(e) }
  guard assembly.joint(id) is Some(joint) &&
    assembly.joint_values().get(id) is Some(values) &&
    values.get(index) is Some(now) else {
    raise Unfit("The joint is not there any more.")
  }
  if to == "" {
    raise Unfit("Say how far it is to go.")
  }
  let now = if joint.kind.is_angle(index) {
    now * 180.0 / @math.PI
  } else {
    now
  }
  let ask = { ..@limits.Ask::of(id), index: Some(index), }
  let r = s.model.sweep_joint(ask, now.to_string(), to, gaps=!keep, apply=keep) catch {
    e => raise unjointed(e)
  }
  let mut gap = Json::null()
  let mut least : Double? = None
  for sample in r.samples {
    if sample.gap is Some((mm, a, b)) && !(least is Some(v) && v <= mm) {
      least = Some(mm)
      gap = {
        "mm": Json::number(in_short(mm)),
        "a": Json::string(a),
        "b": Json::string(b),
        "at": Json::number(in_short(sample.value)),
      }
    }
  }
  let (stop, by) = match r.stop {
    Some((at, by)) => (Json::number(in_short(at)), Json::string(stop_said(by)))
    None => (Json::null(), Json::null())
  }
  { "stop": stop, "by": by, "gap": gap }
}

///|
#export_name("joint_sweep")
pub fn joint_sweep(id : Double, index : Int32, to : String) -> String {
  joint_change(s => Json::object(sweep(s, id, index, to, true)))
}

///|
#export_name("joint_try_sweep")
pub fn joint_try_sweep(id : Double, index : Int32, to : String) -> String {
  jointed(s => Json::object(sweep(s, id, index, to, false)))
}

///|
/// How far a value of a joint can go from where it is before parts meet, rounded toward it to a
/// tenth of a degree or a hundredth of a mm, and what stops each side. `inside` are the parts in
/// each other already; they stop it only once they go deeper. The design is only read.
#export_name("joint_reach")
pub fn joint_reach(id : Double, index : Int32) -> String {
  jointed(s => {
    let found = s.model.joint_limits({
      ..@limits.Ask::of(id.to_uint64()),
      index: Some(index),
    }) catch {
      e => raise unjointed(e)
    }
    guard found.values is [v, ..] else { raise Unfit("Nothing to search.") }
    let steps = if v.angle { 10.0 } else { 100.0 }
    let end = (v : Double?) => {
      match v {
        Some(v) => Json::number(v + 0.0)
        None => Json::null()
      }
    }
    Json::object({
      "low": end(v.min.map(x => (x * steps).ceil() / steps)),
      "high": end(v.max.map(x => (x * steps).floor() / steps)),
      "low_by": Json::string(stop_said(v.min_by)),
      "high_by": Json::string(stop_said(v.max_by)),
      "touching": Json::array(
        found.touching.map(t => Json::string("\{t.0} and \{t.1}")),
      ),
      "inside": Json::array(
        found.overlapping.map(t => {
          Json::string("\{t.0} and \{t.1}, \{in_short(t.2)} mm deep")
        }),
      ),
    })
  })
}

///|
/// The part held by the pointer, with the number the page gave the drag.
priv struct Dragging {
  number : Double
  held : @joints.Drag
  mut last : @joints.Reached?
}

///|
let dragging : Ref[Dragging?] = Ref(None)

///|
/// One frame: `drag`, a number of its own for each drag, `body`, the point `at` it was taken as
/// the design stands and `to` where the pointer is; `path` when it isn't the body's own part that
/// is held, and `scope` as `assemble_grip` takes it.
fn drag_frame(s : Session, text : String) -> Unit raise {
  guard @json.parse(text) is Object(asked) &&
    asked.get("drag") is Some(Number(number, ..)) &&
    vec(asked.get("at")) is Some(at) &&
    vec(asked.get("to")) is Some(to) else {
    raise Unfit("The tool gave no point.")
  }
  let held = match dragging.val {
    Some(d) if d.number == number => d
    _ => {
      let (body, _) = body_of(s, Some(Json::object(asked)))
      let path = places_in(asked.get("path")).unwrap_or(body.path)
      guard path.last() is Some(part) else {
        raise Unfit("\{body.name} is in no component, so no joint moves it.")
      }
      let held = s.model.take_hold(part, at, path~, scope=scope_in(asked)) catch {
        e => raise unjointed(e)
      }
      let d = { number, held, last: None, }
      dragging.val = Some(d)
      d
    }
  }
  let r = s.model.drag_frame(held.held, to) catch { e => raise unjointed(e) }
  if r.reason is Some(why) {
    raise Unfit(sentence(why))
  }
  held.last = Some(r)
}

///|
/// One frame of a drag, shown until the next.
#export_name("joint_try_reach")
pub fn joint_try_reach(text : String) -> String {
  joint_try(s => drag_frame(s, text))
}

///|
/// Lets go of the part where the last frame showed it.
#export_name("joint_let_go")
pub fn joint_let_go(text : String) -> String {
  // A drag let go before its first frame was shown.
  let shown = match
    (@json.parse(text) catch { _ => Json::null() }, dragging.val) {
    (Object({ "drag": Number(n, ..), .. }), Some(d)) => n == d.number
    _ => false
  }
  if !shown {
    let why = joint_try_reach(text)
    if why != "" {
      return Json::object({ "error": Json::string(why) }).stringify()
    }
    untry()
  }
  joint_change(s => {
    guard dragging.val is Some({ held, last: Some(last), .. }) else {
      raise Unfit("Nothing is held.")
    }
    dragging.val = None
    let r = s.model.let_go(held) catch { e => raise unjointed(e) }
    if !r.moved {
      raise Unfit("It doesn't move that way.")
    }
    let named = (id : UInt64) => {
      match r.placed.written.assembly.joint(id) {
        Some(j) => j.name
        None => "a joint"
      }
    }
    let notes = last.limits.map(l => "\{named(l.0)} is at its limit.")
    if last.stopped_by_loop is Some(id) {
      notes.push("The loop at \{named(id)} lets it go no farther.")
    }
    if last.stopped_by_contact is Some((a, b, _)) {
      notes.push("\{a} and \{b} touch.")
    }
    { "notes": Json::array(notes.map(n => Json::string(n))) }
  })
}
