// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Commands that are text with values written into it, for the handlers whose
//! devices take JSON or ASCII lines.

use crate::spec::types::{Command, Parameter, ParameterSet, TemplateElement};

/// The command that sends `text`, each `{name}` of `parameters` standing where
/// its value goes. Any other brace is itself, so a JSON object can be written
/// as it is read.
pub(super) fn text_command(
    description: &str,
    text: &str,
    parameters: Vec<(&str, Parameter)>,
) -> Command {
    let mut template = Vec::new();
    let mut rest = text;
    while let Some(first) = rest.chars().next() {
        let hole = parameters.iter().find_map(|(name, _)| {
            let after = rest.strip_prefix('{')?.strip_prefix(name)?;
            Some((*name, after.strip_prefix('}')?))
        });
        if let Some((name, after)) = hole {
            template.push(TemplateElement::Param(name.to_string()));
            rest = after;
        } else {
            let (character, after) = rest.split_at(first.len_utf8());
            template.extend(character.bytes().map(TemplateElement::Byte));
            rest = after;
        }
    }
    let fixed = !template
        .iter()
        .any(|e| matches!(e, TemplateElement::Param(_)));
    Command {
        description: description.to_string(),
        // Only a fixed command can be a poll, so say so when it is one.
        value: fixed.then(|| text.as_bytes().to_vec()),
        template: (!fixed).then_some(template),
        parameters: (!parameters.is_empty()).then(|| ParameterSet {
            params: parameters
                .into_iter()
                .map(|(name, parameter)| (name.to_string(), parameter))
                .collect(),
            ..Default::default()
        }),
        setting_id: None,
        encoding: None,
        payload: None,
        locate: None,
        advanced: false,
        advanced_reason: None,
        fixed_length: None,
        protocol_id: None,
        ask_first: None,
    }
}
