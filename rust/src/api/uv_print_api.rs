// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The UV print studio's bridge to [`crate::uv_art`].
//!
//! An imported image can be 100 MB of pixels, and a relief slider asks for a
//! new preview several times a second, so the pixels cross once and Dart
//! holds a handle to them.

use std::path::Path;

use flutter_rust_bridge::frb;

use crate::uv_art::{self, Artwork, Layout};

pub use crate::uv_art::{UvExport, UvPlacement, UvPreview, UvRelief, UvReliefSource, UvView};

/// An imported image, with its height map once one is imported for it.
#[derive(Debug)]
#[frb(opaque)]
pub struct UvArtwork {
    art: Artwork,
}

/// Take in an image: straight-alpha RGBA, row by row from the top. The pixels
/// come last so the bridge's buffer is sized for them once, not doubled.
pub fn uv_artwork(width: u32, height: u32, rgba: Vec<u8>) -> anyhow::Result<UvArtwork> {
    Ok(UvArtwork {
        art: Artwork::new(rgba, width, height)?,
    })
}

impl UvArtwork {
    /// The same image with a height map: a greyscale picture, white tallest,
    /// stretched over it. The image's own pixels are shared, not copied.
    pub fn with_height_map(
        &self,
        width: u32,
        height: u32,
        rgba: Vec<u8>,
    ) -> anyhow::Result<UvArtwork> {
        Ok(UvArtwork {
            art: self.art.with_height_map(rgba, width, height)?,
        })
    }

    #[frb(sync)]
    pub fn has_height_map(&self) -> bool {
        self.art.has_height_map()
    }

    /// Draw it as it will lie, at most `max_side` pixels on its long side.
    /// `full_scale_mm` is the height [`UvView::Height`] paints white.
    pub fn preview(
        &self,
        placement: UvPlacement,
        relief: UvRelief,
        view: UvView,
        full_scale_mm: f32,
        max_side: u32,
    ) -> anyhow::Result<UvPreview> {
        uv_art::preview(&self.art, placement, relief, view, full_scale_mm, max_side)
    }
}

/// One bed's worth of artwork, built to be exported.
#[derive(Debug)]
#[frb(opaque)]
pub struct UvLayout {
    layout: Layout,
}

#[frb(sync)]
pub fn uv_layout(bed_width_mm: f32, bed_height_mm: f32) -> anyhow::Result<UvLayout> {
    Ok(UvLayout {
        layout: Layout::new(bed_width_mm, bed_height_mm)?,
    })
}

impl UvLayout {
    /// Lay `art` over whatever is already there.
    #[frb(sync)]
    pub fn add(
        &mut self,
        art: &UvArtwork,
        placement: UvPlacement,
        relief: UvRelief,
    ) -> anyhow::Result<()> {
        self.layout.add(&art.art, placement, relief)
    }

    /// Write the bed as PNGs, cropped to the artwork: the colours to
    /// `colour_path` and, when given, the heights to `height_path` with white
    /// as tall as the tallest relief. Seconds of work for a full bed.
    pub fn export_png(
        &self,
        dpi: u32,
        colour_path: String,
        height_path: Option<String>,
    ) -> anyhow::Result<UvExport> {
        let height = height_path.as_deref().map(Path::new);
        self.layout.export(dpi, Path::new(&colour_path), height)
    }
}
