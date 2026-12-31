// The sizes of the standard parts, in millimetres unless a table says otherwise.
//
// Ported from crates/engine/src/cmd/parts.rs. The tables are taken from there by a script and
// compared with it number by number.

///|
/// A size of a shoulder screw, named by the ground shoulder under its head.
priv struct ShoulderRow {
  shoulder : Double
  thread : Double
  thread_length : Double
  head_diameter : Double
  head_height : Double
  socket : Double
  socket_depth : Double
  thread_chamfer : Double
  thread_relief_dia : Double
  thread_relief_width : Double
  head_relief_dia : Double
  head_relief_width : Double
  head_chamfer : Double
}

///|
/// ISO 4762 socket head cap screws: size, head diameter, head height, socket, socket depth.
let socket_heads : ReadOnlyArray[(String, Double, Double, Double, Double)] = [
  ("M2", 3.8, 2.0, 1.5, 1.0),
  ("M2.5", 4.5, 2.5, 2.0, 1.1),
  ("M3", 5.5, 3.0, 2.5, 1.3),
  ("M4", 7.0, 4.0, 3.0, 2.0),
  ("M5", 8.5, 5.0, 4.0, 2.5),
  ("M6", 10.0, 6.0, 5.0, 3.0),
  ("M8", 13.0, 8.0, 6.0, 4.0),
  ("M10", 16.0, 10.0, 8.0, 5.0),
  ("M12", 18.0, 12.0, 10.0, 6.0),
  ("M14", 21.0, 14.0, 12.0, 7.0),
  ("M16", 24.0, 16.0, 14.0, 8.0),
  ("M20", 30.0, 20.0, 17.0, 10.0),
  ("M24", 36.0, 24.0, 19.0, 12.0),
  ("M30", 45.0, 30.0, 22.0, 15.5),
]

///|
/// ISO 7380-1 button head screws: size, head diameter, head height, socket, socket depth. The
/// standard begins at M3; M2 and M2.5 are as makers sell them.
let button_heads : ReadOnlyArray[(String, Double, Double, Double, Double)] = [
  ("M2", 3.5, 1.3, 1.3, 0.8),
  ("M2.5", 4.5, 1.5, 1.5, 1.0),
  ("M3", 5.7, 1.65, 2.0, 1.04),
  ("M4", 7.6, 2.2, 2.5, 1.3),
  ("M5", 9.5, 2.75, 3.0, 1.56),
  ("M6", 10.5, 3.3, 4.0, 2.08),
  ("M8", 14.0, 4.4, 5.0, 2.6),
  ("M10", 17.5, 5.5, 6.0, 3.12),
  ("M12", 21.0, 6.6, 8.0, 4.16),
  ("M16", 28.0, 8.8, 10.0, 5.2),
]

///|
/// ISO 10642 countersunk screws: size, diameter of the sharp cone at the top, head height, socket,
/// socket depth.
let countersunk_heads : ReadOnlyArray[(String, Double, Double, Double, Double)] = [
  ("M2", 4.7, 1.35, 1.3, 0.75),
  ("M2.5", 5.88, 1.69, 1.5, 1.0),
  ("M3", 6.72, 1.86, 2.0, 1.1),
  ("M4", 8.96, 2.48, 2.5, 1.4),
  ("M5", 11.2, 3.1, 3.0, 1.75),
  ("M6", 13.44, 3.72, 4.0, 2.2),
  ("M8", 17.92, 4.96, 5.0, 2.9),
  ("M10", 22.4, 6.2, 6.0, 3.5),
  ("M12", 26.88, 7.44, 8.0, 4.3),
  ("M14", 30.8, 8.4, 10.0, 4.5),
  ("M16", 33.6, 8.8, 10.0, 4.8),
  ("M20", 40.32, 10.16, 12.0, 5.6),
]

///|
/// ISO 7045 pan head screws with a cross recess: size, head diameter, head height, radius of the
/// crown, width of the recess, its depth.
let pan_heads : ReadOnlyArray[(String, Double, Double, Double, Double, Double)] = [
  ("M1.6", 3.2, 1.3, 2.5, 1.7, 0.7),
  ("M2", 4.0, 1.6, 3.2, 1.9, 0.9),
  ("M2.5", 5.0, 2.1, 4.0, 2.7, 1.15),
  ("M3", 5.6, 2.4, 5.0, 3.0, 1.4),
  ("M3.5", 7.0, 2.6, 6.0, 3.9, 1.4),
  ("M4", 8.0, 3.1, 6.5, 4.4, 1.9),
  ("M5", 9.5, 3.7, 8.0, 4.9, 2.4),
  ("M6", 12.0, 4.6, 10.0, 6.9, 3.1),
  ("M8", 16.0, 6.0, 13.0, 9.0, 4.0),
  ("M10", 20.0, 7.5, 16.0, 10.1, 5.2),
]

///|
/// ISO 4014 and ISO 4017 hex heads: size, width across flats, head height.
let hex_heads : ReadOnlyArray[(String, Double, Double)] = [
  ("M2", 4.0, 1.4),
  ("M2.5", 5.0, 1.7),
  ("M3", 5.5, 2.0),
  ("M4", 7.0, 2.8),
  ("M5", 8.0, 3.5),
  ("M6", 10.0, 4.0),
  ("M8", 13.0, 5.3),
  ("M10", 16.0, 6.4),
  ("M12", 18.0, 7.5),
  ("M14", 21.0, 8.8),
  ("M16", 24.0, 10.0),
  ("M20", 30.0, 12.5),
  ("M24", 36.0, 15.0),
  ("M30", 46.0, 18.7),
]

///|
/// ISO 4032 hex nuts: size, width across flats, height.
let hex_nuts : ReadOnlyArray[(String, Double, Double)] = [
  ("M2", 4.0, 1.6),
  ("M2.5", 5.0, 2.0),
  ("M3", 5.5, 2.4),
  ("M4", 7.0, 3.2),
  ("M5", 8.0, 4.7),
  ("M6", 10.0, 5.2),
  ("M8", 13.0, 6.8),
  ("M10", 16.0, 8.4),
  ("M12", 18.0, 10.8),
  ("M14", 21.0, 12.8),
  ("M16", 24.0, 14.8),
  ("M20", 30.0, 18.0),
  ("M24", 36.0, 21.5),
  ("M30", 46.0, 25.6),
]

///|
/// ISO 4035 thin hex nuts: size, width across flats, height.
let thin_nuts : ReadOnlyArray[(String, Double, Double)] = [
  ("M3", 5.5, 1.8),
  ("M4", 7.0, 2.2),
  ("M5", 8.0, 2.7),
  ("M6", 10.0, 3.2),
  ("M8", 13.0, 4.0),
  ("M10", 16.0, 5.0),
  ("M12", 18.0, 6.0),
  ("M14", 21.0, 7.0),
  ("M16", 24.0, 8.0),
  ("M18", 27.0, 9.0),
  ("M20", 30.0, 10.0),
  ("M22", 34.0, 11.0),
  ("M24", 36.0, 12.0),
  ("M27", 41.0, 13.5),
  ("M30", 46.0, 15.0),
  ("M33", 50.0, 16.5),
  ("M36", 55.0, 18.0),
]

///|
/// ISO 7089 plain washers: size, hole, outside diameter, thickness.
let washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("M2", 2.2, 5.0, 0.3),
  ("M2.5", 2.7, 6.0, 0.5),
  ("M3", 3.2, 7.0, 0.5),
  ("M4", 4.3, 9.0, 0.8),
  ("M5", 5.3, 10.0, 1.0),
  ("M6", 6.4, 12.0, 1.6),
  ("M8", 8.4, 16.0, 1.6),
  ("M10", 10.5, 20.0, 2.0),
  ("M12", 13.0, 24.0, 2.5),
  ("M14", 15.0, 28.0, 2.5),
  ("M16", 17.0, 30.0, 3.0),
  ("M20", 21.0, 37.0, 3.0),
  ("M24", 25.0, 44.0, 4.0),
  ("M30", 31.0, 56.0, 4.0),
]

///|
/// ISO 7092 (DIN 433) narrow plain washers: size, hole, outside diameter, thickness.
let narrow_washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("M1.6", 1.7, 3.5, 0.3),
  ("M2", 2.2, 4.5, 0.3),
  ("M2.5", 2.7, 5.0, 0.5),
  ("M3", 3.2, 6.0, 0.5),
  ("M4", 4.3, 8.0, 0.5),
  ("M5", 5.3, 9.0, 1.0),
  ("M6", 6.4, 11.0, 1.6),
  ("M8", 8.4, 15.0, 1.6),
  ("M10", 10.5, 18.0, 1.6),
  ("M12", 13.0, 20.0, 2.0),
  ("M14", 15.0, 24.0, 2.5),
  ("M16", 17.0, 28.0, 2.5),
  ("M20", 21.0, 34.0, 3.0),
  ("M24", 25.0, 39.0, 4.0),
  ("M30", 31.0, 50.0, 4.0),
  ("M36", 37.0, 60.0, 5.0),
]

///|
/// DIN 127 spring washers: size, inside and outside diameter, width and thickness of the section,
/// free height.
let spring_washers : ReadOnlyArray[
  (String, Double, Double, Double, Double, Double),
] = [
  ("M3", 3.1, 6.2, 1.3, 0.8, 1.6),
  ("M4", 4.1, 7.6, 1.5, 0.9, 1.8),
  ("M5", 5.1, 9.2, 1.8, 1.2, 2.4),
  ("M6", 6.1, 11.8, 2.5, 1.6, 3.2),
  ("M8", 8.1, 14.8, 3.0, 2.0, 4.0),
  ("M10", 10.2, 18.1, 3.5, 2.2, 4.4),
  ("M12", 12.2, 21.1, 4.0, 2.5, 5.0),
  ("M14", 14.2, 24.1, 4.5, 3.0, 6.0),
  ("M16", 16.2, 27.4, 5.0, 3.5, 7.0),
  ("M18", 18.2, 29.4, 5.0, 3.5, 7.0),
  ("M20", 20.2, 33.6, 6.0, 4.0, 8.0),
  ("M22", 22.5, 35.9, 6.0, 4.0, 8.0),
  ("M24", 24.5, 40.0, 7.0, 5.0, 10.0),
]

///|
/// ISO 4026 set screws with a flat point: size, socket, socket depth.
let flat_set_screws : ReadOnlyArray[(String, Double, Double)] = [
  ("M1.6", 0.7, 0.7),
  ("M2", 0.9, 0.8),
  ("M2.5", 1.3, 1.2),
  ("M3", 1.5, 1.2),
  ("M4", 2.0, 1.5),
  ("M5", 2.5, 2.0),
  ("M6", 3.0, 2.0),
  ("M8", 4.0, 3.0),
  ("M10", 5.0, 4.0),
  ("M12", 6.0, 4.8),
  ("M16", 8.0, 6.4),
  ("M20", 10.0, 8.0),
  ("M24", 12.0, 10.0),
]

///|
/// ISO 4027 set screws with a cone point: size, socket, socket depth, the flat the cone ends in.
let cone_set_screws : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("M1.6", 0.7, 0.7, 0.4),
  ("M2", 0.9, 0.8, 0.5),
  ("M2.5", 1.3, 1.2, 0.65),
  ("M3", 1.5, 1.2, 0.75),
  ("M4", 2.0, 1.5, 1.0),
  ("M5", 2.5, 2.0, 1.25),
  ("M6", 3.0, 2.0, 1.5),
  ("M8", 4.0, 3.0, 2.0),
  ("M10", 5.0, 4.0, 2.5),
  ("M12", 6.0, 4.8, 3.0),
  ("M16", 8.0, 6.4, 4.0),
  ("M20", 10.0, 8.0, 5.0),
  ("M24", 12.0, 10.0, 6.0),
]

///|
/// ISO 4028 set screws with a dog point: size, socket, socket depth, diameter and length of the dog.
let dog_set_screws : ReadOnlyArray[(String, Double, Double, Double, Double)] = [
  ("M1.6", 0.7, 0.7, 0.8, 0.5),
  ("M2", 0.9, 0.8, 1.0, 0.6),
  ("M2.5", 1.3, 1.2, 1.5, 0.8),
  ("M3", 1.5, 1.2, 2.0, 0.9),
  ("M4", 2.0, 1.5, 2.5, 1.1),
  ("M5", 2.5, 2.0, 3.5, 1.4),
  ("M6", 3.0, 2.0, 4.0, 1.6),
  ("M8", 4.0, 3.0, 5.5, 2.1),
  ("M10", 5.0, 4.0, 7.0, 2.6),
  ("M12", 6.0, 4.8, 8.5, 3.1),
  ("M16", 8.0, 6.4, 12.0, 4.2),
  ("M20", 10.0, 8.0, 15.0, 5.2),
  ("M24", 12.0, 10.0, 18.0, 6.2),
]

///|
/// ISO 7379 shoulder screws.
let shoulder_screws : ReadOnlyArray[ShoulderRow] = [
  {
    shoulder: 4.0,
    thread: 3.0,
    thread_length: 7.0,
    head_diameter: 7.0,
    head_height: 3.0,
    socket: 2.0,
    socket_depth: 1.6,
    thread_chamfer: 0.31,
    thread_relief_dia: 2.5,
    thread_relief_width: 0.5,
    head_relief_dia: 3.5,
    head_relief_width: 0.5,
    head_chamfer: 0.4,
  },
  {
    shoulder: 5.0,
    thread: 4.0,
    thread_length: 8.0,
    head_diameter: 9.0,
    head_height: 4.0,
    socket: 2.5,
    socket_depth: 2.0,
    thread_chamfer: 0.43,
    thread_relief_dia: 3.3,
    thread_relief_width: 0.7,
    head_relief_dia: 4.3,
    head_relief_width: 0.7,
    head_chamfer: 0.5,
  },
  {
    shoulder: 6.0,
    thread: 5.0,
    thread_length: 9.5,
    head_diameter: 10.0,
    head_height: 4.5,
    socket: 3.0,
    socket_depth: 2.4,
    thread_chamfer: 0.49,
    thread_relief_dia: 4.2,
    thread_relief_width: 0.8,
    head_relief_dia: 5.2,
    head_relief_width: 0.8,
    head_chamfer: 0.6,
  },
  {
    shoulder: 8.0,
    thread: 6.0,
    thread_length: 11.0,
    head_diameter: 13.0,
    head_height: 5.5,
    socket: 4.0,
    socket_depth: 3.3,
    thread_chamfer: 0.61,
    thread_relief_dia: 5.0,
    thread_relief_width: 1.0,
    head_relief_dia: 7.0,
    head_relief_width: 1.0,
    head_chamfer: 0.8,
  },
  {
    shoulder: 10.0,
    thread: 8.0,
    thread_length: 13.0,
    head_diameter: 16.0,
    head_height: 7.0,
    socket: 5.0,
    socket_depth: 4.2,
    thread_chamfer: 0.77,
    thread_relief_dia: 6.75,
    thread_relief_width: 1.25,
    head_relief_dia: 8.75,
    head_relief_width: 1.25,
    head_chamfer: 1.0,
  },
  {
    shoulder: 12.0,
    thread: 10.0,
    thread_length: 16.0,
    head_diameter: 18.0,
    head_height: 9.0,
    socket: 6.0,
    socket_depth: 4.9,
    thread_chamfer: 0.92,
    thread_relief_dia: 8.5,
    thread_relief_width: 1.5,
    head_relief_dia: 10.5,
    head_relief_width: 1.5,
    head_chamfer: 1.2,
  },
  {
    shoulder: 16.0,
    thread: 12.0,
    thread_length: 18.0,
    head_diameter: 24.0,
    head_height: 11.0,
    socket: 8.0,
    socket_depth: 6.6,
    thread_chamfer: 1.07,
    thread_relief_dia: 10.25,
    thread_relief_width: 1.75,
    head_relief_dia: 14.25,
    head_relief_width: 1.75,
    head_chamfer: 1.6,
  },
  {
    shoulder: 20.0,
    thread: 16.0,
    thread_length: 22.0,
    head_diameter: 30.0,
    head_height: 14.0,
    socket: 10.0,
    socket_depth: 8.8,
    thread_chamfer: 1.23,
    thread_relief_dia: 14.0,
    thread_relief_width: 2.0,
    head_relief_dia: 18.0,
    head_relief_width: 2.0,
    head_chamfer: 2.0,
  },
  {
    shoulder: 24.0,
    thread: 20.0,
    thread_length: 27.0,
    head_diameter: 36.0,
    head_height: 16.0,
    socket: 12.0,
    socket_depth: 10.0,
    thread_chamfer: 1.53,
    thread_relief_dia: 17.5,
    thread_relief_width: 2.5,
    head_relief_dia: 21.5,
    head_relief_width: 2.5,
    head_chamfer: 2.4,
  },
]

///|
/// ISO 8734 hardened parallel pins: diameter, height of the rounded end.
let dowels : ReadOnlyArray[(Double, Double)] = [
  (2.0, 0.27),
  (3.0, 0.4),
  (4.0, 0.54),
  (5.0, 0.67),
  (6.0, 0.8),
  (8.0, 1.07),
  (10.0, 1.34),
  (12.0, 1.61),
  (16.0, 2.14),
]

///|
/// ISO 2338 parallel pins: diameter, height of the end, drawn rounded.
let soft_pins : ReadOnlyArray[(Double, Double)] = [
  (0.6, 0.12),
  (0.8, 0.16),
  (1.0, 0.2),
  (1.2, 0.25),
  (1.5, 0.3),
  (2.0, 0.35),
  (2.5, 0.4),
  (3.0, 0.5),
  (4.0, 0.63),
  (5.0, 0.8),
  (6.0, 1.2),
  (8.0, 1.6),
  (10.0, 2.0),
  (12.0, 2.5),
  (16.0, 3.0),
  (20.0, 3.5),
  (25.0, 4.0),
  (30.0, 5.0),
  (40.0, 6.3),
  (50.0, 8.0),
]

///|
/// Deep groove ball bearings as ISO 15 gives their envelope: designation, bore, outside diameter,
/// width, chamfers outside and inside, width of the land beside each.
let bearings : ReadOnlyArray[
  (String, Double, Double, Double, Double, Double, Double),
] = [
  ("625", 5.0, 16.0, 5.0, 0.3, 0.3, 1.39),
  ("626", 6.0, 19.0, 6.0, 0.3, 0.3, 1.25),
  ("608", 8.0, 22.0, 7.0, 0.3, 0.3, 1.4),
  ("6000", 10.0, 26.0, 8.0, 0.3, 0.3, 1.7),
  ("6001", 12.0, 28.0, 8.0, 0.3, 0.3, 1.64),
  ("6002", 15.0, 32.0, 9.0, 0.3, 0.3, 1.9),
  ("6003", 17.0, 35.0, 10.0, 0.3, 0.3, 1.9),
  ("6004", 20.0, 42.0, 12.0, 0.6, 0.6, 2.41),
  ("6200", 10.0, 30.0, 9.0, 0.6, 0.6, 2.64),
  ("6201", 12.0, 32.0, 10.0, 0.6, 0.6, 2.33),
  ("6202", 15.0, 35.0, 11.0, 0.6, 0.6, 2.25),
  ("6203", 17.0, 40.0, 12.0, 0.6, 0.6, 2.51),
  ("6204", 20.0, 47.0, 14.0, 1.0, 1.0, 3.21),
  ("681", 1.0, 3.0, 1.0, 0.05, 0.05, 0.22),
  ("682", 2.0, 5.0, 1.5, 0.08, 0.08, 0.33),
  ("683", 3.0, 7.0, 2.0, 0.1, 0.1, 0.44),
  ("684", 4.0, 9.0, 2.5, 0.1, 0.1, 0.55),
  ("685", 5.0, 11.0, 3.0, 0.15, 0.15, 0.66),
  ("686", 6.0, 13.0, 3.5, 0.15, 0.15, 0.77),
  ("687", 7.0, 14.0, 3.5, 0.15, 0.15, 0.77),
  ("688", 8.0, 16.0, 4.0, 0.2, 0.2, 0.88),
  ("689", 9.0, 17.0, 4.0, 0.2, 0.2, 0.88),
  ("6800", 10.0, 19.0, 5.0, 0.3, 0.3, 0.99),
  ("6801", 12.0, 21.0, 5.0, 0.3, 0.3, 0.99),
  ("6802", 15.0, 24.0, 5.0, 0.3, 0.3, 0.99),
  ("6803", 17.0, 26.0, 5.0, 0.3, 0.3, 0.99),
  ("6804", 20.0, 32.0, 7.0, 0.3, 0.3, 1.32),
  ("6805", 25.0, 37.0, 7.0, 0.3, 0.3, 1.32),
  ("6806", 30.0, 42.0, 7.0, 0.3, 0.3, 1.32),
  ("6807", 35.0, 47.0, 7.0, 0.3, 0.3, 1.32),
  ("6808", 40.0, 52.0, 7.0, 0.3, 0.3, 1.32),
  ("6809", 45.0, 58.0, 7.0, 0.3, 0.3, 1.43),
  ("6810", 50.0, 65.0, 7.0, 0.3, 0.3, 1.65),
  ("682ZZ", 2.0, 5.0, 2.3, 0.08, 0.08, 0.33),
  ("683ZZ", 3.0, 7.0, 3.0, 0.1, 0.1, 0.44),
  ("684ZZ", 4.0, 9.0, 4.0, 0.1, 0.1, 0.55),
  ("685ZZ", 5.0, 11.0, 5.0, 0.15, 0.15, 0.66),
  ("686ZZ", 6.0, 13.0, 5.0, 0.15, 0.15, 0.77),
  ("687ZZ", 7.0, 14.0, 5.0, 0.15, 0.15, 0.77),
  ("688ZZ", 8.0, 16.0, 5.0, 0.2, 0.2, 0.88),
  ("689ZZ", 9.0, 17.0, 5.0, 0.2, 0.2, 0.88),
]

///|
/// DIN 7997 countersunk wood screws: size, diameter, head diameter, head height.
let wood_screws : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("3", 3.0, 5.6, 1.65),
  ("3.5", 3.5, 6.5, 1.93),
  ("4", 4.0, 7.5, 2.2),
  ("4.5", 4.5, 8.3, 2.35),
  ("5", 5.0, 9.2, 2.5),
  ("6", 6.0, 11.0, 3.0),
]

///|
/// DIN 1624 tee nuts: size, barrel diameter, flange diameter, flange thickness, heights over all.
let tee_nuts : ReadOnlyArray[(String, Double, Double, Double, Array[Double])] = [
  ("M4", 5.6, 15.0, 0.95, [6.95, 8.95]),
  ("M5", 6.5, 17.0, 1.15, [9.15]),
  ("M6", 7.7, 19.0, 1.3, [10.3, 13.3]),
  ("M8", 10.0, 22.0, 1.75, [12.75, 16.75]),
  ("M10", 12.0, 25.5, 1.5, [14.5]),
]

///|
/// GOST 7798-70 hex bolts and GOST 5915-70 hex nuts: size, width across flats, head height of the
/// bolt where there is one, height of the nut.
let gost_hexes : ReadOnlyArray[(String, Double, Double?, Double)] = [
  ("M1.6", 3.2, None, 1.3),
  ("M2", 4.0, None, 1.6),
  ("M2.5", 5.0, None, 2.0),
  ("M3", 5.5, None, 2.4),
  ("M3.5", 6.0, None, 2.8),
  ("M4", 7.0, None, 3.2),
  ("M5", 8.0, None, 4.7),
  ("M6", 10.0, Some(4.0), 5.2),
  ("M8", 13.0, Some(5.3), 6.8),
  ("M10", 16.0, Some(6.4), 8.4),
  ("M12", 18.0, Some(7.5), 10.8),
  ("M14", 21.0, Some(8.8), 12.8),
  ("M16", 24.0, Some(10.0), 14.8),
  ("M18", 27.0, Some(12.0), 16.4),
  ("M20", 30.0, Some(12.5), 18.0),
  ("M22", 34.0, Some(14.0), 19.8),
  ("M24", 36.0, Some(15.0), 21.5),
  ("M27", 41.0, Some(17.0), 23.6),
  ("M30", 46.0, Some(18.7), 25.6),
  ("M36", 55.0, Some(22.5), 31.0),
  ("M42", 65.0, Some(26.0), 34.0),
  ("M48", 75.0, Some(30.0), 38.0),
]

///|
/// GOST 5916-70 thin hex nuts: size, width across flats, height.
let gost_thin_nuts : ReadOnlyArray[(String, Double, Double)] = [
  ("M1", 3.2, 0.8),
  ("M1.4", 3.2, 0.8),
  ("M1.6", 3.2, 1.0),
  ("M2", 4.0, 1.2),
  ("M2.5", 5.0, 1.6),
  ("M3", 5.5, 1.8),
  ("M3.5", 6.0, 2.0),
  ("M4", 7.0, 2.2),
  ("M5", 8.0, 2.7),
  ("M6", 10.0, 3.2),
  ("M8", 13.0, 4.0),
  ("M10", 16.0, 5.0),
  ("M12", 18.0, 6.0),
  ("M14", 21.0, 7.0),
  ("M16", 24.0, 8.0),
  ("M18", 27.0, 9.0),
  ("M20", 30.0, 10.0),
  ("M22", 34.0, 11.0),
  ("M24", 36.0, 12.0),
  ("M27", 41.0, 13.5),
  ("M30", 46.0, 15.0),
  ("M36", 55.0, 18.0),
  ("M42", 65.0, 21.0),
  ("M48", 75.0, 24.0),
]

///|
/// GOST 11738-84 socket head cap screws: size, head diameter, head height, socket, socket depth.
let gost_socket_heads : ReadOnlyArray[(String, Double, Double, Double, Double)] = [
  ("M3", 5.5, 3.0, 2.5, 1.3),
  ("M4", 7.0, 4.0, 3.0, 2.0),
  ("M5", 8.5, 5.0, 4.0, 2.5),
  ("M6", 10.0, 6.0, 5.0, 3.0),
  ("M8", 13.0, 8.0, 6.0, 4.0),
  ("M10", 16.0, 10.0, 8.0, 5.0),
  ("M12", 18.0, 12.0, 10.0, 6.0),
  ("M14", 21.0, 14.0, 12.0, 7.0),
  ("M16", 24.0, 16.0, 14.0, 8.0),
  ("M18", 27.0, 18.0, 14.0, 9.0),
  ("M20", 30.0, 20.0, 17.0, 10.0),
  ("M22", 33.0, 22.0, 17.0, 11.0),
  ("M24", 36.0, 24.0, 19.0, 12.0),
  ("M27", 40.0, 27.0, 19.0, 13.5),
  ("M30", 45.0, 30.0, 22.0, 15.5),
  ("M33", 50.0, 33.0, 24.0, 17.5),
  ("M36", 54.0, 36.0, 27.0, 19.0),
]

///|
/// GOST 11074-93 set screws with a flat point: size, socket, socket depth.
let gost_set_screws : ReadOnlyArray[(String, Double, Double)] = [
  ("M1.6", 0.7, 0.7),
  ("M2", 0.9, 0.8),
  ("M2.5", 1.3, 1.2),
  ("M3", 1.5, 1.2),
  ("M4", 2.0, 1.5),
  ("M5", 2.5, 2.0),
  ("M6", 3.0, 2.0),
  ("M8", 4.0, 3.0),
  ("M10", 5.0, 4.0),
  ("M12", 6.0, 4.8),
  ("M16", 8.0, 6.4),
  ("M20", 10.0, 8.0),
  ("M24", 12.0, 10.0),
]

///|
/// GOST 11371-78 plain washers: size, hole, outside diameter, thickness.
let gost_washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("M1", 1.1, 3.5, 0.3),
  ("M1.2", 1.3, 4.0, 0.3),
  ("M1.4", 1.5, 4.0, 0.3),
  ("M1.6", 1.7, 4.0, 0.3),
  ("M2", 2.2, 5.0, 0.3),
  ("M2.5", 2.7, 6.0, 0.5),
  ("M3", 3.2, 7.0, 0.5),
  ("M3.5", 3.7, 8.0, 0.5),
  ("M4", 4.3, 9.0, 0.8),
  ("M5", 5.3, 10.0, 1.0),
  ("M6", 6.4, 12.0, 1.6),
  ("M8", 8.4, 16.0, 1.6),
  ("M10", 10.5, 20.0, 2.0),
  ("M12", 13.0, 24.0, 2.5),
  ("M14", 15.0, 28.0, 2.5),
  ("M16", 17.0, 30.0, 3.0),
  ("M18", 19.0, 34.0, 3.0),
  ("M20", 21.0, 37.0, 3.0),
  ("M22", 23.0, 39.0, 3.0),
  ("M24", 25.0, 44.0, 4.0),
  ("M27", 28.0, 50.0, 4.0),
  ("M30", 31.0, 56.0, 4.0),
  ("M33", 34.0, 60.0, 5.0),
  ("M36", 37.0, 66.0, 5.0),
  ("M39", 40.0, 72.0, 6.0),
  ("M42", 43.0, 78.0, 7.0),
  ("M48", 50.0, 92.0, 8.0),
]

///|
/// GOST 6958-78 large plain washers: size, hole, outside diameter, thickness.
let gost_large_washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("M1", 1.1, 4.0, 0.3),
  ("M1.2", 1.3, 4.0, 0.3),
  ("M1.6", 1.7, 5.0, 0.3),
  ("M2", 2.2, 6.0, 0.5),
  ("M2.5", 2.7, 8.0, 0.5),
  ("M3", 3.2, 9.0, 0.8),
  ("M3.5", 3.7, 11.0, 0.8),
  ("M4", 4.3, 12.0, 1.0),
  ("M5", 5.3, 15.0, 1.2),
  ("M6", 6.4, 18.0, 1.6),
  ("M8", 8.4, 24.0, 2.0),
  ("M10", 10.5, 30.0, 2.5),
  ("M12", 13.0, 37.0, 3.0),
  ("M14", 15.0, 44.0, 3.0),
  ("M16", 17.0, 50.0, 3.0),
  ("M18", 19.0, 56.0, 4.0),
  ("M20", 21.0, 60.0, 4.0),
  ("M22", 23.0, 66.0, 5.0),
  ("M24", 25.0, 72.0, 5.0),
  ("M27", 28.0, 85.0, 6.0),
  ("M30", 31.0, 92.0, 6.0),
  ("M36", 37.0, 110.0, 8.0),
]

///|
/// GOST 3128-70 parallel pins: diameter, height of the rounded end.
let gost_pins : ReadOnlyArray[(Double, Double)] = [
  (0.6, 0.08),
  (0.8, 0.1),
  (1.0, 0.12),
  (1.2, 0.16),
  (1.5, 0.2),
  (2.0, 0.25),
  (2.5, 0.3),
  (3.0, 0.4),
  (4.0, 0.5),
  (5.0, 0.63),
  (6.0, 0.8),
  (8.0, 1.0),
  (10.0, 1.2),
  (12.0, 1.6),
  (16.0, 2.0),
  (20.0, 2.5),
  (25.0, 3.0),
  (30.0, 4.0),
  (40.0, 5.0),
  (50.0, 6.3),
]

///|
/// ASME B18.2.1 hex cap screws, in inches: size, width across flats, head height.
let inch_hex_heads : ReadOnlyArray[(String, Double, Double)] = [
  ("1/4", 0.4375, 0.156),
  ("5/16", 0.5, 0.203),
  ("3/8", 0.5625, 0.234),
  ("7/16", 0.625, 0.281),
  ("1/2", 0.75, 0.312),
  ("5/8", 0.9375, 0.391),
  ("3/4", 1.125, 0.469),
  ("7/8", 1.3125, 0.547),
  ("1", 1.5, 0.609),
]

///|
/// ASME B18.2.2 hex nuts, in inches: size, width across flats, height.
let inch_hex_nuts : ReadOnlyArray[(String, Double, Double)] = [
  ("1/4", 0.4375, 0.219),
  ("5/16", 0.5, 0.266),
  ("3/8", 0.5625, 0.328),
  ("7/16", 0.6875, 0.375),
  ("1/2", 0.75, 0.438),
  ("5/8", 0.9375, 0.547),
  ("3/4", 1.125, 0.641),
  ("7/8", 1.3125, 0.75),
  ("1", 1.5, 0.859),
]

///|
/// ANSI B18.22.1 narrow (SAE) washers, in inches: size, hole, outside diameter, thickness.
let sae_washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("1/4", 0.281, 0.625, 0.065),
  ("5/16", 0.344, 0.688, 0.065),
  ("3/8", 0.406, 0.812, 0.065),
  ("7/16", 0.469, 0.922, 0.065),
  ("1/2", 0.531, 1.062, 0.095),
  ("5/8", 0.656, 1.312, 0.095),
  ("3/4", 0.812, 1.469, 0.134),
  ("7/8", 0.938, 1.75, 0.134),
  ("1", 1.062, 2.0, 0.134),
]

///|
/// ANSI B18.22.1 wide (USS) washers, in inches: size, hole, outside diameter, thickness.
let uss_washers : ReadOnlyArray[(String, Double, Double, Double)] = [
  ("1/4", 0.312, 0.734, 0.065),
  ("5/16", 0.375, 0.875, 0.083),
  ("3/8", 0.438, 1.0, 0.083),
  ("7/16", 0.5, 1.25, 0.083),
  ("1/2", 0.562, 1.375, 0.109),
  ("5/8", 0.688, 1.75, 0.134),
  ("3/4", 0.812, 2.0, 0.148),
  ("7/8", 0.938, 2.25, 0.165),
  ("1", 1.062, 2.5, 0.165),
]

///|
/// Lengths of the ISO screws, set screws and dowels.
let screw_lengths : ReadOnlyArray[Double] = [
  3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0,
  50.0, 55.0, 60.0, 65.0, 70.0, 80.0, 90.0, 100.0, 120.0,
]

///|
/// Lengths of the shoulders of shoulder screws.
let shoulder_lengths : ReadOnlyArray[Double] = [
  4.0, 5.0, 6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0,
  55.0, 60.0, 65.0, 70.0, 80.0, 90.0, 100.0, 120.0,
]

///|
/// Lengths of ISO 2338 pins.
let soft_pin_lengths : ReadOnlyArray[Double] = [
  2.0, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 22.0, 24.0, 26.0,
  28.0, 30.0, 32.0, 35.0, 40.0, 45.0, 50.0, 55.0, 60.0, 65.0, 70.0, 75.0, 80.0, 85.0,
  90.0, 95.0, 100.0, 120.0, 140.0, 160.0, 180.0, 200.0,
]

///|
/// Lengths of DIN 7997 wood screws, with their heads.
let wood_screw_lengths : ReadOnlyArray[Double] = [
  10.0, 12.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 60.0, 70.0, 80.0, 90.0,
  100.0,
]

///|
/// Lengths of GOST 7798-70 bolts.
let gost_bolt_lengths : ReadOnlyArray[Double] = [
  8.0, 10.0, 12.0, 14.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 55.0, 60.0,
  65.0, 70.0, 75.0, 80.0, 90.0, 100.0, 110.0, 120.0, 130.0, 140.0, 150.0, 160.0,
  170.0, 180.0, 190.0, 200.0, 220.0, 240.0, 260.0, 280.0, 300.0,
]

///|
/// Lengths of GOST 11738-84 screws.
let gost_screw_lengths : ReadOnlyArray[Double] = [
  5.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0,
  55.0, 60.0, 65.0, 70.0, 75.0, 80.0, 90.0, 100.0, 110.0, 120.0, 130.0, 140.0, 150.0,
  160.0, 170.0, 180.0, 190.0, 200.0,
]

///|
/// Lengths of GOST 11074-93 set screws.
let gost_set_screw_lengths : ReadOnlyArray[Double] = [
  2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0, 30.0, 35.0, 40.0,
  45.0, 50.0, 55.0, 60.0, 70.0, 80.0, 90.0, 100.0,
]

///|
/// Lengths of GOST 3128-70 pins.
let gost_pin_lengths : ReadOnlyArray[Double] = [
  2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 22.0, 24.0,
  25.0, 26.0, 28.0, 30.0, 32.0, 35.0, 40.0, 45.0, 50.0, 55.0, 60.0, 65.0, 70.0, 75.0,
  80.0, 85.0, 90.0, 95.0, 100.0, 110.0, 120.0, 140.0, 160.0, 180.0, 200.0, 220.0,
  250.0, 280.0,
]

///|
/// Lengths of hex cap screws, in inches.
let inch_screw_lengths : ReadOnlyArray[Double] = [
  0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25, 2.5, 2.75, 3.0, 3.5, 4.0, 4.5, 5.0,
  5.5, 6.0, 7.0, 8.0,
]

///|
/// The families of standard parts: id, name, standard.
let family_rows : ReadOnlyArray[(String, String, String)] = [
  ("socket_head_cap_screw", "Socket head cap screw", "ISO 4762"),
  ("button_head_cap_screw", "Button head cap screw", "ISO 7380-1"),
  ("countersunk_socket_screw", "Countersunk socket screw", "ISO 10642"),
  ("pan_head_screw", "Pan head screw, cross recess", "ISO 7045"),
  ("hex_bolt", "Hex head bolt / screw", "ISO 4014 / ISO 4017"),
  ("hex_nut", "Hex nut", "ISO 4032"),
  ("hex_nut_thin", "Thin hex nut", "ISO 4035"),
  ("washer", "Plain washer", "ISO 7089"),
  ("washer_narrow", "Plain washer, narrow series", "ISO 7092 / DIN 433"),
  ("spring_washer", "Spring washer", "DIN 127"),
  ("set_screw", "Hex socket set screw, flat point", "ISO 4026"),
  ("set_screw_cone", "Hex socket set screw, cone point", "ISO 4027"),
  ("set_screw_dog", "Hex socket set screw, dog point", "ISO 4028"),
  ("shoulder_screw", "Shoulder screw", "ISO 7379 (similar to)"),
  ("dowel_pin", "Parallel pin (dowel)", "ISO 8734"),
  ("parallel_pin_unhardened", "Parallel pin, unhardened", "ISO 2338"),
  (
    "bearing", "Deep groove ball bearing (envelope)", "ISO 15 (600/6000/6200/68 series)",
  ),
  ("wood_screw", "Countersunk wood screw", "DIN 7997"),
  ("tee_nut", "Tee nut (prongs not modeled)", "DIN 1624"),
  ("hex_bolt_gost", "Hex head bolt", "GOST 7798-70"),
  ("socket_head_cap_screw_gost", "Socket head cap screw", "GOST 11738-84"),
  ("set_screw_gost", "Hex socket set screw, flat point", "GOST 11074-93"),
  ("hex_nut_gost", "Hex nut", "GOST 5915-70"),
  ("hex_nut_thin_gost", "Thin hex nut", "GOST 5916-70"),
  ("washer_gost", "Plain washer, product grade A", "GOST 11371-78"),
  ("washer_large_gost", "Large plain washer, product grade A", "GOST 6958-78"),
  ("dowel_pin_gost", "Parallel pin, unhardened", "GOST 3128-70"),
  ("hex_cap_screw_inch", "Hex cap screw (inch)", "ASME B18.2.1"),
  ("hex_nut_inch", "Hex nut (inch)", "ASME B18.2.2"),
  ("washer_sae", "Plain washer, SAE (narrow)", "ANSI B18.22.1 Type A"),
  ("washer_uss", "Plain washer, USS (wide)", "ANSI B18.22.1 Type A"),
]

///|
/// Other names families are asked for by.
let family_aliases : ReadOnlyArray[(String, String)] = [
  ("din_433", "washer_narrow"),
  ("iso_7092", "washer_narrow"),
  ("narrow_washer", "washer_narrow"),
  ("din_127", "spring_washer"),
  ("iso_4035", "hex_nut_thin"),
  ("iso_2338", "parallel_pin_unhardened"),
]

///|
/// Hardness classes of plain washers, the softest first.
let hardness_classes : ReadOnlyArray[String] = ["200 HV", "300 HV", "380 HV"]

///|
/// Property classes of steel screws and bolts (ISO 898-1).
let property_classes : ReadOnlyArray[String] = [
  "4.6", "4.8", "5.6", "5.8", "6.8", "8.8", "9.8", "10.9", "12.9",
]

///|
/// The classes for which a washer under 300 HV is too soft.
let high_property_classes : ReadOnlyArray[String] = ["10.9", "12.9"]

///|
/// What screws, bolts, nuts and washers are made in, the usual one first.
let materials_made : ReadOnlyArray[String] = [
  "8.8", "10.9", "12.9", "A2", "A4", "Aluminium",
]

///|
/// What pins are made in, the usual one first.
let pin_materials : ReadOnlyArray[String] = ["Steel", "A1", "A4"]
