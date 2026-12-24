// Components linked to other designs' files, against what SolidCraft 0.70.0 saves without the file.

///|
fn linked(links : String, marker~ : String = "") -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":40,\{marker}\"params\":[],\"features\":[" +
      "{\"id\":3,\"name\":\"Box3\",\"type\":\"box\",\"component\":20,\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body3\"]}]," +
      "\"components\":[{\"id\":20,\"name\":\"Bracket\",\"parent\":0},{\"id\":30,\"name\":\"Inner\",\"parent\":20}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Bracket:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":31,\"component\":30,\"parent\":20,\"name\":\"Inner:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}],\"links\":{\{links}}}",
    ),
  )
}

///|
/// What breaking the link of component 20 says, or why it is refused, and the links left.
fn broken(links : String, marker~ : String = "") -> String raise {
  let model = linked(links, marker~)
  let said = @components.break_link(model, 20).join(" ") catch {
    @timeline.Refused(why) => "refused: \{why}"
  }
  let left = match model.design.root().get("links") {
    Some(links) => links.stringify()
    None => "none"
  }
  "\{said}\nleft: \{left}"
}

///|
test "a component forgets the file it is linked to" {
  let plain = "\"20\":{\"path\":\"bracket.solidcraft\",\"feature\":3}"
  inspect(
    broken(plain),
    content=(
      #|Bracket keeps its bodies as they are, without their history: that is in the linked file, which can't be read here.
      #|left: none
    ),
  )
  inspect(
    broken("\{plain},\"30\":{\"path\":\"inner.solidcraft\",\"feature\":3}"),
    content=(
      #|Bracket keeps its bodies as they are, without their history: that is in the linked file, which can't be read here.
      #|left: {"30":{"path":"inner.solidcraft","feature":3}}
    ),
  )
  inspect(
    broken("\"20\":{\"path\":\"b.step\",\"feature\":3,\"step_names\":\"file\"}"),
    content=(
      #|Bracket was linked to a file without a history: it keeps its bodies as imported bodies.
      #|left: none
    ),
  )
  inspect(
    broken(
      "\"20\":{\"path\":\"b.solidcraft\",\"feature\":3,\"tree\":{\"components\":{\"7\":30},\"occurrences\":{\"8\":31}}}",
    ),
    content=(
      #|Bracket keeps the linked design's components as ordinary components, with the bodies the link read. The link no longer holds them together: each can now move on its own.
      #|left: none
    ),
  )
}

///|
test "a link that can't be broken stays" {
  let plain = "\"20\":{\"path\":\"bracket.solidcraft\",\"feature\":3}"
  inspect(
    broken(plain, marker="\"marker\":0,"),
    content=(
      #|refused: move the timeline marker to the end before Break Link
      #|left: {"20":{"path":"bracket.solidcraft","feature":3}}
    ),
  )
  inspect(
    broken("\"30\":{\"path\":\"i.solidcraft\",\"feature\":3}"),
    content=(
      #|refused: that component is not linked to a design
      #|left: {"30":{"path":"i.solidcraft","feature":3}}
    ),
  )
  inspect(
    broken(
      "\"20\":{\"path\":\"b.solidcraft\",\"feature\":3,\"tree\":{\"occurrences\":{\"8\":31},\"flexible\":{\"21\":{\"4\":60}}}}",
    ),
    content=(
      #|refused: a place of it is flexible, with joints of its own from the linked design: its link can't be broken here yet
      #|left: {"20":{"path":"b.solidcraft","feature":3,"tree":{"occurrences":{"8":31},"flexible":{"21":{"4":60}}}}}
    ),
  )
}
