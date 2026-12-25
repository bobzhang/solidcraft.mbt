// The bodies nearest to some of a design, for designs of many bodies: only those near them are
// read.

///|
/// A body where it stands, read when it is needed.
priv struct Bystander {
  shown : @build.Shown
  lo : @values.Vec3
  hi : @values.Vec3
  mut part : Result[Part, String]?
}

///|
fn Bystander::read(self : Bystander) -> Result[Part, String] {
  if self.part is Some(part) {
    return part
  }
  let b = self.shown
  let part = match b.brep {
    None => Err("its shape isn't known here")
    Some(brep) =>
      Ok(
        Part::of(
          b.title,
          b.path,
          brep,
          sheet=b.sheet,
          perforated=b.holes is Some(_),
        ),
      ) catch {
        MeasureError(why) => Err(why)
      }
  }
  self.part = Some(part)
  part
}

///|
/// `nearest`, looked for close by first: that is much quicker than far and wide at once.
fn Part::nearest_soon(
  self : Part,
  other : Part,
  within : Double,
) -> (Double, @values.Vec3, @values.Vec3, Bool)? {
  let mut reach = box_gap(self, other) +
    0.01 * self.size.fmax(other.size) +
    self.solid.slack(other.solid)
  while reach < within {
    if self.nearest(other, reach) is Some(near) {
      return Some(near)
    }
    reach = 4.0 * reach
  }
  self.nearest(other, within)
}

///|
/// How far apart two bodies are, 0 where they overlap or touch; None for further than `within`.
/// What they share is made only where their skins don't tell.
fn distance_of(
  a : Part,
  b : Part,
  within : Double,
  touching : Double,
) -> Result[Double?, String] {
  let inside = (!a.sheet && a.solid.holds(b.solid)) ||
    (!b.sheet && b.solid.holds(a.solid))
  let crossing = a.solid.mesh_gap(b.solid, a.solid.slack(b.solid)) is Some(_)
  let near = () => {
    a
    .nearest(b, within)
    .map(near => if near.0 < touching { 0.0 } else { near.0 })
  }
  if !inside && !crossing {
    return Ok(near())
  }
  // Skins that stay apart don't cross, and then neither overlaps unless it holds the other.
  if !inside &&
    a.nearest_soon(b, 1.0e300) is Some((d, _, _, true)) &&
    d >= touching {
    return Ok(if d <= within { Some(d) } else { None })
  }
  if a.sheet || b.sheet {
    return Err(OPEN)
  }
  match shared(a, b) {
    Err(why) => Err(why)
    Ok(Some(overlap)) if overlap.volume > 0.0 => Ok(Some(0.0))
    Ok(_) => Ok(near())
  }
}

///|
/// The body nearest to each of the bodies `subjects`, with those that touch it, `count` at most;
/// and what can't be told. Bodies of one component of the design are not compared.
fn nearest_bodies(
  shown : Array[@build.Shown],
  subjects : Array[String],
  count : Int32,
  touching : Double,
) -> (Array[(String, Array[(String, Double)])], Array[Unchecked]) {
  let unchecked = []
  let all : Array[Bystander] = []
  let untold = (title : String, why : String) => {
    unchecked.push({ a: title, b: None, why, distance: None, })
  }
  for b in shown {
    if b.bounds() is Some((lo, hi)) {
      all.push({ shown: b, lo, hi, part: None, })
      continue
    }
    // The box of its mesh is a little larger.
    let body : Bystander = {
      shown: b,
      lo: @values.vec3_zero,
      hi: @values.vec3_zero,
      part: None,
    }
    match body.read() {
      Ok(part) => all.push({ ..body, lo: part.lo, hi: part.hi, })
      Err(why) => untold(b.title, why)
    }
  }
  let known : Map[(Int32, Int32), Double?] = Map([])
  let failed : Set[Int32] = Set([])
  let read = (i : Int32) => {
    match all[i].read() {
      Ok(part) => Some(part)
      Err(why) => {
        if !failed.contains(i) {
          failed.insert(i)
          unchecked.push({
            a: all[i].shown.title,
            b: None,
            why,
            distance: None,
          })
        }
        None
      }
    }
  }
  let lists = []
  for i, a in all {
    guard subjects.contains(a.shown.title) && read(i) is Some(own) else {
      continue
    }
    let others = []
    for j, b in all {
      let (p, q) = (a.shown.path, b.shown.path)
      if j != i && (p.is_empty() || p.get(0) != q.get(0)) {
        let gap = (a : Double, b : Double, c : Double, d : Double) => {
          (c - b).fmax(a - d).fmax(0.0)
        }
        let away = @values.vec3(
          gap(a.lo.x, a.hi.x, b.lo.x, b.hi.x),
          gap(a.lo.y, a.hi.y, b.lo.y, b.hi.y),
          gap(a.lo.z, a.hi.z, b.lo.z, b.hi.z),
        ).len()
        others.push((away, j))
      }
    }
    others.sort()
    let found : Array[(Double, Int32)] = []
    for other in others {
      let (away, j) = other
      let bound = match found.get(0) {
        Some(least) => least.0
        None => 1.0e300
      }
      if away > bound + touching {
        break
      }
      let pair = if i < j { (i, j) } else { (j, i) }
      if !known.contains(pair) {
        guard read(j) is Some(part) else { continue }
        match distance_of(own, part, bound, touching) {
          Ok(Some(d)) => known[pair] = Some(d)
          Ok(None) => continue
          Err(why) => {
            unchecked.push({
              a: all[pair.0].shown.title,
              b: Some(all[pair.1].shown.title),
              why,
              distance: None,
            })
            known[pair] = None
          }
        }
      }
      if known[pair] is Some(d) {
        found.push((d, j))
        found.sort()
      }
    }
    lists.push(
      (
        a.shown.title,
        found.iter().take(count).map(f => (all[f.1].shown.title, f.0)).collect(),
      ),
    )
  }
  (lists, unchecked)
}
