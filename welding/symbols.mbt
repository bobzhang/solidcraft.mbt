// Where the welds' symbols stand in the 3D view (`worked` of
// `crates/ui-egui/src/model_weld_symbols.rs`).

///|
/// Where a weld's symbol stands: one tie, or one for each spot of a spot weld that isn't labelled
/// as a row.
pub(all) struct SymbolStand {
  id : UInt64
  /// Empty where the joint is no longer found.
  ties : Array[@beads.Tie]
  /// What this port can't tell of it.
  why : String?
}

///|
/// Where the symbols of the welds stand with the parts as they are now, all or one; not of a weld
/// whose symbol is deleted.
pub fn symbol_stands(
  model : @build.Model,
  id? : UInt64,
) -> Array[SymbolStand] raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root).filter(w => {
    !w.symbol_deleted && (id is None || id == Some(w.id))
  })
  if welds.is_empty() {
    return []
  }
  let world = World::of(model)
  welds.map(w => {
    let spots = @beads.spot_ties(w.settings)
    if spots.length() > 1 && !labelled_as_row(w) {
      return { id: w.id, ties: spots, why: None, }
    }
    // the picks where they are now, or as saved where one is lost
    let settings = world.follow(w.settings).0 catch { _ => w.settings }
    let named = settings.picks
      .values()
      .to_array()
      .flatten()
      .filter_map(p => p.body)
    let first = named.get(0)
    let parts = if named.all(n => Some(n) == first) {
      world.parts
    } else {
      world.parts.filter(p => named.contains(p.name))
    }
    let lost = why => { id: w.id, ties: [], why: Some(why), }
    let tie = try @beads.weld_tie(settings, parts) catch {
      @beads.Refusal::NotCovered(why) =>
        return lost("This port can't do that yet: \{why}")
      _ => return lost("its joint can't be read")
    } noraise {
      tie => tie
    }
    { id: w.id, ties: tie.iter().to_array(), why: None, }
  })
}

///|
fn labelled_as_row(weld : @weld.Record) -> Bool {
  let symbol = match weld.symbol {
    Some(own) => Some(own)
    None => Some(weld.settings.symbol()) catch { _ => None }
  }
  guard symbol is Some(symbol) else { return false }
  [symbol.arrow_side, symbol.other_side].any(side => {
    side is Some(side) && side.kind.is_spot() && side.intermittent is Some(_)
  })
}
