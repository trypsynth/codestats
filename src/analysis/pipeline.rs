use std::{borrow::Cow, fs::File, io::Seek as _, path::Path};

use anyhow::{Context as _, Result};

use super::{
	attributes::{Attributes, DirCache},
	encoding::{Encoding, decode_bytes, detect_encoding, is_probably_binary},
	file_io::{self, FileSource},
	generated::{has_generated_header, is_generated_name, is_minified, is_visual_studio_project},
	line_counter,
	stats::{AnalysisResults, FileCounts, SkipReason, SkippedFile},
};
use crate::langs::{self, Language, RequireKeywords};

/// How much of a file to read when its extension is shared by several languages and its content decides.
const DETECTION_WINDOW: usize = 64 * 1024;

/// Which files count: the `--lang` and `--exclude-lang` filters, `--include-generated`, `--include-vendored`, and the project's `.gitattributes`.
#[derive(Clone, Copy)]
pub struct FileFilter<'a> {
	pub include: &'a [String],
	pub exclude: &'a [String],
	pub include_generated: bool,
	pub include_vendored: bool,
	/// `--show-skipped`: count the files the filters above leave out too, so they can be reported, and say why each is left out.
	pub report_skipped: bool,
	pub attributes: Option<&'a Attributes>,
	/// `--ext`: only files with these extensions count, when there are any.
	pub extensions: &'a [String],
}

impl FileFilter<'_> {
	fn allows(self, language: &Language) -> bool {
		if !self.include.is_empty() {
			return self.include.iter().any(|filter| filter.eq_ignore_ascii_case(language.name));
		}
		!self.exclude.iter().any(|filter| filter.eq_ignore_ascii_case(language.name))
	}
}

/// The name to detect a file's language by. Non-UTF-8 names fall back to a synthetic one so extension-based detection still works.
fn detection_name(path: &Path) -> Option<Cow<'_, str>> {
	let name = path.file_name()?.to_string_lossy();
	if !name.contains('\u{FFFD}') {
		return Some(name);
	}
	Some(path.extension().map_or(name, |ext| Cow::Owned(format!("file.{}", ext.to_string_lossy()))))
}

/// Why a file's name and attributes leave it out, for `--show-skipped`.
#[derive(Clone, Copy)]
struct Skip {
	reason: SkipReason,
	/// Whether a vendored file is generated too, so that counting it takes `--include-generated` as well.
	also_generated: bool,
}

/// The languages a file named `name` at `path` could be, the filter its contents are judged by, and why its name and attributes leave it out, if they do: documentation, or generated or vendored and not included. `None` when it's left out and `--show-skipped` isn't asking, or `--ext` leaves it out. `vendored` says whether it's in a vendored directory. A file whose attributes say it isn't generated is counted whatever its name or header say, one whose attributes say it isn't vendored is counted wherever it is, and one whose attributes name its language is that language, unless its name gives exactly one language.
fn judge_name<'a>(
	path: &Path,
	name: &str,
	vendored: bool,
	languages: FileFilter<'a>,
	cache: &mut DirCache,
) -> Option<(Vec<&'static Language>, FileFilter<'a>, Option<Skip>)> {
	if !languages.extensions.is_empty() {
		let extension = path.extension()?.to_str()?;
		if !languages.extensions.iter().any(|wanted| wanted.eq_ignore_ascii_case(extension)) {
			return None;
		}
	}
	let verdict = languages.attributes.and_then(|attributes| attributes.verdict(path, cache)).unwrap_or_default();
	let generated = verdict.generated.unwrap_or_else(|| is_generated_name(name));
	let vendored = verdict.vendored.unwrap_or(vendored);
	let generated = (generated && !languages.include_generated)
		.then(|| if verdict.generated.is_some() { SkipReason::GeneratedAttribute } else { SkipReason::GeneratedName });
	let vendored = (vendored && !languages.include_vendored).then(|| {
		if verdict.vendored.is_some() { SkipReason::VendoredAttribute } else { SkipReason::VendoredDirectory }
	});
	// A vendored file is reported as vendored, noting whether `--include-generated` is needed too.
	let skip = if verdict.documentation {
		Some(Skip { reason: SkipReason::Documentation, also_generated: false })
	} else if let Some(reason) = vendored {
		Some(Skip { reason, also_generated: generated.is_some() })
	} else {
		generated.map(|reason| Skip { reason, also_generated: false })
	};
	if skip.is_some() && !languages.report_skipped {
		return None;
	}
	let include_generated = languages.include_generated || verdict.generated == Some(false);
	// `linguist-language` decides where the name doesn't: a name only codestats knows (`*.bgt`, often mapped to AngelScript for GitHub's sake) keeps its own language.
	let candidates = match (verdict.language, langs::get_candidates(name)) {
		(Some(language), candidates) if candidates.len() != 1 => vec![language],
		(_, candidates) => candidates,
	};
	Some((candidates, FileFilter { include_generated, ..languages }, skip))
}

/// The language and line counts of a file named `path` with contents `bytes`, or `None` if it isn't counted: unrecognized, binary, or filtered out.
pub fn count_bytes(
	path: &Path,
	vendored: bool,
	bytes: &[u8],
	languages: FileFilter,
	cache: &mut DirCache,
) -> Option<(&'static Language, FileCounts)> {
	let name = detection_name(path)?;
	let (candidates, languages, None) = judge_name(path, &name, vendored, languages, cache)? else { return None };
	match count_contents(&candidates, &name, bytes, languages)? {
		(language, counts, None) => Some((language, counts)),
		(_, _, Some(_)) => None,
	}
}

/// Whether a file named `path` could be counted, judging by its name and attributes alone: false when they leave it out, or its only possible language is filtered out and a shebang couldn't claim it, so its contents needn't be read.
pub fn could_count(path: &Path, vendored: bool, languages: FileFilter, cache: &mut DirCache) -> bool {
	detection_name(path)
		.and_then(|name| judge_name(path, &name, vendored, languages, cache))
		.is_some_and(|(candidates, languages, _)| worth_reading(&candidates, languages))
}

/// Whether a file with these candidates is worth reading: false when its only candidate is filtered out and a shebang couldn't claim it.
fn worth_reading(candidates: &[&Language], languages: FileFilter) -> bool {
	match candidates {
		[language] => languages.allows(language) || language.shebang_overrides,
		_ => true,
	}
}

/// Whether a file whose name says `language` might be a script its shebang claims instead: only where the language allows it, and only if it starts with `#!`.
fn may_be_script(language: &Language, bytes: &[u8]) -> bool {
	language.shebang_overrides && bytes.trim_ascii_start().starts_with(b"#!")
}

/// The language and line counts of a file with these candidates, and why its contents leave it out, if they do: a generated header, or minified code. `None` when it's left out and `--show-skipped` isn't asking, or it's binary, unrecognized, or filtered out.
fn count_contents(
	candidates: &[&'static Language],
	name: &str,
	bytes: &[u8],
	languages: FileFilter,
) -> Option<(&'static Language, FileCounts, Option<SkipReason>)> {
	if bytes.is_empty() {
		let language = langs::detect_language(candidates, None).language?;
		return languages.allows(language).then(|| (language, FileCounts::default(), None));
	}
	let sample_bytes = file_io::sample(bytes);
	let encoding = detect_encoding(&sample_bytes);
	if is_probably_binary(&sample_bytes, encoding) {
		return None;
	}
	let generated =
		!languages.include_generated && (has_generated_header(bytes) || is_visual_studio_project(name, bytes));
	if generated && !languages.report_skipped {
		return None;
	}
	let body = sample_bytes.get(encoding.bom_len..).unwrap_or_default();
	// A single candidate decides by name alone, unless the file might be a script claimed by its shebang, so only decode the sample when content has a say.
	let content_decides = match candidates {
		[language] => language.require_keywords == RequireKeywords::Always || may_be_script(language, body),
		_ => true,
	};
	let mut detection = langs::detect_language(
		candidates,
		content_decides.then(|| decode_bytes(&sample_bytes, encoding, true)).as_deref(),
	);
	// When a shared extension was a close call on the small sample, look further: a long license or doc comment at the top of a file can drown out its code.
	if detection.close_call && bytes.len() > sample_bytes.len() {
		let wide_sample = &bytes[..bytes.len().min(DETECTION_WINDOW)];
		detection = langs::detect_language(candidates, Some(&decode_bytes(wide_sample, encoding, true)));
	}
	let detected = detection.language?;
	let language =
		xml_document_instead_of(detected, body, encoding.encoding).filter(|&language| languages.allows(language))?;
	let counts = line_counter::count_lines(language, encoding, bytes);
	let skip = if generated {
		Some(SkipReason::GeneratedHeader)
	} else if !languages.include_generated && is_minified(language.name, bytes.len() as u64, counts.lines.total) {
		Some(SkipReason::Minified)
	} else {
		None
	};
	if skip.is_some() && !languages.report_skipped {
		return None;
	}
	Some((language, counts, skip))
}

/// XML, for a file named like code that opens with an XML declaration (Qt's `.ts` translations aren't TypeScript), or else
/// the detected language. Languages that can hold markup keep their files.
fn xml_document_instead_of(detected: &'static Language, body: &[u8], encoding: Encoding) -> Option<&'static Language> {
	let holds_markup =
		detected.embedding.is_some() || detected.block_comments.iter().any(|&(start, ..)| start == "<!--");
	let declaration: &[u8] = if encoding == Encoding::Utf16Le {
		b"<\0?\0x\0m\0l\0"
	} else if encoding == Encoding::Utf16Be {
		b"\0<\0?\0x\0m\0l"
	} else {
		b"<?xml"
	};
	if holds_markup || !body.starts_with(declaration) {
		return Some(detected);
	}
	langs::language_named("XML")
}

/// Analyze a single file and merge its statistics into `results`.
///
/// Returns `false` if name or language filters skip the path before opening it, and an error for I/O or decoding failures.
pub fn process_file(
	file_path: &Path,
	vendored: bool,
	display_root: &Path,
	results: &mut AnalysisResults,
	collect_details: bool,
	languages: FileFilter,
	cache: &mut DirCache,
) -> Result<bool> {
	let filename = detection_name(file_path).context("Missing file name")?;
	let Some((candidates, languages, skip)) = judge_name(file_path, &filename, vendored, languages, cache) else {
		return Ok(false);
	};
	if !worth_reading(&candidates, languages) {
		return Ok(false);
	}
	let mut file = File::open(file_path).with_context(|| format!("Failed to open file {}", file_path.display()))?;
	// `fstat` on the open file rather than `stat` on its path, so the path is only looked up once.
	let file_size =
		file.metadata().with_context(|| format!("Failed to read metadata for {}", file_path.display()))?.len();
	// A file whose name matches no language, or only ones that are filtered out, counts only if it starts with a shebang, so check that before reading it all, or weighing its content between candidates that can't count anyway.
	let needs_shebang = !candidates.iter().any(|&language| languages.allows(language));
	if needs_shebang && file_size > 0 {
		let mut head = [0; file_io::SAMPLE_SIZE];
		let len = FileSource::head(&mut file, &mut head)
			.with_context(|| format!("Failed to read file {}", file_path.display()))?;
		let head = &head[..len];
		let encoding = detect_encoding(head);
		if is_probably_binary(head, encoding)
			|| langs::detect_language(&[], Some(&decode_bytes(head, encoding, true))).language.is_none()
		{
			return Ok(true);
		}
		file.rewind()?;
	}
	let source = FileSource::open(file, file_size, file_path)?;
	if let Some((language, counts, by_contents)) = count_contents(&candidates, &filename, &source, languages) {
		let skip = match (skip, by_contents) {
			(None, None) => None,
			(None, Some(reason)) => Some(Skip { reason, also_generated: false }),
			(Some(Skip { reason, also_generated }), by_contents) => Some(Skip {
				reason,
				also_generated: also_generated
					|| (by_contents.is_some()
						&& matches!(reason, SkipReason::VendoredDirectory | SkipReason::VendoredAttribute)),
			}),
		};
		match skip {
			None => {
				let path = collect_details.then(|| display_path(file_path, display_root));
				results.add_file(language, counts, file_size, path);
			}
			Some(Skip { reason, also_generated }) => {
				let path = display_path(file_path, display_root);
				results.add_skipped(SkippedFile { path, reason, also_generated, language, lines: counts.lines.total });
			}
		}
	}
	Ok(true)
}

fn display_path(file_path: &Path, display_root: &Path) -> String {
	// `--git` joins a lone file to `.`, so leading `./`s are left out of the comparison.
	let without_dot = |path: &Path| path.strip_prefix(".").map_or_else(|_| path.to_path_buf(), Path::to_path_buf);
	let file = without_dot(file_path);
	let relative = file.strip_prefix(without_dot(display_root)).unwrap_or(file_path);
	// Counting a single file makes it the root, which would leave nothing of its path.
	let relative =
		if relative.as_os_str().is_empty() { file_path.file_name().map_or(file_path, Path::new) } else { relative };
	relative.display().to_string()
}

#[cfg(test)]
mod tests {
	use super::*;

	/// Counting a file's bytes in memory must give what processing the file on disk does, for every fixture.
	#[test]
	fn count_bytes_matches_process_file() {
		let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests").join("fixtures");
		let mut checked = 0;
		let mut stack = vec![root.clone()];
		while let Some(dir) = stack.pop() {
			for entry in std::fs::read_dir(dir).unwrap() {
				let path = entry.unwrap().path();
				if path.is_dir() {
					stack.push(path);
					continue;
				}
				let languages = FileFilter {
					include: &[],
					exclude: &[],
					include_generated: true,
					include_vendored: false,
					report_skipped: false,
					attributes: None,
					extensions: &[],
				};
				let mut results = AnalysisResults::default();
				process_file(&path, false, &root, &mut results, true, languages, &mut DirCache::default()).unwrap();
				let from_disk = results.languages().next().map(|(lang, stats)| {
					let file = &stats.files_list()[0];
					(lang.name, *file.counts(), file.embedded().clone())
				});
				let from_bytes =
					count_bytes(&path, false, &std::fs::read(&path).unwrap(), languages, &mut DirCache::default())
						.map(|(lang, counts)| (lang.name, counts.lines, counts.embedded));
				assert_eq!(from_bytes, from_disk, "{}", path.display());
				checked += 1;
			}
		}
		assert!(checked > 100, "only {checked} fixtures");
	}
}
