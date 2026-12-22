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

#[cfg(test)]
mod tests {
    use super::*;

    const PLACE: UvPlacement = UvPlacement {
        x_mm: 5.0,
        y_mm: 6.0,
        width_mm: 20.0,
        height_mm: 10.0,
        mirrored: false,
        quarter_turns: 0,
    };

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

    #[test]
    fn a_height_map_makes_a_second_artwork_and_leaves_the_first() {
        let plain = uv_artwork(1, 1, vec![9, 9, 9, 255]).unwrap();
        let mapped = plain.with_height_map(1, 1, vec![255; 4]).unwrap();
        assert!(!plain.has_height_map() && mapped.has_height_map());

        let r = relief(UvReliefSource::HeightMap);
        let height = |art: &UvArtwork| art.preview(PLACE, r, UvView::Height, 2.0, 20);
        assert!(height(&plain).is_err());
        let drawn = height(&mapped).unwrap();
        assert_eq!((drawn.width, drawn.height), (20, 10));
        assert_eq!(drawn.rgba[..4], [255; 4]);
        // 20 x 10 x 2 mm.
        assert!((drawn.relief_ml - 0.4).abs() < 1e-4);
    }

    #[test]
    fn a_height_file_is_written_only_when_asked_for() {
        let art = uv_artwork(1, 1, vec![9, 9, 9, 255]).unwrap();
        let mut layout = uv_layout(100.0, 100.0).unwrap();
        layout
            .add(&art, PLACE, relief(UvReliefSource::Raised))
            .unwrap();

        let dir = std::env::temp_dir().join(format!("uv_print_api_{}", std::process::id()));
        std::fs::create_dir(&dir).unwrap();
        let path = |name: &str| dir.join(name).to_str().unwrap().to_owned();
        let files = || std::fs::read_dir(&dir).unwrap().count();
        let placed = layout.export_png(254, path("a.png"), None).unwrap();
        assert_eq!(files(), 1);
        layout
            .export_png(254, path("b.png"), Some(path("b-height.png")))
            .unwrap();
        assert_eq!(files(), 3);
        std::fs::remove_dir_all(&dir).unwrap();
        assert_eq!((placed.x_mm, placed.y_mm), (5.0, 6.0));
        assert_eq!((placed.width_mm, placed.height_mm), (20.0, 10.0));
    }

    #[test]
    fn what_cannot_be_used_is_an_error() {
        assert!(uv_artwork(2, 2, vec![0; 3]).is_err());
        assert!(uv_layout(0.0, 10.0).is_err());
        let art = uv_artwork(1, 1, vec![0; 4]).unwrap();
        assert!(art.with_height_map(0, 1, vec![]).is_err());
    }
}
