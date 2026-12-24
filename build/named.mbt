///|
/// The parameters of its own that feature `index` has, each with the label of the input
/// that follows it.
pub fn Model::own_parameters(
  self : Model,
  index : Int32,
) -> Array[(String, String)] {
  guard self.run.document.features.get(index) is Some(f) else { return [] }
  let named = @inputs.named(Json::object(f.fields)) catch { _ => return [] }
  named.filter(pair => pair.1.label != "").map(pair => (pair.1.label, pair.0))
}
