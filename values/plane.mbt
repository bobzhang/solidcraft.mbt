///|
/// A sketch plane: an origin and two orthonormal in-plane axes. The normal is
/// `x × y`; the world point of sketch point `(u, v)` is `origin + u·x + v·y`.
/// The axes are saved as `x_dir` and `y_dir`.
#derive(Eq, Debug)
pub(all) struct Plane {
  origin : Vec3
  x : Vec3
  y : Vec3
}

///|
/// Top: sketch x = +X, y = +Y, normal +Z.
pub let plane_xy : Plane = { origin: vec3_zero, x: vec3_x, y: vec3_y, }

///|
/// Front: sketch x = +X, y = −Z, normal +Y.
pub let plane_xz : Plane = {
  origin: vec3_zero,
  x: vec3_x,
  y: { x: 0.0, y: 0.0, z: -1.0, },
}

///|
/// Right: sketch x = +Y, y = +Z, normal +X.
pub let plane_yz : Plane = { origin: vec3_zero, x: vec3_y, y: vec3_z, }

///|
/// Named origin plane: `XY`, `XZ`, `YZ` or `TOP`, `FRONT`, `RIGHT`
/// (case-insensitive).
pub fn Plane::named(name : String) -> Plane? {
  match name.to_upper() {
    "XY" | "TOP" => Some(plane_xy)
    "XZ" | "FRONT" => Some(plane_xz)
    "YZ" | "RIGHT" => Some(plane_yz)
    _ => None
  }
}

///|
pub impl ToJson for Plane with fn to_json(self) {
  { "origin": self.origin, "x_dir": self.x, "y_dir": self.y }
}

///|
pub impl @json.FromJson for Plane with fn from_json(json, path) {
  match json {
    { "origin": o, "x_dir": x, "y_dir": y, .. } =>
      {
        origin: @json.FromJson::from_json(o, path.add_key("origin")),
        x: @json.FromJson::from_json(x, path.add_key("x_dir")),
        y: @json.FromJson::from_json(y, path.add_key("y_dir")),
      }
    _ => raise @json.JsonDecodeError((path, "expected origin, x_dir and y_dir"))
  }
}
