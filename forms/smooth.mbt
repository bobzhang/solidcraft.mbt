// Points moved towards the middle of their neighbours. A point on a rim or a crease slides along
// it as it is given, and a corner stays. Ported from
// `solidcore/crates/solidcore-forms/src/form_cage/smooth.rs` and
// `crates/feature-forms/src/smooth.rs`.

///|
const MAX_ITERATIONS : Int32 = 100

///|
/// The most corners of all faces of a level.
const MAX_CORNERS : Int32 = 240000

///|
/// The most neighbours and face corners looked at in all steps together.
const MAX_WORK : Int64 = 100000000

///|
/// The cosine of 75 degrees. Where a rim or a crease turns by more, it has a corner.
const CORNER : Double = 0.25881904510252074

///|
#derive(Eq)
pub(all) enum Smoothing {
  /// The whole step: bumps go, and what is round shrinks.
  Smooth
  /// The part of it along the cage: the points spread out evenly.
  EvenOut
}

///|
/// The faces of a level of a cage and the points that find their neighbours in it.
pub(all) struct SmoothLevel {
  faces : Array[Array[Int32]]
  creased : Array[(Int32, Int32)]
  /// Points that may move, each with a weight from 0 to 1.
  moving : Array[(Int32, Double)]
}

///|
/// A point inside: its neighbours, and its faces to even it out.
priv struct Site {
  id : Int32
  reach : Double
  ring : Array[Int32]
  faces : Array[Array[Int32]]
}

///|
/// A stretch of a rim or a crease. An open one starts and ends at points that stay.
priv struct Run {
  ids : Array[Int32]
  reach : Array[Double]
  /// How far along the line each point is.
  along : Array[Double]
  /// The rim as given, each corner with the length up to it; a closed one has its first point at
  /// the end again.
  line : Array[(Double, @values.Vec3)]
}

///|
/// One step: each point towards the middle of its two neighbours along the line.
fn Run::slide(self : Run) -> Unit {
  let n = self.along.length()
  let total = self.line[self.line.length() - 1].0
  let along = self.along.copy()
  for i in 0..<n {
    let back = if i > 0 { along[i - 1] } else { along[n - 1] - total }
    let ahead = if i + 1 < n { along[i + 1] } else { along[0] + total }
    self.along[i] = along[i] + self.reach[i] * ((back + ahead) / 2.0 - along[i])
  }
}

///|
/// The place this far along the line; a closed one goes round.
fn Run::place(self : Run, along : Double) -> @values.Vec3 {
  let n = self.line.length()
  let along = if n > self.ids.length() {
    let total = self.line[n - 1].0
    let total = if total > @double.min_positive {
      total
    } else {
      @double.min_positive
    }
    let rest = along % total
    if rest < 0.0 {
      rest + total
    } else {
      rest
    }
  } else {
    along
  }
  // The corners up to there.
  let mut low = 0
  let mut high = n
  while low < high {
    let mid = (low + high) / 2
    if self.line[mid].0 <= along {
      low = mid + 1
    } else {
      high = mid
    }
  }
  let (start, from) = self.line[if low > 0 { low - 1 } else { 0 }]
  if low >= n {
    return from
  }
  let (end, to) = self.line[low]
  from + (to - from).scale((along - start) / (end - start))
}

///|
/// The edges of a level, in order, and whether each is on a rim or creased.
fn SmoothLevel::sharp_edges(
  self : SmoothLevel,
  count : Int32,
) -> Array[(Int32, Int32, Bool)] raise FormError {
  if self.faces.length() > MAX_FACES || self.creased.length() > MAX_CORNERS {
    misfit("smoothing cage budget exceeded")
  }
  let uses : Map[Int64, Int32] = Map([])
  let mut corners = 0
  for f in self.faces {
    corners += f.length()
    if f.length() < 3 || corners > MAX_CORNERS {
      misfit(
        "smoothing needs faces of three or more points within the cage budget",
      )
    }
    for i, a in f {
      let b = f[(i + 1) % f.length()]
      if a == b || a < 0 || b < 0 || a >= count || b >= count {
        misfit("invalid smoothing face")
      }
      let k = key(a, b)
      uses[k] = uses.get(k).unwrap_or(0) + 1
    }
  }
  let creased : Map[Int64, Unit] = Map([])
  for e in self.creased {
    creased[key(e.0, e.1)] = ()
  }
  sorted_keys(uses).map(k => {
    let (a, b) = ends(k)
    (a, b, uses.get(k) != Some(2) || creased.contains(k))
  })
}

///|
/// Move points `iterations` times by `strength` times their weight towards the middle of their
/// neighbours, each step from where all were before it. `points` has a place for every point.
/// Gives the points that have moved, in order.
pub fn smooth_levels(
  points : Array[@values.Vec3],
  levels : Array[SmoothLevel],
  mode : Smoothing,
  strength : Double,
  iterations : Int32,
) -> Array[(Int32, @values.Vec3)] raise FormError {
  if points.is_empty() || points.length() > MAX_POINTS || !points.all(bounded) {
    misfit("smoothing needs finite points within the Form coordinate budget")
  }
  if !(strength > 0.0 && strength <= 1.0) {
    misfit("strength must be above 0 and at most 1")
  }
  if iterations < 1 || iterations > MAX_ITERATIONS {
    misfit("iterations must be 1 to 100")
  }
  if levels.length() > MAX_LEVELS + 1 {
    misfit("smoothing cage budget exceeded")
  }
  let listed = Array::make(points.length(), false)
  let sites : Array[Site] = []
  let runs : Array[Run] = []
  for level in levels {
    level.collect(points, listed, mode, strength, sites, runs)
  }
  let mut work = 0L
  for site in sites {
    work += site.ring.length().to_int64()
    for f in site.faces {
      work += f.length().to_int64()
    }
  }
  if work * iterations.to_int64() > MAX_WORK {
    misfit("smoothing work budget exceeded; select fewer points or iterations")
  }
  let current = points.copy()
  let next = []
  for _ in 0..<iterations {
    next.clear()
    for site in sites {
      next.push((site.id, site.moved(current, mode)))
    }
    for run in runs {
      run.slide()
      for i, id in run.ids {
        if run.reach[i] > 0.0 {
          next.push((id, run.place(run.along[i])))
        }
      }
    }
    for pair in next {
      current[pair.0] = pair.1
    }
  }
  if !current.all(bounded) {
    misfit("smoothed points exceed the Form coordinate budget")
  }
  let out = []
  for id, moved in listed {
    if moved && (current[id] - points[id]).length() > 1.0e-9 {
      out.push((id, current[id]))
    }
  }
  out
}

///|
/// What the moving points of a level do: those inside to `sites`, those on rims and creases to
/// `runs`.
fn SmoothLevel::collect(
  self : SmoothLevel,
  points : Array[@values.Vec3],
  listed : Array[Bool],
  mode : Smoothing,
  strength : Double,
  sites : Array[Site],
  runs : Array[Run],
) -> Unit raise FormError {
  let n = points.length()
  let weights = Array::make(n, -1.0)
  for pair in self.moving {
    let (id, weight) = pair
    if !(weight >= 0.0 && weight <= 1.0) {
      misfit("give each point a weight from 0 to 1")
    }
    if id < 0 || id >= n || listed[id] {
      misfit("a point to smooth is not in the cage or is listed twice")
    }
    listed[id] = true
    weights[id] = weight
  }
  // The other ends of the edges at each moving point, and of the sharp edges at every point.
  let rings : Array[Array[Int32]] = Array::makei(n, _ => [])
  let chains : Array[Array[Int32]] = Array::makei(n, _ => [])
  for e in self.sharp_edges(n) {
    let (a, b, sharp) = e
    for pair in [(a, b), (b, a)] {
      let (id, other) = pair
      if weights[id] >= 0.0 {
        rings[id].push(other)
      }
      if sharp {
        chains[id].push(other)
      }
    }
  }
  let around : Array[Array[Array[Int32]]] = Array::makei(n, _ => [])
  if mode is EvenOut {
    for f in self.faces {
      for id in f {
        if weights[id] >= 0.0 {
          around[id].push(f)
        }
      }
    }
  }
  // The points that slide.
  let sliding = Array::make(n, false)
  for id, ring in rings {
    if ring.is_empty() {
      continue
    }
    match chains[id] {
      [] =>
        sites.push({
          id,
          reach: strength * weights[id],
          ring,
          faces: around[id],
        })
      [a, b] if ring.length() > 2 => {
        let before = points[id] - points[a]
        let after = points[b] - points[id]
        if before.dot(after) >= CORNER * before.length() * after.length() {
          sliding[id] = true
        }
      }
      _ => ()
    }
  }
  // A run begins beside a point that stays. What is left then are whole rims.
  let placed = Array::make(n, false)
  let begin = (stop : Int32, first : Int32) => {
    let ids = if stop >= 0 { [stop] } else { [] }
    let mut from = stop
    let mut id = first
    while sliding[id] && !placed[id] {
      placed[id] = true
      ids.push(id)
      let next = if from == chains[id][0] {
        chains[id][1]
      } else {
        chains[id][0]
      }
      from = id
      id = next
    }
    ids.push(id)
    let line = []
    let mut length = 0.0
    for i, id in ids {
      if i > 0 {
        length += (points[id] - points[ids[i - 1]]).length()
      }
      line.push((length, points[id]))
    }
    if stop < 0 {
      ids.pop() |> ignore
    }
    runs.push({
      ids,
      reach: ids.map(id => {
        if sliding[id] {
          strength * weights[id]
        } else {
          0.0
        }
      }),
      along: Array::makei(ids.length(), i => line[i].0),
      line,
    })
  }
  for id in 0..<n {
    if sliding[id] {
      for stop in chains[id] {
        if !placed[id] && !sliding[stop] {
          begin(stop, id)
        }
      }
    }
  }
  for id in 0..<n {
    if sliding[id] && !placed[id] {
      begin(-1, id)
    }
  }
}

///|
/// Where one step puts the point.
fn Site::moved(
  self : Site,
  points : Array[@values.Vec3],
  mode : Smoothing,
) -> @values.Vec3 {
  let point = points[self.id]
  let mut step = centroid(self.ring.map(id => points[id])) - point
  if mode is EvenOut {
    // Twice the area of each face, as a vector.
    let mut area = @values.vec3(0, 0, 0)
    for f in self.faces {
      for i, a in f {
        let b = f[(i + 1) % f.length()]
        area = area + (points[a] - point).cross(points[b] - point)
      }
    }
    step = match unit(area) {
      Some(normal) => step - normal.scale(step.dot(normal))
      None => @values.vec3(0, 0, 0)
    }
  }
  point + step.scale(self.reach)
}

///|
/// As `smooth_levels` for a cage that isn't refined; `points` are its own or those of its
/// surface. A sharp point stays.
pub fn Cage::smooth(
  self : Cage,
  points : Array[@values.Vec3],
  moving : Array[(Int32, Double)],
  mode : Smoothing,
  strength : Double,
  iterations : Int32,
) -> Array[(Int32, @values.Vec3)] raise FormError {
  let sharp : Map[Int32, Unit] = Map([])
  for c in self.vertex_creases {
    if c.sharpness > 0.0 {
      sharp[c.vertex] = ()
    }
  }
  let creased = []
  for c in self.edge_creases {
    if c.sharpness > 0.0 {
      creased.push((c.a, c.b))
    }
  }
  let moving = moving.filter(m => !sharp.contains(m.0))
  smooth_levels(
    points,
    [{ faces: self.faces, creased, moving, }],
    mode,
    strength,
    iterations,
  )
}
