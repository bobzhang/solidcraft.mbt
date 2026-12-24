// What an extrude stores of the profiles it takes. Ported from `ProfileSel` of
// `crates/doc/src/document.rs`, with the steps `format/v76` (a face extrude takes the
// whole face) and `v84` (sides that don't name their loop) of older designs.

///|
#derive(Eq, Debug)
priv enum Side {
  Inside
  Outside
  Left
  Right
  Both
}

///|
/// Which profiles of a sketch a feature takes.
#derive(Eq, Debug)
priv enum Pick {
  All
  DrawnMaterial
  Indices(Array[UInt64])
  Curves(Array[Array[String]], Array[Array[(String, Side)]])
  OffsetBoundaries(Array[String])
  WholeBoundaries(Array[Boundary])
  Points(Array[@values.Vec2])
  TextRegions(Array[String])
  SidedCurves(Array[Array[(String, Side)]])
  LinkedFaces(Array[String])
  Mixed(Array[Pick])
}

///|
/// All the curves around a profile and around each of its holes.
#derive(Eq, Debug)
priv struct Boundary {
  outer : Array[String]
  holes : Array[Array[String]]
}

///|
fn[T] bad_pick() -> T raise Failure {
  raise Invalid("damaged design: the picked profiles can't be read")
}

///|
fn ids_in(
  fields : Map[String, Json],
  name : String,
) -> Array[String] raise Failure {
  guard fields.get(name) is Some(json) && texts(json) is Some(ids) else {
    bad_pick()
  }
  ids
}

///|
fn sided_loops(json : Json?) -> Array[Array[(String, Side)]] raise Failure {
  guard json is Some(Array(loops)) else { bad_pick() }
  loops.map(entry => {
    guard entry is Array(sides) else { bad_pick() }
    sides.map(side => {
      guard side is Object({ "curve": String(curve), "side": String(side), .. }) else {
        bad_pick()
      }
      let side = match side {
        "inside" => Inside
        "outside" => Outside
        "left" => Left
        "right" => Right
        "both" => Both
        _ => bad_pick()
      }
      (curve, side)
    })
  })
}

///|
fn Pick::read(json : Json?, depth : Int32) -> Pick raise Failure {
  guard json is Some(Object(fields)) &&
    fields.get("type") is Some(String(kind)) &&
    depth <= 2 else {
    bad_pick()
  }
  match kind {
    "all" => All
    "drawn_material" => DrawnMaterial
    "indices" => {
      guard fields.get("indices") is Some(Array(items)) else { bad_pick() }
      Indices(
        items.map(i => {
          guard whole(Some(i)) is Some(i) else { bad_pick() }
          i
        }),
      )
    }
    "curves" => {
      guard fields.get("loops") is Some(Array(loops)) else { bad_pick() }
      let loops = loops.map(ids => {
        guard texts(ids) is Some(ids) else { bad_pick() }
        ids
      })
      let sides = match field(fields, "sides") {
        None => []
        sides => sided_loops(sides)
      }
      Curves(loops, kept_sides(loops, sides))
    }
    "offset_boundaries" => OffsetBoundaries(ids_in(fields, "associations"))
    "whole_boundaries" => {
      guard fields.get("profiles") is Some(Array(items)) else { bad_pick() }
      let profiles = items.map(item => {
        guard item is Object(fields) else { bad_pick() }
        let holes = match fields.get("holes") {
          None => []
          Some(Array(holes)) =>
            holes.map(ids => {
              guard texts(ids) is Some(ids) else { bad_pick() }
              ids
            })
          Some(_) => bad_pick()
        }
        { outer: ids_in(fields, "outer"), holes, }
      })
      WholeBoundaries(profiles)
    }
    "points" => {
      guard fields.get("points") is Some(Array(items)) else { bad_pick() }
      Points(
        items.map(p => {
          guard p is Array([Number(x, ..), Number(y, ..)]) else { bad_pick() }
          @values.vec2(x, y)
        }),
      )
    }
    "text_regions" => TextRegions(ids_in(fields, "links"))
    "sided_curves" => SidedCurves(sided_loops(fields.get("loops")))
    "linked_faces" => LinkedFaces(ids_in(fields, "links"))
    "mixed" => {
      guard fields.get("picks") is Some(Array(items)) else { bad_pick() }
      Mixed(items.map(item => Pick::read(Some(item), depth + 1)))
    }
    _ => bad_pick()
  }
}

///|
/// The sides of a curve pick that name exactly their loop's curves (the step to format
/// 84); newer designs hold no others.
fn kept_sides(
  loops : Array[Array[String]],
  sides : Array[Array[(String, Side)]],
) -> Array[Array[(String, Side)]] {
  if sides.length() != loops.length() {
    return []
  }
  let kept = []
  for k, entry in sides {
    let named = Set::from_iter(entry.iter().map(s => s.0))
    if named == Set::from_array(loops[k]) {
      kept.push(entry)
    } else {
      kept.push([])
    }
  }
  if kept.all(entry => entry.is_empty()) {
    []
  } else {
    kept
  }
}
