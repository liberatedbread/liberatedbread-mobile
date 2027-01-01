// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! Artwork and relief for UV printers, whoever made the printer.
//!
//! A UV printer cures ink as it lands, so it can print a picture and it can
//! print a height. This turns an imported image into both: the colour raster,
//! and a height map in which white is the tallest point and black is none,
//! the convention the desktop UV tools share.
//!
//! Everything a person sets is in millimetres. A preview a few hundred
//! pixels wide and an export thousands wide go through the same
//! [`relief_mm`], so smoothing of 0.5 mm is 0.5 mm in both.
//!
//! Exports are written to their files a row at a time. A 330 x 420 mm bed at
//! 720 dpi is 111 megapixels, 445 MB of RGBA, which a phone cannot hold.

use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::Path;
use std::sync::Arc;

use anyhow::{ensure, Context, Result};

const MM_PER_INCH: f32 = 25.4;

/// The most cells a height grid is worked out on. Ink cannot hold detail
/// finer than [`RELIEF_CELLS_PER_MM`], and the grid is `f32`s in memory.
const MAX_RELIEF_CELLS: f32 = 4_000_000.0;
const RELIEF_CELLS_PER_MM: f32 = 10.0;

/// The largest export, in pixels: a 330 x 420 mm bed at 720 dpi, and room.
const MAX_EXPORT_PIXELS: u64 = 130_000_000;

/// One size of an image: straight-alpha RGBA, and how many of its texels the
/// original spans (fractional once an odd size has been halved).
#[derive(Debug)]
struct Level {
    width: usize,
    height: usize,
    span_x: f32,
    span_y: f32,
    rgba: Vec<u8>,
}

impl Level {
    /// Half the size, colours weighted by alpha so what is under a
    /// transparent pixel never bleeds into its neighbours.
    fn halved(&self) -> Level {
        let (width, height) = (self.width.div_ceil(2), self.height.div_ceil(2));
        let mut rgba = Vec::with_capacity(width * height * 4);
        for y in 0..height {
            for x in 0..width {
                let (mut rgb, mut alpha, mut n) = ([0u32; 3], 0u32, 0u32);
                for sy in y * 2..(y * 2 + 2).min(self.height) {
                    for sx in x * 2..(x * 2 + 2).min(self.width) {
                        let i = (sy * self.width + sx) * 4;
                        let a = u32::from(self.rgba[i + 3]);
                        for (sum, c) in rgb.iter_mut().zip(&self.rgba[i..i + 3]) {
                            *sum += u32::from(*c) * a;
                        }
                        alpha += a;
                        n += 1;
                    }
                }
                for sum in rgb {
                    rgba.push(((sum + alpha / 2) / alpha.max(1)) as u8);
                }
                rgba.push(((alpha + n / 2) / n) as u8);
            }
        }
        Level {
            width,
            height,
            span_x: self.span_x / 2.0,
            span_y: self.span_y / 2.0,
            rgba,
        }
    }

    /// Bilinear at `(u, v)` in 0..1: straight RGB 0..255 and alpha 0..1.
    fn sample(&self, u: f32, v: f32) -> [f32; 4] {
        let (x0, x1, tx) = neighbours(u * self.span_x - 0.5, self.width);
        let (y0, y1, ty) = neighbours(v * self.span_y - 0.5, self.height);
        let mut out = [0f32; 4];
        for (x, y, weight) in [
            (x0, y0, (1.0 - tx) * (1.0 - ty)),
            (x1, y0, tx * (1.0 - ty)),
            (x0, y1, (1.0 - tx) * ty),
            (x1, y1, tx * ty),
        ] {
            let i = (y * self.width + x) * 4;
            let a = f32::from(self.rgba[i + 3]) / 255.0 * weight;
            for (sum, c) in out.iter_mut().zip(&self.rgba[i..i + 3]) {
                *sum += f32::from(*c) * a;
            }
            out[3] += a;
        }
        if out[3] > 0.0 {
            let a = out[3];
            out[..3].iter_mut().for_each(|c| *c /= a);
        }
        out
    }
}

/// The two cells either side of `at`, clamped to the grid, and how far
/// between them it falls.
fn neighbours(at: f32, len: usize) -> (usize, usize, f32) {
    let at = at.clamp(0.0, (len - 1) as f32);
    let low = at as usize;
    (low, (low + 1).min(len - 1), at - low as f32)
}

/// An image at every size down to one pixel, so drawing it small averages
/// the pixels it covers rather than picking among them.
#[derive(Debug)]
struct Picture {
    levels: Vec<Level>,
}

impl Picture {
    fn new(rgba: Vec<u8>, width: u32, height: u32) -> Result<Self> {
        let bytes = (width as usize)
            .checked_mul(height as usize)
            .and_then(|pixels| pixels.checked_mul(4))
            .ok_or_else(|| anyhow::anyhow!("the image is too large: {width} x {height}"))?;
        ensure!(bytes > 0, "the image is empty");
        ensure!(
            rgba.len() == bytes,
            "the image is {} bytes, not {bytes} for {width} x {height}",
            rgba.len()
        );
        let mut levels = vec![Level {
            width: width as usize,
            height: height as usize,
            span_x: width as f32,
            span_y: height as f32,
            rgba,
        }];
        while let Some(next) = levels
            .last()
            .filter(|l| l.width > 1 || l.height > 1)
            .map(Level::halved)
        {
            levels.push(next);
        }
        Ok(Self { levels })
    }

    /// The level to draw from at `cols` output pixels across.
    fn level_for(&self, cols: f32) -> &Level {
        let mut best = &self.levels[0];
        for level in &self.levels[1..] {
            if level.span_x < cols {
                break;
            }
            best = level;
        }
        best
    }
}

/// An imported image, and the height map imported for it, if any.
#[derive(Debug, Clone)]
pub struct Artwork {
    picture: Arc<Picture>,
    height_map: Option<Arc<Picture>>,
}

impl Artwork {
    /// `rgba` is straight alpha, row by row from the top.
    pub fn new(rgba: Vec<u8>, width: u32, height: u32) -> Result<Self> {
        Ok(Self {
            picture: Arc::new(Picture::new(rgba, width, height)?),
            height_map: None,
        })
    }

    /// The same artwork with a height map. It is stretched over the
    /// artwork, so it need not have the same number of pixels.
    pub fn with_height_map(&self, rgba: Vec<u8>, width: u32, height: u32) -> Result<Self> {
        Ok(Self {
            picture: self.picture.clone(),
            height_map: Some(Arc::new(Picture::new(rgba, width, height)?)),
        })
    }

    pub fn has_height_map(&self) -> bool {
        self.height_map.is_some()
    }
}

/// Where the height comes from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UvReliefSource {
    /// No relief: an ordinary flat print.
    Flat,
    /// The whole shape raised to one height.
    Raised,
    /// Light parts of the artwork tall, dark parts low.
    Brightness,
    /// A separate greyscale image, white tallest.
    HeightMap,
}

/// How an image becomes a height.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct UvRelief {
    pub source: UvReliefSource,
    /// The height of the tallest point, in mm.
    pub height_mm: f32,
    /// Dark parts tall instead of light ones.
    pub invert: bool,
    /// Tones at or below this (0..1) print no height at all.
    pub floor: f32,
    /// Tones at or above this (0..1) print the full height.
    pub ceiling: f32,
    /// Above 1 lifts the middle tones, below 1 lowers them.
    pub gamma: f32,
    /// How far detail is blurred, in mm.
    pub smooth_mm: f32,
    /// How far in from the edge the height takes to rise, in mm. A relief
    /// that stops dead at its edge prints a cliff of bare white ink.
    pub taper_mm: f32,
}

impl UvRelief {
    fn checked(self) -> Result<Self> {
        let lengths = [
            self.height_mm,
            self.floor,
            self.ceiling,
            self.gamma,
            self.smooth_mm,
            self.taper_mm,
        ];
        ensure!(
            lengths.iter().all(|v| v.is_finite() && *v >= 0.0) && self.gamma > 0.0,
            "not a usable relief: {self:?}"
        );
        Ok(self)
    }

    fn peak_mm(&self) -> f32 {
        match self.source {
            UvReliefSource::Flat => 0.0,
            _ => self.height_mm,
        }
    }
}

/// Where an artwork lies. The size is the artwork's own, before turning; the
/// corner is the top left of the space it takes up once turned.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct UvPlacement {
    pub x_mm: f32,
    pub y_mm: f32,
    pub width_mm: f32,
    pub height_mm: f32,
    /// Flipped left to right, before turning.
    pub mirrored: bool,
    /// Quarter turns clockwise.
    pub quarter_turns: u8,
}

impl UvPlacement {
    fn checked(self) -> Result<Self> {
        ensure!(
            [self.x_mm, self.y_mm].iter().all(|v| v.is_finite())
                && [self.width_mm, self.height_mm]
                    .iter()
                    .all(|v| v.is_finite() && *v > 0.0),
            "not a usable place: {self:?}"
        );
        Ok(self)
    }

    /// Width and height as it lies on the bed.
    fn footprint(&self) -> (f32, f32) {
        if self.quarter_turns.is_multiple_of(2) {
            (self.width_mm, self.height_mm)
        } else {
            (self.height_mm, self.width_mm)
        }
    }

    /// From a fraction across the footprint to one across the artwork.
    fn to_artwork(self, fx: f32, fy: f32) -> (f32, f32) {
        let (u, v) = match self.quarter_turns % 4 {
            0 => (fx, fy),
            1 => (fy, 1.0 - fx),
            2 => (1.0 - fx, 1.0 - fy),
            _ => (1.0 - fy, fx),
        };
        (if self.mirrored { 1.0 - u } else { u }, v)
    }
}

fn luma(c: [f32; 4]) -> f32 {
    (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255.0
}

/// A grid's shape for a size and resolution, capped at [`MAX_RELIEF_CELLS`].
/// An extreme aspect ratio rounds the short side to one cell, which must not
/// leave the long side unbounded.
fn grid_dims(width_mm: f32, height_mm: f32, per_mm: f32) -> (usize, usize) {
    let max_cells = MAX_RELIEF_CELLS as usize;
    let cols = ((width_mm * per_mm).round() as usize).max(1);
    let rows = ((height_mm * per_mm).round() as usize).max(1);
    if cols.saturating_mul(rows) <= max_cells {
        return (cols, rows);
    }
    let scale = (max_cells as f64 / (cols as f64 * rows as f64)).sqrt();
    let cols = ((cols as f64 * scale).floor() as usize).max(1);
    let rows = ((rows as f64 * scale).floor() as usize).max(1);
    let cols = cols.min(max_cells);
    let rows = rows.min((max_cells / cols).max(1));
    (cols, rows)
}

/// The height of every cell of a `cols` x `rows` grid laid over the artwork
/// (before turning), in mm.
fn relief_mm(
    art: &Artwork,
    width_mm: f32,
    height_mm: f32,
    relief: UvRelief,
    cols: usize,
    rows: usize,
) -> Result<Grid> {
    let cells = cols
        .checked_mul(rows)
        .filter(|cells| *cells <= MAX_RELIEF_CELLS as usize)
        .ok_or_else(|| {
            anyhow::anyhow!(
                "a {cols} x {rows} relief grid exceeds the {MAX_RELIEF_CELLS}-cell limit"
            )
        })?;
    if relief.peak_mm() == 0.0 {
        return Ok(Grid {
            cols,
            rows,
            heights: vec![0.0; cells],
        });
    }
    let picture = art.picture.level_for(cols as f32);
    let map = match relief.source {
        UvReliefSource::HeightMap => {
            let map = art.height_map.as_ref();
            let map = map.context("this relief needs a height map, and none was imported")?;
            Some(map.level_for(cols as f32))
        }
        _ => None,
    };

    let mut tone = Vec::with_capacity(cells);
    let mut cover = Vec::with_capacity(cells);
    // What has a height at all: a transparent part of a height map has none.
    // Kept apart from the tone, or inverting would make that part the tallest.
    let mut solid = Vec::with_capacity(cells);
    for y in 0..rows {
        let v = (y as f32 + 0.5) / rows as f32;
        for x in 0..cols {
            let u = (x as f32 + 0.5) / cols as f32;
            let colour = picture.sample(u, v);
            let (t, there) = match (relief.source, map) {
                (UvReliefSource::Raised, _) => (1.0, 1.0),
                (_, Some(map)) => {
                    let c = map.sample(u, v);
                    (luma(c), c[3])
                }
                _ => (luma(colour), 1.0),
            };
            tone.push(t);
            cover.push(colour[3]);
            solid.push(colour[3] * there);
        }
    }
    if relief.source != UvReliefSource::Raised {
        let sigma = relief.smooth_mm / 2.0;
        let blur = |grid: &mut Vec<f32>| {
            blur(
                grid,
                cols,
                rows,
                sigma * cols as f32 / width_mm,
                sigma * rows as f32 / height_mm,
            );
        };
        if relief.smooth_mm > 0.0 {
            // Weighted by coverage, or a cut-out's empty surroundings would
            // pull its edges down.
            let mut weight = solid.clone();
            tone.iter_mut().zip(&solid).for_each(|(t, a)| *t *= a);
            blur(&mut tone);
            blur(&mut weight);
            tone.iter_mut()
                .zip(&weight)
                .for_each(|(t, w)| *t = if *w > 1e-4 { *t / w } else { 0.0 });
        }
        let span = (relief.ceiling - relief.floor).max(1.0 / 255.0);
        for t in &mut tone {
            let v = if relief.invert { 1.0 - *t } else { *t };
            *t = ((v - relief.floor) / span)
                .clamp(0.0, 1.0)
                .powf(1.0 / relief.gamma);
        }
    }

    if relief.taper_mm > 0.0 {
        let cell = (width_mm / cols as f32, height_mm / rows as f32);
        for (tone, inside) in tone.iter_mut().zip(depth(&cover, cols, rows, cell)) {
            let t = (inside / relief.taper_mm).min(1.0);
            *tone *= t * t * (3.0 - 2.0 * t);
        }
    }

    tone.iter_mut()
        .zip(&solid)
        .for_each(|(t, a)| *t *= a * relief.height_mm);
    Ok(Grid {
        cols,
        rows,
        heights: tone,
    })
}

/// A Gaussian blur, near enough: three box blurs each way.
fn blur(grid: &mut [f32], cols: usize, rows: usize, sigma_x: f32, sigma_y: f32) {
    // Three boxes of radius r have variance r(r + 1).
    let radius = |sigma: f32| ((sigma * sigma + 0.25).sqrt() - 0.5).round() as usize;
    let mut line = Vec::with_capacity(cols.max(rows));
    let (rx, ry) = (radius(sigma_x), radius(sigma_y));
    for _ in 0..3 {
        if rx > 0 {
            for y in 0..rows {
                box_line(grid, y * cols, 1, cols, rx, &mut line);
            }
        }
        if ry > 0 {
            for x in 0..cols {
                box_line(grid, x, cols, rows, ry, &mut line);
            }
        }
    }
}

/// One line of a box blur, in place; past its ends the line repeats its
/// first and last value.
fn box_line(
    grid: &mut [f32],
    start: usize,
    step: usize,
    len: usize,
    radius: usize,
    line: &mut Vec<f32>,
) {
    line.clear();
    line.extend((0..len).map(|i| grid[start + i * step]));
    let last = len - 1;
    // f64: a running f32 sum over thousands of cells drifts. Counted in
    // closed form so a radius past the line's length does not loop on it.
    let mut sum = f64::from(line[0]) * (radius as f64 + 1.0);
    sum += (1..=radius.min(last))
        .map(|i| f64::from(line[i]))
        .sum::<f64>();
    if radius > last {
        sum += f64::from(line[last]) * (radius - last) as f64;
    }
    let scale = 1.0 / (2.0 * radius as f64 + 1.0);
    for i in 0..len {
        grid[start + i * step] = (sum * scale) as f32;
        let next = i.saturating_add(radius).saturating_add(1).min(last);
        sum += f64::from(line[next]);
        sum -= f64::from(line[i.saturating_sub(radius)]);
    }
}

/// How far each cell is from the nearest uncovered one or the edge, in mm:
/// the shortest way there in steps across, down and diagonally, which on the
/// square cells used here is right to within 9%.
fn depth(
    cover: &[f32],
    cols: usize,
    rows: usize,
    (dx, dy): (f32, f32),
) -> impl Iterator<Item = f32> {
    // With a border one cell wide standing for all that is outside.
    let wide = cols + 2;
    let mut grid = vec![0.0f32; wide * (rows + 2)];
    let at = move |i: usize| (i / cols + 1) * wide + i % cols + 1;
    let covered = |i: &usize| cover[*i] >= 0.5;
    (0..cover.len())
        .filter(covered)
        .for_each(|i| grid[at(i)] = f32::MAX);
    let diagonal = dx.hypot(dy);
    let steps = [
        (1, dx),
        (wide - 1, diagonal),
        (wide, dy),
        (wide + 1, diagonal),
    ];
    for i in (0..cover.len()).filter(covered).map(at) {
        for (back, mm) in steps {
            grid[i] = grid[i].min(grid[i - back] + mm);
        }
    }
    for i in (0..cover.len()).rev().filter(covered).map(at) {
        for (on, mm) in steps {
            grid[i] = grid[i].min(grid[i + on] + mm);
        }
    }
    (0..cols * rows).map(move |i| grid[at(i)])
}

/// What a preview shows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UvView {
    /// The picture.
    Colour,
    /// The height map, white tallest.
    Height,
    /// The picture as light from the top left would catch the relief.
    Lit,
}

/// A picture of one artwork as it will lie, and what its relief costs.
#[derive(Debug, Clone, PartialEq)]
pub struct UvPreview {
    pub width: u32,
    pub height: u32,
    /// The colours scaled by their alpha, as Flutter takes raw pixels.
    pub rgba: Vec<u8>,
    /// The ink the relief alone would take as a solid, in millilitres.
    pub relief_ml: f32,
}

/// Draw `art` for the screen, at most `max_side` pixels on its long side.
/// `full_scale_mm` is the height the Height view paints white.
pub fn preview(
    art: &Artwork,
    placement: UvPlacement,
    relief: UvRelief,
    view: UvView,
    full_scale_mm: f32,
    max_side: u32,
) -> Result<UvPreview> {
    let placement = placement.checked()?;
    let relief = relief.checked()?;
    let (w_mm, h_mm) = (placement.width_mm, placement.height_mm);
    // A preview never needs more than the relief grid's own ceiling, and the
    // caller's max_side is otherwise free to ask for a gigapixel canvas.
    let max_side = max_side.min(MAX_RELIEF_CELLS.sqrt() as u32);
    let per_mm = max_side.max(1) as f32 / w_mm.max(h_mm);
    let (cols, rows) = grid_dims(w_mm, h_mm, per_mm);
    let grid = relief_mm(art, w_mm, h_mm, relief, cols, rows)?;

    let cell_mm2 = f64::from(w_mm / cols as f32) * f64::from(h_mm / rows as f32);
    let total: f64 = grid.heights.iter().map(|h| f64::from(*h)).sum();
    let relief_ml = (total * cell_mm2 / 1000.0) as f32;

    let (out_w, out_h) = if placement.quarter_turns % 2 == 0 {
        (cols, rows)
    } else {
        (rows, cols)
    };
    let picture = art.picture.level_for(cols as f32);
    let mut rgba = Vec::with_capacity(out_w * out_h * 4);
    for y in 0..out_h {
        let fy = (y as f32 + 0.5) / out_h as f32;
        for x in 0..out_w {
            let fx = (x as f32 + 0.5) / out_w as f32;
            let (u, v) = placement.to_artwork(fx, fy);
            let mut c = picture.sample(u, v);
            match view {
                UvView::Colour => {}
                UvView::Height => {
                    let grey = grid.sample(u, v) / full_scale_mm.max(1e-3) * 255.0;
                    c[..3].fill(grey);
                }
                UvView::Lit => {
                    let slope = |dx: f32, dy: f32| {
                        let at = |sx: f32, sy: f32| {
                            let (u, v) = placement
                                .to_artwork(fx + sx / out_w as f32, fy + sy / out_h as f32);
                            grid.sample(u, v)
                        };
                        (at(dx, dy) - at(-dx, -dy)) * per_mm / 2.0
                    };
                    let light = lighting(slope(1.0, 0.0), slope(0.0, 1.0));
                    c[..3].iter_mut().for_each(|c| *c *= light);
                }
            }
            let alpha = c[3];
            c[..3].iter_mut().for_each(|c| *c = c.min(255.0) * alpha);
            rgba.extend(to_bytes(c));
        }
    }
    Ok(UvPreview {
        width: out_w as u32,
        height: out_h as u32,
        rgba,
        relief_ml,
    })
}

/// How brightly a surface rising by `sx` and `sy` mm per mm to the right and
/// downwards is lit from the top left, 1 being a flat one.
fn lighting(sx: f32, sy: f32) -> f32 {
    // The light is 45 degrees up, from the top left: (-1, -1, sqrt 2) / 2.
    let toward = (sx + sy + std::f32::consts::SQRT_2) / 2.0;
    let facing = toward / (sx * sx + sy * sy + 1.0).sqrt();
    0.4 + 0.6 * facing.max(0.0) * std::f32::consts::SQRT_2
}

fn to_bytes(c: [f32; 4]) -> [u8; 4] {
    // `as` saturates, so an over-lit highlight is white.
    [
        (c[0] + 0.5) as u8,
        (c[1] + 0.5) as u8,
        (c[2] + 0.5) as u8,
        (c[3] * 255.0 + 0.5) as u8,
    ]
}

/// Heights in mm, to read between the cells of.
#[derive(Debug)]
struct Grid {
    cols: usize,
    rows: usize,
    heights: Vec<f32>,
}

impl Grid {
    fn sample(&self, u: f32, v: f32) -> f32 {
        let (x0, x1, tx) = neighbours(u * self.cols as f32 - 0.5, self.cols);
        let (y0, y1, ty) = neighbours(v * self.rows as f32 - 0.5, self.rows);
        let at = |x: usize, y: usize| self.heights[y * self.cols + x];
        let top = at(x0, y0) * (1.0 - tx) + at(x1, y0) * tx;
        let bottom = at(x0, y1) * (1.0 - tx) + at(x1, y1) * tx;
        top * (1.0 - ty) + bottom * ty
    }
}

/// Where on the bed an export goes.
#[derive(Debug, Clone, PartialEq)]
pub struct UvExport {
    pub x_mm: f32,
    pub y_mm: f32,
    pub width_mm: f32,
    pub height_mm: f32,
}

#[derive(Debug, Clone)]
struct Placed {
    art: Artwork,
    placement: UvPlacement,
    relief: UvRelief,
}

/// Everything on one bed, later artworks over earlier ones.
#[derive(Debug, Clone)]
pub struct Layout {
    bed_width_mm: f32,
    bed_height_mm: f32,
    items: Vec<Placed>,
}

impl Layout {
    pub fn new(bed_width_mm: f32, bed_height_mm: f32) -> Result<Self> {
        ensure!(
            [bed_width_mm, bed_height_mm]
                .iter()
                .all(|v| v.is_finite() && *v > 0.0),
            "not a usable bed: {bed_width_mm} x {bed_height_mm} mm"
        );
        Ok(Self {
            bed_width_mm,
            bed_height_mm,
            items: Vec::new(),
        })
    }

    pub fn add(&mut self, art: &Artwork, placement: UvPlacement, relief: UvRelief) -> Result<()> {
        self.items.push(Placed {
            art: art.clone(),
            placement: placement.checked()?,
            relief: relief.checked()?,
        });
        Ok(())
    }

    /// The part of the bed the artwork covers: left, top, right, bottom.
    fn bounds(&self) -> Result<[f32; 4]> {
        let mut b = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
        for item in &self.items {
            let (w, h) = item.placement.footprint();
            b[0] = b[0].min(item.placement.x_mm);
            b[1] = b[1].min(item.placement.y_mm);
            b[2] = b[2].max(item.placement.x_mm + w);
            b[3] = b[3].max(item.placement.y_mm + h);
        }
        let b = [
            b[0].max(0.0),
            b[1].max(0.0),
            b[2].min(self.bed_width_mm),
            b[3].min(self.bed_height_mm),
        ];
        ensure!(b[2] > b[0] && b[3] > b[1], "nothing is on the bed");
        Ok(b)
    }

    /// Write everything on the bed as PNGs, cropped to what is covered: the
    /// colours to `colour`, and the heights, if wanted, to `height` with
    /// white as tall as the tallest relief. The two are the same size, pixel
    /// for pixel, and carry their physical size. Nothing is left behind by an
    /// export that fails.
    pub fn export(&self, dpi: u32, colour: &Path, height: Option<&Path>) -> Result<UvExport> {
        let [left, top, right, bottom] = self.bounds()?;
        let per_mm = dpi as f32 / MM_PER_INCH;
        let size = (
            (((right - left) * per_mm).round() as u32).max(1),
            (((bottom - top) * per_mm).round() as u32).max(1),
        );
        ensure!(
            dpi > 0 && u64::from(size.0) * u64::from(size.1) <= MAX_EXPORT_PIXELS,
            "cannot export {} x {} pixels at {dpi} dpi",
            size.0,
            size.1
        );
        let row_mm = |y: u32| top + (y as f32 + 0.5) / per_mm;

        let heights = |path: &Path| {
            let grids = self.items.iter().map(Placed::height_grid);
            let grids = grids.collect::<Result<Vec<_>>>()?;
            let peaks = self.items.iter().map(|i| i.relief.peak_mm());
            let white_mm = peaks.fold(1e-3, f32::max);
            write_png(path, size, per_mm, png::ColorType::Grayscale, |y, row| {
                for (item, grid) in self.items.iter().zip(&grids) {
                    for (x, u, v) in item.across(left, row_mm(y), per_mm, row.len()) {
                        let grey = grid.sample(u, v) / white_mm * 255.0 + 0.5;
                        row[x] = row[x].max(grey as u8);
                    }
                }
            })
        };
        let colours = |path: &Path| {
            write_png(path, size, per_mm, png::ColorType::Rgba, |y, row| {
                for item in &self.items {
                    let width_px = item.placement.width_mm * per_mm;
                    let picture = item.art.picture.level_for(width_px);
                    for (x, u, v) in item.across(left, row_mm(y), per_mm, row.len() / 4) {
                        lay_over(&mut row[x * 4..x * 4 + 4], picture.sample(u, v));
                    }
                }
            })
        };
        let written = std::thread::scope(|scope| {
            let heights = height.map(|path| scope.spawn(move || heights(path)));
            let colours = colours(colour);
            let heights = heights.map_or(Ok(()), |h| h.join().expect("the height map writer"));
            colours.and(heights)
        });
        if written.is_err() {
            for path in [Some(colour), height].into_iter().flatten() {
                let _ = fs::remove_file(path);
            }
        }
        written?;
        Ok(UvExport {
            x_mm: left,
            y_mm: top,
            width_mm: right - left,
            height_mm: bottom - top,
        })
    }
}

/// Write a PNG, `paint` filling each row, which starts out all zero.
fn write_png(
    path: &Path,
    (width, height): (u32, u32),
    per_mm: f32,
    colour: png::ColorType,
    mut paint: impl FnMut(u32, &mut [u8]),
) -> Result<()> {
    let mut file = BufWriter::new(File::create(path)?);
    let mut encoder = png::Encoder::new(&mut file, width, height);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.set_color(colour);
    encoder.set_compression(png::Compression::Fast);
    let per_metre = (per_mm * 1000.0).round() as u32;
    encoder.set_pixel_dims(Some(png::PixelDimensions {
        xppu: per_metre,
        yppu: per_metre,
        unit: png::Unit::Meter,
    }));
    let mut writer = encoder.write_header()?;
    let mut stream = writer.stream_writer()?;
    let mut row = vec![0u8; width as usize * colour.samples()];
    for y in 0..height {
        row.fill(0);
        paint(y, &mut row);
        stream.write_all(&row)?;
    }
    stream.finish()?;
    writer.finish()?;
    file.flush()?;
    Ok(())
}

/// Lay `over`, alpha 0..1, on a pixel already painted.
fn lay_over(under: &mut [u8], over: [f32; 4]) {
    let under_a = f32::from(under[3]) / 255.0 * (1.0 - over[3]);
    let alpha = over[3] + under_a;
    if alpha <= 0.0 {
        return;
    }
    let mut mixed = [0.0, 0.0, 0.0, alpha];
    for c in 0..3 {
        mixed[c] = (over[c] * over[3] + f32::from(under[c]) * under_a) / alpha;
    }
    under.copy_from_slice(&to_bytes(mixed));
}

impl Placed {
    /// This artwork's heights on a grid as fine as ink can show.
    fn height_grid(&self) -> Result<Grid> {
        let (w, h) = (self.placement.width_mm, self.placement.height_mm);
        let per_mm = RELIEF_CELLS_PER_MM.min((MAX_RELIEF_CELLS / (w * h)).sqrt());
        let (cols, rows) = grid_dims(w, h, per_mm);
        relief_mm(&self.art, w, h, self.relief, cols, rows)
    }

    /// The pixels this artwork covers in a row `pixels` long at `bed_y`, and
    /// where in the artwork each falls.
    fn across(
        &self,
        left_mm: f32,
        bed_y: f32,
        per_mm: f32,
        pixels: usize,
    ) -> impl Iterator<Item = (usize, f32, f32)> {
        let place = self.placement;
        let (w, h) = place.footprint();
        let fy = (bed_y - place.y_mm) / h;
        // The pixels whose centres fall inside, so neighbours never overlap.
        let column = |mm: f32| ((mm - left_mm) * per_mm - 0.5).ceil().max(0.0) as usize;
        let columns = if (0.0..1.0).contains(&fy) {
            column(place.x_mm)..column(place.x_mm + w).min(pixels)
        } else {
            0..0
        };
        columns.map(move |x| {
            let fx = (left_mm + (x as f32 + 0.5) / per_mm - place.x_mm) / w;
            let (u, v) = place.to_artwork(fx, fy);
            (x, u, v)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WHITE: [u8; 4] = [255, 255, 255, 255];
    const BLACK: [u8; 4] = [0, 0, 0, 255];
    const CLEAR: [u8; 4] = [0, 0, 0, 0];

    fn image(width: u32, height: u32, at: impl Fn(u32, u32) -> [u8; 4]) -> Artwork {
        Artwork::new(pixels(width, height, at), width, height).unwrap()
    }

    fn pixels(width: u32, height: u32, at: impl Fn(u32, u32) -> [u8; 4]) -> Vec<u8> {
        (0..height)
            .flat_map(|y| (0..width).map(move |x| (x, y)))
            .flat_map(|(x, y)| at(x, y))
            .collect()
    }

    fn relief(source: UvReliefSource) -> UvRelief {
        UvRelief {
            source,
            height_mm: 2.0,
            invert: false,
            floor: 0.0,
            ceiling: 1.0,
            gamma: 1.0,
            smooth_mm: 0.0,
            taper_mm: 0.0,
        }
    }

    fn placed(x_mm: f32, y_mm: f32, width_mm: f32, height_mm: f32) -> UvPlacement {
        UvPlacement {
            x_mm,
            y_mm,
            width_mm,
            height_mm,
            mirrored: false,
            quarter_turns: 0,
        }
    }

    /// The heights of `art` over `cols` x `rows` cells.
    fn heights(art: &Artwork, mm: (f32, f32), r: UvRelief, cells: (usize, usize)) -> Vec<f32> {
        relief_mm(art, mm.0, mm.1, r, cells.0, cells.1)
            .unwrap()
            .heights
    }

    /// One raster of an export, read back.
    struct Raster {
        width: u32,
        height: u32,
        per_metre: u32,
        pixels: Vec<u8>,
    }

    fn read(path: &Path) -> Raster {
        let decoder = png::Decoder::new(std::io::BufReader::new(File::open(path).unwrap()));
        let mut reader = decoder.read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size().unwrap()];
        reader.next_frame(&mut pixels).unwrap();
        let info = reader.info();
        Raster {
            width: info.width,
            height: info.height,
            per_metre: info.pixel_dims.unwrap().xppu,
            pixels,
        }
    }

    /// Export both rasters of `layout`: where they go, the colours, the heights.
    fn export(layout: &Layout, dpi: u32) -> Result<(UvExport, Raster, Raster)> {
        static NEXT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
        let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!("uv_art_{}_{n}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let (colour, height) = (dir.join("colour.png"), dir.join("height.png"));
        let result = layout
            .export(dpi, &colour, Some(&height))
            .map(|e| (e, read(&colour), read(&height)));
        if result.is_err() {
            assert_eq!(fs::read_dir(&dir).unwrap().count(), 0, "left files behind");
        }
        fs::remove_dir_all(&dir).unwrap();
        result
    }

    #[test]
    fn shrinking_does_not_bleed_the_colour_under_transparency() {
        // Red beside clear pixels that happen to hold green.
        let art = image(2, 1, |x, _| {
            if x == 0 {
                [200, 0, 0, 255]
            } else {
                [0, 255, 0, 0]
            }
        });
        let smallest = art.picture.levels.last().unwrap();
        assert_eq!(smallest.rgba, [200, 0, 0, 128]);
    }

    #[test]
    fn light_tones_are_tall_unless_inverted() {
        let art = image(2, 1, |x, _| if x == 0 { BLACK } else { WHITE });
        let mut r = relief(UvReliefSource::Brightness);
        assert_eq!(heights(&art, (2.0, 1.0), r, (2, 1)), [0.0, 2.0]);
        r.invert = true;
        assert_eq!(heights(&art, (2.0, 1.0), r, (2, 1)), [2.0, 0.0]);
    }

    #[test]
    fn floor_ceiling_and_midtones_shape_the_height() {
        let art = image(5, 1, |x, _| {
            let v = (x * 64).min(255) as u8;
            [v, v, v, 255]
        });
        let mut r = relief(UvReliefSource::Brightness);
        r.floor = 0.26;
        r.ceiling = 0.74;
        let mm = heights(&art, (5.0, 1.0), r, (5, 1));
        assert_eq!((mm[0], mm[1]), (0.0, 0.0));
        assert_eq!((mm[3], mm[4]), (2.0, 2.0));
        assert!((mm[2] - 1.0).abs() < 0.02, "{mm:?}");
        r.gamma = 2.0;
        let lifted = heights(&art, (5.0, 1.0), r, (5, 1));
        assert!(lifted[2] > 1.3, "{lifted:?}");
    }

    #[test]
    fn a_height_map_drives_the_height_whatever_its_size() {
        let art = image(4, 4, |_, _| BLACK);
        let r = relief(UvReliefSource::HeightMap);
        assert!(relief_mm(&art, 4.0, 4.0, r, 4, 4).is_err(), "none yet");
        let map = pixels(2, 1, |x, _| if x == 0 { WHITE } else { CLEAR });
        let art = art.with_height_map(map, 2, 1).unwrap();
        let mm = heights(&art, (4.0, 4.0), r, (4, 4));
        assert_eq!((mm[0], mm[3]), (2.0, 0.0));
    }

    #[test]
    fn a_clear_part_of_a_height_map_stays_flat_when_inverted() {
        let map = pixels(2, 1, |x, _| if x == 0 { BLACK } else { CLEAR });
        let art = image(4, 4, |_, _| BLACK)
            .with_height_map(map, 2, 1)
            .unwrap();
        for smooth_mm in [0.0, 1.0] {
            let mut r = relief(UvReliefSource::HeightMap);
            r.invert = true;
            r.smooth_mm = smooth_mm;
            let mm = heights(&art, (4.0, 4.0), r, (4, 4));
            assert_eq!((mm[0], mm[3]), (2.0, 0.0), "smoothed {smooth_mm} mm");
        }
    }

    #[test]
    fn nothing_transparent_gets_any_height() {
        let art = image(4, 1, |x, _| if x < 2 { WHITE } else { CLEAR });
        for source in [UvReliefSource::Raised, UvReliefSource::Brightness] {
            let mut r = relief(source);
            r.smooth_mm = 1.0;
            let mm = heights(&art, (4.0, 1.0), r, (4, 1));
            // Smoothing must not pull the cut-out's own edge down either.
            assert_eq!(mm, [2.0, 2.0, 0.0, 0.0], "{source:?}");
        }
    }

    #[test]
    fn smoothing_is_the_same_distance_at_any_resolution() {
        let art = image(400, 4, |x, _| if x < 200 { BLACK } else { WHITE });
        let mut r = relief(UvReliefSource::Brightness);
        r.smooth_mm = 4.0;
        let at_mm = |cols: usize, mm: f32| {
            heights(&art, (40.0, 0.4), r, (cols, 1))[(mm * cols as f32 / 40.0) as usize]
        };
        for mm in [17.0, 19.0, 21.0, 23.0] {
            let (coarse, fine) = (at_mm(200, mm), at_mm(400, mm));
            assert!((coarse - fine).abs() < 0.12, "{mm} mm: {coarse} v {fine}");
        }
        assert!(at_mm(400, 18.0) > 0.05 && at_mm(400, 22.0) < 1.95);
        assert!(at_mm(400, 5.0) < 1e-4 && at_mm(400, 35.0) > 1.999);
    }

    #[test]
    fn the_taper_rises_from_every_edge_the_cut_outs_own_included() {
        // Clear from 20 mm across; 5 cells to the millimetre.
        let art = image(3, 1, |x, _| if x < 2 { WHITE } else { CLEAR });
        let mut r = relief(UvReliefSource::Raised);
        r.taper_mm = 2.0;
        let mm = heights(&art, (30.0, 10.0), r, (150, 50));
        let at = |x: usize, y: usize| mm[y * 150 + x];
        let edge = (0..150).rev().find(|x| at(*x, 25) > 0.0).unwrap();
        assert!((74..126).contains(&edge), "{edge}");
        for (x, y) in [(0, 25), (edge, 25), (50, 0), (50, 49)] {
            assert!(at(x, y) < 0.1, "({x}, {y}) is {}", at(x, y));
        }
        // Halfway up the taper is half the height.
        assert!((at(4, 25) - 1.0).abs() < 0.05, "{}", at(4, 25));
        assert_eq!(at(50, 25), 2.0);
    }

    #[test]
    fn depth_is_the_distance_to_what_is_outside() {
        // Against every cell outside by turns.
        let (cols, rows, dx, dy) = (23usize, 17usize, 0.3f32, 0.3f32);
        let covered = |x: usize, y: usize| (y * cols + x) * 7919 % 311 >= 4;
        let cover: Vec<f32> = (0..cols * rows)
            .map(|i| f32::from(u8::from(covered(i % cols, i / cols))))
            .collect();
        for (i, got) in depth(&cover, cols, rows, (dx, dy)).enumerate() {
            let (x, y) = (i % cols, i / cols);
            let nearest = (0..cols + 2)
                .flat_map(|ox| (0..rows + 2).map(move |oy| (ox, oy)))
                .filter(|(ox, oy)| {
                    let inside = (1..=cols).contains(ox) && (1..=rows).contains(oy);
                    !inside || !covered(ox - 1, oy - 1)
                })
                .map(|(ox, oy)| {
                    let across = ox as f32 - (x + 1) as f32;
                    let down = oy as f32 - (y + 1) as f32;
                    (across * dx).hypot(down * dy)
                })
                .fold(f32::MAX, f32::min);
            assert!(
                got > nearest - 1e-3 && got < nearest * 1.09 + 1e-3,
                "({x}, {y}): {got} v {nearest}"
            );
        }
    }

    #[test]
    fn the_preview_reports_the_ink_a_relief_takes() {
        let art = image(1, 1, |_, _| WHITE);
        let r = relief(UvReliefSource::Raised);
        let p = preview(
            &art,
            placed(0.0, 0.0, 10.0, 20.0),
            r,
            UvView::Height,
            4.0,
            40,
        )
        .unwrap();
        assert_eq!((p.width, p.height), (20, 40));
        // 10 x 20 x 2 mm is 400 cubic millimetres.
        assert!((p.relief_ml - 0.4).abs() < 1e-4);
        // Half of the 4 mm that paints white.
        assert_eq!(p.rgba[..4], [128, 128, 128, 255]);
    }

    #[test]
    fn a_preview_scales_its_colours_by_their_alpha() {
        let art = image(1, 1, |_, _| [200, 100, 0, 128]);
        let flat = relief(UvReliefSource::Flat);
        let place = placed(0.0, 0.0, 10.0, 10.0);
        let p = preview(&art, place, flat, UvView::Colour, 0.0, 1).unwrap();
        assert_eq!(p.rgba, [100, 50, 0, 128]);
    }

    #[test]
    fn a_quarter_turn_is_clockwise_and_a_mirror_comes_before_it() {
        let art = image(2, 1, |x, _| {
            if x == 0 {
                [255, 0, 0, 255]
            } else {
                [0, 0, 255, 255]
            }
        });
        let mut p = placed(0.0, 0.0, 20.0, 10.0);
        let corner = |p: UvPlacement| {
            let v = preview(
                &art,
                p,
                relief(UvReliefSource::Flat),
                UvView::Colour,
                0.0,
                20,
            )
            .unwrap();
            ((v.width, v.height), v.rgba[0] > v.rgba[2])
        };
        assert_eq!(corner(p), ((20, 10), true));
        // The left end goes to the top, then the right, then the bottom.
        p.quarter_turns = 1;
        assert_eq!(corner(p), ((10, 20), true));
        p.quarter_turns = 2;
        assert_eq!(corner(p), ((20, 10), false));
        p.quarter_turns = 3;
        assert_eq!(corner(p), ((10, 20), false));
        // Mirrored first, so turned it starts from the other end.
        p.mirrored = true;
        assert_eq!(corner(p), ((10, 20), true));
        p.quarter_turns = 0;
        assert_eq!(corner(p), ((20, 10), false));
    }

    #[test]
    fn a_flat_surface_is_lit_as_it_is_and_slopes_catch_the_light() {
        assert!((lighting(0.0, 0.0) - 1.0).abs() < 1e-6);
        assert!(lighting(0.5, 0.5) > 1.0, "rising away from the light");
        assert!(lighting(-0.5, -0.5) < 1.0, "falling away from it");
    }

    #[test]
    fn both_rasters_are_one_size_and_carry_it() {
        let mut layout = Layout::new(330.0, 420.0).unwrap();
        let art = image(3, 2, |_, _| [10, 20, 30, 255]);
        layout
            .add(
                &art,
                placed(5.0, 7.0, 25.4, 12.7),
                relief(UvReliefSource::Raised),
            )
            .unwrap();
        let (at, colour, height) = export(&layout, 720).unwrap();
        assert_eq!((colour.width, colour.height), (720, 360));
        assert_eq!((height.width, height.height), (720, 360));
        assert_eq!((at.x_mm, at.y_mm), (5.0, 7.0));
        assert_eq!(colour.per_metre, 28346, "720 dpi");
        let colours = colour.pixels.as_chunks::<4>().0;
        assert!(colours.iter().all(|p| *p == [10, 20, 30, 255]));
        assert!(height.pixels.iter().all(|g| *g == 255));
    }

    #[test]
    fn artworks_share_one_height_scale_and_stack() {
        let mut layout = Layout::new(100.0, 100.0).unwrap();
        let red = image(1, 1, |_, _| [255, 0, 0, 255]);
        let blue = image(1, 1, |_, _| [0, 0, 255, 128]);
        let mut low = relief(UvReliefSource::Raised);
        low.height_mm = 1.0;
        let tall = relief(UvReliefSource::Raised);
        layout
            .add(&red, placed(0.0, 0.0, 20.0, 10.0), tall)
            .unwrap();
        layout
            .add(&blue, placed(10.0, 0.0, 20.0, 10.0), low)
            .unwrap();
        let (_, colour, height) = export(&layout, 254).unwrap();
        assert_eq!((colour.width, colour.height), (300, 100));
        let pixel = |x: usize| &colour.pixels[x * 4..x * 4 + 4];
        assert_eq!(pixel(50), [255, 0, 0, 255]);
        assert_eq!(pixel(150), [127, 0, 128, 255]);
        assert_eq!(pixel(250), [0, 0, 255, 128]);
        let grey = height.pixels;
        assert_eq!((grey[50], grey[150]), (255, 255));
        // Half the scale, less what the half-transparent ink leaves out.
        assert_eq!(grey[250], 64);
    }

    #[test]
    fn an_export_stops_at_the_edge_of_the_bed() {
        let mut layout = Layout::new(50.0, 50.0).unwrap();
        assert!(export(&layout, 254).is_err(), "nothing on it");
        let art = image(2, 1, |x, _| if x == 0 { BLACK } else { WHITE });
        let flat = relief(UvReliefSource::Flat);
        layout
            .add(&art, placed(-20.0, 40.0, 40.0, 40.0), flat)
            .unwrap();
        let (at, colour, _) = export(&layout, 254).unwrap();
        assert_eq!((at.width_mm, at.height_mm), (20.0, 10.0));
        assert_eq!((colour.width, colour.height), (200, 100));
        // Only the white half is on the bed.
        assert_eq!(colour.pixels[199 * 4..200 * 4], WHITE);
    }

    #[test]
    fn a_large_bed_is_exportable_and_an_absurd_one_is_refused() {
        let art = image(1, 1, |_, _| WHITE);
        let flat = relief(UvReliefSource::Flat);
        let mut layout = Layout::new(330.0, 420.0).unwrap();
        layout
            .add(&art, placed(0.0, 0.0, 330.0, 420.0), flat)
            .unwrap();
        assert!(export(&layout, 1440).is_err());
        assert!(export(&layout, 0).is_err());
        let (_, colour, _) = export(&layout, 72).unwrap();
        assert_eq!((colour.width, colour.height), (935, 1191));
    }

    #[test]
    fn unusable_input_is_an_error_and_not_a_panic() {
        assert!(Artwork::new(vec![0; 3], 1, 1).is_err());
        assert!(Artwork::new(vec![], 0, 1).is_err());
        assert!(Layout::new(0.0, 10.0).is_err());
        let art = image(1, 1, |_, _| WHITE);
        let mut layout = Layout::new(10.0, 10.0).unwrap();
        let flat = relief(UvReliefSource::Flat);
        assert!(layout
            .add(&art, placed(f32::NAN, 0.0, 1.0, 1.0), flat)
            .is_err());
        assert!(layout.add(&art, placed(0.0, 0.0, 0.0, 1.0), flat).is_err());
        let mut bad = relief(UvReliefSource::Raised);
        bad.gamma = 0.0;
        assert!(layout.add(&art, placed(0.0, 0.0, 1.0, 1.0), bad).is_err());
        assert!(Artwork::new(vec![], u32::MAX, u32::MAX).is_err());
    }

    #[test]
    fn a_grid_never_exceeds_its_cell_limit() {
        for (w, h, per_mm) in [
            (1e30, 1e-30, 10.0),
            (1e-30, 1e30, 10.0),
            (1e6, 1e6, 10.0),
            (10.0, 20.0, 10.0),
        ] {
            let (cols, rows) = grid_dims(w, h, per_mm);
            let cells = cols.saturating_mul(rows);
            assert!(cols >= 1 && rows >= 1, "{w} x {h}: {cols} x {rows}");
            assert!(
                cells <= MAX_RELIEF_CELLS as usize,
                "{w} x {h}: {cols} x {rows}"
            );
        }
        assert!(relief_mm(
            &image(1, 1, |_, _| WHITE),
            1.0,
            1.0,
            relief(UvReliefSource::Raised),
            5000,
            5000
        )
        .is_err());
    }

    #[test]
    fn a_preview_caps_an_enormous_side() {
        let art = image(1, 1, |_, _| WHITE);
        let p = preview(
            &art,
            placed(0.0, 0.0, 10.0, 10.0),
            relief(UvReliefSource::Raised),
            UvView::Colour,
            2.0,
            2100,
        )
        .unwrap();
        assert!(p.width <= 2000 && p.height <= 2000);
    }

    #[test]
    fn huge_smoothing_finishes_instead_of_looping() {
        let art = image(2, 1, |_, _| WHITE);
        let mut r = relief(UvReliefSource::Brightness);
        r.smooth_mm = 1e30;
        let p = preview(&art, placed(0.0, 0.0, 2.0, 1.0), r, UvView::Height, 2.0, 8).unwrap();
        assert_eq!(p.rgba[..4], [255, 255, 255, 255]);
    }
}
