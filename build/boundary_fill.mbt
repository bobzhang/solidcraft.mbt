// Boundary Fill: solids from the cells bodies and planes close off. Ported from the BoundaryFill
// arm of `eval_feature_kind` and `overlap_check` of `crates/doc/src/eval.rs`. A frame captured
// from another component's tools (`FillFrames`) isn't read.

///|
/// A point as a message shows it, to a thousandth of a millimetre.
fn point_text(p : @values.Vec3) -> String {
  let c = (x : Double) => shown((x * 1000.0).round() / 1000.0 + 0.0)
  "[\{c(p.x)}, \{c(p.y)}, \{c(p.z)}]"
}

///|
/// The point as the original prints it for its own use, which two of its messages do.
fn point_debug(p : @values.Vec3) -> String {
  let c = debug_number
  "Position(Vec3 { x: \{c(p.x)}, y: \{c(p.y)}, z: \{c(p.z)} })"
}

///|
/// Whether `p` is inside the body; `None` on its skin.
fn holds_point(brep : @brep.Brep, p : @values.Vec3) -> Bool? raise Failure {
  let near = fmax(brep.tolerance, 1.0e-6)
  if face_distances(brep, p).any(d => d <= near) {
    return None
  }
  match
    (@boolean.contains(brep, [p]) catch {
      e =>
        raise NotCovered("telling where a cell's point lies (\{e.message()})")
    }) {
    [inside] => Some(inside)
    _ => None
  }
}

///|
fn Run::boundary_fill_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = self.inputs(f, "tools", "tool_features")
  let planes = list_in(f.fields, "planes")
  let points = points_of(f, "cells")
  if names.is_empty() ||
    names.length() + planes.length() > 64 ||
    points.is_empty() ||
    points.length() > 1000 {
    raise Invalid("Boundary Fill needs 1…64 tool bodies and 1…1000 cells")
  }
  if field(f.fields, "profile_frame") is Some(_) {
    raise NotCovered("a Boundary Fill of another component's bodies")
  }
  let frame = self.document.component_transform(f.component)
  // The points are where the first tool is, so they move with its part.
  let base = match self.find(names[0]) {
    Some(i) => self.world(self.bodies[i])
    None => frame
  }
  guard base.inverse() is Some(inverse) else {
    raise Invalid("the first tool's placement cannot be inverted")
  }
  guard frame.inverse() is Some(from) else {
    raise Invalid("component \{f.component}'s frame cannot be inverted")
  }
  let back = if base == frame {
    Placement::identity()
  } else {
    from.times(base)
  }
  let tools = names.map(name => {
    guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
    let body = self.bodies[i]
    let world = self.world(body)
    let shape = if world == base {
      body.shape
    } else {
      body.shape.at(inverse.times(world))
    }
    for why in body.missing() {
      if !self.doubts.contains(why) {
        self.doubts.push(why)
      }
    }
    { ..body, shape, }
  })
  if tools.any(b => b.is_surface()) {
    raise Invalid(
      "Boundary Fill needs closed solid tools; open surface and mesh tools are not supported",
    )
  }
  let solids = tools.map(b => {
    guard b.shape.brep is Some(brep) else {
      raise Failure::NotCovered("`\{b.name}`, which this step works on,")
    }
    (
      {
        brep,
        names: b.shape.faces,
        key: "body|\{b.shape.revision}",
        trace: None,
      } : Operand)
  })
  let cuts = planes.map(json => {
    let seat = self.plane(f, Some(json), 0)
    if seat.left {
      raise Failure::NotCovered(
        "filling up to the plane of a face that has moved",
      )
    }
    if base == frame {
      return seat.plane
    }
    guard inverse.times(frame).plane(seat.plane) is Some(plane) else {
      raise Failure::NotCovered("filling up to a plane of a part placed so")
    }
    plane
  })
  // With planes a cell may hold no body at all, as the bore of an open tube: it is cut from a
  // box that covers every tool and point with a margin, and one that reaches that box is open.
  let mut lo = points[0]
  let mut hi = points[0]
  let mut margin = 0.0
  let universe = if cuts.is_empty() {
    None
  } else {
    let reach = (p : @values.Vec3) => {
      lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
    points.each(reach)
    for tool in solids {
      let box = exact_box(tool.brep)
      reach(box.lo)
      reach(box.hi)
    }
    margin = (hi - lo).len() * 0.5 + 1.0
    let pad = @values.vec3(margin, margin, margin)
    let made = @primitives.make_box(lo - pad, hi + pad - (lo - pad)) catch {
      _ => raise NotCovered("a Boundary Fill of this size")
    }
    let (lo, hi) = (vec_key(lo), vec_key(hi))
    Some(
      self.one("fill|\{lo}|\{hi}", () => {
        Shape::new(
          Some(made.brep),
          made_names(made.brep.faces.map(_ => []), f.id),
        )
      }),
    )
  }
  let cells : Array[Operand] = []
  for p in points {
    let inside = solids.map(tool => {
      guard holds_point(tool.brep, p) is Some(inside) else {
        raise Failure::Invalid(
          "Boundary Fill cell points must be away from tool boundaries",
        )
      }
      inside
    })
    let mut cell = None
    for k, tool in tools {
      if inside[k] {
        cell = Some(
          match cell {
            None => tool.shape
            Some(shape) =>
              self.after_boolean(f, tool.name, shape, solids[k], Intersect)
          },
        )
      }
    }
    guard (if cell is None { universe } else { cell }) is Some(first) else {
      raise Invalid(
        "the point \{point_text(p)} is outside every tool: no enclosed cell there",
      )
    }
    let mut cell = first
    for plane in cuts {
      guard cell.brep is Some(brep) else {
        raise Invalid("a cell came out empty")
      }
      let side = plane.height(p)
      if side.abs() <= 1.0e-7 * (1.0 + exact_size(brep)) {
        raise Invalid("Boundary Fill cell points must be away from tool planes")
      }
      cell = self.half(f, { ..tools[0], shape: cell, }, plane, side > 0.0, [
        "section",
      ])
      if cell.brep is None {
        raise Invalid("a cell came out empty")
      }
    }
    for k, tool in tools {
      if !inside[k] {
        cell = self.after_boolean(f, tool.name, cell, solids[k], Cut)
        if cell.brep is None {
          raise Invalid("a cell came out empty")
        }
      }
    }
    guard cell.brep is Some(brep) else {
      raise NotCovered("a cell that comes out empty")
    }
    if universe is Some(_) {
      // The planes can part a cell's region: the cell is the piece that holds the point.
      let lumps = @boolean.lumps(brep) catch {
        e => raise NotCovered("a cell in pieces (\{e.message()})")
      }
      let mut held = None
      for k, lump in lumps {
        if holds_point(lump.brep, p) == Some(true) {
          held = Some((k, lump))
          break
        }
      }
      guard held is Some((k, lump)) else {
        raise Invalid(
          "the point \{point_debug(p)} is not inside a cell the tools and planes enclose",
        )
      }
      if lumps.length() > 1 {
        let whole = cell
        cell = self.one("fill|\{whole.revision}|\{k}", () => {
          let faces = []
          for at in lump.faces {
            guard whole.faces.get(at) is Some(name) else {
              raise Failure::NotCovered("a cell in pieces")
            }
            faces.push(name)
          }
          Shape::new(Some(lump.brep), faces)
        })
      }
      let box = exact_box(lump.brep)
      let reach = margin * 0.5
      if box.lo.x < lo.x - reach ||
        box.lo.y < lo.y - reach ||
        box.lo.z < lo.z - reach ||
        box.hi.x > hi.x + reach ||
        box.hi.y > hi.y + reach ||
        box.hi.z > hi.z + reach {
        raise Invalid(
          "the point \{point_debug(p)} is in a region the tools and planes leave open: no enclosed cell there",
        )
      }
    }
    let shape = cell.at(back)
    guard shape.brep is Some(brep) else {
      raise NotCovered("a cell that comes out empty")
    }
    cells.push({
      brep,
      names: shape.faces,
      key: "cell|\{shape.revision}",
      trace: None,
    })
  }
  if is_on(f.fields, "remove_tools") {
    self.bodies = self.bodies.filter(b => !names.contains(b.name))
  }
  self.apply_ready(f, cells, f.text("operation", "new_body"), [], [])
}
