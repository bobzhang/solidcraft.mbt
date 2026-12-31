// The cable routes a design keeps, as JSON: `CableRoute` of `crates/doc/src/routes.rs`.

///|
/// The cable routes, each as it is stored.
pub fn Design::cable_routes(self : Design) -> Array[Json] raise DesignError {
  match self.root().get("cable_routes") {
    None | Some(Null) => []
    Some(Array(list)) => list
    Some(_) => raise Invalid("damaged design: `cable_routes` is not a list")
  }
}

///|
/// Give the design other cable routes in place of all it has.
pub fn Design::set_cable_routes(
  self : Design,
  routes : Array[Json],
) -> Unit raise DesignError {
  // What can't be read isn't replaced: it would be lost.
  let _ = self.cable_routes()
  self.set_items("cable_routes", routes)
}

///|
/// Add a cable route after all others, and give it a new id.
pub fn Design::add_cable_route(
  self : Design,
  route : Map[String, Json],
) -> UInt64 raise DesignError {
  let routes = self.cable_routes()
  self.with_new_id(route, made => self.set_cable_routes([..routes, made]))
}
