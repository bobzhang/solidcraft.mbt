// The sections of frames: the kinds with their dimensions, the families of standard sizes, and the points a section can be held by.
/** The sections of a frame, with their dimensions and what those are to begin with, in mm. */
export const SECTIONS = {
  rect_tube: ["Rectangular tube", { width: ["Width", 40], height: ["Height", 40], wall: ["Wall", 3], outer_radius: ["Outer round (or empty)"], inner_radius: ["Inner round (or empty)"] }],
  round_tube: ["Round tube", { diameter: ["Diameter", 42.4], wall: ["Wall", 3.2] }],
  bar: ["Flat or square bar", { width: ["Width", 40], height: ["Height", 10], corner_radius: ["Corners (or empty)"] }],
  round_bar: ["Round bar", { diameter: ["Diameter", 20] }],
  angle: ["L-angle", { width: ["Width", 50], height: ["Height", 50], thickness: ["Thickness", 5], root_radius: ["Inside round (or empty)"], toe_radius: ["Round of the toes (or empty)"] }],
  channel: ["Channel", { height: ["Height", 100], width: ["Width", 50], web: ["Web", 6], flange: ["Flanges", 8], root_radius: ["Inside round (or empty)"], toe_radius: ["Round of the toes (or empty)"], flange_slope: ["Slope of the flanges (or empty)"] }],
  i_beam: ["I-beam", { height: ["Height", 100], width: ["Width", 50], web: ["Web", 4.5], flange: ["Flanges", 7], root_radius: ["Inside round (or empty)"] }],
};
export const FAMILIES = { SHS: "Square hollow (SHS)", RHS: "Rectangular hollow (RHS)", CHS: "Round hollow (CHS)", RSA: "Angles (RSA)", RSC: "Channels, sloped flanges (RSC)", PFC: "Channels, parallel flanges (PFC)" };
export const ANCHORS = [["origin", "The section's own origin"], ["center", "Its middle"], ["centroid", "Its centre of gravity"], ["top_left", "Top left"], ["top", "Top"], ["top_right", "Top right"], ["left", "Left"], ["right", "Right"], ["bottom_left", "Bottom left"], ["bottom", "Bottom"], ["bottom_right", "Bottom right"]];
/** The standard sizes by family, which the engine tells once. */
export const standard = { families: null };
export const sizesOf = v => (standard.families?.find(f => f.family === v.family)?.names || []).map(n => [n, n]);
const plain = v => (v.section === "size" ? { section: "size", size: v.size } : { section: v.section, ...Object.fromEntries(Object.keys(SECTIONS[v.section][1]).map(d => ["s_" + d, v[v.section + "_" + d] ?? ""])) });
/** What the engine takes as a profile, from the choices `v` of `CHOICES`. */
export const profileOf = plain;
/** The choices of a section: `[key, label, options, when]`; those of a kind are called `kind_dimension`. */
export const CHOICES = [
  ["section", "Section", () => [["size", "A standard size"], ...Object.entries(SECTIONS).map(([k, [title]]) => [k, title])]],
  ["family", "Kind", () => Object.entries(FAMILIES), v => v.section === "size"], ["size", "Size", sizesOf, v => v.section === "size"],
  ...Object.entries(SECTIONS).flatMap(([k, [, all]]) => Object.entries(all).map(([d, [label]]) => [k + "_" + d, label, null, v => v.section === k])),
];
/** What they are to begin with. */
export const FIRST = { section: "size", family: "SHS", size: "", ...Object.fromEntries(Object.entries(SECTIONS).flatMap(([k, [, all]]) => Object.entries(all).map(([d, [, first]]) => [k + "_" + d, first ? first + " mm" : ""]))) };
/** The size stays one of its family. */
export function keepSize(v) { const all = sizesOf(v); if (all.length && !all.some(([n]) => n === v.size)) v.size = all[0][0]; }
