// Parts of the page that have a file of their own.
//
// A part is a file parts/NAME.js, listed below, with its engine calls in a file of its own in
// demo/engine/. Its default export is given `page` and answers an object; all of it is optional:
//
//   name:    what page.part finds it by
//   menu:    { title, icon, items: () => [[icon, title, what it does, act], …] }, or several of them
//            a button of the toolbar with a list under it; parts with the same title share one,
//            in the order they are listed below: Assembly has the components and what joins them
//   icons:   { name: '<path d="…"/>' }   drawn in a square of 24, lines only
//   exports: () => [[icon, title, what it does, act], …]   more under Export
//   render:  () => [nodes]      the panel at the side while the part is open (page.open)
//   click:   hit => {}          a click in the 3D view while it is open
//   through: true   it takes no clicks: one on a body closes it and selects as ever
//   bodies:  () => true         whole bodies are what `click` takes: a click on one in the browser is
//            the same, with { body, name } alone
//   hold:    event => the same as grab gives, with `at`, its place, for a handle that needs no body under the pointer
//   grab:    (hit, event) => ({ move: (point, event) => {}, drop: () => {}, leave: () => {} }) or null
//            the pointer went down on a body: takes hold of it instead of turning the view. `move`
//            gets the pointer's place in the plane of the screen through the grabbed point; `drop`
//            comes after a move, `leave` when there was none or a second finger came
//   keyed:   true         `hold` gets presses with Shift or Ctrl too, which turn or shift the view elsewhere
//   hover:   (x, y) => {}       the pointer rests on a pixel of the 3D view, with nothing held
//   twice:   event => true      a double click there: true when that did something
//   key:     (key, mod, event) => true   a key was pressed, `mod` with Ctrl or Cmd: true when that did something
//   looked:  () => {}           bodies are shown or hidden now
//   changed: opened => {}       the design is another now; `opened` when it is a new file
//   mode:    () => "text"     what it is about now: when that changes, the panel is shown from its top
//   back:    () => true         Esc was pressed: true when that ended something in it, and it stays open
//   closed:  () => {}           it was left: by Esc, another tool, a sketch or page.close()
//   about:   (feature, i) => [nodes]   more under the details of a step of the history
//   tree:    () => [nodes]      more under the bodies in the browser
//   chips:   (node, width) => {}   the steps of the history were drawn into `node`, one every `width`
//
// `hit` is { x, y, body, name, face, point, edge }: the pixel, the index and name of the body,
// the numbers of its face and of an edge within 6 pixels, and the point in the world, in mm;
// { x, y } alone beside every body.
//
// What `page` has:
//
//   state             the design as the engine's `state` gives it
//   call(name, …)     a question to the engine: the export `name` with texts and numbers. A promise
//                     of its answer, read as JSON. It must leave the design as it was.
//   numbers(name, …)  a question whose answer is in the memory: the export says how many bytes it
//                     takes, and the promise gives them as 32-bit numbers
//   change(what, name, …)  the same for what changes the design; `what` is shown meanwhile
//                     ("Making the joint"). The export answers "" or a JSON object when it worked,
//                     and otherwise the reason, or {"error": reason}: then the promise fails with
//                     that reason, in words for a person. It is one step for undo, and leaves the
//                     design as it was when it refuses.
//   preview(name, …)  shows what a change would make, without making it: the export builds it and
//                     the engine's `untry` takes it back. The newest wins (the promise of
//                     an older one may never answer). A promise of "" or why not. page.preview() ends it.
//   tool(kind, own)   opens a tool; with `own`, for a step that is there (parts/history.js)
//   roll(marker)      the history to that place
//   pick(i)           opens the details of step `i`, or draws them and the history again
//   file(what, ending, name, …)  the export puts a file in the memory and answers "" or why not;
//                     it is saved under the design's name with that ending.
//   bytes(name, [Uint8Array, …])  gives the engine files, such as fonts: they lie in the memory one
//                     after the other from 0, and the export gets their lengths. It answers "" or
//                     why not. An engine that has to be started again gets them again by itself.
//   helper()          another engine beside the first, for work that takes long. What it answers has
//                     design(name)  brings it the design as it is now: the export gets the length
//                                   of the design's file in the memory
//                     call(name, …)  bytes(name, files, …)  file(ending, file's name, name, …)
//                                   as above; the page stays free meanwhile
//                     made(name, files, …)  as bytes; the answer has the file the export made as `bytes`
//                     end()  stops it at once, and what was asked fails; `ended` says so. It holds
//                                   a design of its own: end it when it isn't needed.
//   open(part) close() redraw()    `part` is the object above; redraw draws the panel again
//   part(name)        another part, by its name, for what it offers the others
//   cover(node)       puts a node over the 3D view, page.cover() takes it away
//   mark({ edges: [[body, edge], …], spots: [{ at: [x, y, z], text }, …], lines, tints })  in the
//                     view, until the next call: lines and coloured faces as View.draw takes them
//   section           the planes that cut the view, [{ normal, at, stripes }, …]: what has
//                     normal · p > at is left out. Setting it cuts at once; [] shows all.
//   el(tag, properties, …nodes)  icon(name)  field(label, value, given, note)  button(text, act)
//   say(text)         under the title bar for some seconds; fail(text) in a window
//   length(mm) area(mm²) volume(mm³)  in the design's unit, as text; parse(text) is left to the engine
//   view              the 3D view (view.js), or null where there is none
//
// Files a part needs (a font, a table) are fetched when they are first needed, not before.
// Names of elements begin with the part's name. A part never touches another one's.
import assemble from "./parts/assemble.js";
import bom from "./parts/bom.js";
import canvases from "./parts/canvases.js";
import components from "./parts/components.js";
import configs from "./parts/configs.js";
import drawings from "./parts/drawings.js";
import frames from "./parts/frames.js";
import profiles from "./parts/profiles.js";
import folders from "./parts/folders.js";
import seeing from "./parts/seeing.js";
import edit_face from "./parts/edit_face.js";
import forms from "./parts/forms.js";
import explode from "./parts/explode.js";
import welds from "./parts/welds.js";
import replane from "./parts/replane.js";
import looks from "./parts/looks.js";
import sketches from "./parts/sketches.js";
import unhide from "./parts/unhide.js";
import words from "./parts/words.js";
import mesh from "./parts/mesh.js";
import standard from "./parts/standard.js";
import files from "./parts/files.js";
import gears from "./parts/gears.js";
import history from "./parts/history.js";
import inspect from "./parts/inspect.js";
import joints from "./parts/joints.js";
import keeps from "./parts/keeps.js";
import chosen from "./parts/chosen.js";
import weights from "./parts/weights.js";
import moments from "./parts/moments.js";
import materials from "./parts/materials.js";
import links from "./parts/links.js";
import robot from "./parts/robot.js";
import spatial from "./parts/spatial.js";
import sections from "./parts/sections.js";
import shading from "./parts/shading.js";
import stack from "./parts/stack.js";
import variants from "./parts/variants.js";
import outline from "./parts/outline.js";
import stands from "./parts/stands.js";
import studies from "./parts/studies.js";
import cables from "./parts/cables.js";
import clouds from "./parts/clouds.js";
import timeline from "./parts/timeline.js";
import viewfile from "./parts/viewfile.js";
import shown from "./parts/shown.js";
import views from "./parts/views.js";
import picture from "./parts/picture.js";
import unsaved from "./parts/unsaved.js";

export const PARTS = [history, timeline, components, bom, folders, links, configs, moments, assemble, joints, standard, welds, replane, gears, studies, cables, stands, edit_face, forms, explode, drawings, inspect, stack, variants, outline, weights, materials, looks, sketches, unhide, frames, mesh, spatial, profiles, shading, views, shown, picture, seeing, sections, canvases, clouds, keeps, chosen, files, viewfile, robot, unsaved, words];
