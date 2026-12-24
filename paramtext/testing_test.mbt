// Helpers the tests share.

///|
let pi : Double = 3.141592653589793

///|
fn radians(degrees : Double) -> Double {
  degrees * (pi / 180.0)
}

///|
/// The message `f` is refused with.
fn[T] refusal(f : () -> T raise @paramtext.TextError) -> String raise {
  let e = try f() catch {
    e => e
  } noraise {
    _ => fail("not refused")
  }
  e.to_string()
}

///|
/// A text parameter given `text`, as `Document::set_text_param` reads it when the
/// name has no dots.
fn typed(name : String, text : String) -> @paramtext.TextParam {
  let built = @paramtext.is_built(text)
  let text = if built {
    text.trim().to_owned()
  } else {
    @paramtext.unquote(text)
  }
  { name, text, built, comment: "", }
}

///|
/// The values of number parameters given as name, expression and unit.
fn values(
  defs : Array[(String, String, String)],
) -> Map[String, @expr.Value] raise {
  let defs = defs.map(d => @expr.ParamDef::{ name: d.0, expr: d.1, unit: d.2, })
  let (values, errors) = @expr.eval_params(defs, 1.0)
  assert_true(errors.is_empty())
  values
}

///|
/// Numbers picked the same way on every run (xorshift).
struct Pick {
  mut seed : UInt64
}

///|
fn Pick::of(self : Pick, n : Int32) -> Int32 {
  self.seed = self.seed ^ (self.seed << 13)
  self.seed = self.seed ^ (self.seed >> 7)
  self.seed = self.seed ^ (self.seed << 17)
  (self.seed % n.to_uint64()).to_int()
}

///|
/// A text of fewer than `n` pieces of `pieces`.
fn Pick::text(self : Pick, pieces : Array[String], n : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<self.of(n) {
    out.write_string(pieces[self.of(pieces.length())])
  }
  out.to_string()
}
