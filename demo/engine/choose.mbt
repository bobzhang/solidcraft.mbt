// What a new step does to the bodies there are, chosen as SolidCraft's windows choose it until
// somebody does: a new body when its material touches none, a join when it makes one body with
// what it touches, a cut when it lies inside. Ported from `addition` of
// `crates/engine/src/cmd/join_pieces.rs`, `auto_operation` of `cmd/features.rs`, and the rules
// of `crates/ui-egui/src/op_auto.rs`.

///|
extend @values.Vec2 with @geom.Vec2Geom::{dist, dot, len}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, len, normalized}

///|
extend @values.Plane with @geom.PlaneGeom::{normal}

///|
let last_choice : Ref[String] = Ref("")

///|
/// The result the last step tried or added was given, when it was left open; "" otherwise.
#export_name("chosen")
pub fn chosen() -> String {
  last_choice.val
}

///|
/// Add the step `text` describes. An `operation` of `auto` is decided by what the step makes when
/// it joins; the step as it was added, and its text with the operation it got.
fn add_decided(
  s : Session,
  text : String,
) -> (@design.NewFeature, String) raise {
  last_choice.val = ""
  guard @json.parse(text)
    is Object(
      {
        "kind": String(kind),
        "fields": Object({ "operation": "auto", .. } as fields),
        ..
      } as asked,
    ) else {
    return (add_step(s, text), text)
  }
  let with_ = (operation : String) => {
    let fields = fields.copy()
    fields["operation"] = Json::string(operation)
    let asked = asked.copy()
    asked["fields"] = Json::object(fields)
    Json::object(asked).stringify()
  }
  s.model.set_marker(s.model.features().length())
  let before = own_bodies(s)
  let simple = if before.is_empty() {
    "new_body"
  } else if kind == "extrude" && goes_into(s, fields, before) {
    "cut"
  } else {
    ""
  }
  if simple != "" {
    last_choice.val = simple
    return (add_step(s, with_(simple)), with_(simple))
  }
  // Each is made out for the design as it is; one that is built stays when it is the choice.
  let steps = Map([])
  let inside = kind
    is ("revolve" | "box" | "cylinder" | "cone" | "sphere" | "torus")
  for operation in ["join", "new_body", "cut"] {
    if operation != "cut" || inside {
      steps[operation] = step_for(s, with_(operation))
    }
  }
  let saved = s.model.design.copy()
  let built = Ref("")
  let build = (operation : String) => {
    guard steps.get(operation) is Some(step) && built.val != operation else {
      return
    }
    if built.val != "" {
      s.model.design.restore(saved)
      built.val = ""
    }
    built.val = operation
    put_step(s, step)
    s.model.set_marker(present(s))
  }
  let settle = (operation : String) => {
    last_choice.val = operation
    build(operation)
    (steps[operation], with_(operation))
  }
  build("join") catch {
    e => {
      // As the window opens.
      if kind is ("extrude" | "sweep" | "loft") {
        last_choice.val = "join"
        raise e
      }
      return settle("new_body")
    }
  }
  // Whether what was joined does not touch what it was joined to, as the build says.
  let newest = s.model
    .features()
    .iter()
    .fold(init=None, (best : @build.FeatureResult?, f) => {
      if best is Some(b) && b.id > f.id {
        best
      } else {
        Some(f)
      }
    })
  let apart = newest is Some(f) &&
    f.notes.any(note => note.contains("separate pieces"))
  let after = own_bodies(s)
  if apart ||
    after.length() > before.length() ||
    after.any(b => !before.any(a => a.name == b.name)) {
    return settle("new_body")
  }
  if inside {
    // Of the bodies it changes: the others are as they were.
    let had = volume(before, but=after)
    let more = volume(after, but=before) - had
    // Only what adds next to nothing can lie inside.
    if more < 0.01 * had &&
      (try {
        build("new_body")
        true
      } catch {
        _ => false
      }) {
      let material = volume(own_bodies(s), but=before)
      if material > 0.0 && more < 0.01 * material {
        return settle("cut")
      }
    }
  }
  settle("join")
}

///|
/// The volume of the bodies that are not in `but` as they are.
fn volume(
  bodies : Array[@build.Shown],
  but~ : Array[@build.Shown],
) -> Double raise {
  let mut sum = 0.0
  for b in bodies {
    if b.brep is Some(brep) &&
      !but.any(o => o.name == b.name && o.revision == b.revision) {
      sum += @tess.measure(brep).volume
    }
  }
  sum
}

///|
/// The bodies of the component that is worked on.
fn own_bodies(s : Session) -> Array[@build.Shown] {
  s.model
  .bodies()
  .filter(b => b.component == s.active.component && b.brep is Some(_))
}

///|
/// Whether an extrude starts into a body, just past its profile, or is in one halfway along.
fn goes_into(
  s : Session,
  fields : Map[String, Json],
  bodies : Array[@build.Shown],
) -> Bool raise {
  let sketch = sketch_in(s, typed(fields, "sketch"))
  guard s.model.features().iter().find_first(f => f.id == sketch.id)
    is Some({ outcome: Sketch(plane~, ..), .. }) else {
    return false
  }
  let index = s.model.design.sketches.search_by(k => k.id == sketch.id)
  let profiles = @regions.find_profiles(
    s.model.design.sketch(index.unwrap_or(0)).sketch,
  )
  let at : @values.Vec2 = match fields.get("points") {
    Some(Array([Array([Number(x, ..), Number(y, ..)]), ..])) => { x, y, }
    _ => {
      // The first region that is material: it lies in an even number of others.
      guard profiles
        .iter()
        .find_first(p => {
          let q = @profile.Region2Geom::interior_point(p.region)
          profiles
          .filter(o => {
            let whole : @values.Region2 = { outer: o.region.outer, holes: [], }
            !physical_equal(o, p) && @profile.Region2Geom::contains(whole, q)
          })
          .length() %
          2 ==
          0
        })
        is Some(first) else {
        return false
      }
      @profile.Region2Geom::interior_point(first.region)
    }
  }
  let normal = plane.normal()
  let base = plane.origin + plane.x.scale(at.x) + plane.y.scale(at.y)
  let boxes = bodies.filter_map(b => {
    guard b.visible && !b.sheet && b.brep is Some(brep) else { return None }
    let mesh = @tess.tessellate(brep, quality)
    guard @geom.points_bounds(mesh.positions) is Some((lo, hi)) else {
      return None
    }
    Some((mesh, lo, hi))
  })
  let reach = if typed(fields, "extent") == "through_all" {
    let mut far = 1.0
    for box in boxes {
      let (_, lo, hi) = box
      far = Double::max(
        far,
        ((lo + hi).scale(0.5) - base).len() + (hi - lo).len(),
      )
    }
    far
  } else {
    let text = in_units(s, typed(fields, "distance"))
    @expr.eval_with(text, name => read_parameter(s, name)).to_kind(Length)
  }
  let reach = if typed(fields, "direction") == "negative" {
    -reach
  } else {
    reach
  }
  let inside = (d : Double) => {
    let q = base + normal.scale(d)
    boxes.any(box => {
      let (mesh, lo, hi) = box
      q.x >= lo.x &&
      q.y >= lo.y &&
      q.z >= lo.z &&
      q.x <= hi.x &&
      q.y <= hi.y &&
      q.z <= hi.z &&
      holds(mesh, q)
    })
  }
  let into = (d : Double) => {
    let near = Double::min(d.abs() * 0.5, 0.1)
    d != 0.0 && (inside(if d < 0.0 { -near } else { near }) || inside(d * 0.5))
  }
  into(reach) || (typed(fields, "direction") == "symmetric" && into(-reach))
}

///|
/// Whether a point is inside a closed mesh: a ray from it leaves through one more triangle than
/// it enters by.
fn holds(mesh : @tess.BodyMesh, q : @values.Vec3) -> Bool {
  // Along no edge or face that anybody draws.
  let ray : @values.Vec3 = { x: 0.5377123, y: 0.2183457, z: 0.8143961, }
  let mut crossed = false
  for t in mesh.triangles {
    let a = mesh.positions[t.0]
    let u = mesh.positions[t.1] - a
    let v = mesh.positions[t.2] - a
    let p = cross(ray, v)
    let det = dot(u, p)
    if det == 0.0 {
      continue
    }
    let from = q - a
    let i = dot(from, p) / det
    let r = cross(from, u)
    let j = dot(ray, r) / det
    if i >= 0.0 && j >= 0.0 && i + j <= 1.0 && dot(v, r) / det > 0.0 {
      crossed = !crossed
    }
  }
  crossed
}
