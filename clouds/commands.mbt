// Insert, change, read again and delete a design's point clouds. Ported from
// `crates/engine/src/cmd/point_cloud.rs`. A web page can't read a file by its path: Reload takes the
// file's bytes.

///|
/// What inserting or reading a cloud gave.
pub struct Read {
  cloud : PointCloud
  /// What was left out, to be shown.
  said : Array[String]
}

///|
fn unit_of(name : String) -> (String, Double) raise Refused {
  for u in units {
    if u.0.equal_ignore_ascii_case(name) {
      return u
    }
  }
  refuse("the units must be one of mm, cm, m, in, ft (not `\{name}`)")
}

///|
/// Whether a filter picks from the names of a property that has none.
fn picks_from_no_names(complex : @meshio.Complex, f : Filter) -> Bool {
  f.keep is Values(_) && complex.names(f.property) is None
}

///|
/// A cloud's colours and filters are by properties it has.
fn PointCloud::check_properties(self : PointCloud) -> Unit raise Refused {
  let names = self.property_names()
  let used = self.filters.map(f => f.property)
  if self.color_by is Property && self.color_property is Some(name) {
    used.insert(0, name)
  }
  for name in used {
    if !names.contains(name) {
      refuse(
        "the point cloud has no property `\{name}` (it has \{names.join(", ")})",
      )
    }
  }
  for f in self.filters {
    if picks_from_no_names(self.complex, f) {
      refuse("`\{f.property}` has no named values: filter it with a range")
    }
  }
}

///|
/// How a cloud is shown, changed: what isn't given stays. A colour given alone means one colour, and
/// `color=None` the file's.
fn PointCloud::shown_as(
  self : PointCloud,
  point_size : Double?,
  color_by : String?,
  color : Color??,
  range : (Double, Double)??,
  filters : Array[Filter]?,
) -> PointCloud raise Refused {
  if point_size is Some(v) && !(v >= MIN_SIZE && v <= MAX_SIZE) {
    refuse(
      "the point size must be a number of pixels from \{MIN_SIZE} to \{MAX_SIZE}",
    )
  }
  if color is Some(Some(c)) && ![c.r, c.g, c.b].all(v => v >= 0.0 && v <= 1.0) {
    refuse("the colour must be red, green and blue with each from 0 to 1")
  }
  if range is Some(Some((lo, hi))) &&
    !(lo < hi && lo.abs() <= MAX_COORD && hi.abs() <= MAX_COORD) {
    refuse("the range of the colours must be two numbers, lowest first")
  }
  if filters is Some(list) &&
    !(list.length() <= MAX_FILTERS && list.all(f => f.is_right())) {
    refuse(
      "there may be at most \{MAX_FILTERS} filters, each with a range, lowest first, or at most \{MAX_NAMES} values",
    )
  }
  let mut c = self
  match color {
    None => ()
    Some(None) => c = { ..c, color_by: File, }
    Some(Some(_) as color) => c = { ..c, color, color_by: Single, }
  }
  if color_by is Some(name) {
    let (by, property) : (ColorBy, String?) = match name {
      "file" => (File, None)
      "single" => (Single, None)
      "height" => (Height, None)
      _ => (Property, Some(name))
    }
    if property != c.color_property && range is None {
      // Another property's values have another range.
      c = { ..c, height_range: None, }
    }
    c = { ..c, color_by: by, color_property: property, }
  }
  if range is Some(range) {
    c = { ..c, height_range: range, }
  }
  if filters is Some(filters) {
    c = { ..c, filters: filters.copy(), }
  }
  if point_size is Some(v) {
    c = { ..c, point_size: v, }
  }
  c.check_properties()
  c
}

///|
fn file_name(path : String) -> String {
  let mut from = 0
  for i in 0..<path.length() {
    if path[i] is ('/' | '\\') {
      from = i + 1
    }
  }
  path[from:].to_owned()
}

///|
/// Put a file of scanned points into the design as a cloud. `unit` is what the file is in, one of
/// `units`; `up` the axis it has up. A file with more than `most` points is thinned evenly. `center`:
/// the middle of its base at the origin.
pub fn insert(
  design : @design.Design,
  bytes : BytesView,
  file : String,
  name~ : String = "",
  unit? : String,
  up~ : Up = Z,
  most~ : Int32 = USUAL_POINTS,
  center~ : Bool = false,
  point_size? : Double,
  color_by? : String,
  color? : Color?,
  color_range? : (Double, Double)?,
  filters? : Array[Filter],
) -> Read raise Refused {
  let (unit, scale) = unit_of(unit.unwrap_or(usual_unit(file)))
  if !(most >= 1 && most <= MAX_POINTS) {
    refuse(
      "the most points kept must be a whole number from 1 to \{MAX_POINTS}",
    )
  }
  let taken = []
  for json in stored(design) {
    if json is { "name": String(name), .. } {
      taken.push(name)
    }
  }
  let read = read(bytes, file, scale~, most~) catch {
    Refused(why) => refuse("\{file}: \{why}")
  }
  let file = file_name(file)
  let name = if !name.trim().is_empty() {
    name
  } else {
    let stem = match file.rev_find(".") {
      Some(at) if at > 0 => file[:at].trim().to_owned()
      _ => file.trim().to_owned()
    }
    let base = if stem == "" { "Point Cloud" } else { stem }
    let mut name = base
    let mut k = 1
    while taken.contains(name) {
      k += 1
      name = "\{base} (\{k})"
    }
    name
  }
  let mut cloud = {
    id: 0,
    name,
    file,
    origin: read.origin,
    points: read.points,
    colors: read.colors,
    source_points: read.source_points,
    units: unit,
    up: Z,
    transform: @joints.Mat::identity(),
    point_size: 2.0,
    color_by: File,
    color: None,
    height_range: None,
    visible: true,
    complex: read.complex,
    color_property: None,
    filters: [],
    source: file,
    max_points: Some(most.to_uint64()),
    record: Map([]),
    files: None,
  }
  // The points are read as the file has them, then stood up, before `center` looks at them.
  cloud = cloud
    .turned_up(up)
    .shown_as(point_size, color_by, color, color_range, filters)
  if center && cloud.local_bounds() is Some((lo, hi)) {
    let to = @joints.Mat::from_columns([
      [1, 0, 0, 0],
      [0, 1, 0, 0],
      [0, 0, 1, 0],
      [-(lo.x + hi.x) / 2.0, -(lo.y + hi.y) / 2.0, -lo.z, 1],
    ])
    cloud = { ..cloud, transform: to.unwrap_or(cloud.transform), }
  }
  cloud.check()
  let files = []
  let record = cloud.record(files)
  let id = design.add_point_cloud(record, files) catch {
    e => refuse(@timeline.said(e))
  }
  let whole : Map[String, Json] = Map([("id", Json::number(id.to_double()))])
  for key, value in record {
    whole[key] = value
  }
  let cloud = { ..cloud, id, record: whole, files: Files::of(whole), }
  { cloud, said: read.said, }
}

///|
/// Which of the design's clouds is meant.
fn at(clouds : Array[Json], id : UInt64) -> Int32 raise Refused {
  for i, json in clouds {
    if json is { "id": Number(v, ..), .. } && v == id.to_double() {
      return i
    }
  }
  refuse("no point cloud `\{id}`")
}

///|
/// Put a cloud in place of the one it was read as.
fn PointCloud::put(
  self : PointCloud,
  design : @design.Design,
) -> PointCloud raise Refused {
  let clouds = stored(design).copy()
  let i = at(clouds, self.id)
  let files = []
  // A plain design has the numbers in its text: from now on they are files.
  let own : Map[String, Bytes] = Map([])
  let _ = @design.cloud_packed(clouds[i], own) catch {
    e => refuse(@timeline.said(e))
  }
  for name, bytes in own {
    files.push((name, bytes))
  }
  let record = self.record(files)
  clouds[i] = Json::object(record)
  design.set_point_clouds(clouds, files~) catch {
    e => refuse(@timeline.said(e))
  }
  { ..self, record, files: Files::of(record), }
}

///|
/// Change a cloud; what isn't given stays. `unit` scales the points from the unit that they came in
/// as; `up` turns them, in the cloud's own placement; `matrix` is where the cloud sits, row by row,
/// 12 or 16 numbers. `known` are clouds read before, whose numbers needn't be read again.
pub fn edit(
  design : @design.Design,
  id : UInt64,
  name? : String,
  visible? : Bool,
  unit? : String,
  up? : Up,
  matrix? : Json,
  tolerance~ : Double = @scan.MATRIX_TOLERANCE,
  point_size? : Double,
  color_by? : String,
  color? : Color?,
  color_range? : (Double, Double)?,
  filters? : Array[Filter],
  known~ : ArrayView[PointCloud] = [],
) -> PointCloud raise Refused {
  let clouds = stored(design)
  let i = at(clouds, id)
  let mut c = PointCloud::of(design, clouds[i], known)
  if name is Some(name) && !name.trim().is_empty() {
    let name = name.trim().to_owned()
    for k, json in clouds {
      if k != i && json is { "name": String(other), .. } && other == name {
        refuse("another point cloud is named `\{name}`")
      }
    }
    c = { ..c, name, }
  }
  if unit is Some(unit) {
    let (unit, scale) = unit_of(unit)
    let f = scale / unit_scale(c.units).unwrap_or(1.0)
    if f != 1.0 {
      c = {
        ..c,
        origin: c.origin.scale(f),
        points: c.points.map(v => Float::from_double(v.to_double() * f)),
        files: None,
      }
    }
    c = { ..c, units: unit, }
  }
  if up is Some(up) {
    c = c.turned_up(up)
  }
  if matrix is Some(matrix) {
    let transform = @scan.placement(matrix, tolerance~) catch {
      Refused(why) => refuse(why)
    }
    c = { ..c, transform, }
  }
  c = c.shown_as(point_size, color_by, color, color_range, filters)
  if visible is Some(visible) {
    c = { ..c, visible, }
  }
  // A scale that puts a point out of range is refused, and the cloud stays as it was.
  c.check()
  c.put(design)
}

///|
/// Read a cloud's file again, `bytes` being what it holds now. The name, placement, unit, up axis,
/// colours and the filters by properties that it still has stay. It is read with the limit that it
/// was inserted with, so one that grew is thinned only past that.
pub fn reload(
  design : @design.Design,
  id : UInt64,
  bytes : BytesView,
  file? : String,
) -> Read raise Refused {
  let clouds = stored(design)
  let mut c = PointCloud::of(design, clouds[at(clouds, id)], [])
  let from = match file {
    Some(file) => file
    None if c.source != "" => file_name(c.source)
    None => refuse("point cloud `\{c.name}` does not remember its file")
  }
  let most = match c.max_points {
    None => USUAL_POINTS
    Some(n) if n < MAX_POINTS.to_uint64() => n.to_int()
    Some(_) => MAX_POINTS
  }
  let read = read(bytes, from, scale=unit_scale(c.units).unwrap_or(1.0), most~) catch {
    Refused(why) => refuse("\{from}: \{why}")
  }
  // The file is read as it has its points, then stood up as the cloud was.
  let up = c.up
  c = {
    ..c,
    up: Z,
    origin: read.origin,
    points: read.points,
    colors: read.colors,
    source_points: read.source_points,
    complex: read.complex,
    files: None,
  }.turned_up(up)
  if file is Some(file) {
    c = { ..c, file: file_name(file), source: file_name(file), }
  }
  // What the file no longer has is no longer coloured or filtered by.
  let names = c.property_names()
  let filters = c.filters.filter(f => {
    names.contains(f.property) && !picks_from_no_names(c.complex, f)
  })
  c = { ..c, filters, }
  if c.color_by is Property &&
    !(c.color_property is Some(name) && names.contains(name)) {
    c = { ..c, color_by: File, color_property: None, }
  }
  c.check()
  { cloud: c.put(design), said: read.said, }
}

///|
/// Take a cloud out of the design.
pub fn delete(design : @design.Design, id : UInt64) -> Unit raise Refused {
  let clouds = stored(design).copy()
  let _ = clouds.remove(at(clouds, id))
  design.set_point_clouds(clouds) catch {
    e => refuse(@timeline.said(e))
  }
}
