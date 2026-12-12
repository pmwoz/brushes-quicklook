#![expect(
    clippy::missing_safety_doc,
    reason = "the C contract is documented in include/brushkit_ffi.h"
)]

use brushkit_preview::{
    Format, GrayscaleBitmap, PreviewEntry, PreviewOptions, SourceDimensions, Take, TipPreview,
    UnavailableReason,
};
use std::ffi::{CString, c_char, c_uint};
use std::panic::catch_unwind;
use std::ptr;
use std::time::{Duration, Instant};

pub const BQK_FORMAT_ABR: c_uint = 0;
pub const BQK_FORMAT_BRUSH: c_uint = 1;
pub const BQK_FORMAT_BRUSHSET: c_uint = 2;
pub const BQK_FORMAT_KPP: c_uint = 3;
pub const BQK_FORMAT_MYB: c_uint = 4;
pub const BQK_FORMAT_BUNDLE: c_uint = 5;
pub const BQK_FORMAT_GBR: c_uint = 6;
pub const BQK_FORMAT_GIH: c_uint = 7;

pub struct PreviewSet {
    name: Option<CString>,
    entries: Vec<Entry>,
    not_reached: usize,
}

struct Entry {
    name: CString,
    tip: Option<GrayscaleBitmap>,
    reason: Option<CString>,
    source_dimensions: Option<SourceDimensions>,
    thumbnail: Option<Vec<u8>>,
}

#[repr(C)]
pub struct CEntry {
    name: *const c_char,
    width: u32,
    height: u32,
    pixels: *const u8,
    unavailable_reason: *const c_char,
    source_width: u32,
    source_height: u32,
    thumbnail: *const u8,
    thumbnail_len: usize,
}

fn c_string(value: String) -> CString {
    CString::new(value.replace('\0', "\u{fffd}")).expect("interior NULs were replaced")
}

const DAMAGED_SHAPE_IMAGE: &str = "This brush’s shape image is damaged.";

fn reason_text(reason: UnavailableReason) -> String {
    match reason {
        UnavailableReason::NoShapePng => "This brush has no shape image.".to_owned(),
        UnavailableReason::UnsupportedTipKind(kind) => match kind.as_str() {
            "svg_brush" => "This brush’s SVG tip can’t be previewed.".to_owned(),
            "abr_brush" => "This brush’s Photoshop tip can’t be previewed.".to_owned(),
            "kis_text_brush" => "This brush’s text tip can’t be previewed.".to_owned(),
            // Krita names its tip types in snake case, `.abr` in camel case or with spaces.
            kind if kind.contains('_') => "This brush’s tip type can’t be previewed.".to_owned(),
            kind => match tip_kind_label(kind) {
                Some(label) => format!("{label} is a computed tip with no stored image."),
                None => "This is a computed tip with no stored image.".to_owned(),
            },
        },
        UnavailableReason::Corrupt(_) => DAMAGED_SHAPE_IMAGE.to_owned(),
        UnavailableReason::MissingTip { .. } => {
            "This brush’s shape image is missing from the file.".to_owned()
        }
        UnavailableReason::TooLarge { width, height } => {
            format!("The shape image is {width} × {height} px, too large to preview.")
        }
        UnavailableReason::OverBudget => {
            "This file has too many brushes to preview them all.".to_owned()
        }
        UnavailableReason::NoTipShape { .. } => "This brush paints without a tip shape.".to_owned(),
        UnavailableReason::NoInk => "This brush’s tip is empty.".to_owned(),
    }
}

/// brushkit names the kind with a Debug variant name (`AirbrushTip`) or a
/// lowercase literal (`shape tip`). Generic kinds get no label.
fn tip_kind_label(kind: &str) -> Option<String> {
    let mut words = Vec::new();
    for part in kind.split_whitespace() {
        let mut word = String::new();
        for c in part.chars() {
            if c.is_uppercase() && word.chars().last().is_some_and(|p| !p.is_uppercase()) {
                words.push(std::mem::take(&mut word));
            }
            word.push(c);
        }
        words.push(word);
    }
    if words.last().is_some_and(|w| w == "Tip" || w == "tip") {
        words.pop();
    }
    let label = words
        .iter()
        .map(|word| {
            let mut chars = word.chars();
            chars.next().map_or_else(String::new, |first| {
                first.to_uppercase().chain(chars).collect()
            })
        })
        .collect::<Vec<_>>()
        .join(" ");
    (!label.is_empty() && label != "Computed" && label != "Shape").then_some(label)
}

fn convert_entry(entry: PreviewEntry) -> Entry {
    let (tip, reason) = match entry.tip {
        TipPreview::Available(bitmap)
            if bitmap.data.len() == bitmap.width as usize * bitmap.height as usize =>
        {
            (Some(bitmap), None)
        }
        TipPreview::Available(_) => (None, Some(c_string(DAMAGED_SHAPE_IMAGE.to_owned()))),
        TipPreview::Unavailable(reason) => (None, Some(c_string(reason_text(reason)))),
    };
    Entry {
        name: c_string(entry.name),
        source_dimensions: entry.source_dimensions,
        tip,
        reason,
        thumbnail: entry.thumbnail.filter(|png| !png.is_empty()),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview(
    bytes: *const u8,
    len: usize,
    // A Rust enum would make unknown C discriminants undefined behaviour before validation.
    format: c_uint,
    max_cell: u32,
    stop_after_ms: u32,
    error: *mut *mut c_char,
) -> *mut PreviewSet {
    unsafe {
        preview(
            bytes,
            len,
            format,
            max_cell,
            Take::All,
            stop_after_ms,
            error,
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_first_available(
    bytes: *const u8,
    len: usize,
    format: c_uint,
    max_cell: u32,
    count: usize,
    stop_after_ms: u32,
    error: *mut *mut c_char,
) -> *mut PreviewSet {
    let take = Take::FirstAvailable(count);
    unsafe { preview(bytes, len, format, max_cell, take, stop_after_ms, error) }
}

unsafe fn preview(
    bytes: *const u8,
    len: usize,
    format: c_uint,
    max_cell: u32,
    take: Take,
    stop_after_ms: u32,
    error: *mut *mut c_char,
) -> *mut PreviewSet {
    // Taken first, so parsing the file's index counts against the time too.
    let deadline = Instant::now() + Duration::from_millis(stop_after_ms.into());
    if !error.is_null() {
        unsafe { *error = ptr::null_mut() };
    }
    let result = catch_unwind(|| {
        if len > isize::MAX as usize || (bytes.is_null() && len != 0) {
            return Err("invalid input buffer".to_owned());
        }
        let bytes = if len == 0 {
            &[]
        } else {
            unsafe { std::slice::from_raw_parts(bytes, len) }
        };
        let format = match format {
            BQK_FORMAT_ABR => Format::Abr,
            BQK_FORMAT_BRUSH => Format::Brush,
            BQK_FORMAT_BRUSHSET => Format::Brushset,
            BQK_FORMAT_KPP => Format::Kpp,
            BQK_FORMAT_MYB => Format::Myb,
            BQK_FORMAT_BUNDLE => Format::Bundle,
            BQK_FORMAT_GBR => Format::Gbr,
            BQK_FORMAT_GIH => Format::Gih,
            _ => return Err(format!("unknown brush format: {format}")),
        };
        let opts = PreviewOptions { max_cell };
        let set =
            brushkit_preview::preview(bytes, format, opts, take, &mut || Instant::now() < deadline)
                .map_err(|e| e.to_string())?;
        let entries = set.entries.into_iter().map(convert_entry).collect();
        Ok(Box::new(PreviewSet {
            name: set.set_name.map(c_string),
            entries,
            not_reached: set.not_reached,
        }))
    })
    .unwrap_or_else(|_| Err("brush parser panicked".to_owned()));

    match result {
        Ok(set) => Box::into_raw(set),
        Err(message) => {
            if !error.is_null() {
                unsafe { *error = c_string(message).into_raw() };
            }
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_set_name(set: *const PreviewSet) -> *const c_char {
    unsafe { &*set }
        .name
        .as_ref()
        .map_or(ptr::null(), |name| name.as_ptr())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_set_count(set: *const PreviewSet) -> usize {
    unsafe { &*set }.entries.len()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_set_not_reached(set: *const PreviewSet) -> usize {
    unsafe { &*set }.not_reached
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_set_entry(set: *const PreviewSet, index: usize) -> CEntry {
    let entry = &unsafe { &*set }.entries[index];
    let (width, height, pixels) = entry.tip.as_ref().map_or((0, 0, ptr::null()), |tip| {
        (tip.width, tip.height, tip.data.as_ptr())
    });
    let (thumbnail, thumbnail_len) = entry
        .thumbnail
        .as_ref()
        .map_or((ptr::null(), 0), |png| (png.as_ptr(), png.len()));
    CEntry {
        name: entry.name.as_ptr(),
        source_width: entry.source_dimensions.map_or(0, SourceDimensions::width),
        source_height: entry.source_dimensions.map_or(0, SourceDimensions::height),
        width,
        height,
        pixels,
        unavailable_reason: entry
            .reason
            .as_ref()
            .map_or(ptr::null(), |reason| reason.as_ptr()),
        thumbnail,
        thumbnail_len,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_preview_set_free(set: *mut PreviewSet) {
    if !set.is_null() {
        unsafe { drop(Box::from_raw(set)) };
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn bqk_string_free(s: *mut c_char) {
    if !s.is_null() {
        unsafe { drop(CString::from_raw(s)) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CStr;

    const NO_STOP: u32 = u32::MAX;
    const FORMATS: [c_uint; 8] = [
        BQK_FORMAT_ABR,
        BQK_FORMAT_BRUSH,
        BQK_FORMAT_BRUSHSET,
        BQK_FORMAT_KPP,
        BQK_FORMAT_MYB,
        BQK_FORMAT_BUNDLE,
        BQK_FORMAT_GBR,
        BQK_FORMAT_GIH,
    ];

    unsafe fn call(
        bytes: &[u8],
        format: c_uint,
        count: Option<usize>,
        stop_after_ms: u32,
        error: *mut *mut c_char,
    ) -> *mut PreviewSet {
        let (bytes, len) = (bytes.as_ptr(), bytes.len());
        unsafe {
            match count {
                None => bqk_preview(bytes, len, format, 160, stop_after_ms, error),
                Some(count) => bqk_preview_first_available(
                    bytes,
                    len,
                    format,
                    160,
                    count,
                    stop_after_ms,
                    error,
                ),
            }
        }
    }

    fn corpus() -> Vec<(std::path::PathBuf, c_uint)> {
        let mut files = Vec::new();
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/corpus");
        for directory in std::fs::read_dir(root).unwrap() {
            let directory = directory.unwrap().path();
            if !directory.is_dir() {
                continue;
            }
            let formats: &[c_uint] = match directory.file_name().unwrap().to_str().unwrap() {
                "preview_abr" => &[BQK_FORMAT_ABR],
                "preview_brush" => &[BQK_FORMAT_BRUSH],
                "preview_brushset" => &[BQK_FORMAT_BRUSHSET],
                "krita_kpp" => &[BQK_FORMAT_KPP],
                "krita_myb" => &[BQK_FORMAT_MYB],
                "krita_bundle" => &[BQK_FORMAT_BUNDLE],
                // brushkit's krita_gimp target reads every seed as both.
                "krita_gimp" => &[BQK_FORMAT_GBR, BQK_FORMAT_GIH],
                _ => panic!("{} has no format mapping in corpus()", directory.display()),
            };
            for file in std::fs::read_dir(directory).unwrap() {
                let path = file.unwrap().path();
                if path.is_file() {
                    files.extend(formats.iter().map(|&format| (path.clone(), format)));
                }
            }
        }
        files
    }

    fn assert_set_or_error(bytes: &[u8], format: c_uint) {
        for count in [None, Some(1)] {
            let mut error = ptr::null_mut();
            unsafe {
                let set = call(bytes, format, count, NO_STOP, &mut error);
                if set.is_null() {
                    assert!(!error.is_null());
                    let message = CStr::from_ptr(error).to_string_lossy().into_owned();
                    bqk_string_free(error);
                    assert!(!message.is_empty());
                    assert!(!message.starts_with("brush parser panicked"), "{message}");
                } else {
                    bqk_preview_set_free(set);
                    assert!(error.is_null());
                }
            }
        }
    }

    #[derive(Clone, Debug, PartialEq)]
    struct Copied {
        name: String,
        width: u32,
        height: u32,
        pixels: Option<Vec<u8>>,
        source_width: u32,
        source_height: u32,
        thumbnail: Option<Vec<u8>>,
    }

    fn copy_entries(bytes: &[u8], format: c_uint, count: Option<usize>) -> Option<Vec<Copied>> {
        let mut error = ptr::null_mut();
        unsafe {
            let set = call(bytes, format, count, NO_STOP, &mut error);
            if set.is_null() {
                bqk_string_free(error);
                return None;
            }
            let entries = (0..bqk_preview_set_count(set))
                .map(|index| {
                    let entry = bqk_preview_set_entry(set, index);
                    let size = entry.width as usize * entry.height as usize;
                    Copied {
                        name: CStr::from_ptr(entry.name).to_string_lossy().into_owned(),
                        width: entry.width,
                        height: entry.height,
                        pixels: (!entry.pixels.is_null())
                            .then(|| std::slice::from_raw_parts(entry.pixels, size).to_vec()),
                        source_width: entry.source_width,
                        source_height: entry.source_height,
                        thumbnail: (!entry.thumbnail.is_null()).then(|| {
                            std::slice::from_raw_parts(entry.thumbnail, entry.thumbnail_len)
                                .to_vec()
                        }),
                    }
                })
                .collect();
            bqk_preview_set_free(set);
            Some(entries)
        }
    }

    #[test]
    fn empty_input_returns_errors_for_every_format() {
        for format in FORMATS {
            let mut error = ptr::null_mut();
            unsafe {
                let set = bqk_preview(ptr::null(), 0, format, 160, NO_STOP, &mut error);
                assert!(set.is_null());
                assert!(!error.is_null());
                assert!(!CStr::from_ptr(error).to_bytes().is_empty());
                bqk_string_free(error);
            }
        }
    }

    #[test]
    fn truncation_sweep() {
        for (path, format) in [
            ("preview_abr/wellformed_v6_patt", BQK_FORMAT_ABR),
            ("preview_brush/root_brush", BQK_FORMAT_BRUSH),
            ("preview_brushset/ordered_set", BQK_FORMAT_BRUSHSET),
            ("krita_kpp/linked_v5", BQK_FORMAT_KPP),
            ("krita_myb/deep", BQK_FORMAT_MYB),
            ("krita_bundle/small_bundle", BQK_FORMAT_BUNDLE),
            ("krita_gimp/rgba_gbr", BQK_FORMAT_GBR),
            ("krita_gimp/short_hose", BQK_FORMAT_GIH),
        ] {
            let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("tests/corpus")
                .join(path);
            let bytes = std::fs::read(path).unwrap();
            for len in 0..=bytes.len() {
                assert_set_or_error(&bytes[..len], format);
            }
        }
    }

    #[test]
    fn corpus_replay() {
        for (path, format) in corpus() {
            assert_set_or_error(&std::fs::read(path).unwrap(), format);
        }
    }

    #[test]
    fn first_available_matches_the_available_entries_of_the_full_preview() {
        for (path, format) in corpus() {
            let bytes = std::fs::read(&path).unwrap();
            let full = copy_entries(&bytes, format, None);
            for entry in full.iter().flatten() {
                assert!(
                    entry.pixels.is_none() || entry.width > 0 && entry.height > 0,
                    "{}: {} is available with zero area",
                    path.display(),
                    entry.name
                );
                assert_ne!(
                    entry.thumbnail.as_ref().map(Vec::len),
                    Some(0),
                    "{}: {} has an empty thumbnail",
                    path.display(),
                    entry.name
                );
            }
            for count in [0, 1, 2, 3, usize::MAX] {
                let first = copy_entries(&bytes, format, Some(count));
                let expected = full.as_ref().map(|entries| {
                    entries
                        .iter()
                        .filter(|entry| entry.pixels.is_some())
                        .take(count)
                        .cloned()
                        .collect::<Vec<_>>()
                });
                assert_eq!(first, expected, "{} with count {count}", path.display());
            }
        }
    }

    #[test]
    fn a_kpp_entry_carries_the_file_as_its_thumbnail_and_other_formats_none() {
        let mut kpp = 0;
        for (path, format) in corpus() {
            let bytes = std::fs::read(&path).unwrap();
            for entry in copy_entries(&bytes, format, None).into_iter().flatten() {
                if format == BQK_FORMAT_KPP {
                    assert_eq!(entry.thumbnail.as_ref(), Some(&bytes), "{}", path.display());
                    kpp += 1;
                } else if [BQK_FORMAT_ABR, BQK_FORMAT_BRUSH, BQK_FORMAT_BRUSHSET].contains(&format)
                {
                    assert_eq!(entry.thumbnail, None, "{}", path.display());
                }
            }
        }
        assert!(kpp > 0, "no .kpp seed in the corpus reads");
    }

    unsafe fn counts(bytes: &[u8], format: c_uint, stop_after_ms: u32) -> Option<(usize, usize)> {
        let mut error = ptr::null_mut();
        unsafe {
            let set = call(bytes, format, None, stop_after_ms, &mut error);
            if set.is_null() {
                bqk_string_free(error);
                return None;
            }
            let counts = (bqk_preview_set_count(set), bqk_preview_set_not_reached(set));
            bqk_preview_set_free(set);
            Some(counts)
        }
    }

    #[test]
    fn an_elapsed_time_limit_builds_no_entry_and_counts_every_one() {
        for (path, format) in corpus() {
            let bytes = std::fs::read(&path).unwrap();
            let (full, stopped) =
                unsafe { (counts(&bytes, format, NO_STOP), counts(&bytes, format, 0)) };
            assert_eq!(
                full.map(|(_, not_reached)| not_reached),
                full.map(|_| 0),
                "{}",
                path.display()
            );
            assert_eq!(
                stopped,
                full.map(|(count, _)| (0, count)),
                "{}",
                path.display()
            );
        }
    }

    #[test]
    fn malformed_bitmap_is_unavailable() {
        let entry = convert_entry(PreviewEntry {
            index: 0,
            name: "Malformed tip".to_owned(),
            source_dimensions: SourceDimensions::new(800, 600),
            tip: TipPreview::Available(GrayscaleBitmap {
                width: 2,
                height: 2,
                data: vec![0; 3],
            }),
            thumbnail: None,
        });
        assert_eq!(entry.source_dimensions, SourceDimensions::new(800, 600));
        assert!(entry.tip.is_none());
        assert_eq!(entry.reason.unwrap().to_str().unwrap(), DAMAGED_SHAPE_IMAGE);
    }

    #[test]
    fn reasons_read_as_plain_sentences() {
        let computed = |kind: &str| UnavailableReason::UnsupportedTipKind(kind.to_owned());
        for (reason, expected) in [
            (
                UnavailableReason::NoShapePng,
                "This brush has no shape image.",
            ),
            (
                computed("RoundPoint"),
                "Round Point is a computed tip with no stored image.",
            ),
            (
                computed("AirbrushTip"),
                "Airbrush is a computed tip with no stored image.",
            ),
            (
                computed("ErodibleFlat"),
                "Erodible Flat is a computed tip with no stored image.",
            ),
            (
                computed("bristle"),
                "Bristle is a computed tip with no stored image.",
            ),
            (
                computed("computed"),
                "This is a computed tip with no stored image.",
            ),
            (
                computed("shape tip"),
                "This is a computed tip with no stored image.",
            ),
            (computed(""), "This is a computed tip with no stored image."),
            (
                computed("svg_brush"),
                "This brush’s SVG tip can’t be previewed.",
            ),
            (
                computed("abr_brush"),
                "This brush’s Photoshop tip can’t be previewed.",
            ),
            (
                computed("kis_text_brush"),
                "This brush’s text tip can’t be previewed.",
            ),
            (
                computed("new_brush"),
                "This brush’s tip type can’t be previewed.",
            ),
            (
                UnavailableReason::MissingTip {
                    id: "0f1e2d3c".to_owned(),
                },
                "This brush’s shape image is missing from the file.",
            ),
            (
                UnavailableReason::MissingTip {
                    id: "A_Tip.png".to_owned(),
                },
                "This brush’s shape image is missing from the file.",
            ),
            (
                UnavailableReason::NoTipShape {
                    paintop: "deformbrush".to_owned(),
                },
                "This brush paints without a tip shape.",
            ),
            (
                UnavailableReason::TooLarge {
                    width: 60000,
                    height: 512,
                },
                "The shape image is 60000 × 512 px, too large to preview.",
            ),
            (
                UnavailableReason::OverBudget,
                "This file has too many brushes to preview them all.",
            ),
            (
                UnavailableReason::Corrupt("tip has zero area".to_owned()),
                "This brush’s shape image is damaged.",
            ),
            (UnavailableReason::NoInk, "This brush’s tip is empty."),
        ] {
            assert_eq!(reason_text(reason), expected);
        }
    }

    #[test]
    fn minimal_abr_matches_preview_count() {
        let bytes = include_bytes!("../tests/fixtures/wellformed_v6_min");
        let expected =
            brushkit_preview::preview_abr(bytes, PreviewOptions { max_cell: 160 }).unwrap();
        let mut error = ptr::null_mut();
        unsafe {
            let set = bqk_preview(
                bytes.as_ptr(),
                bytes.len(),
                BQK_FORMAT_ABR,
                160,
                NO_STOP,
                &mut error,
            );
            assert!(!set.is_null());
            assert!(error.is_null());
            assert_eq!(bqk_preview_set_count(set), expected.entries.len());
            assert!(bqk_preview_set_name(set).is_null());
            for index in 0..bqk_preview_set_count(set) {
                let entry = bqk_preview_set_entry(set, index);
                assert!(!entry.name.is_null());
                let source = expected.entries[index].source_dimensions;
                assert_eq!(
                    entry.source_width,
                    source.map_or(0, SourceDimensions::width)
                );
                assert_eq!(
                    entry.source_height,
                    source.map_or(0, SourceDimensions::height)
                );
            }
            bqk_preview_set_free(set);
        }
    }

    #[test]
    fn garbage_returns_owned_errors_for_every_format() {
        let bytes = b"not a brush file";
        for format in FORMATS {
            let mut error = ptr::null_mut();
            unsafe {
                let set = bqk_preview(
                    bytes.as_ptr(),
                    bytes.len(),
                    format,
                    160,
                    NO_STOP,
                    &mut error,
                );
                assert!(set.is_null());
                assert!(!error.is_null());
                assert!(!CStr::from_ptr(error).to_bytes().is_empty());
                bqk_string_free(error);
            }
        }
    }

    #[test]
    fn unknown_format_returns_an_error() {
        let mut error = ptr::null_mut();
        unsafe {
            let set = bqk_preview(ptr::null(), 0, c_uint::MAX, 160, NO_STOP, &mut error);
            assert!(set.is_null());
            assert!(!error.is_null());
            assert!(
                CStr::from_ptr(error)
                    .to_str()
                    .unwrap()
                    .starts_with("unknown brush format:")
            );
            bqk_string_free(error);
        }
    }
}
