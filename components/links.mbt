// Components linked to another design's file. Ported from `break_link` of
// `crates/engine/src/cmd/component_link.rs` and `component_extract.rs`.

///|
/// The file a component is linked to, as the link names it.
fn Tree::linked(self : Tree, id : UInt64) -> String? {
  guard self.root.get("links") is Some(Object(links)) &&
    links.get(id.to_string()) is Some(Object(link)) else {
    return None
  }
  Some(text_at(link, "path"))
}

///|
/// Let a component forget the file it is linked to. It keeps the bodies the link last read. What
/// is to be said of it is given back.
///
/// SolidCraft brings the linked design's history in where it can read that file. Here there is
/// only this one, so it is as SolidCraft does without the file: the bodies stay without a history.
pub fn break_link(
  model : @build.Model,
  id : UInt64,
) -> Array[String] raise @timeline.Refused {
  edit(model, tree => {
    if id == 0 {
      refuse("pick a component, not the design")
    }
    tree.need_component(id)
    guard tree.root.get("links") is Some(Object(links)) &&
      links.get(id.to_string()) is Some(Object(link)) else {
      refuse("that component is not linked to a design")
    }
    let held = match link.get("tree") {
      Some(Object(held)) => held
      _ => Map([])
    }
    let some = (name : String) => {
      match held.get(name) {
        Some(Object(list)) => !list.is_empty()
        _ => false
      }
    }
    if some("flexible") {
      refuse(
        "a place of it is flexible, with joints of its own from the linked design: its link can't be broken here yet",
      )
    }
    let name = tree.name(id)
    let said = []
    if some("components") || some("occurrences") {
      said.push(
        "\{name} keeps the linked design's components as ordinary components, with the bodies the link read.",
      )
      if some("occurrences") {
        said.push(
          "The link no longer holds them together: each can now move on its own.",
        )
      }
    } else if link.get("step_names") is Some(String(_)) ||
      link.get("importer") is Some(Object(_)) {
      said.push(
        "\{name} was linked to a file without a history: it keeps its bodies as imported bodies.",
      )
    } else {
      if whole(tree.root.get("marker")) is Some(marker) &&
        marker < objects(tree.root, "features").length().to_uint64() {
        refuse("move the timeline marker to the end before Break Link")
      }
      said.push(
        "\{name} keeps its bodies as they are, without their history: that is in the linked file, which can't be read here.",
      )
    }
    links.remove(id.to_string())
    if links.is_empty() {
      tree.root.remove("links")
    }
    said
  })
}
