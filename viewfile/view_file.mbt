// `file.export_view_dxf` (crates/engine/src/cmd/view_dxf.rs), with the lines worked out of the
// exact edges as those of a drawing's view are.

///|
extend @values.Vec3 with @geom.Vec3Geom::{dot, normalized}

///|
/// Why a view can't be written.
pub(all) suberror Refused {
  Refused(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  let Refused(why) = self
  logger.write_string(why)
}

///|
/// The drawing of a view: bodies as they are seen, in true size.
pub struct ViewFile {
  /// DXF text in millimetres. What is seen is on the layer VISIBLE; what is behind, dashed, on HIDDEN.
  dxf : String
  /// How many of its lines and curves are seen, and how many are behind.
  seen : Int32
  behind : Int32
  size : (Double, Double)
  /// Whether every line is worked out of exact edges: otherwise some are straight pieces near
  /// the true curve.
  exact : Bool
}

///|
/// The bodies `names` of the model looked at along a parallel view: `right` and `up` are the
/// directions of the page in the world, made square to one another, and `origin` is what comes
/// to 0,0. Lines behind faces are left out unless `hidden`.
pub fn view_file(
  model : @build.Model,
  names : ArrayView[String],
  right : @values.Vec3,
  up : @values.Vec3,
  origin~ : @values.Vec3,
  hidden~ : Bool,
) -> ViewFile raise Refused {
  let square = (v : @values.Vec3, x : @values.Vec3) => {
    (v - x.scale(v.dot(x))).normalized()
  }
  // Twice, for two directions that are nearly one.
  guard right.normalized() is Some(x) &&
    square(up, x) is Some(y) &&
    square(y, x) is Some(y) else {
    raise Refused("the view has no direction")
  }
  if names.is_empty() {
    raise Refused("no body is visible")
  }
  try {
    let middle = @values.vec2(0.0, 0.0)
    let view = @drawing.view_lines(
      @drawing.Bodies::of(model).bodies.filter(b => names.contains(b.name)),
      @drawing.ViewFrame::new(
        { origin, x, y, },
        @drawing.Scale::parse("1:1"),
        middle,
        middle,
      ),
      hidden~,
      tangent_edges=true,
    )
    let entities : Array[@dxf.Entity] = []
    let mut behind = 0
    let mut reach : @geom.Aabb2? = None
    // Those behind first, so that what is seen is drawn over them.
    for hides in [true, false] {
      for line in view.lines {
        for piece in line.pieces {
          if piece.hidden != hides {
            continue
          }
          for seg in piece.path {
            let box = @profile.Seg2Geom::bounds(seg)
            reach = Some(
              match reach {
                None => box
                Some(all) => all.union(box)
              },
            )
          }
          // A curve seen at a slant is a chain of short lines: one polyline.
          let style : @dxf.Style = if piece.path.length() > 1 &&
            piece.path.all(g => g is Line(..)) {
            Joined
          } else {
            Exact
          }
          let layer = if hides { "HIDDEN" } else { "VISIBLE" }
          for shape in @dxf.path_shapes(piece.path, closed=false, style) {
            entities.push({ layer, shape, weight: None, })
          }
        }
      }
      if hides {
        behind = entities.length()
      }
    }
    guard reach is Some(reach) && !entities.is_empty() else {
      raise Refused("nothing is seen in this view")
    }
    let layers : Array[@dxf.Layer] = [
      { name: "VISIBLE", color: 7, linetype: Continuous, weight: None, },
    ]
    if behind > 0 {
      layers.push({ name: "HIDDEN", color: 8, linetype: Hidden, weight: None, })
    }
    let size = reach.size()
    {
      dxf: @dxf.write(layers, entities, unit=Millimetre),
      seen: entities.length() - behind,
      behind,
      size: (size.x, size.y),
      exact: view.provenance() == "hidden_lines",
    }
  } catch {
    Refused(_) as e => raise e
    @drawing.DrawingError::Invalid(why) => raise Refused(why)
    @drawing.DrawingError::NotYet(what) =>
      raise Refused("this port can't do that yet: \{what}")
    @dxf.DxfError::_ as e => raise Refused(e.message())
    e => raise Refused("\{e}")
  }
}
