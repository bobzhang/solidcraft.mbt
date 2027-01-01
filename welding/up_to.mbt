// `weld.size_up_to`: a size measured up to something picked, for the panel to write.

///|
/// The size `key` of the fillet `asked` that reaches `target`, in millimetres. Nothing is saved;
/// the sizes and the symbol asked for aren't read.
pub fn size_up_to(
  model : @build.Model,
  asked : Map[String, Json],
  key : String,
  target : Json,
) -> Double raise @timeline.Refused {
  let asked = asked.copy()
  asked.remove("size")
  asked.remove("symbol")
  let (settings, _) = settings_of(model, asked)
  let target = exact(target)
  let target = told(() => @weld.Pick::read(target))
  let named = [..settings.picks.values().to_array().flatten(), target].filter_map(p => {
      p.body
    },
  )
  let parts = []
  for body in model.bodies() {
    if named.contains(body.title) {
      guard body.brep is Some(brep) else {
        refuse(
          "This port can't do that yet: a weld on a body it can't rebuild (`\{body.title}`)",
        )
      }
      parts.push(@beads.Part::new(body.title, brep))
    }
  }
  if named.any(name => !parts.any(p => p.name == name)) {
    refuse("picked body does not exist")
  }
  @beads.size_up_to(settings, parts, key, target) catch {
    e => refuse(words(model, e.message()))
  }
}
