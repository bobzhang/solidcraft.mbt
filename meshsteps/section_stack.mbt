// Section Stack: a sketch of the outline of a mesh body on each plane of a stack, and slabs of
// them. Ported from `section_stack` of `crates/engine/src/cmd/mesh.rs`, and the fit from
// `fit_section` of `crates/engine/src/cmd/sketch_project.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{dot}

///|
extend @values.Plane with @geom.PlaneGeom::{normal}

///|
extend @values.Loop2 with @profile.Loop2Geom::{contains}

///|
extend @values.Region2 with @profile.Region2Geom::{interior_point}

///|
/// The most sections of a stack when no other number is given, and the most there can be: each
/// goes through all triangles of the mesh.
const DEFAULT_MAX_SECTIONS : Int32 = 100

///|
const MOST_SECTIONS : Int32 = 1000

///|
const MAX_NAME : Int32 = 100

///|
const MAX_FOLDER_NAME : Int32 = 128

///|
/// What a section stack made.
pub struct Stack {
  sketches : Array[UInt64]
  /// How many planes there are, and how many of them miss the mesh.
  planes : Int32
  empty : Int32
  /// The extrudes and their bodies.
  slabs : Array[UInt64]
  bodies : Array[String]
  /// The sketches without a slab, and why.
  skipped : Array[(UInt64, String)]
  folder : UInt64
}

///|
/// Add the lines, arcs and circles of a mesh's section to a sketch on `plane`, both in the frame
/// of the sketch. Gives the curves; none where the plane misses the mesh. They belong to the
/// sketch from then on and don't follow the mesh.
pub fn fit_section(
  sketch : @sketch.Sketch,
  mesh : @meshcut.Cutter,
  plane : @values.Plane,
) -> Array[String] raise Refused {
  let traces = mesh
    .section(plane)
    .map(c => {
      match c {
        Line(a, b) => @sketchedit.Trace::Straight(a, b)
        Circle(c, r) => Ring(c, r)
        Arc(c, a, b) => Bow(c, a, b)
      }
    })
  if traces.is_empty() {
    return []
  }
  let before = sketch.curves.length()
  let link = @sketchedit.project(
    sketch,
    { "kind": "intersect", "source": { "type": "body", "body": "" } },
    traces,
    [],
  ) catch {
    @sketchedit.Refused(why) => refuse(why)
    e => refuse(@timeline.said(e))
  }
  sketch.break_link(link) |> ignore
  sketch.curves[before:].iter().map(c => c.id).to_array()
}

///|
/// Sketch the sections of a mesh body on planes every `spacing` along the normal of `plane`, as
/// files have planes, in the frame of the active component; with `extrude` also a slab of each up
/// to the next plane, each a body of its own. `from` and `to` are distances from the plane, at
/// first the body's ends. Lengths are as they are typed. All of it is in one folder.
pub fn section_stack(
  model : @build.Model,
  active : @components.Active,
  body : String,
  plane : Json,
  spacing : String,
  from? : String,
  to? : String,
  most~ : Int32 = DEFAULT_MAX_SECTIONS,
  extrude~ : Bool = false,
  name~ : String = "Section",
) -> Stack raise Refused {
  let b = body_named(model, body)
  guard b.shape.mesh is Some(own) else {
    refuse("`\{body}` is \{kind_of(b)}, not a mesh body")
  }
  let mesh = measured(model, active, b, own)
  let step = length(model, "spacing", spacing)
  if step <= 0.0 {
    refuse("`spacing` must be more than 0")
  }
  if most < 1 || most > MOST_SECTIONS {
    refuse("`max_sections` must be a whole number from 1 to \{MOST_SECTIONS}")
  }
  let name = name.trim().to_owned()
  if name == "" || name.char_length() > MAX_NAME {
    refuse("`name` must be 1…\{MAX_NAME} characters")
  }
  let first = match model.plane_at(plane, component=active.component) {
    Ok((plane, _)) => plane
    Err(why) => refuse("`plane`: \{why}")
  }
  let plane = if plane is Object({ "type": String("custom"), .. }) {
    Json::object({ "type": "custom", "plane": first.to_json() })
  } else {
    plane
  }
  let normal = first.normal()
  let reach = reach_along(mesh.bounds(), first.origin, normal)
  let from = match from {
    Some(text) => length(model, "from", text)
    None => reach.0
  }
  let to = match to {
    Some(text) => length(model, "to", text)
    None => reach.1
  }
  let unit = model.design.units() catch { _ => "mm" }
  let offsets = stack_offsets(from, to, step, reach, most, v => in_unit(v, unit))
  let n = offsets.length()
  let spans = Spans::new(mesh, first.origin, normal)
  let hair = Double::max((reach.1 - reach.0).abs(), 1.0) * SAME
  // The first of `name`, `name 2`, `name 3`… of whose names none is taken.
  let label = (prefix : String, i : Int32) => {
    "\{prefix} \{i + 1} of \{n} (\{mm(offsets[i])} mm)"
  }
  let taken = Set::from_iter(model.features().iter().map(f => f.name))
  let prefix = for k in 1..<(MOST_SECTIONS + 1) {
    let prefix = if k == 1 { name } else { "\{name} \{k}" }
    if !Array::makei(n, i => label(prefix, i)).any(l => taken.contains(l)) {
      break prefix
    }
  } nobreak {
    refuse(
      "every name from `\{name}` to `\{name} \{MOST_SECTIONS}` is taken: give the stack another `name`",
    )
  }
  let cutter = @meshcut.Cutter::new(mesh)
  let drawn : Array[(Int32, @sketch.Sketch)] = []
  for i, at in offsets {
    if !spans.meet(at, hair) {
      continue
    }
    let sketch = @sketch.Sketch::new()
    let curves = fit_section(sketch, cutter, {
      ..first,
      origin: first.origin + normal.scale(at),
    })
    if !curves.is_empty() {
      drawn.push((i, sketch))
    } else if spans.crossed(at, hair) {
      refuse(
        "the section at \{in_unit(at, unit)} has no curves that can be drawn",
      )
    }
  }
  if drawn.is_empty() {
    refuse(
      "none of the \{n} planes meets the mesh body `\{b.name}`: check `plane`, `from` and `to`",
    )
  }
  @timeline.changing(model, () => {
    let design = model.design
    let owner : Map[String, Json] = if active.component == 0 {
      Map([])
    } else {
      { "component": Json::number(active.component.to_double()) }
    }
    let sketches = design.add_features(
      drawn.map(one => {
        let (i, sketch) = one
        let fields = owner.copy()
        fields["plane"] = {
          "type": "offset",
          "base": plane,
          "distance": Json::string("\{offsets[i]} mm"),
        }
        fields["sketch"] = @json.parse(sketch.save())
        (
          { kind: "sketch", title: "Sketch", fields, inputs: 1, bodies: 0, },
          Some(label(prefix, i)),
        )
      }),
    )
    let skipped = []
    let mut slabs = []
    let extrudes : Array[(@design.NewFeature, String?)] = []
    let extruded = []
    if extrude {
      let heights = stack_extrudes(offsets, step, reach.1 - STACK_EDGE)
      let met = Set::from_iter(drawn.iter().map(d => d.0))
      let bodies = Set::from_iter(model.own_bodies().iter().map(b => b.name))
      let mut number = 0
      for k, one in drawn {
        let (i, sketch) = one
        guard heights[i] is Some(height) else {
          skipped.push((sketches[k], "the stack's end: drawn, not extruded"))
          continue
        }
        // Never on through a gap.
        let height = if i + 1 < n && !met.contains(i + 1) {
          Double::min(height, offsets[i + 1] - offsets[i])
        } else {
          height
        }
        let outlines = material(@regions.find_profiles(sketch))
        if outlines.is_empty() {
          skipped.push((sketches[k], "no closed outline to extrude"))
          continue
        }
        number += 1
        while bodies.contains("\{b.name} slab \{number}") {
          number += 1
        }
        let slab = "\{b.name} slab \{number}"
        let fields = owner.copy()
        fields["sketch"] = Json::number(sketches[k].to_double())
        fields["profiles"] = {
          "type": "curves",
          "loops": Json::array(outlines),
        }
        fields["extent"] = {
          "distance": Json::string("\{height} mm"),
          "convention": "total_distance",
          "direction": "positive",
        }
        fields["operation"] = "new_body"
        fields["body_names"] = [Json::string(slab)]
        fields["requested_body_names"] = [Json::string(slab)]
        extrudes.push(
          (
            { kind: "extrude", title: "Extrude", fields, inputs: 1, bodies: 0, },
            None,
          ),
        )
        extruded.push(sketches[k])
      }
      slabs = design.add_features(extrudes).mapi((i, id) => (id, extruded[i]))
    }
    rebuild(model)
    // A slab that can't be built is left out: the other ones stand.
    let failed = slabs.filter_map(slab => {
      trouble(model, slab.0).map(why => (slab.0, slab.1, why))
    })
    if !failed.is_empty() {
      for one in failed {
        design.delete_feature(one.0) |> ignore
        skipped.push((one.1, "its slab could not be built: \{one.2}"))
      }
      slabs = slabs.filter(s => !failed.any(f => f.0 == s.0))
    }
    for id in sketches {
      if trouble(model, id) is Some(why) {
        refuse(why)
      }
    }
    let slabs = slabs.map(s => s.0)
    let history = design.history()
    let folder = history.group(
      [..sketches, ..slabs],
      [],
      [],
      name="\{prefix} stack (\{b.name})".iter().take(MAX_FOLDER_NAME).collect()
        |> String::from_array,
    )
    design.take_history(history)
    rebuild(model)
    let made : Map[UInt64, Array[String]] = Map::from_iter(
      slabs.iter().map(id => (id, [])),
    )
    for b in model.own_bodies() {
      if made.get(b.feature) is Some(names) {
        names.push(b.name)
      }
    }
    design.keep_body_names(made)
    let bodies = slabs.iter().flat_map(id => made[id].iter()).to_array()
    {
      sketches,
      planes: n,
      empty: n - drawn.length(),
      slabs,
      bodies,
      skipped,
      folder,
    }
  })
}

///|
/// The mesh in the frame of the active component: as it is there when it is that component's, and
/// where it is placed when the design is active.
fn measured(
  model : @build.Model,
  active : @components.Active,
  b : @build.Body,
  own : @build.Mesh,
) -> @trimesh.Body raise Refused {
  if b.component == active.component {
    return own.body()
  }
  if active.component != 0 {
    refuse(
      "activate component '\{component_name(model, b.component)}' (or the design's top level) first: the sections are sketched in the active component",
    )
  }
  let placed = model.bodies().filter(s => s.name == b.name)
  match placed {
    [{ mesh: Some(mesh), .. }] => mesh.body()
    _ =>
      refuse(
        "the mesh body is placed \{placed.length()} times: activate component '\{component_name(model, b.component)}' to cut it there",
      )
  }
}

///|
/// How far a box reaches along `normal` from `origin`.
fn reach_along(
  box : (@values.Vec3, @values.Vec3),
  origin : @values.Vec3,
  normal : @values.Vec3,
) -> (Double, Double) {
  let mut low = 0.0
  let mut high = 0.0
  for
    side in [
      (box.0.x - origin.x, box.1.x - origin.x, normal.x),
      (box.0.y - origin.y, box.1.y - origin.y, normal.y),
      (box.0.z - origin.z, box.1.z - origin.z, normal.z),
    ] {
    let (a, b) = (side.0 * side.2, side.1 * side.2)
    low += Double::min(a, b)
    high += Double::max(a, b)
  }
  (low, high)
}

///|
/// How far each triangle reaches along the normal.
priv struct Spans(Array[(Double, Double)])

///|
fn Spans::new(
  mesh : @trimesh.Body,
  origin : @values.Vec3,
  normal : @values.Vec3,
) -> Spans {
  let heights = mesh.points.map(p => (p - origin).dot(normal))
  Spans(
    mesh.triangles.map(t => {
      let (a, b, c) = (heights[t.0], heights[t.1], heights[t.2])
      (Double::min(a, Double::min(b, c)), Double::max(a, Double::max(b, c)))
    }),
  )
}

///|
/// Whether a triangle has corners on both sides of the plane.
fn Spans::crossed(self : Spans, at : Double, hair : Double) -> Bool {
  self.0.any(s => s.0 < at - hair && s.1 > at + hair)
}

///|
/// Whether triangles touch the plane from both sides, as on a shoulder.
fn Spans::meet(self : Spans, at : Double, hair : Double) -> Bool {
  self.0.any(s => s.0 <= at + hair && s.1 > at + hair) &&
  self.0.any(s => s.1 >= at - hair && s.0 < at - hair)
}

///|
/// The outer curves of the regions that are material: those inside an even number of the holes of
/// others.
fn material(profiles : Array[@regions.Profile]) -> Array[Json] {
  let holes = profiles.filter(p => !p.region.holes.is_empty())
  profiles
  .filter(p => {
    let probe = p.region.interior_point()
    holes
    .filter(of => of.region.holes.any(hole => hole.contains(probe)))
    .length() %
    2 ==
    0
  })
  .map(p => Json::array(p.outer_curves.map(id => Json::string(id))))
}
