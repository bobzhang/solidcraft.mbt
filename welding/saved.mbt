// The welds a design has, read from it and put back.

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused::Refused(why)
}

///|
/// Runs `f`, with a weld's refusal as the command's.
fn[T] told(f : () -> T raise @weld.Refused) -> T raise @timeline.Refused {
  f() catch {
    e => refuse(e.message())
  }
}

///|
fn root_of(model : @build.Model) -> Map[String, Json] raise @timeline.Refused {
  model.design.root() catch {
    e => refuse(@timeline.said(e))
  }
}

///|
fn records_in(
  root : Map[String, Json],
) -> Array[@weld.Record] raise @timeline.Refused {
  match root.get("welds") {
    None => []
    Some(saved) => told(() => @weld.read_records(saved))
  }
}

///|
/// The design's welds in the order it saves them.
pub fn welds(
  model : @build.Model,
) -> Array[@weld.Record] raise @timeline.Refused {
  records_in(root_of(model))
}

///|
fn ids_in(root : Map[String, Json], name : String) -> Array[UInt64] {
  guard root.get(name) is Some(Array(items)) else { return [] }
  items.filter_map(whole)
}

///|
fn whole(value : Json) -> UInt64? {
  match value {
    Number(x, ..) if x >= 0.0 && x < 9.0e15 && x.floor() == x =>
      Some(x.to_uint64())
    _ => None
  }
}

///|
fn of_id(id : UInt64) -> Json {
  Json::number(id.to_double(), repr=id.to_string())
}

///|
fn put_ids(
  into : Map[String, Json],
  name : String,
  ids : Array[UInt64],
) -> Unit {
  if ids.is_empty() {
    into.remove(name)
  } else {
    into[name] = Json::array(ids.map(of_id))
  }
}

///|
fn put_welds(root : Map[String, Json], welds : Array[@weld.Record]) -> Unit {
  if welds.is_empty() {
    root.remove("welds")
  } else {
    root["welds"] = Json::array(welds.map(w => w.to_json()))
  }
}

///|
fn take(
  model : @build.Model,
  root : Map[String, Json],
) -> Unit raise @timeline.Refused {
  model.design.take_root(root) catch {
    e => refuse(@timeline.said(e))
  }
}

///|
/// The welds whose symbols are hidden in the 3D view.
fn hidden_in(root : Map[String, Json]) -> Array[UInt64] {
  match root.get("visibility") {
    Some(Object(visibility)) => ids_in(visibility, "hidden_weld_symbols")
    _ => []
  }
}

///|
fn put_hidden(root : Map[String, Json], ids : Array[UInt64]) -> Unit {
  let visibility = match root.get("visibility") {
    Some(Object(visibility)) => visibility.copy()
    _ => Map([])
  }
  put_ids(visibility, "hidden_weld_symbols", ids)
  if visibility.is_empty() {
    root.remove("visibility")
  } else {
    root["visibility"] = Json::object(visibility)
  }
}

///|
pub fn hidden_symbols(
  model : @build.Model,
) -> Array[UInt64] raise @timeline.Refused {
  hidden_in(root_of(model))
}
