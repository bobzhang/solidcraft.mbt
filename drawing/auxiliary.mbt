// Ported from crates/engine/src/cmd/drawing_view.rs (`auxiliary`, `along_reference`, `unfolded`) and
// crates/doc/src/drawing/fold.rs (`auxiliary_side`): adding a view that looks square to an edge of
// its parent, or along it.

///|
/// The drawing with a view folded from view `parent` across a picked straight edge, so that the edge
/// shows at its true length, and the new view's id. With `along` it looks along the edge instead.
/// It goes to the side of its parent that `toward` points to, or that the edge is on. With no
/// place it goes 20 mm past its parent, in line with it.
pub fn Drawing::add_auxiliary(
  self : Drawing,
  parent : UInt64,
  picked : Picked,
  toward : Vec2?,
  position : Vec2?,
  bodies : Bodies,
  ids : IdSource,
  along~ : Bool = false,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(parent) is Some(of) else {
    raise Invalid("no view \{encode_id(parent)}")
  }
  self.can_project_from(parent)
  require(
    of.rotation == 0.0,
    "not supported yet: a section, auxiliary, looking or detail view of a turned view",
  )
  let resolved = self.resolve(parent)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  let basis = resolved.basis
  guard picked.what is Straight(edge, _) &&
    straight(own.edges(edge).points(own.edges(edge).pieces[0])) is Some(_) else {
    raise Invalid("give a straight edge the view shows as a line")
  }
  let (start, end) = own.line(edge, basis)
  guard scaled_unit(end - start) is Some(e) else {
    raise Invalid("the edge has no direction to look along: it has no length")
  }
  let image = (v : Vec3) => vec2(v.dot(basis.x), v.dot(basis.y))
  let unit = (v : Vec2) => {
    scaled_unit(vec3(v.x, v.y, 0.0)).map(w => vec2(w.x, w.y))
  }
  let no_side = "toward has no length: give toward as a direction"
  let side = if along {
    match toward {
      Some(toward) =>
        match unit(toward) {
          Some(side) => side
          None => raise Invalid(no_side)
        }
      None => {
        let sign = if self.projection is First { -1.0 } else { 1.0 }
        guard unit(image(-e).scale(sign)) is Some(side) else {
          raise Invalid(
            "the view looks along its parent's own axis: give toward as a direction on the parent's paper",
          )
        }
        side
      }
    }
  } else {
    guard unit(image(e)) is Some(line) else {
      raise Invalid(
        "the parent view sees the edge end-on, as a point: give an edge it shows as a line",
      )
    }
    let q = vec2(-line.y, line.x)
    let s = match toward {
      Some(toward) => {
        guard unit(toward) is Some(toward) else { raise Invalid(no_side) }
        let s = toward.dot(q)
        require(
          s.abs() > 1.0e-9,
          "toward is along the fold line: give a side across it",
        )
        s
      }
      None => {
        let box = own.shown_box(resolved)
        (image(start - basis.origin) - (box.min + box.max).scale(0.5)).dot(q)
      }
    }
    let keep = s > 0.0 || (s == 0.0 && (q.x > 0.0 || (q.x == 0.0 && q.y > 0.0)))
    let q = if keep { q } else { -q }
    vec2(q.x + 0.0, q.y + 0.0)
  }
  let id = self.new_id(ids)
  let of_kind : Json = if along {
    {
      "looking": {
        "parent": id_json(parent),
        "toward": [number(side.x), number(side.y)],
        "look": [number(e.x), number(e.y), number(e.z)],
      },
    }
  } else {
    {
      "auxiliary": {
        "parent": id_json(parent),
        "toward": [number(side.x), number(side.y)],
      },
    }
  }
  let make = (at : Vec2) => {
    self.with_views([
      view_json(id, of.sheet, of_kind, At(at), Json::object(Map([]))),
    ])
  }
  let parent_centre = self.view_centre(parent)
  let at = match position {
    Some(at) => at
    None => {
      let staged = make(parent_centre)
      let theirs = staged.boundary(parent, bodies)
      let ours = staged.boundary(id, bodies)
      // Where a view shows the point both views turn about.
      let shows = (view : UInt64) => {
        let resolved = staged.resolve(view)
        staged
        .source_bodies(resolved, () => Ok(bodies))
        .view_frame(resolved, staged.view_centre(view))
        .to_paper(basis.origin)
      }
      let shift = if along { vec2(0.0, 0.0) } else { shows(parent) - shows(id) }
      let ours = shifted(ours, shift)
      let past = past_by_gap(side, ours, theirs, DEFAULT_GAP_MM)
      let usual = side.scale(past)
      let others = self.views.filter_map(v => {
        guard v.sheet == of.sheet else { return None }
        Some(self.boundary(v.id, bodies)) catch {
          _ => None
        }
      })
      guard self.sheet(of.sheet) is Some(sheet) else {
        raise Invalid("no sheet \{encode_id(of.sheet)}")
      }
      parent_centre +
      shift +
      usual +
      self.room(sheet).shift(shifted(ours, usual), theirs, others, side)
    }
  }
  (make(at).give_letter(id), id)
}
