// Bodies read once for all their places.

///|
/// What was read of bodies, by the number of their own shape, and where it stood.
priv struct Readings {
  known : Map[Int32, (Part, @build.Placement)]
  shelf : Shelf
  /// Triangles of the known ones together, which stay in memory.
  mut weight : Int32
}

///|
/// As many triangles of different bodies as there is memory for in a browser: they take a quarter
/// of a kilobyte each, and what is worked out meanwhile as much again.
const MOST_KEPT : Int32 = 10_000_000

///|
/// Why no more bodies can be read: `done` of `all` are.
fn Readings::full(self : Readings, done : Int32, all : Int32) -> String? {
  if self.weight <= MOST_KEPT {
    None
  } else {
    Some(
      "\{done} of the \{all} bodies already have \{(self.weight + 500_000) / 1_000_000} million triangles in \{self.known.length()} different shapes, more than there is memory for. Choose fewer bodies.",
    )
  }
}

///|
/// What a part is measured from.
priv enum Own {
  Kept(@between.Solid)
  /// Another part's, moved here: made when it is asked for.
  Moved(Copy)
}

///|
priv struct Copy {
  shelf : Shelf
  make : () -> @between.Solid
  mut made : @between.Solid?
  /// When it was last asked for.
  mut asked : Int32
  /// What the part's nearest points are looked for on.
  kits : Map[Int32, FaceKit?]
}

///|
/// The moved copies at hand. A large assembly has thousands, more than there is memory for at
/// once, and pairs ask for the same few again and again.
priv struct Shelf {
  mut copies : Array[Copy]
  mut weight : Int32
  mut asks : Int32
  /// Triangles of all of them together; past that the ones not asked for longest go.
  limit : Int32
}

///|
/// Triangles of the moved copies kept at once.
const SHELF : Int32 = 1_000_000

///|
fn Shelf::new(limit : Int32) -> Shelf {
  { copies: [], weight: 0, asks: 0, limit, }
}

///|
fn Copy::solid(self : Copy) -> @between.Solid {
  let shelf = self.shelf
  shelf.asks += 1
  self.asked = shelf.asks
  if self.made is Some(solid) {
    return solid
  }
  let solid = (self.make)()
  self.made = Some(solid)
  shelf.copies.push(self)
  shelf.weight += solid.weight()
  if shelf.weight > shelf.limit {
    shelf.clear()
  }
  solid
}

///|
/// Takes away the half not asked for longest.
fn Shelf::clear(self : Shelf) -> Unit {
  self.copies.sort_by_key(c => -c.asked)
  let stay = []
  let mut weight = 0
  for c in self.copies {
    let w = match c.made {
      Some(solid) => solid.weight()
      None => 0
    }
    // The last two are the pair being looked at.
    if stay.length() < 2 || weight + w <= self.limit / 2 {
      stay.push(c)
      weight += w
    } else {
      c.made = None
      c.kits.clear()
    }
  }
  self.copies = stay
  self.weight = weight
}

///|
fn Part::solid(self : Part) -> @between.Solid {
  match self.own {
    Kept(solid) => solid
    Moved(copy) => copy.solid()
  }
}

///|
fn Readings::new() -> Readings {
  { known: Map([]), shelf: Shelf::new(SHELF), weight: 0, }
}

///|
/// The way from one place to another; None where the first is not only turned and shifted.
fn way(
  from : @build.Placement,
  to : @build.Placement,
) -> ((@values.Vec3) -> @values.Vec3)? {
  let axes = (p : @build.Placement) => {
    (
      p.vector(@values.vec3(1.0, 0.0, 0.0)),
      p.vector(@values.vec3(0.0, 1.0, 0.0)),
      p.vector(@values.vec3(0.0, 0.0, 1.0)),
    )
  }
  let rigid = (p : @build.Placement) => {
    let (x, y, z) = axes(p)
    (x.len() - 1.0).abs() < 1.0e-9 &&
    (y.len() - 1.0).abs() < 1.0e-9 &&
    (x.cross(y) - z).len() < 1.0e-9
  }
  guard rigid(from) && rigid(to) else { return None }
  let (x, y, z) = axes(from)
  let origin = from.point(@values.vec3_zero)
  Some(p => {
    let off = p - origin
    to.point(@values.vec3(off.dot(x), off.dot(y), off.dot(z)))
  })
}

///|
/// A body where it stands, `brep` its record there.
fn Readings::part(
  self : Readings,
  b : @build.Shown,
  brep : @brep.Brep,
) -> Part raise @between.MeasureError {
  let perforated = b.holes is Some(_)
  if self.known.get(b.own_revision) is Some((read, place)) &&
    way(place, b.place) is Some(to) {
    let make = () => read.solid().moved(brep, to)
    let kits : Map[Int32, FaceKit?] = Map([])
    let copy : Copy = { shelf: self.shelf, make, made: None, asked: 0, kits, }
    // Most copies are nowhere near another body, and their boxes say so.
    let (lo, hi) = read.solid().box_at(to)
    let grown = read.solid().slack(read.solid())
    let by = @values.vec3(grown, grown, grown)
    return {
      ..read,
      title: b.title,
      path: b.path,
      brep,
      own: Moved(copy),
      lo: lo - by,
      hi: hi + by,
      sheet: b.sheet,
      perforated,
      kits,
    }
  }
  let part = Part::of(b.title, b.path, brep, sheet=b.sheet, perforated~)
  if self.known.get(b.own_revision) is None {
    self.weight += part.solid().weight()
  }
  self.known[b.own_revision] = (part, b.place)
  part
}
