// What a simulator needs to know that shapes and joints don't tell: how strong and fast a joint is,
// and the shape a body touches others with. Only `robot_file` reads it.

///|
/// The largest value of a joint's dynamics that a design can hold.
const MOST_DYNAMICS : Double = 1.0e9

///|
/// What a joint can be given, and whether 0 is allowed.
let dynamics_words : ReadOnlyArray[(String, Bool)] = [
  ("effort", false),
  ("velocity", false),
  ("damping", true),
  ("friction", true),
]

///|
/// The kind of a joint as the design has it; none for the rules, which have no values of their own.
fn joint_kind(joint : Map[String, Json]) -> @joints.Kind? {
  guard joint.get("kind") is Some(String(word)) &&
    !(joint.get("constraint") is Some(Object(_) | String(_))) else {
    return None
  }
  @joints.Kind::parse(word)
}

///|
/// `{"joints": [{"id", "name", "values": [{"name", "turns", "effort"?, "velocity"?, "damping"?,
/// "friction"?}]}], "shapes": {body: "mesh" | "box" | "cylinder" | "sphere" | "none"}}` of the
/// design; a body without a shape isn't named. Effort and friction are in N or N·m, velocity in m/s or
/// rad/s, damping in N·s/m or N·m·s/rad.
#export_name("robot_facts")
pub fn robot_facts() -> String {
  let none = "{\"joints\":[],\"shapes\":{}}"
  guard session.val is Some(s) else { return none }
  let root = s.model.design.root() catch { _ => return none }
  let joints = list_of(fields_of(root.get("assembly")).get("joints"))
  Json::object({
    "joints": Json::array(
      joints.filter_map(joint => {
        guard joint is Object(fields) && joint_kind(fields) is Some(kind) else {
          return None
        }
        let given = list_of(fields.get("dynamics"))
        Some(
          Json::object({
            "id": fields.get("id").unwrap_or(Json::null()),
            "name": fields.get("name").unwrap_or(Json::string("")),
            "values": Json::array(
              Array::makei(kind.count(), i => {
                let one : Map[String, Json] = {
                  "name": Json::string(kind.dofs()[i]),
                  "turns": Json::boolean(kind.is_angle(i)),
                }
                if given.get(i) is Some(Object(had)) {
                  for word in dynamics_words {
                    if had.get(word.0) is Some(Number(_) as x) {
                      one[word.0] = x
                    }
                  }
                }
                Json::object(one)
              }),
            ),
          }),
        )
      }),
    ),
    "shapes": Json::object(fields_of(root.get("collision_shapes"))),
  }).stringify()
}

///|
/// Change what `robot_facts` tells: `{"joint": its id, "index": which value, "effort"?, "velocity"?,
/// "damping"?, "friction"?}`, where what isn't given is taken away, or `{"bodies": [names], "shape":
/// "auto" | "mesh" | "box" | "cylinder" | "sphere" | "none"}`. "" or why not.
#export_name("robot_say")
pub fn robot_say(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    if asked.get("shape") is Some(String(shape)) {
      give_shape(s, root, list_of(asked.get("bodies")), shape)
    } else {
      give_dynamics(root, asked)
    }
    s.model.design.take_root(root)
  })
}

///|
fn give_shape(
  s : Session,
  root : Map[String, Json],
  bodies : Array[Json],
  shape : String,
) -> Unit raise Unfit {
  guard shape is ("auto" | "mesh" | "box" | "cylinder" | "sphere" | "none") else {
    raise Unfit("There is no such shape.")
  }
  guard !bodies.is_empty() else { raise Unfit("Click the bodies first.") }
  let shapes = fields_of(root.get("collision_shapes")).copy()
  for body in bodies {
    guard body is String(name) && s.model.bodies().any(b => b.name == name) else {
      raise Unfit("The body is not there any more.")
    }
    if shape == "auto" {
      shapes.remove(name)
    } else {
      shapes[name] = Json::string(shape)
    }
  }
  if shapes.is_empty() {
    root.remove("collision_shapes")
    return
  }
  let names = shapes.keys().collect()
  names.sort_by((a, b) => a.lexical_compare(b))
  let sorted : Map[String, Json] = Map([])
  for name in names {
    sorted[name] = shapes[name]
  }
  root["collision_shapes"] = Json::object(sorted)
}

///|
fn give_dynamics(
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise Unfit {
  let assembly = fields_of(root.get("assembly")).copy()
  let joints = list_of(assembly.get("joints")).copy()
  let gone = "The joint is not there any more."
  guard asked.get("joint") is Some(Number(id, ..)) &&
    asked.get("index") is Some(Number(index, ..)) else {
    raise Unfit(gone)
  }
  let at = joints.search_by(j => {
    j is Object({ "id": Number(own, ..), .. }) && own == id
  })
  guard at is Some(at) &&
    joints[at] is Object(old) &&
    joint_kind(old) is Some(kind) &&
    index >= 0.0 &&
    index < kind.count().to_double() else {
    raise Unfit(gone)
  }
  let one : Map[String, Json] = Map([])
  for word in dynamics_words {
    match asked.get(word.0) {
      None | Some(Null) => ()
      Some(Number(x, ..) as given) if x <= MOST_DYNAMICS &&
        (x > 0.0 || (word.1 && x == 0.0)) => one[word.0] = given
      _ =>
        raise Unfit(
          "Effort and speed are numbers above 0, damping and friction 0 or more, and none is above 1,000,000,000.",
        )
    }
  }
  let had = list_of(old.get("dynamics"))
  let all = Array::makei(kind.count(), i => {
    if i == index.to_int() {
      if one.is_empty() {
        Json::null()
      } else {
        Json::object(one)
      }
    } else {
      had.get(i).unwrap_or(Json::null())
    }
  })
  let joint = old.copy()
  if all.all(x => x is Null) {
    joint.remove("dynamics")
  } else {
    joint["dynamics"] = Json::array(all)
  }
  joints[at] = Json::object(joint)
  assembly["joints"] = Json::array(joints)
  root["assembly"] = Json::object(assembly)
}
