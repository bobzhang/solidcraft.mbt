// Ported from crates/io/src/paper/svg.rs: a paper scene as SVG, one user unit a millimetre, y
// flipped by writing the page height less y, exact on a grid of nanometres.

///|
/// Steps to the millimetre of the numbers written: six decimals.
const SVG_STEPS : Double = 1.0e6

///|
/// Whole nanometres written as millimetres with up to six decimals.
fn put_number(out : StringBuilder, n : Int64) -> Unit {
  if n < 0L {
    out.write_char('-')
  }
  let n = n.abs()
  out.write_string((n / 1_000_000L).to_string())
  let mut fraction = n % 1_000_000L
  if fraction == 0L {
    return
  }
  let mut width = 6
  while fraction % 10L == 0L {
    fraction = fraction / 10L
    width -= 1
  }
  out.write_char('.')
  let digits = fraction.to_string()
  for _ in digits.length()..<width {
    out.write_char('0')
  }
  out.write_string(digits)
}

///|
/// A path's `d`, a closed one ending with `Z`.
fn put_path(out : StringBuilder, path : GridPath, height : Int64) -> Unit {
  let point = (p : GridPoint) => {
    put_number(out, p.0)
    out.write_char(' ')
    put_number(out, height - p.1)
  }
  out.write_char('M')
  point(path.start)
  for piece in path.pieces {
    match piece {
      LineTo(to) => {
        out.write_char('L')
        point(to)
      }
      ArcTo(radius~, clockwise~, to~) => {
        out.write_char('A')
        put_number(out, radius)
        out.write_char(' ')
        put_number(out, radius)
        out.write_string(if clockwise { " 0 0 1 " } else { " 0 0 0 " })
        point(to)
      }
      CubicTo(c1, c2, to) => {
        out.write_char('C')
        point(c1)
        out.write_char(' ')
        point(c2)
        out.write_char(' ')
        point(to)
      }
      QuadraticTo(c, to) => {
        out.write_char('Q')
        point(c)
        out.write_char(' ')
        point(to)
      }
    }
  }
  if path.closed {
    out.write_char('Z')
  }
}

///|
/// The scene as an SVG document. For a screen, `dpi` takes its pictures at fewer dots per inch than
/// a file has, 25 at least.
pub fn Scene::to_svg(
  self : Scene,
  dpi~ : Double = @double.infinity,
) -> String raise DrawingError {
  self.validate()
  let walk : GridWalk = { per_mm: SVG_STEPS, placed: 0, }
  let (width, height) = walk.point(self.size)
  let size = (n : Int64) => {
    let text = StringBuilder()
    put_number(text, n)
    text.to_string()
  }
  let (w, h) = (size(width), size(height))
  let mut clips = 0
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  out.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{w}mm\" height=\"\{h}mm\" viewBox=\"0 0 \{w} \{h}\" fill=\"none\" stroke=\"#000\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\n",
  )
  for group in self.groups {
    out.write_string(
      "<g data-object=\"\{group.object}\" data-kind=\"\{group.kind.name()}\">\n",
    )
    for item in group.items {
      match item {
        Picture(picture) => {
          guard { ..picture, dpi: fmin(picture.dpi, dpi), }.on_page(self.size)
            is Some({ covers, width, height: rows_down, pitch, rows, }) else {
            continue
          }
          let low = walk.point(covers.min)
          let high = walk.point(covers.max)
          let clip = picture.cut_by()
          if clip is Some(clip) {
            clips += 1
            out.write_string("<clipPath id=\"clip\{clips}\">")
            match clip {
              Rectangle(min~, max~) => {
                let (low, high) = (walk.point(min), walk.point(max))
                out.write_string("<rect x=\"")
                put_number(out, low.0)
                out.write_string("\" y=\"")
                put_number(out, height - high.1)
                out.write_string("\" width=\"")
                put_number(out, high.0 - low.0)
                out.write_string("\" height=\"")
                put_number(out, high.1 - low.1)
              }
              Circle(centre~, radius~) => {
                let at = walk.point(centre)
                out.write_string("<circle cx=\"")
                put_number(out, at.0)
                out.write_string("\" cy=\"")
                put_number(out, height - at.1)
                out.write_string("\" r=\"")
                put_number(out, steps(SVG_STEPS, radius))
              }
            }
            out.write_string("\"/></clipPath>\n")
          }
          out.write_string("<image x=\"")
          put_number(out, low.0)
          out.write_string("\" y=\"")
          put_number(out, height - high.1)
          out.write_string("\" width=\"")
          put_number(out, high.0 - low.0)
          out.write_string("\" height=\"")
          put_number(out, high.1 - low.1)
          out.write_string("\" preserveAspectRatio=\"none\"")
          if clip is Some(_) {
            out.write_string(" clip-path=\"url(#clip\{clips})\"")
          }
          out.write_string(" href=\"data:image/png;base64,")
          out.write_string(
            @base64.encode(@pixels.to_png(width, rows_down, rows, pitch)),
          )
        }
        Stroke(path~, closed~, width~, pattern~) => {
          guard walk.path(path, closed) is Some(path) else { continue }
          out.write_string("<path stroke-width=\"")
          put_number(out, at_least_one(steps(SVG_STEPS, width)))
          if pattern is Some(pattern) {
            let (lengths, phase) = walk.dashes(pattern, width)
            out.write_string("\" stroke-dasharray=\"")
            for i, length in lengths {
              if i > 0 {
                out.write_char(' ')
              }
              // A dot is a dash one step long: some renderers draw nothing for none.
              put_number(out, at_least_one(length))
            }
            if phase != 0L {
              out.write_string("\" stroke-dashoffset=\"")
              put_number(out, phase)
            }
          }
          out.write_string("\" d=\"")
          put_path(out, path, height)
        }
        Fill(loops) => {
          out.write_string(
            "<path fill=\"#000\" stroke=\"none\" fill-rule=\"evenodd\" d=\"",
          )
          for l in loops {
            if walk.path(l, true) is Some(path) {
              put_path(out, path, height)
            }
          }
        }
        Text(run) => {
          out.write_string("<path fill=\"#000\" stroke=\"none\" d=\"")
          for l in run.outlines() {
            if walk.path(l, true) is Some(path) {
              put_path(out, path, height)
            }
          }
        }
      }
      out.write_string("\"/>\n")
    }
    out.write_string("</g>\n")
  }
  out.write_string("</svg>\n")
  out.to_string()
}
