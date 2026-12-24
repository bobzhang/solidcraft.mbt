// Helpers the tests share.

///|
let pi : Double = 3.141592653589793

///|
fn radians(degrees : Double) -> Double {
  degrees * (pi / 180.0)
}

///|
fn degrees(radians : Double) -> Double {
  radians * (180.0 / pi)
}

///|
/// `s` as a value of kind `k`, with `width` 40 mm, `ang` a quarter turn and
/// `count` 3.
fn ev(s : String, k : @expr.Kind) -> Double raise @expr.ExprError {
  let look = (n : String) => {
    match n {
      "width" => @expr.Value::length(40.0)
      "ang" => @expr.Value::angle(pi / 2.0)
      "count" => @expr.Value::num(3.0)
      _ => raise @expr.ExprError("unknown \{n}")
    }
  }
  @expr.eval_with(s, look).to_kind(k)
}

///|
/// [`ev`], None when it is refused.
fn ev_ok(s : String, k : @expr.Kind) -> Double? {
  Some(ev(s, k)) catch {
    _ => None
  }
}

///|
/// The message `f` is refused with.
fn[T] refusal(f : () -> T raise @expr.ExprError) -> String raise {
  let e = try f() catch {
    e => e
  } noraise {
    _ => fail("not refused")
  }
  e.to_string()
}

///|
fn ev_refusal(s : String, k : @expr.Kind) -> String raise {
  refusal(() => ev(s, k)) catch {
    _ => fail("\{s} is not refused")
  }
}

///|
/// A lookup for expressions that name no parameter.
fn no_names(_ : String) -> @expr.Value raise @expr.ExprError {
  raise @expr.ExprError("no parameters")
}

///|
fn near(a : Double, b : Double, tolerance : Double) -> Bool {
  (a - b).abs() < tolerance
}

///|
fn def(name : String, expr : String, unit : String) -> @expr.ParamDef {
  { name, expr, unit, }
}
