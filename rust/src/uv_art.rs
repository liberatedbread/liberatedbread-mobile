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
//! Exports are encoded a row at a time. A 330 x 420 mm bed at 720 dpi is 111
//! megapixels, 445 MB of RGBA, which a phone cannot hold.

use std::sync::Arc;

const MM_PER_INCH: f32 = 25.4;

/// The most cells a height grid is worked out on. Ink cannot hold detail
/// finer than [`RELIEF_CELLS_PER_MM`], and the grid is `f32`s in memory.
const MAX_RELIEF_CELLS: f32 = 4_000_000.0;
const RELIEF_CELLS_PER_MM: f32 = 10.0;

/// The largest export, in pixels: a 330 x 420 mm bed at 720 dpi, and room.
const MAX_EXPORT_PIXELS: u64 = 130_000_000;

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum UvArtError {
    #[error("the image is {got} bytes, not {want} for {width} x {height}")]
    WrongLength {
        got: usize,
        want: usize,
        width: u32,
        height: u32,
    },
    #[error("the image is empty")]
    EmptyImage,
    #[error("{0} is not a usable number")]
    BadNumber(&'static str),
    #[error("this relief needs a height map, and none was imported")]
    NoHeightMap,
    #[error("nothing is on the bed")]
    NothingToExport,
    #[error("{width} x {height} pixels is too large to export; choose a lower resolution")]
    TooLarge { width: u32, height: u32 },
    #[error("could not write the PNG: {0}")]
    Png(String),
}

type Result<T> = std::result::Result<T, UvArtError>;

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
        if width == 0 || height == 0 {
            return Err(UvArtError::EmptyImage);
        }
        let want = width as usize * height as usize * 4;
        if rgba.len() != want {
            return Err(UvArtError::WrongLength {
                got: rgba.len(),
                want,
                width,
                height,
            });
        }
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
        for (name, value) in [
            ("the relief height", self.height_mm),
            ("the floor", self.floor),
            ("the ceiling", self.ceiling),
            ("the midtone setting", self.gamma),
            ("the smoothing", self.smooth_mm),
            ("the edge taper", self.taper_mm),
        ] {
            if !value.is_finite() || value < 0.0 {
                return Err(UvArtError::BadNumber(name));
            }
        }
        if self.gamma == 0.0 {
            return Err(UvArtError::BadNumber("the midtone setting"));
        }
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
    /// Quarter turns clockwise.
    pub quarter_turns: u8,
}

impl UvPlacement {
    fn checked(self) -> Result<Self> {
        for (name, value) in [("the position", self.x_mm), ("the position", self.y_mm)] {
            if !value.is_finite() {
                return Err(UvArtError::BadNumber(name));
            }
        }
        for (name, value) in [("the width", self.width_mm), ("the height", self.height_mm)] {
            if !value.is_finite() || value <= 0.0 {
                return Err(UvArtError::BadNumber(name));
            }
        }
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
        match self.quarter_turns % 4 {
            0 => (fx, fy),
            1 => (fy, 1.0 - fx),
            2 => (1.0 - fx, 1.0 - fy),
            _ => (1.0 - fy, fx),
        }
    }
}

fn luma(c: [f32; 4]) -> f32 {
    (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255.0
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
) -> Result<Vec<f32>> {
    let cells = cols * rows;
    if relief.peak_mm() == 0.0 {
        return Ok(vec![0.0; cells]);
    }
    let picture = art.picture.level_for(cols as f32);
    let map = match relief.source {
        UvReliefSource::HeightMap => {
            let map = art.height_map.as_ref().ok_or(UvArtError::NoHeightMap)?;
            Some(map.level_for(cols as f32))
        }
        _ => None,
    };

    let mut tone = Vec::with_capacity(cells);
    let mut cover = Vec::with_capacity(cells);
    for y in 0..rows {
        let v = (y as f32 + 0.5) / rows as f32;
        for x in 0..cols {
            let u = (x as f32 + 0.5) / cols as f32;
            let colour = picture.sample(u, v);
            tone.push(match (relief.source, map) {
                (UvReliefSource::Raised, _) => 1.0,
                (_, Some(map)) => {
                    // A transparent part of a height map is no height.
                    let c = map.sample(u, v);
                    luma(c) * c[3]
                }
                _ => luma(colour),
            });
            cover.push(colour[3]);
        }
    }
    let cutout = cover.iter().any(|a| *a < 1.0);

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
        if relief.smooth_mm > 0.0 && cutout {
            // Weighted by coverage, or a cut-out's empty surroundings would
            // pull its edges down.
            let mut weight = cover.clone();
            tone.iter_mut().zip(&cover).for_each(|(t, a)| *t *= a);
            blur(&mut tone);
            blur(&mut weight);
            tone.iter_mut()
                .zip(&weight)
                .for_each(|(t, w)| *t = if *w > 1e-4 { *t / w } else { 0.0 });
        } else if relief.smooth_mm > 0.0 {
            blur(&mut tone);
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
        let (dx, dy) = (width_mm / cols as f32, height_mm / rows as f32);
        let inside = cutout.then(|| distance_to_outside(&cover, cols, rows, dx, dy));
        for y in 0..rows {
            let edge_y = (y.min(rows - 1 - y) as f32 + 0.5) * dy;
            for x in 0..cols {
                let edge_x = (x.min(cols - 1 - x) as f32 + 0.5) * dx;
                let i = y * cols + x;
                let mut d = edge_x.min(edge_y);
                if let Some(inside) = &inside {
                    d = d.min(inside[i]);
                }
                let t = (d / relief.taper_mm).min(1.0);
                tone[i] *= t * t * (3.0 - 2.0 * t);
            }
        }
    }

    tone.iter_mut()
        .zip(&cover)
        .for_each(|(t, a)| *t *= a * relief.height_mm);
    Ok(tone)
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
    // f64: a running f32 sum over thousands of cells drifts.
    let mut sum = f64::from(line[0]) * (radius + 1) as f64;
    sum += (1..=radius)
        .map(|i| f64::from(line[i.min(last)]))
        .sum::<f64>();
    let scale = 1.0 / (2 * radius + 1) as f64;
    for i in 0..len {
        grid[start + i * step] = (sum * scale) as f32;
        sum += f64::from(line[(i + radius + 1).min(last)]);
        sum -= f64::from(line[i.saturating_sub(radius)]);
    }
}

/// How far each covered cell is from the nearest uncovered one, in mm: the
/// exact Euclidean distance, by Felzenszwalb and Huttenlocher's two passes.
fn distance_to_outside(cover: &[f32], cols: usize, rows: usize, dx: f32, dy: f32) -> Vec<f32> {
    // Far enough to lose to any real distance, finite so it can be compared.
    const FAR: f32 = 1e12;
    let mut grid: Vec<f32> = cover
        .iter()
        .map(|a| if *a < 0.5 { 0.0 } else { FAR })
        .collect();
    let mut scratch = Envelope::default();
    for y in 0..rows {
        scratch.pass(&mut grid, y * cols, 1, cols, dx);
    }
    for x in 0..cols {
        scratch.pass(&mut grid, x, cols, rows, dy);
    }
    grid.iter_mut().for_each(|d| *d = d.sqrt());
    grid
}

/// The lower envelope of parabolas one distance pass walks.
#[derive(Default)]
struct Envelope {
    values: Vec<f32>,
    /// Which cell each parabola stands on, and where it takes over.
    roots: Vec<(usize, f32)>,
}

impl Envelope {
    fn pass(&mut self, grid: &mut [f32], start: usize, step: usize, len: usize, cell: f32) {
        self.values.clear();
        self.values.extend((0..len).map(|i| grid[start + i * step]));
        self.roots.clear();
        let at = |i: usize| i as f32 * cell;
        for q in 0..len {
            let mut from = f32::NEG_INFINITY;
            while let Some(&(p, p_from)) = self.roots.last() {
                let meet = ((self.values[q] + at(q) * at(q)) - (self.values[p] + at(p) * at(p)))
                    / (2.0 * (at(q) - at(p)));
                if meet > p_from {
                    from = meet;
                    break;
                }
                self.roots.pop();
            }
            self.roots.push((q, from));
        }
        let mut k = 0;
        for i in 0..len {
            while k + 1 < self.roots.len() && self.roots[k + 1].1 <= at(i) {
                k += 1;
            }
            let p = self.roots[k].0;
            let gap = at(i) - at(p);
            grid[start + i * step] = gap * gap + self.values[p];
        }
    }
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
    pub rgba: Vec<u8>,
    /// The ink the relief alone would take as a solid, in millilitres.
    pub relief_ml: f32,
    pub peak_mm: f32,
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
    let per_mm = max_side.max(1) as f32 / w_mm.max(h_mm);
    let cols = ((w_mm * per_mm).round() as usize).max(1);
    let rows = ((h_mm * per_mm).round() as usize).max(1);
    let heights = relief_mm(art, w_mm, h_mm, relief, cols, rows)?;

    let cell_mm2 = f64::from(w_mm / cols as f32) * f64::from(h_mm / rows as f32);
    let relief_ml = (heights.iter().map(|h| f64::from(*h)).sum::<f64>() * cell_mm2 / 1000.0) as f32;
    let peak_mm = heights.iter().copied().fold(0.0, f32::max);

    let (out_w, out_h) = if placement.quarter_turns % 2 == 0 {
        (cols, rows)
    } else {
        (rows, cols)
    };
    let grid = Grid {
        cols,
        rows,
        heights: &heights,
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
            rgba.extend(to_bytes(c));
        }
    }
    Ok(UvPreview {
        width: out_w as u32,
        height: out_h as u32,
        rgba,
        relief_ml,
        peak_mm,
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

/// A height grid to read between the cells of.
struct Grid<'a> {
    cols: usize,
    rows: usize,
    heights: &'a [f32],
}

impl Grid<'_> {
    fn sample(&self, u: f32, v: f32) -> f32 {
        let (x0, x1, tx) = neighbours(u * self.cols as f32 - 0.5, self.cols);
        let (y0, y1, ty) = neighbours(v * self.rows as f32 - 0.5, self.rows);
        let at = |x: usize, y: usize| self.heights[y * self.cols + x];
        let top = at(x0, y0) * (1.0 - tx) + at(x1, y0) * tx;
        let bottom = at(x0, y1) * (1.0 - tx) + at(x1, y1) * tx;
        top * (1.0 - ty) + bottom * ty
    }
}

/// Which of the two rasters to write.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UvRaster {
    Colour,
    Height,
}

/// A PNG, and where on the bed it goes.
#[derive(Debug, Clone, PartialEq)]
pub struct UvExport {
    pub png: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub x_mm: f32,
    pub y_mm: f32,
    pub width_mm: f32,
    pub height_mm: f32,
    /// The height a white pixel of the Height raster stands for.
    pub full_scale_mm: f32,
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
        for (name, value) in [
            ("the bed width", bed_width_mm),
            ("the bed height", bed_height_mm),
        ] {
            if !value.is_finite() || value <= 0.0 {
                return Err(UvArtError::BadNumber(name));
            }
        }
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
        if b[2] <= b[0] || b[3] <= b[1] {
            return Err(UvArtError::NothingToExport);
        }
        Ok(b)
    }

    /// Write one raster of everything on the bed, cropped to what is
    /// covered. Both rasters of a layout are the same size, pixel for pixel,
    /// and carry their physical size.
    pub fn export(&self, raster: UvRaster, dpi: u32) -> Result<UvExport> {
        let [left, top, right, bottom] = self.bounds()?;
        if dpi == 0 {
            return Err(UvArtError::BadNumber("the resolution"));
        }
        let per_mm = dpi as f32 / MM_PER_INCH;
        let width = (((right - left) * per_mm).round() as u32).max(1);
        let height = (((bottom - top) * per_mm).round() as u32).max(1);
        if u64::from(width) * u64::from(height) > MAX_EXPORT_PIXELS {
            return Err(UvArtError::TooLarge { width, height });
        }
        let full_scale_mm = self
            .items
            .iter()
            .map(|i| i.relief.peak_mm())
            .fold(0.0, f32::max);

        let heights = match raster {
            UvRaster::Colour => Vec::new(),
            UvRaster::Height => self
                .items
                .iter()
                .map(Placed::height_grid)
                .collect::<Result<Vec<_>>>()?,
        };

        let mut png = Vec::new();
        let channels = match raster {
            UvRaster::Colour => 4,
            UvRaster::Height => 1,
        };
        let mut encoder = png::Encoder::new(&mut png, width, height);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_color(match raster {
            UvRaster::Colour => png::ColorType::Rgba,
            UvRaster::Height => png::ColorType::Grayscale,
        });
        encoder.set_compression(png::Compression::Fast);
        let per_metre = (dpi as f32 / MM_PER_INCH * 1000.0).round() as u32;
        encoder.set_pixel_dims(Some(png::PixelDimensions {
            xppu: per_metre,
            yppu: per_metre,
            unit: png::Unit::Meter,
        }));
        let failed = |e: &dyn std::fmt::Display| UvArtError::Png(e.to_string());
        let mut writer = encoder.write_header().map_err(|e| failed(&e))?;
        let mut stream = writer.stream_writer().map_err(|e| failed(&e))?;

        let mut row = vec![0u8; width as usize * channels];
        for y in 0..height {
            row.fill(0);
            let bed_y = top + (y as f32 + 0.5) / per_mm;
            for (i, item) in self.items.iter().enumerate() {
                let grid = heights.get(i).map(|(cols, rows, heights)| Grid {
                    cols: *cols,
                    rows: *rows,
                    heights,
                });
                item.draw_row(&mut row, left, bed_y, per_mm, grid, full_scale_mm);
            }
            std::io::Write::write_all(&mut stream, &row).map_err(|e| failed(&e))?;
        }
        stream.finish().map_err(|e| failed(&e))?;
        writer.finish().map_err(|e| failed(&e))?;
        Ok(UvExport {
            png,
            width,
            height,
            x_mm: left,
            y_mm: top,
            width_mm: right - left,
            height_mm: bottom - top,
            full_scale_mm,
        })
    }
}

impl Placed {
    /// This artwork's heights on a grid as fine as ink can show.
    fn height_grid(&self) -> Result<(usize, usize, Vec<f32>)> {
        let (w, h) = (self.placement.width_mm, self.placement.height_mm);
        let per_mm = RELIEF_CELLS_PER_MM.min((MAX_RELIEF_CELLS / (w * h)).sqrt());
        let cols = ((w * per_mm).round() as usize).max(1);
        let rows = ((h * per_mm).round() as usize).max(1);
        let heights = relief_mm(&self.art, w, h, self.relief, cols, rows)?;
        Ok((cols, rows, heights))
    }

    /// Paint this artwork's part of one row: colour over what is there, or
    /// with `grid`, height where it is the taller.
    fn draw_row(
        &self,
        row: &mut [u8],
        left_mm: f32,
        bed_y: f32,
        per_mm: f32,
        grid: Option<Grid<'_>>,
        full_scale_mm: f32,
    ) {
        let (w, h) = self.placement.footprint();
        let fy = (bed_y - self.placement.y_mm) / h;
        if !(0.0..1.0).contains(&fy) {
            return;
        }
        let picture = self.art.picture.level_for(self.placement.width_mm * per_mm);
        let pixels = row.len() / if grid.is_some() { 1 } else { 4 };
        // The pixels whose centres fall inside, so neighbours never overlap.
        let column = |mm: f32| ((mm - left_mm) * per_mm - 0.5).ceil().max(0.0) as usize;
        let from = column(self.placement.x_mm);
        let to = column(self.placement.x_mm + w).min(pixels);
        for x in from..to {
            let fx = (left_mm + (x as f32 + 0.5) / per_mm - self.placement.x_mm) / w;
            let (u, v) = self.placement.to_artwork(fx, fy);
            if let Some(grid) = &grid {
                let grey = grid.sample(u, v) / full_scale_mm.max(1e-3) * 255.0 + 0.5;
                row[x] = row[x].max(grey as u8);
                continue;
            }
            let over = picture.sample(u, v);
            let under = &mut row[x * 4..x * 4 + 4];
            let under_a = f32::from(under[3]) / 255.0 * (1.0 - over[3]);
            let alpha = over[3] + under_a;
            if alpha <= 0.0 {
                continue;
            }
            let mut mixed = [0.0, 0.0, 0.0, alpha];
            for c in 0..3 {
                mixed[c] = (over[c] * over[3] + f32::from(under[c]) * under_a) / alpha;
            }
            under.copy_from_slice(&to_bytes(mixed));
        }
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
            quarter_turns: 0,
        }
    }

    /// Decode an export: its pixels, and its pixels per metre.
    fn decode(export: &UvExport) -> (Vec<u8>, u32) {
        let decoder = png::Decoder::new(std::io::Cursor::new(&export.png));
        let mut reader = decoder.read_info().unwrap();
        let mut out = vec![0; reader.output_buffer_size().unwrap()];
        reader.next_frame(&mut out).unwrap();
        let info = reader.info();
        assert_eq!((info.width, info.height), (export.width, export.height));
        (out, info.pixel_dims.unwrap().xppu)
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
        assert_eq!(relief_mm(&art, 2.0, 1.0, r, 2, 1).unwrap(), [0.0, 2.0]);
        r.invert = true;
        assert_eq!(relief_mm(&art, 2.0, 1.0, r, 2, 1).unwrap(), [2.0, 0.0]);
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
        let heights = relief_mm(&art, 5.0, 1.0, r, 5, 1).unwrap();
        assert_eq!((heights[0], heights[1]), (0.0, 0.0));
        assert_eq!((heights[3], heights[4]), (2.0, 2.0));
        assert!((heights[2] - 1.0).abs() < 0.02, "{heights:?}");
        r.gamma = 2.0;
        let lifted = relief_mm(&art, 5.0, 1.0, r, 5, 1).unwrap();
        assert!(lifted[2] > 1.3, "{lifted:?}");
    }

    #[test]
    fn a_height_map_drives_the_height_whatever_its_size() {
        let art = image(4, 4, |_, _| BLACK);
        let r = relief(UvReliefSource::HeightMap);
        assert_eq!(
            relief_mm(&art, 4.0, 4.0, r, 4, 4),
            Err(UvArtError::NoHeightMap)
        );
        let map = pixels(2, 1, |x, _| if x == 0 { WHITE } else { CLEAR });
        let art = art.with_height_map(map, 2, 1).unwrap();
        let heights = relief_mm(&art, 4.0, 4.0, r, 4, 4).unwrap();
        assert_eq!((heights[0], heights[3]), (2.0, 0.0));
    }

    #[test]
    fn nothing_transparent_gets_any_height() {
        let art = image(4, 1, |x, _| if x < 2 { WHITE } else { CLEAR });
        for source in [UvReliefSource::Raised, UvReliefSource::Brightness] {
            let mut r = relief(source);
            r.smooth_mm = 1.0;
            let heights = relief_mm(&art, 4.0, 1.0, r, 4, 1).unwrap();
            // Smoothing must not pull the cut-out's own edge down either.
            assert_eq!(heights, [2.0, 2.0, 0.0, 0.0], "{source:?}");
        }
    }

    #[test]
    fn smoothing_is_the_same_distance_at_any_resolution() {
        let art = image(400, 4, |x, _| if x < 200 { BLACK } else { WHITE });
        let mut r = relief(UvReliefSource::Brightness);
        r.smooth_mm = 4.0;
        let at_mm = |cols: usize, mm: f32| {
            let heights = relief_mm(&art, 40.0, 0.4, r, cols, 1).unwrap();
            heights[(mm * cols as f32 / 40.0) as usize]
        };
        for mm in [17.0, 19.0, 21.0, 23.0] {
            let (coarse, fine) = (at_mm(200, mm), at_mm(400, mm));
            assert!((coarse - fine).abs() < 0.12, "{mm} mm: {coarse} v {fine}");
        }
        assert!(at_mm(400, 18.0) > 0.05 && at_mm(400, 22.0) < 1.95);
        assert!(at_mm(400, 5.0) < 1e-4 && at_mm(400, 35.0) > 1.999);
    }

    #[test]
    fn the_taper_rises_from_every_edge() {
        let art = image(1, 1, |_, _| WHITE);
        let mut r = relief(UvReliefSource::Raised);
        r.taper_mm = 2.0;
        let heights = relief_mm(&art, 10.0, 10.0, r, 100, 100).unwrap();
        let at = |x: usize, y: usize| heights[y * 100 + x];
        assert!(at(0, 50) < 0.01 && at(99, 50) < 0.01 && at(50, 0) < 0.01);
        // Halfway up the taper is half the height.
        assert!((at(10, 50) - 1.0).abs() < 0.08, "{}", at(10, 50));
        assert_eq!(at(50, 50), 2.0);
    }

    #[test]
    fn the_distance_to_a_cut_out_edge_is_exact() {
        // Odd sizes and cells that are not square, against brute force.
        let (cols, rows, dx, dy) = (23usize, 17usize, 0.3f32, 0.5f32);
        let cover: Vec<f32> = (0..cols * rows)
            .map(|i| if (i * 7919) % 31 < 2 { 0.0 } else { 1.0 })
            .collect();
        let fast = distance_to_outside(&cover, cols, rows, dx, dy);
        for (i, got) in fast.iter().enumerate() {
            let nearest = (0..cols * rows)
                .filter(|j| cover[*j] < 0.5)
                .map(|j| {
                    let x = (i % cols) as f32 - (j % cols) as f32;
                    let y = (i / cols) as f32 - (j / cols) as f32;
                    (x * dx).hypot(y * dy)
                })
                .fold(f32::MAX, f32::min);
            assert!((got - nearest).abs() < 1e-3, "{i}: {got} v {nearest}");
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
        assert_eq!(p.peak_mm, 2.0);
        // Half of the 4 mm that paints white.
        assert_eq!(p.rgba[..4], [128, 128, 128, 255]);
    }

    #[test]
    fn a_quarter_turn_is_clockwise() {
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
        let colour = layout.export(UvRaster::Colour, 720).unwrap();
        let height = layout.export(UvRaster::Height, 720).unwrap();
        assert_eq!((colour.width, colour.height), (720, 360));
        assert_eq!((height.width, height.height), (720, 360));
        assert_eq!((colour.x_mm, colour.y_mm), (5.0, 7.0));
        assert_eq!(height.full_scale_mm, 2.0);
        let (rgba, per_metre) = decode(&colour);
        assert_eq!(per_metre, 28346, "720 dpi");
        assert!(rgba
            .as_chunks::<4>()
            .0
            .iter()
            .all(|p| *p == [10, 20, 30, 255]));
        assert!(decode(&height).0.iter().all(|g| *g == 255));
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
        let colour = layout.export(UvRaster::Colour, 254).unwrap();
        assert_eq!((colour.width, colour.height), (300, 100));
        let (rgba, _) = decode(&colour);
        let pixel = |x: usize| &rgba[x * 4..x * 4 + 4];
        assert_eq!(pixel(50), [255, 0, 0, 255]);
        assert_eq!(pixel(150), [127, 0, 128, 255]);
        assert_eq!(pixel(250), [0, 0, 255, 128]);
        let (grey, _) = decode(&layout.export(UvRaster::Height, 254).unwrap());
        assert_eq!((grey[50], grey[150]), (255, 255));
        // Half the scale, less what the half-transparent ink leaves out.
        assert_eq!(grey[250], 64);
    }

    #[test]
    fn an_export_stops_at_the_edge_of_the_bed() {
        let mut layout = Layout::new(50.0, 50.0).unwrap();
        assert_eq!(
            layout.export(UvRaster::Colour, 254),
            Err(UvArtError::NothingToExport)
        );
        let art = image(2, 1, |x, _| if x == 0 { BLACK } else { WHITE });
        let flat = relief(UvReliefSource::Flat);
        layout
            .add(&art, placed(-20.0, 40.0, 40.0, 40.0), flat)
            .unwrap();
        let export = layout.export(UvRaster::Colour, 254).unwrap();
        assert_eq!((export.width_mm, export.height_mm), (20.0, 10.0));
        assert_eq!((export.width, export.height), (200, 100));
        // Only the white half is on the bed.
        assert_eq!(decode(&export).0[199 * 4..200 * 4], WHITE);
    }

    #[test]
    fn a_large_bed_is_exportable_and_an_absurd_one_is_refused() {
        let art = image(1, 1, |_, _| WHITE);
        let flat = relief(UvReliefSource::Flat);
        let mut layout = Layout::new(330.0, 420.0).unwrap();
        layout
            .add(&art, placed(0.0, 0.0, 330.0, 420.0), flat)
            .unwrap();
        assert!(matches!(
            layout.export(UvRaster::Colour, 1440),
            Err(UvArtError::TooLarge { .. })
        ));
        let export = layout.export(UvRaster::Height, 72).unwrap();
        assert_eq!((export.width, export.height), (935, 1191));
    }

    #[test]
    fn unusable_input_is_an_error_and_not_a_panic() {
        assert!(matches!(
            Artwork::new(vec![0; 3], 1, 1),
            Err(UvArtError::WrongLength {
                got: 3,
                want: 4,
                ..
            })
        ));
        assert_eq!(
            Artwork::new(vec![], 0, 1).unwrap_err(),
            UvArtError::EmptyImage
        );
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
    }
}
