//! Reads the configuration through granit-parser's events, the parser serde-saphyr is built on and re-exports, its
//! lowest public layer with every construct's position, collection style and anchor. Its option to refuse directives
//! refuses them at their '%'. The loader is copied from the B4 probe, probe/yaml/rust-serde-saphyr.

use crate::yaml_shared::{EventKind, Loaded, TreeBuilder};
use serde_saphyr::granit_parser::{Event, Options, Parser, ScalarStyle, StructureStyle, Tag};
use std::borrow::Cow;

pub fn load(text: &str) -> Loaded {
    let mut options = Options::default();
    options.disallow_directives = true;
    let mut builder = TreeBuilder::default();
    let mut parser = Parser::new_from_str_with_options(text, options);
    let tag = |tag: Option<Cow<'_, Tag>>| tag.filter(|tag| !(tag.handle() == "!" && tag.suffix().is_empty())).map(|tag| format!("{}{}", tag.handle(), tag.suffix()));
    let anchor = |id: usize| (id != 0).then(|| format!("#{id}"));
    while let Some(next) = parser.next_event() {
        let (event, span) = next.map_err(|error| ("ScanError".to_string(), error.to_string()))?;
        let (line, column) = (span.start.line(), span.start.col() + 1);
        match event {
            Event::Scalar { value, style, anchor_id, tag: scalar_tag, .. } => builder.add(EventKind::Scalar { value: value.into_owned(), plain: matches!(style, ScalarStyle::Plain { .. }) }, line, column, anchor(anchor_id), tag(scalar_tag), false),
            Event::Alias { .. } => builder.add(EventKind::Alias, line, column, None, None, false),
            Event::MappingStart { style, anchor_id, tag: mapping_tag, .. } => builder.add(EventKind::MappingStart, line, column, anchor(anchor_id), tag(mapping_tag), style == StructureStyle::Flow),
            Event::SequenceStart { style, anchor_id, tag: sequence_tag, .. } => builder.add(EventKind::SequenceStart, line, column, anchor(anchor_id), tag(sequence_tag), style == StructureStyle::Flow),
            Event::MappingEnd { .. } | Event::SequenceEnd { .. } => builder.add(EventKind::End, line, column, None, None, false),
            _ => {}
        }
    }
    Ok(builder.stream)
}
