///|
test "kept bodies are written as SolidCraft writes them" {
  let written = (x : Double) => {
    let out = StringBuilder()
    write_real(out, x)
    out.to_string()
  }
  let numbers = [
    0.0, -0.0, 1.0, -2.5, 1.0e-5, 1.0e-6, -2.4587100253878386e-16, 1.234e-7, 1.0e15,
    1.0e16, 1.25e18, 1.5e21, -3.0e22, 0.1,
  ]
  inspect(
    numbers.map(written).join(" "),
    content="0.0 -0.0 1.0 -2.5 0.00001 1e-6 -2.4587100253878386e-16 1.234e-7 1000000000000000.0 1e16 1.25e18 1.5e21 -3e22 0.1",
  )
  guard! (
      {
        "version": 5,
        "tolerance": 1,
        "faces": [{ "face": 0, "a\"b": [2, "x"] }],
        "native": true,
      } : Json)
    is Object(records)
  inspect(
    records_text(records),
    content=(
      #|{"version":5,"tolerance":1.0,"faces":[{"face":0,"a\"b":[2.0,"x"]}],"native":true}
    ),
  )
}
