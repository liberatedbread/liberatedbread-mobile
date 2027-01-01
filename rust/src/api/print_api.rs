// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The printing surface Dart sees: what a raster printer is, in the units a
//! label composer needs to size its canvas.

use crate::api::device_api::{image_plan_dto, BrotherQlJobParamsDto, ImageWritePlanDto};
use crate::protocol::dither::{self, DitherMode};
use crate::protocol::raster_print::{self, PrintOptions, ASSUMED_DPI};
use crate::spec::types::{PrintChoice, PrintMedia};

/// A raster printer's print surface, resolved from its spec.
#[derive(Debug, Clone)]
pub struct RasterPrintDto {
    /// The spec's `protocol_handler`, when it names one.
    pub handler: Option<String>,
    /// `raw_stream` (write the job to a TCP socket) or `ble_write_plan` (run
    /// the image-upload write plan over GATT). None when this build has no
    /// encoder for the handler — the printer is known but not printable.
    pub transport: Option<String>,
    /// True when [`Self::transport`] is set: a print from this app will work.
    pub encodable: bool,
    /// Head resolution. Falls back to 203 when the spec states none, and
    /// [`Self::dpi_assumed`] says so.
    pub dpi: u32,
    pub dpi_assumed: bool,
    /// Dots across the head.
    pub head_dots: Option<u32>,
    /// Widest canvas that actually prints: `printable_dots`, else
    /// `head_dots`, else the image feature's `max_width`.
    pub printable_dots: Option<u32>,
    /// Longest label the printer produces, in feed dots.
    pub max_length_dots: Option<u32>,
    /// Loadable rolls and tapes, in spec order. Empty when the spec lists
    /// none (the BLE thermal printers take whatever roll fits the head).
    pub media: Vec<PrintMediaDto>,
    pub density: Option<PrintChoiceDto>,
    pub paper_type: Option<PrintChoiceDto>,
    /// The spec variants this print surface belongs to; empty for every
    /// model. A caller that knows which variant it is connected to offers
    /// printing only when that one is listed.
    pub variants: Vec<String>,
    /// True unless the spec says it has not been run against real hardware
    /// (`device.testing.status: untested`) — the composer says so, rather
    /// than let a first print on a reported-only protocol look routine.
    pub hardware_tested: bool,
    /// The spec's command that ends a job early, when it has one: a job on
    /// such a printer can be stopped partway through a label.
    pub cancel_command: Option<String>,
}

/// One loadable roll or tape.
#[derive(Debug, Clone)]
pub struct PrintMediaDto {
    pub name: String,
    /// `continuous`, `die_cut` or `round_die_cut`.
    pub kind: String,
    pub width_mm: f64,
    pub length_mm: Option<f64>,
    /// Dots of this roll that print, across the head.
    pub print_width_dots: Option<u32>,
    /// Dots of one label that print, along the feed (die-cut only).
    pub print_length_dots: Option<u32>,
}

/// A closed choice (density, paper type): wire values with labels.
#[derive(Debug, Clone)]
pub struct PrintChoiceDto {
    pub allowed: Vec<i64>,
    pub labels: Vec<String>,
    pub default_value: Option<i64>,
    pub command: Option<String>,
}

impl From<&PrintMedia> for PrintMediaDto {
    fn from(m: &PrintMedia) -> Self {
        PrintMediaDto {
            name: m.name.clone(),
            kind: m.kind.clone(),
            width_mm: m.width_mm,
            length_mm: m.length_mm,
            print_width_dots: m.print_width_dots,
            print_length_dots: m.print_length_dots,
        }
    }
}

impl From<&PrintChoice> for PrintChoiceDto {
    fn from(c: &PrintChoice) -> Self {
        PrintChoiceDto {
            allowed: c.allowed.clone(),
            labels: c.labels.clone(),
            default_value: c.default,
            command: c.command.clone(),
        }
    }
}

/// The spec's raster-print surface, or None when the spec is not a raster
/// printer (no `raster_print` marker, or no `image_upload` entry beside it).
///
/// A family spec (the P-touch Cube) has one surface per head; `variant`,
/// when the caller knows which model it is printing to, picks that one, and
/// None keeps the spec's first.
pub fn raster_print_for_spec(
    spec_yaml: String,
    variant: Option<String>,
) -> anyhow::Result<Option<RasterPrintDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(raster_print_dto(&spec, variant.as_deref()))
}

/// The variant of a raster-printer family a device is, from the name it
/// answers to (see [`raster_print::variant_for_device_name`]). None when the
/// spec names no variant that fits; pass that on and the spec's first print
/// surface is used.
pub fn raster_print_variant_for_name(
    spec_yaml: String,
    device_name: String,
) -> anyhow::Result<Option<String>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(raster_print::variant_for_device_name(&spec, &device_name))
}

fn raster_print_dto(
    spec: &crate::spec::types::DeviceSpec,
    variant: Option<&str>,
) -> Option<RasterPrintDto> {
    let feature = raster_print::raster_feature_for(spec, variant)?;
    let transport = spec
        .protocol_handler
        .as_deref()
        .and_then(raster_print::transport_for);
    let geometry = feature.print_geometry.clone().unwrap_or_default();
    Some(RasterPrintDto {
        handler: spec.protocol_handler.clone(),
        transport: transport.map(|t| t.as_str().to_string()),
        encodable: transport.is_some(),
        dpi: geometry.dpi.unwrap_or(ASSUMED_DPI),
        dpi_assumed: geometry.dpi.is_none(),
        head_dots: geometry.head_dots,
        printable_dots: geometry
            .printable_dots
            .or(geometry.head_dots)
            .or(feature.max_width),
        max_length_dots: geometry.max_length_dots.or(feature.max_height),
        media: feature.media.iter().map(PrintMediaDto::from).collect(),
        density: raster_print::density_choice(spec, feature)
            .as_ref()
            .map(PrintChoiceDto::from),
        paper_type: feature.paper_type.as_ref().map(PrintChoiceDto::from),
        variants: feature.variants.clone(),
        hardware_tested: spec
            .device
            .extensions
            .get("testing")
            .and_then(|t| t.get("status"))
            .and_then(|s| s.as_str())
            != Some("untested"),
        cancel_command: raster_print::cancel_command(spec).map(str::to_string),
    })
}

/// Encode one RGB888 label for a BLE printer, at the darkness and for the
/// label stock picked from [`RasterPrintDto::density`] and
/// [`RasterPrintDto::paper_type`]. A choice left out is the printer's own
/// default, and one the printer does not offer is refused.
pub fn encode_print_job(
    spec_yaml: String,
    width: u32,
    height: u32,
    rgb: Vec<u8>,
    max_payload_per_write: u32,
    density: Option<i64>,
    paper_type: Option<i64>,
) -> anyhow::Result<ImageWritePlanDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let options = PrintOptions {
        density,
        paper_type,
    };
    options.check(&spec)?;
    let handler = crate::protocol::require_image_upload_handler(&spec)?;
    let payload = max_payload_per_write as usize;
    let frame = match handler.print {
        Some(print) => print(&spec, &rgb, width, height, payload, options)?,
        None => (handler.encode)(&spec, &rgb, width, height, 0, payload)?,
    };
    image_plan_dto(&spec, frame, 0)
}

/// How [`prepare_print_raster`] turns grey into black and white.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PrintDither {
    /// A hard cut at the threshold — text, QR codes, line art.
    Threshold,
    /// Floyd–Steinberg error diffusion — photos.
    FloydSteinberg,
    /// Atkinson error diffusion — photos, lighter and crisper.
    Atkinson,
}

/// Reduce a composed RGBA canvas (straight alpha) to the black-and-white
/// RGB888 every raster printer encoder takes, and the preview shows.
pub fn prepare_print_raster(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    dither: PrintDither,
    threshold: u8,
) -> anyhow::Result<Vec<u8>> {
    let (w, h) = (width as usize, height as usize);
    if w == 0 || h == 0 {
        anyhow::bail!("an empty canvas has nothing to print");
    }
    // Checked: a wrapped product would agree with a short buffer and send
    // the dither past its end.
    let expected = canvas_len(w, h, 4)?;
    if rgba.len() != expected {
        anyhow::bail!(
            "an RGBA canvas of {width}x{height} is {expected} bytes, not {}",
            rgba.len()
        );
    }
    let mode = match dither {
        PrintDither::Threshold => DitherMode::Threshold,
        PrintDither::FloydSteinberg => DitherMode::FloydSteinberg,
        PrintDither::Atkinson => DitherMode::Atkinson,
    };
    Ok(dither::to_mono_rgb(&rgba, w, h, mode, threshold))
}

/// The canvas a Brother QL label should be composed on for the loaded roll.
#[derive(Debug, Clone)]
pub struct LabelCanvasDto {
    /// Dots across the tape that print.
    pub width_dots: u32,
    /// Dots along the feed that print, for a die-cut label; None for
    /// continuous tape, whose length the content decides.
    pub length_dots: Option<u32>,
    pub dpi: u32,
    /// The spec's name for the roll ("62mm continuous (DK-22205)"), when the
    /// loaded media matched one.
    pub media_name: Option<String>,
}

/// Where a label canvas sits on a Brother QL head.
struct BrotherPlacement {
    head_dots: usize,
    /// Dots from the print's left edge to the canvas's column 0.
    left: usize,
    /// Widest canvas that prints.
    width: usize,
    /// Printable length of one die-cut label.
    length: Option<usize>,
    dpi: u32,
    media_name: Option<String>,
}

fn brother_placement(
    spec: &crate::spec::types::DeviceSpec,
    params: &BrotherQlJobParamsDto,
) -> anyhow::Result<BrotherPlacement> {
    let feature = crate::protocol::image_upload::image_feature(spec)
        .ok_or_else(|| anyhow::anyhow!("the spec declares no image_upload feature"))?;
    let geometry = feature.print_geometry.clone().unwrap_or_default();
    // The encoder sizes every row from the image feature (max_width), so the
    // placement must use the same head, or each row would be shifted by the
    // difference.
    let head_dots = crate::protocol::image_upload::printhead_row_bytes(spec)? * 8;
    if let Some(declared) = geometry.head_dots {
        if declared as usize != head_dots {
            anyhow::bail!(
                "the spec's print_geometry.head_dots ({declared}) disagrees with its \
                 image width ({head_dots} dots)"
            );
        }
    }
    let dead_zone = geometry.additional_offset_right_dots.unwrap_or(0) as usize;
    let dpi = geometry.dpi.unwrap_or(300);
    let media = raster_print::matching_media(
        feature,
        params.media_width_mm,
        params.media_length_mm,
        params.media_die_cut,
    );
    match media.and_then(|m| m.print_width_dots.map(|w| (m, w as usize))) {
        // The spec's roll table: brother_ql's placement — the printable width
        // sits `right_margin + dead zone` in from the head's right end.
        Some((m, width)) => {
            let right = (m.right_margin_dots.unwrap_or(0) as usize).saturating_add(dead_zone);
            let width = width.min(head_dots.saturating_sub(right)).max(1);
            Ok(BrotherPlacement {
                head_dots,
                left: head_dots.saturating_sub(width.saturating_add(right)),
                width,
                length: m
                    .print_length_dots
                    .map(|l| l as usize)
                    .filter(|_| params.media_die_cut),
                dpi,
                media_name: Some(m.name.clone()),
            })
        }
        // A roll the spec does not list: millimetres to dots, left-aligned,
        // kept off the dead zone — the test label's long-standing arithmetic.
        None => {
            let dots = |mm: u8| -> usize {
                let dots = u64::from(mm) * u64::from(dpi) * 10 / 254;
                usize::try_from(dots).unwrap_or(usize::MAX)
            };
            let width = dots(params.media_width_mm)
                .min(head_dots.saturating_sub(dead_zone))
                .max(8);
            let length = params.media_die_cut.then(|| {
                let l = dots(params.media_length_mm);
                (l - l / 8).max(1)
            });
            Ok(BrotherPlacement {
                head_dots,
                left: 0,
                width,
                length,
                dpi,
                media_name: None,
            })
        }
    }
}

/// The canvas to compose a Brother QL label on, for the media the printer
/// reported (or the caller assumed).
pub fn brother_ql_label_canvas(
    spec_yaml: String,
    params: BrotherQlJobParamsDto,
) -> anyhow::Result<LabelCanvasDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let p = brother_placement(&spec, &params)?;
    Ok(LabelCanvasDto {
        width_dots: p.width as u32,
        length_dots: p.length.map(|l| u32::try_from(l).unwrap_or(u32::MAX)),
        dpi: p.dpi,
        media_name: p.media_name,
    })
}

/// A decoded P-touch Cube status record.
#[derive(Debug, Clone)]
pub struct BrotherPtStatusDto {
    /// Loaded tape in whole millimetres (3.5 mm reports 4); 0 = none.
    pub media_width_mm: u8,
    pub media_type: u8,
    /// 0 reply, 1 completed, 2 error, 4 turned off, 5 notification, 6 phase.
    pub status_type: u8,
    pub phase_type: u8,
    pub errors: Vec<String>,
    /// No error bits, not printing, tape loaded: what a job needs first.
    pub ready_to_print: bool,
    /// Completed, error or turned off: the frame that ends a job.
    pub ends_job: bool,
}

/// The bytes that make a P-touch Cube report its status — invalidate,
/// initialize, `ESC i S` — sized for `variant`.
pub fn brother_pt_status_request(
    spec_yaml: String,
    variant: Option<String>,
) -> anyhow::Result<Vec<u8>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::brother_pt::status_request(
        &spec,
        variant.as_deref(),
    ))
}

/// Decode one 32-byte P-touch status record.
pub fn decode_brother_pt_status(reply: Vec<u8>) -> anyhow::Result<BrotherPtStatusDto> {
    let status = crate::protocol::brother_pt::decode_status(&reply)?;
    Ok(BrotherPtStatusDto {
        media_width_mm: status.media_width_mm,
        media_type: status.media_type,
        status_type: status.status_type,
        phase_type: status.phase_type,
        ready_to_print: status.ready_to_print(),
        ends_job: status.ends_job(),
        errors: status.errors,
    })
}

/// Why a BLE printer will not print, in words, read from the status reply its
/// job's readiness poll ended on (`None` when the handler has nothing to say
/// about it, and the caller keeps its own message). The MXW01 answers an out
/// of paper status with an error flag rather than a refusal frame, so without
/// this its job waited out the poll and read as a printer gone quiet.
pub fn describe_print_refusal(spec_yaml: String, reply: Vec<u8>) -> anyhow::Result<Option<String>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(match spec.protocol_handler.as_deref() {
        Some(crate::protocol::cat_printer_mxw01::HANDLER_NAME) => {
            crate::protocol::cat_printer_mxw01::refusal_reason(&spec, &reply)
        }
        _ => None,
    })
}

/// The canvas to compose a P-touch label on: the dots that print across
/// `tape_width_mm` tape on `variant`'s head, continuous along the feed.
pub fn brother_pt_label_canvas(
    spec_yaml: String,
    variant: Option<String>,
    tape_width_mm: u8,
) -> anyhow::Result<LabelCanvasDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let tape = crate::protocol::brother_pt::tape(&spec, variant.as_deref(), tape_width_mm)?;
    Ok(LabelCanvasDto {
        width_dots: tape.print_dots as u32,
        length_dots: None,
        dpi: tape
            .feature
            .print_geometry
            .as_ref()
            .and_then(|g| g.dpi)
            .unwrap_or(ASSUMED_DPI),
        media_name: Some(tape.media.name.clone()),
    })
}

/// Encode a composed label as a whole P-touch job for `tape_width_mm` tape
/// on `variant`: the byte stream to write to the printer's SPP socket.
pub fn render_brother_pt_job(
    spec_yaml: String,
    variant: Option<String>,
    tape_width_mm: u8,
    rgb: Vec<u8>,
    width: u32,
    height: u32,
) -> anyhow::Result<Vec<u8>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::brother_pt::encode_print_job(
        &spec,
        variant.as_deref(),
        tape_width_mm,
        &rgb,
        width,
        height,
    )?)
}

/// `width * height * channels` bytes, or an error for a canvas too large to
/// address — never a wrapped product.
fn canvas_len(width: usize, height: usize, channels: usize) -> anyhow::Result<usize> {
    width
        .checked_mul(height)
        .and_then(|pixels| pixels.checked_mul(channels))
        .ok_or_else(|| anyhow::anyhow!("a canvas of {width}x{height} is too large"))
}

/// Encode a composed label as a Brother QL raster job. `rgb` is RGB888 of
/// `width` x `height`, at most the canvas [`brother_ql_label_canvas`] gives;
/// a narrower canvas is centred in the printable width. The result is the
/// whole byte stream for TCP 9100.
pub fn render_brother_ql_job(
    spec_yaml: String,
    params: BrotherQlJobParamsDto,
    rgb: Vec<u8>,
    width: u32,
    height: u32,
    copies: u32,
) -> anyhow::Result<Vec<u8>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let p = brother_placement(&spec, &params)?;
    let copies = u16::try_from(copies)
        .ok()
        .filter(|n| (1..=crate::protocol::brother_ql::MAX_COPIES).contains(n))
        .ok_or_else(|| {
            anyhow::anyhow!(
                "{copies} copies is outside the 1-{} one job carries",
                crate::protocol::brother_ql::MAX_COPIES
            )
        })?;
    let (w, h) = (width as usize, height as usize);
    if w == 0 || h == 0 {
        anyhow::bail!("an empty canvas has nothing to print");
    }
    let expected = canvas_len(w, h, 3)?;
    if rgb.len() != expected {
        anyhow::bail!("an RGB canvas of {width}x{height} must be {expected} bytes");
    }
    if w > p.width {
        anyhow::bail!(
            "the label is {w} dots wide but this roll prints {} — compose it on the roll's canvas",
            p.width
        );
    }
    let height = if params.media_die_cut {
        height
    } else {
        let minimum = crate::protocol::image_upload::image_feature(&spec)
            .and_then(|f| f.print_geometry.as_ref())
            .and_then(|g| g.min_length_dots)
            .unwrap_or(0);
        height.max(minimum)
    };
    let left = p.left + (p.width - w) / 2;
    // The head canvas is the label's length at the HEAD's width, so a tall
    // sliver of a label is a far larger allocation than the bytes handed in.
    // Refuse a length the printer would refuse anyway before reserving it —
    // the encoder's own check comes after, and a failed allocation aborts.
    let max_height = crate::protocol::image_upload::image_feature(&spec)
        .and_then(|f| f.max_height)
        .filter(|max| *max > 0);
    if let Some(max) = max_height {
        if height > max {
            anyhow::bail!("the label is {height} dots long but this printer prints at most {max}");
        }
    }
    // A spec's `max_height` is untrusted too, and `min_length_dots` can push
    // the canvas up even for a small label. Bound the head buffer so neither
    // can make the allocation abort the process.
    const MAX_HEAD_CANVAS_PIXELS: u64 = 64_000_000;
    let head_pixels = u64::from(p.head_dots as u32) * u64::from(height);
    if head_pixels > MAX_HEAD_CANVAS_PIXELS {
        anyhow::bail!(
            "the label is {height} dots long on a {} dot head ({head_pixels} pixels), \
             past the {MAX_HEAD_CANVAS_PIXELS}-pixel canvas limit",
            p.head_dots
        );
    }
    let mut head = vec![255u8; canvas_len(p.head_dots, height as usize, 3)?];
    for y in 0..h {
        let src = &rgb[y * w * 3..(y + 1) * w * 3];
        let at = (y * p.head_dots + left) * 3;
        head[at..at + w * 3].copy_from_slice(src);
    }
    let media = crate::protocol::brother_ql::Media {
        media_type: if params.media_die_cut {
            crate::protocol::brother_ql::MediaType::DieCut
        } else {
            crate::protocol::brother_ql::MediaType::Continuous
        },
        width_mm: params.media_width_mm,
        length_mm: if params.media_die_cut {
            params.media_length_mm
        } else {
            0
        },
    };
    let options = crate::protocol::brother_ql::JobOptions {
        auto_cut: params.auto_cut,
        copies,
        // The feed margin is the encoder's to pick: the spec's media table
        // entry for this roll, else the per-kind default.
        ..Default::default()
    };
    Ok(crate::protocol::brother_ql::encode_print_job(
        &spec,
        &head,
        p.head_dots as u32,
        height,
        media,
        options,
    )?)
}

/// One ink or toner supply from an IPP printer's status.
#[derive(Debug, Clone)]
pub struct IppMarkerDto {
    pub name: String,
    /// `#RRGGBB` (or several, `#`-joined, for a multi-colour cartridge).
    pub color: Option<String>,
    /// `toner`, `ink-cartridge`, ...
    pub kind: Option<String>,
    /// Percent remaining; None when the printer does not know.
    pub level: Option<u8>,
    /// The printer knows only that some remains.
    pub some_remaining: bool,
    /// At or below this percent the printer calls it low.
    pub low_level: Option<u8>,
}

/// An IPP printer's status, from one Get-Printer-Attributes reply.
#[derive(Debug, Clone)]
pub struct IppPrinterStatusDto {
    /// The IPP status code; [`Self::ok`] is whether it is a success.
    pub status_code: u16,
    pub ok: bool,
    /// `idle`, `processing`, `stopped` or `unknown`.
    pub state: String,
    /// Keywords such as `media-empty-error`, `toner-low-report`; "none" is
    /// dropped.
    pub state_reasons: Vec<String>,
    pub state_message: Option<String>,
    pub make_and_model: Option<String>,
    pub markers: Vec<IppMarkerDto>,
    /// PWG media names of what is loaded (`iso_a4_210x297mm`).
    pub media_ready: Vec<String>,
    pub document_formats: Vec<String>,
}

/// Whether the spec's status surface is IPP Get-Printer-Attributes.
pub fn ipp_status_supported(spec_yaml: String) -> anyhow::Result<bool> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(spec.protocol_handler.as_deref() == Some(crate::protocol::ipp::HANDLER_NAME))
}

/// The body of an IPP Get-Printer-Attributes POST for `printer_uri`
/// (`ipp://host:631/ipp/print`).
pub fn ipp_get_printer_attributes_request(printer_uri: String, request_id: u32) -> Vec<u8> {
    crate::protocol::ipp::encode_get_printer_attributes(&printer_uri, request_id)
}

/// Decode a Get-Printer-Attributes reply body.
pub fn decode_ipp_printer_attributes(reply: Vec<u8>) -> anyhow::Result<IppPrinterStatusDto> {
    let s = crate::protocol::ipp::decode_printer_attributes(&reply)?;
    Ok(IppPrinterStatusDto {
        ok: s.status_code < 0x0100,
        status_code: s.status_code,
        state: s.state,
        state_reasons: s.state_reasons,
        state_message: s.state_message,
        make_and_model: s.make_and_model,
        markers: s
            .markers
            .into_iter()
            .map(|m| IppMarkerDto {
                name: m.name,
                color: m.color,
                kind: m.kind,
                level: m.level,
                some_remaining: m.some_remaining,
                low_level: m.low_level,
            })
            .collect(),
        media_ready: s.media_ready,
        document_formats: s.document_formats,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_fixtures::{vendored_yaml, vendored_yaml_edited};

    #[test]
    fn brother_is_a_raw_stream_printer_with_its_rolls() {
        let dto = raster_print_for_spec(vendored_yaml("brother-ql-1110nwb.yaml"), None)
            .unwrap()
            .expect("brother prints");
        assert_eq!(dto.transport.as_deref(), Some("raw_stream"));
        assert!(dto.encodable);
        assert_eq!(dto.dpi, 300);
        assert!(!dto.dpi_assumed);
        assert_eq!(dto.printable_dots, Some(1252));
        let roll = dto
            .media
            .iter()
            .find(|m| m.kind == "continuous" && m.width_mm == 62.0)
            .expect("62 mm roll");
        assert!(roll.print_width_dots.is_some());
    }

    #[test]
    fn ble_printers_run_write_plans() {
        for name in ["cat-printer.yaml", "fichero-d11-printer.yaml"] {
            let dto = raster_print_for_spec(vendored_yaml(name), None)
                .unwrap()
                .expect(name);
            assert_eq!(dto.transport.as_deref(), Some("ble_write_plan"), "{name}");
            assert!(dto.encodable);
            assert!(dto.printable_dots.is_some(), "{name} has a width");
        }
        let fichero = raster_print_for_spec(vendored_yaml("fichero-d11-printer.yaml"), None)
            .unwrap()
            .unwrap();
        assert_eq!(fichero.printable_dots, Some(96));
    }

    /// Every byte of the plan, in order.
    fn plan_bytes(plan: &ImageWritePlanDto) -> Vec<u8> {
        plan.writes
            .iter()
            .flat_map(|w| w.bytes.iter().copied())
            .collect()
    }

    fn encode(yaml: &str, density: Option<i64>, paper: Option<i64>) -> anyhow::Result<Vec<u8>> {
        let rgb = vec![0; 8 * 2 * 3];
        encode_print_job(yaml.into(), 8, 2, rgb, 244, density, paper).map(|p| plan_bytes(&p))
    }

    #[test]
    fn a_picked_darkness_and_stock_reach_each_printers_job() {
        for name in [
            "niimbot-d110.yaml",
            "fichero-d11-printer.yaml",
            "cat-printer.yaml",
            "cat-printer-mxw01.yaml",
        ] {
            let yaml = vendored_yaml(name);
            let plain = encode(&yaml, None, None).unwrap();
            let same = crate::api::device_api::encode_image_frame(
                yaml.clone(),
                8,
                2,
                vec![0; 8 * 2 * 3],
                0,
                244,
            )
            .unwrap();
            assert_eq!(plain, plan_bytes(&same), "{name}: nothing picked");

            let dto = raster_print_for_spec(yaml.clone(), None).unwrap().unwrap();
            let density = dto.density.expect(name);
            assert_eq!(density.labels.len(), density.allowed.len(), "{name}");
            let default = density.default_value.expect(name);
            assert_eq!(encode(&yaml, Some(default), None).unwrap(), plain, "{name}");
            for value in density.allowed.iter().filter(|v| **v != default) {
                let job = encode(&yaml, Some(*value), None).unwrap();
                assert_ne!(job, plain, "{name} at {value}");
            }
            let beyond = density.allowed.iter().max().unwrap() + 1;
            assert!(encode(&yaml, Some(beyond), None).is_err(), "{name}");

            match dto.paper_type {
                Some(paper) => {
                    let other = paper
                        .allowed
                        .iter()
                        .find(|v| Some(**v) != paper.default_value);
                    let job = encode(&yaml, None, other.copied()).unwrap();
                    assert_ne!(job, plain, "{name}: stock");
                }
                None => assert!(encode(&yaml, None, Some(1)).is_err(), "{name}: stock"),
            }
        }
    }

    #[test]
    fn the_picked_bytes_are_the_ones_each_protocol_names() {
        let fichero = vendored_yaml("fichero-d11-printer.yaml");
        let job = encode(&fichero, Some(2), Some(1)).unwrap();
        assert_eq!(
            job[..9],
            [0x10, 0xFF, 0x10, 0x00, 0x02, 0x10, 0xFF, 0x84, 0x01]
        );

        let niimbot = vendored_yaml("niimbot-d110.yaml");
        let job = encode(&niimbot, Some(3), Some(5)).unwrap();
        for packet in [
            crate::protocol::niimbot::packet(0x21, &[3]),
            crate::protocol::niimbot::packet(0x23, &[5]),
        ] {
            assert!(job.windows(packet.len()).any(|w| w == packet));
        }

        let darkest_of = |yaml: &str| {
            let dto = raster_print_for_spec(yaml.into(), None).unwrap().unwrap();
            *dto.density.unwrap().allowed.iter().max().unwrap()
        };

        // The energy, low byte first.
        let cat = vendored_yaml("cat-printer.yaml");
        let darkest = darkest_of(&cat);
        let job = encode(&cat, Some(darkest), None).unwrap();
        let [low, high] = u16::try_from(darkest).unwrap().to_le_bytes();
        let energy = [0x51, 0x78, 0xAF, 0x00, 0x02, 0x00, low, high];
        assert!(job.windows(energy.len()).any(|w| w == energy));

        let mxw01 = vendored_yaml("cat-printer-mxw01.yaml");
        let darkest = darkest_of(&mxw01);
        assert!(darkest <= 140, "150 risks scorching the paper");
        let job = encode(&mxw01, Some(darkest), None).unwrap();
        assert_eq!(
            job[..7],
            [0x22, 0x21, 0xA2, 0x00, 0x01, 0x00, darkest as u8]
        );
    }

    #[test]
    fn a_job_can_be_cancelled_where_the_spec_has_a_command_for_it() {
        let cancel = |command: &str| {
            let yaml = format!(
                r#"
device: {{name: P, manufacturer: M, manufacturer_status: active, protocol: ble}}
services:
  - uuid: "0000ff00-0000-1000-8000-00805f9b34fb"
    name: Print
    characteristics:
      - uuid: "0000ff01-0000-1000-8000-00805f9b34fb"
        name: Data
        properties: [write]
        commands:
          {command}: {{description: Test, bytes: [1]}}
"#
            );
            raster_print::cancel_command(&crate::spec::parser::parse_device_spec(&yaml).unwrap())
        };
        assert_eq!(cancel("cancel_print"), Some("cancel_print"));
        assert_eq!(cancel("print_end"), Some("print_end"));
        assert_eq!(cancel("print_start"), None);
    }

    #[test]
    fn an_uncut_strip_is_cut_once_at_its_end() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        let job = |auto_cut| {
            let params = BrotherQlJobParamsDto {
                auto_cut,
                ..params(62, 0, false)
            };
            render_brother_ql_job(yaml.clone(), params, vec![0; 3], 1, 1, 3).unwrap()
        };
        let has = |job: &[u8], needle: &[u8]| job.windows(needle.len()).any(|w| w == needle);
        for cut_each in [[0x1B, 0x69, 0x4D, 0x40], [0x1B, 0x69, 0x41, 0x01]] {
            assert!(has(&job(true), &cut_each));
            assert!(!has(&job(false), &cut_each));
        }
        assert!(has(&job(false), &[0x1B, 0x69, 0x4B, 0x08]), "cut at end");
    }

    #[test]
    fn a_printer_without_an_encoder_is_known_but_not_printable() {
        let yaml = r#"
device:
  name: "Unimplemented Printer"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  category: "printer"
protocol_handler: "no_such_encoder"
features:
  - type: "image_upload"
    max_width: 384
  - type: "raster_print"
"#;
        let dto = raster_print_for_spec(yaml.to_string(), None)
            .unwrap()
            .expect("a raster printer");
        assert!(!dto.encodable);
        assert!(dto.transport.is_none());
    }

    /// The MXW01 was the test above's example until its encoder landed.
    #[test]
    fn the_mxw01_prints_over_a_ble_write_plan() {
        let dto = raster_print_for_spec(vendored_yaml("cat-printer-mxw01.yaml"), None)
            .unwrap()
            .expect("mxw01 is a raster printer");
        assert!(dto.encodable);
        assert_eq!(dto.transport.as_deref(), Some("ble_write_plan"));
    }

    #[test]
    fn a_non_printer_has_no_raster_surface() {
        let yaml = "device:\n  name: X\n  manufacturer: Y\n  manufacturer_status: active\n  protocol: ble\n  category: light\n";
        assert!(raster_print_for_spec(yaml.to_string(), None)
            .unwrap()
            .is_none());
    }

    fn params(width: u8, length: u8, die_cut: bool) -> BrotherQlJobParamsDto {
        BrotherQlJobParamsDto {
            media_width_mm: width,
            media_length_mm: length,
            media_die_cut: die_cut,
            auto_cut: true,
        }
    }

    /// Dot indices (from the print's left edge) lit in the first raster row.
    fn first_row_lit(job: &[u8], head_dots: usize) -> Vec<usize> {
        let row_bytes = head_dots / 8;
        let start = job
            .windows(3)
            .position(|w| w == [0x67, 0x00, row_bytes as u8])
            .expect("a raster row");
        let row = &job[start + 3..start + 3 + row_bytes];
        (0..head_dots)
            .filter(|i| row[i / 8] & (0x80 >> (i % 8)) != 0)
            .map(|i| head_dots - 1 - i)
            .rev()
            .collect()
    }

    #[test]
    fn the_62mm_roll_canvas_and_placement_come_from_the_spec() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        let canvas = brother_ql_label_canvas(yaml.clone(), params(62, 0, false)).unwrap();
        assert_eq!(canvas.dpi, 300);
        assert!(canvas.length_dots.is_none());
        assert!(canvas.media_name.unwrap().contains("62"));
        let w = canvas.width_dots as usize;

        let rgb = [0u8, 0, 0].repeat(w * 2);
        let job = render_brother_ql_job(yaml, params(62, 0, false), rgb, w as u32, 2, 1).unwrap();
        let lit = first_row_lit(&job, 1296);
        assert_eq!(lit.len(), w, "the whole canvas prints");
        // The run ends right_margin (12) + dead zone (44) dots from the
        // head's right end, as brother_ql places it.
        assert_eq!(*lit.last().unwrap(), 1296 - 1 - (12 + 44));
    }

    #[test]
    fn a_die_cut_roll_fixes_the_length() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        let canvas = brother_ql_label_canvas(yaml.clone(), params(17, 54, true)).unwrap();
        assert_eq!(canvas.width_dots, 165);
        assert_eq!(canvas.length_dots, Some(566));

        let job =
            render_brother_ql_job(yaml, params(17, 54, true), vec![0, 0, 0], 1, 1, 1).unwrap();
        assert!(job.windows(13).any(|field| {
            field.starts_with(&[0x1B, 0x69, 0x7A])
                && field[4] == 0x0B
                && field[5] == 17
                && field[6] == 54
        }));
    }

    #[test]
    fn continuous_jobs_meet_the_minimum_length_without_padding_die_cut_jobs() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        for (die_cut, expected_rows) in [(false, 301), (true, 1)] {
            let (width, length) = if die_cut { (17, 54) } else { (62, 0) };
            let job = render_brother_ql_job(
                yaml.clone(),
                params(width, length, die_cut),
                vec![0, 0, 0],
                1,
                1,
                1,
            )
            .unwrap();
            let field = job
                .windows(13)
                .find(|field| field.starts_with(&[0x1B, 0x69, 0x7A]))
                .expect("media and quality field");
            assert_eq!(
                u32::from_le_bytes(field[7..11].try_into().unwrap()),
                expected_rows,
                "die_cut={die_cut}"
            );
        }
    }

    #[test]
    fn a_narrow_canvas_is_centred_and_an_oversized_one_refused() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        let canvas = brother_ql_label_canvas(yaml.clone(), params(62, 0, false)).unwrap();
        let full = canvas.width_dots as usize;
        let job = render_brother_ql_job(
            yaml.clone(),
            params(62, 0, false),
            [0u8, 0, 0].repeat(100),
            100,
            1,
            1,
        )
        .unwrap();
        let lit = first_row_lit(&job, 1296);
        let full_left = 1296 - (12 + 44) - full;
        assert_eq!(lit[0], full_left + (full - 100) / 2);

        let too_wide = (full + 1) as u32;
        assert!(render_brother_ql_job(
            yaml,
            params(62, 0, false),
            vec![0; (full + 1) * 3],
            too_wide,
            1,
            1
        )
        .is_err());
    }

    #[test]
    fn an_unlisted_roll_falls_back_to_millimetres() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        // No 45 mm roll in the table.
        let canvas = brother_ql_label_canvas(yaml.clone(), params(45, 0, false)).unwrap();
        assert!(canvas.media_name.is_none());
        assert_eq!(canvas.width_dots, 45 * 3000 / 254);

        let die_cut = brother_ql_label_canvas(yaml, params(45, 80, true)).unwrap();
        let expected = 80 * 3000 / 254;
        assert_eq!(die_cut.length_dots, Some(expected - expected / 8));
    }

    #[test]
    fn a_canvas_too_large_to_address_is_refused_not_wrapped() {
        // 2^31 x 2^31 x 4 wraps to 0 in 64 bits, which an empty buffer
        // "matches"; 65536 x 65536 x 4 does the same in 32.
        for side in [1u32 << 31, 1 << 16] {
            let err = prepare_print_raster(vec![], side, side, PrintDither::Threshold, 128);
            assert!(err.is_err(), "{side}");
        }
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        assert!(render_brother_ql_job(
            yaml.clone(),
            params(62, 0, false),
            vec![],
            1 << 31,
            1 << 31,
            1
        )
        .is_err());
        // A one-dot-wide label ten million dots long is a 30 MB buffer the
        // length check accepts, and a head canvas of tens of gigabytes.
        let tall = 10_000_000u32;
        let err = render_brother_ql_job(
            yaml,
            params(62, 0, false),
            vec![255; tall as usize * 3],
            1,
            tall,
            1,
        )
        .unwrap_err();
        assert!(err.to_string().contains("at most"), "{err}");
    }

    #[test]
    fn copies_are_pages_of_one_job() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        let job = |copies| {
            render_brother_ql_job(yaml.clone(), params(62, 0, false), vec![0; 3], 1, 1, copies)
        };
        let one = job(1).unwrap();
        let three = job(3).unwrap();
        let count = |bytes: &[u8], needle: &[u8]| {
            bytes.windows(needle.len()).filter(|w| *w == needle).count()
        };
        // One job: one switch to raster mode, one initialise, three pages.
        assert_eq!(count(&three, &[0x1B, 0x69, 0x61, 0x01]), 1);
        assert_eq!(count(&three, &[0x1B, 0x69, 0x7A]), 3);
        // The first page says it is first; the others say they are not.
        let pages: Vec<u8> = three
            .windows(13)
            .filter(|w| w.starts_with(&[0x1B, 0x69, 0x7A]))
            .map(|w| w[11])
            .collect();
        assert_eq!(pages, [0, 1, 1]);
        // FF between pages, SUB after the last, and only there.
        assert_eq!(three.last(), Some(&0x1A));
        assert_eq!(one.last(), Some(&0x1A));
        assert!(three.len() > one.len() * 2);
        assert!(job(0).is_err());
        assert!(job(100).is_err());
    }

    #[test]
    fn prepare_print_raster_checks_its_buffer_and_each_dither() {
        assert!(prepare_print_raster(vec![0; 15], 2, 2, PrintDither::Threshold, 128).is_err());
        assert!(prepare_print_raster(vec![], 0, 0, PrintDither::Threshold, 128).is_err());
        for mode in [
            PrintDither::Threshold,
            PrintDither::FloydSteinberg,
            PrintDither::Atkinson,
        ] {
            let out = prepare_print_raster(vec![0, 0, 0, 255], 1, 1, mode, 128).unwrap();
            assert_eq!(out, vec![0, 0, 0]);
        }
    }

    /// The vendored Brother spec with its raster feature edited: the entry
    /// under `features` that carries `print_geometry`, found by key so a
    /// reflow or a changed number upstream cannot make the edit a no-op.
    fn brother_with(edit: impl FnOnce(&mut serde_yaml::Value)) -> String {
        vendored_yaml_edited("brother-ql-1110nwb.yaml", |yaml| {
            let feature = yaml["features"]
                .as_sequence_mut()
                .expect("features")
                .iter_mut()
                .find(|feature| feature.get("print_geometry").is_some())
                .expect("a feature with print_geometry");
            edit(feature);
        })
    }

    #[test]
    fn an_absurd_dpi_in_a_spec_pack_does_not_overflow_the_canvas() {
        let yaml = brother_with(|feature| {
            feature["print_geometry"]["dpi"] = u32::MAX.into();
        });
        let canvas = brother_ql_label_canvas(yaml, params(45, 80, true)).unwrap();
        assert!(canvas.width_dots > 0);
        assert_eq!(canvas.length_dots, Some(u32::MAX));
    }

    #[test]
    fn an_absurd_minimum_length_in_a_spec_pack_is_refused_before_allocating() {
        let yaml = brother_with(|feature| {
            feature["max_height"] = u32::MAX.into();
            let geometry = feature["print_geometry"].as_mapping_mut().unwrap();
            geometry.insert("min_length_dots".into(), u32::MAX.into());
        });
        let err = render_brother_ql_job(yaml, params(62, 0, false), vec![255; 3], 1, 1, 1)
            .expect_err("a gigapixel head canvas must be refused");
        assert!(err.to_string().contains("canvas limit"), "{err}");
    }

    #[test]
    fn a_brother_head_disagreement_is_an_error_not_a_misplaced_label() {
        let yaml = brother_with(|feature| {
            assert!(feature["print_geometry"].get("head_dots").is_some());
            feature["print_geometry"]["head_dots"] = 16.into();
        });
        let error = brother_ql_label_canvas(yaml, params(62, 0, false)).unwrap_err();
        assert!(error.to_string().contains("disagrees"));

        let no_declared_head = brother_with(|feature| {
            let geometry = feature["print_geometry"].as_mapping_mut().unwrap();
            geometry.remove("head_dots").expect("head_dots");
        });
        let canvas = brother_ql_label_canvas(no_declared_head, params(62, 0, false)).unwrap();
        assert!(canvas.width_dots > 0);
        assert!(canvas.media_name.unwrap().contains("62"));
    }

    #[test]
    fn brother_rendering_rejects_bad_buffers_and_encoder_limits() {
        let yaml = vendored_yaml("brother-ql-1110nwb.yaml");
        assert!(
            render_brother_ql_job(yaml.clone(), params(62, 0, false), vec![0; 3], 1, 2, 1).is_err()
        );

        let no_height = brother_with(|feature| {
            assert!(feature.get("max_height").is_some());
            feature["max_height"] = 0.into();
        });
        assert!(
            render_brother_ql_job(no_height, params(62, 0, false), vec![255; 3], 1, 1, 1).is_err()
        );
    }

    #[test]
    fn the_niimbot_surface_is_scoped_to_the_d110() {
        let yaml = vendored_yaml("niimbot-d110.yaml");
        let dto = raster_print_for_spec(yaml, None)
            .unwrap()
            .expect("a raster printer");
        assert_eq!(dto.transport.as_deref(), Some("ble_write_plan"));
        // The scope is the spec's to widen and the levels its to list; what
        // is held here is that the surface carries both.
        assert!(dto.variants.iter().any(|v| v == "D110"));
        assert_eq!(dto.printable_dots, Some(96));
        assert_eq!(dto.dpi, 203);
        assert!(!dto.density.unwrap().allowed.is_empty());
    }

    fn ipp_attribute(reply: &mut Vec<u8>, tag: u8, name: &str, value: &[u8]) {
        reply.push(tag);
        reply.extend_from_slice(&(name.len() as u16).to_be_bytes());
        reply.extend_from_slice(name.as_bytes());
        reply.extend_from_slice(&(value.len() as u16).to_be_bytes());
        reply.extend_from_slice(value);
    }

    fn ipp_reply() -> Vec<u8> {
        let mut reply = vec![0x02, 0x00, 0x00, 0x00, 0, 0, 0, 7, 0x01, 0x04];
        ipp_attribute(&mut reply, 0x23, "printer-state", &5i32.to_be_bytes());
        ipp_attribute(
            &mut reply,
            0x44,
            "printer-state-reasons",
            b"toner-low-report",
        );
        ipp_attribute(&mut reply, 0x41, "printer-state-message", b"Ready");
        ipp_attribute(
            &mut reply,
            0x41,
            "printer-make-and-model",
            b"Example LaserJet 400",
        );
        ipp_attribute(&mut reply, 0x42, "marker-names", b"Black Toner");
        ipp_attribute(&mut reply, 0x42, "marker-colors", b"#000000");
        ipp_attribute(&mut reply, 0x44, "marker-types", b"toner");
        ipp_attribute(&mut reply, 0x21, "marker-levels", &12i32.to_be_bytes());
        ipp_attribute(&mut reply, 0x21, "marker-low-levels", &15i32.to_be_bytes());
        ipp_attribute(&mut reply, 0x44, "media-ready", b"iso_a4_210x297mm");
        ipp_attribute(
            &mut reply,
            0x49,
            "document-format-supported",
            b"application/pdf",
        );
        reply.push(0x03);
        reply
    }

    #[test]
    fn the_ipp_surface_round_trips_through_the_dtos() {
        let req = ipp_get_printer_attributes_request("ipp://printer.local:631/ipp/print".into(), 9);
        assert_eq!(&req[2..8], &[0x00, 0x0B, 0, 0, 0, 9]);
        assert!(decode_ipp_printer_attributes(vec![1, 2, 3]).is_err());
        let yaml = "device:\n  name: X\n  manufacturer: Y\n  manufacturer_status: active\n  protocol: wifi\n  category: printer\nprotocol_handler: ipp_status\n";
        assert!(ipp_status_supported(yaml.to_string()).unwrap());

        let status = decode_ipp_printer_attributes(ipp_reply()).unwrap();
        assert!(status.ok);
        assert_eq!(status.status_code, 0);
        assert_eq!(status.state, "stopped");
        assert_eq!(status.state_reasons, vec!["toner-low-report"]);
        assert_eq!(status.state_message.as_deref(), Some("Ready"));
        assert_eq!(
            status.make_and_model.as_deref(),
            Some("Example LaserJet 400")
        );
        assert_eq!(status.markers.len(), 1);
        let marker = &status.markers[0];
        assert_eq!(marker.name, "Black Toner");
        assert_eq!(marker.color.as_deref(), Some("#000000"));
        assert_eq!(marker.kind.as_deref(), Some("toner"));
        assert_eq!(marker.level, Some(12));
        assert!(!marker.some_remaining);
        assert_eq!(marker.low_level, Some(15));
        assert_eq!(status.media_ready, vec!["iso_a4_210x297mm"]);
        assert_eq!(status.document_formats, vec!["application/pdf"]);
    }

    #[test]
    fn the_updated_ipp_spec_is_a_status_surface_not_a_raster_printer() {
        let yaml = vendored_yaml("ipp-network-printer.yaml");
        assert!(ipp_status_supported(yaml.clone()).unwrap());
        assert!(raster_print_for_spec(yaml.clone(), None).unwrap().is_none());
        // Its sensors describe what the status screen reads; none binds a
        // generic control, so the entity panel stays out of the way.
        let surface = crate::api::device_api::network_entities_for_device(yaml, vec![]).unwrap();
        assert!(surface.entities.is_empty());
    }
}
