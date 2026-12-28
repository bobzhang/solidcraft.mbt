// Groups of curves in a sketch that keep their shape and move as one, as the commands `sketch.group.*` of
// SolidCraft (`crates/engine/src/cmd/sketch_group.rs`), and offsets made plain curves.

///|
/// Do what a tool asks of the groups; false when it is something else.
fn grouped(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> Bool raise {
  let sk = k.sketch
  let ids = (name : String) => {
    indexes(asked.get(name), sk.curves.length()).map(c => sk.curves[c].id)
  }
  let own = () => {
    let id = typed(asked, "group")
    guard sk.groups.iter().find_first(g => g.id == id) is Some(group) else {
      raise Unfit("The group is not there any more.")
    }
    group
  }
  let let_go = (released : @sketch.Released) => {
    if !released.dropped.is_empty() {
      told.val = "Let go what no longer holds where the curves are: \{counted(released.dropped.length())}."
    }
  }
  let scale = (free : Json?) => {
    match free {
      Some(True) => Some(@sketch.GroupScale::Free)
      Some(False) => Some(Fixed)
      _ => None
    }
  }
  match what {
    "group" => {
      let curves = ids("curves")
      if curves.is_empty() {
        raise Unfit("Select the curves of the group first.")
      }
      if sk.groups.iter().find_first(g => curves.any(c => g.curves.contains(c)))
        is Some(other) {
        raise Unfit(
          "\{other.label()} has one of these curves already: a curve is in one group only.",
        )
      }
      let origin = match indexes(asked.get("points"), sk.points.length()) {
        [] => None
        [p] => Some(p)
        _ => raise Unfit("One point can be the group's origin, not more.")
      }
      let name = typed_or(asked, "name")
      sk.make_group(
        curves,
        scale(asked.get("free")).unwrap_or(Fixed),
        origin?,
        name?,
      )
      |> ignore
      true
    }
    "ungroup" => {
      let_go(sk.ungroup(own().id).1)
      true
    }
    "group_set" => {
      let id = own().id
      let name = match asked.get("name") {
        Some(String(name)) => Some(name)
        _ => None
      }
      let (add, remove) = (ids("add"), ids("remove"))
      let scale = scale(asked.get("free"))
      if name is Some(_) ||
        scale is Some(_) ||
        !add.is_empty() ||
        !remove.is_empty() {
        let_go(sk.edit_group(id, scale?, name?, add~, remove~).1)
      }
      if asked.get("show") is Some(True | False as show) {
        sk.set_group_show_held(id, show is True) |> ignore
      }
      true
    }
    "group_open" => {
      let_go(sk.open_group(own().id).0)
      true
    }
    "group_close" => {
      guard sk.open_group_now() is Some(group) else {
        raise Unfit("No group is open.")
      }
      let closed = sk.close_group(group.id)
      if !closed.left_out.is_empty() {
        told.val = "Letters, projected curves, offsets and patterns stay outside the group (\{closed.left_out.length()} here)."
      } else if closed.made is None {
        told.val = "The group has no curve left, so it is gone."
      }
      true
    }
    "offset_off" => {
      let c = index_in(asked.get("c"), sk.curves.length())
      @sketchedit.break_offset(sk, sk.curves[c].id) |> ignore
      true
    }
    _ => false
  }
}

///|
/// A text the page gave, `None` when it is missing or empty.
fn typed_or(asked : Map[String, Json], name : String) -> String? {
  match asked.get(name) {
    Some(String(text)) if text.trim() != "" => Some(text.trim().to_owned())
    _ => None
  }
}

///|
/// Refuse what an edit of `before` that made `sk` did against its groups: a constraint that lies
/// wholly inside a closed one, or a change outside the open one.
fn keep_groups(
  before : @sketch.Sketch,
  sk : @sketch.Sketch,
  what : String,
  asked : Map[String, Json],
) -> Unit raise {
  if before.groups.is_empty() ||
    what is ("ungroup" | "group_set" | "group_open" | "group_close") {
    return
  }
  if before.open_group_now() is Some(group) {
    let own = before.curves.iter().find_first(c => c.id == group.axis)
    if !sk.curves.any(c => c.id == group.axis) && own is Some(_) {
      raise Unfit(
        "This line is the axis of group \{group.label()}, which is open: close the group first.",
      )
    }
    if sk.outside_change(before) is Some(_) {
      raise Unfit(
        "This would change something outside group \{group.label()}, which is open: close the group first.",
      )
    }
  }
  // What a group holds doesn't drive, so a change of it would do nothing.
  for group in before.groups {
    if group.open is Some(_) {
      continue
    }
    for id in group.held {
      let was = before.constraints.iter().find_first(c => c.id == id)
      let now = sk.constraints.iter().find_first(c => c.id == id)
      let touched = match (was, now) {
        (Some(was), Some(now)) =>
          was.kind.value() != now.kind.value() || was.driven != now.driven
        (Some(_), None) =>
          asked.get("constraints") is Some(Array(ids)) &&
          ids.contains(Json::string(id))
        _ => false
      }
      if touched {
        raise Unfit(
          "Group \{group.label()} holds this: open the group to change it.",
        )
      }
    }
  }
  let had = Map([])
  for c in before.constraints {
    had[c.id] = c.driven
  }
  let fresh = sk.constraints.filter(c => {
    !c.driven && had.get(c.id) is (None | Some(true))
  })
  if !fresh.is_empty() && sk.loose_inside_closed(fresh) is Some((_, group)) {
    raise Unfit(
      "This would lie wholly inside group \{group}, which keeps its shape: open the group to change it.",
    )
  }
}

///|
/// The sketch's groups for the page.
fn groups_of(sk : @sketch.Sketch) -> Json {
  let at = (id : String) => {
    sk.curves.search_by(c => c.id == id).map(i => Json::number(i.to_double()))
  }
  Json::array(
    sk.groups.map(g => {
      Json::object({
        "id": Json::string(g.id),
        "name": Json::string(g.label()),
        "curves": Json::array(g.curves.filter_map(at)),
        "axis": at(g.axis).unwrap_or(Json::null()),
        "free": Json::boolean(g.scale is Free),
        "show": Json::boolean(g.show_held),
        "open": Json::boolean(g.open is Some(_)),
        "held": Json::array(g.held.map(id => Json::string(id))),
      })
    }),
  )
}

///|
/// The curves that belong to an offset, by their place.
fn offsets_of(sk : @sketch.Sketch) -> Json {
  let out = []
  for i, c in sk.curves {
    if sk.offsets.any(o => o.owns_output(c.id)) ||
      sk.freeform_offsets.any(o => o.output == c.id) ||
      sk.freeform_chain_offsets.any(o => o.outputs.contains(c.id)) {
      out.push(Json::number(i.to_double()))
    }
  }
  Json::array(out)
}
