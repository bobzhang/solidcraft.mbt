// What Assemble Mode lets through while it is open. Ported from
// `crates/engine/src/cmd/assemble_mode.rs`; which commands only read is as the app says.

///|
/// What a command does while Assemble Mode is open.
#derive(Eq, Debug)
pub(all) enum Verdict {
  /// It works as always.
  Works
  /// It finishes Assemble Mode first, and then works.
  Finishes
  /// It waits until the mode is finished: `finish_first` is what to say.
  Waits
}

///|
pub const FINISH_FIRST : String = "Finish Assemble first"

///|
/// The families of commands that make or change geometry.
let geometry : Set[String] = Set([
  "solid", "surface", "construct", "sheet", "plastic", "weld", "frame", "form", "mesh",
  "canvas", "pointcloud", "face", "scan", "gear", "pulley", "shaft_spline",
])

///|
/// The commands of those families that change nothing in the design.
let reading : Set[String] = Set([
  "form.blend.export", "form.blend.import", "form.edit", "form.prototype.close",
  "form.prototype.detach_surface", "form.prototype.extrude_drag", "form.prototype.finish_options",
  "form.prototype.freeze", "form.prototype.insert_edge", "form.prototype.insert_loop",
  "form.prototype.insert_points", "form.prototype.inspect", "form.prototype.isolate",
  "form.prototype.make_circular", "form.prototype.make_symmetric", "form.prototype.match",
  "form.prototype.parameters", "form.prototype.project", "form.prototype.pull", "form.prototype.quality",
  "form.prototype.redo", "form.prototype.refine", "form.prototype.set_surface_vertices",
  "form.prototype.set_vertices", "form.prototype.smooth", "form.prototype.symmetry",
  "form.prototype.tool.apply", "form.prototype.tool.begin", "form.prototype.tool.cancel",
  "form.prototype.tool.preview", "form.prototype.topology", "form.prototype.transform",
  "form.prototype.undo", "form.prototype.unweld", "form.prototype.validate", "form.prototype.weld",
  "form.repair", "frame.end_plate.inspect", "frame.export_cope_dxf", "frame.joint_plate.check",
  "frame.profile.list", "frame.profile.properties", "plastic.rules", "pointcloud.deviation",
  "pointcloud.list", "sheet.export_bend_table", "sheet.export_dxf", "sheet.flat_pattern",
  "sheet.measure_body", "sheet.rule_library", "sheet.rules", "solid.loft.handles",
  "surface.loft.handles", "surface.midsurface_analyze", "surface.tspline.net", "weld.export",
  "weld.size_up_to", "weld.status",
])

///|
/// The commands of the timeline that change what is built.
let timeline_edits : Set[String] = Set([
  "timeline.add", "timeline.delete", "timeline.edit", "timeline.move_many", "timeline.paste",
  "timeline.redefine", "timeline.reorder", "timeline.reorder_many", "timeline.suppress",
])

///|
/// The commands that enter another mode.
let other_modes : Set[String] = Set([
  "sketch.create", "sketch.create3d", "sketch.edit", "drawing.sketch.create", "drawing.sketch.edit",
  "annotation.begin",
])

///|
/// What one of SolidCraft's commands, such as `solid.extrude`, does while Assemble Mode is open.
pub fn while_assembling(command : String) -> Verdict {
  if other_modes.contains(command) {
    return Finishes
  }
  let family = command.split(".").next().map_or("", f => f.to_owned())
  if (geometry.contains(family) && !reading.contains(command)) ||
    timeline_edits.contains(command) {
    return Waits
  }
  Works
}

///|
/// The same for making, or changing, a step of the timeline by its type as the file has it.
pub fn step_while_assembling(kind : String) -> Verdict {
  match kind {
    "sketch" | "sketch3d" => Finishes
    "capture_position" => Works
    _ => Waits
  }
}

///|
/// What a press on a part takes hold of.
#derive(Eq, Debug)
pub(all) enum Grip {
  /// The placement at this path, which its joints let move: `build`'s `take_hold` with `scope`.
  ByJoints(Array[UInt64])
  /// The loose placement at this path: `drag`.
  Loose(Array[UInt64])
  /// It would be loose, but loose parts move in Assemble Mode only.
  NeedsMode
  /// It stays, and this is why.
  Stays(String)
}

///|
/// What a press on a body moves: `path` is where its part is, from the root down, empty for a body
/// in no component, and `scope` is what the Drag menu has. In Assemble Mode it is the outermost
/// placement that isn't grounded; outside it `active` is the path of the active component.
pub fn grip(
  model : @build.Model,
  body : String,
  path : Array[UInt64],
  scope~ : @joints.Scope = Chain,
  assembling~ : Bool = false,
  active~ : Array[UInt64] = [],
) -> Grip raise @timeline.Refused {
  let parts = Parts::of(model)
  let group = path => Some(parts.group(path)) catch { _ => None }
  if !assembling {
    if path.length() > active.length() &&
      path[:active.length()] == active[:] &&
      group(path[:active.length() + 1].to_owned()) is Some(_) {
      return NeedsMode
    }
    return parts.by_joints(path, scope).unwrap_or(Stays(""))
  }
  let mut grounded = None
  let mut why = None
  for end in 1..<=path.length() {
    let up = path[:end].to_owned()
    let part = parts.placement(up).0
    if part.grounded {
      grounded = Some(part.name)
      continue
    }
    // A choice short of the whole assembly leaves the subassembly around the part where it is.
    let up = if scope == Chain { up } else { path }
    try parts.group(up) catch {
      Refused(it) => why = Some(it)
    } noraise {
      _ => return Loose(up.copy())
    }
    break
  }
  if parts.by_joints(path, scope) is Some(grip) {
    return grip
  }
  match (why, grounded) {
    (Some(why), _) => Stays("This part can't be dragged: \{why}")
    (None, Some(name)) =>
      Stays(
        "\{name} is grounded, so it stays where it is. Unground it to drag it.",
      )
    (None, None) =>
      Stays(
        "\{body} is a body, not a component. Make it a component (From Bodies) to drag it.",
      )
  }
}

///|
/// The part itself, or the nearest assembly it is in, that joints place and let move.
fn Parts::by_joints(
  self : Parts,
  path : Array[UInt64],
  scope : @joints.Scope,
) -> Grip? raise @timeline.Refused {
  guard path.last() is Some(own) else { return None }
  if self.held_in(own) is Some((_, true)) {
    return Some(ByJoints(path.copy()))
  }
  let jointed = (id : UInt64) => {
    self.assembly.joints.any(j => {
      !j.suppressed && (j.a.occurrence == id || j.b.occurrence == id)
    })
  }
  if !path.any(jointed) {
    return None
  }
  let solved = self.setting.solve(self.assembly) catch {
    e => refuse(@timeline.said(e))
  }
  for i = path.length() - 1; i >= 0; i = i - 1 {
    let id = path[i]
    if self.by_id.get(id) is Some(p) && p.grounded {
      return None
    }
    if jointed(id) {
      guard solved.world.contains(id) &&
        solved.dof.get(id) is Some(free) &&
        free > 0 else {
        return None
      }
      if i + 1 < path.length() && scope == Subassembly {
        return Some(
          Stays(
            "Drag is set to Subassembly: \{self.name(own)} moves only with the subassembly around it, which stays where it is.",
          ),
        )
      }
      return Some(ByJoints(path[:i + 1].to_owned()))
    }
  }
  None
}
