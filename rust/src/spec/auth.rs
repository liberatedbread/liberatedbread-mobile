// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! A spec's `auth_schemes:` and the `auth:` list a command names them from.
//!
//! Three specs declare how a request is authenticated this way rather than
//! as a per-command `headers:` entry: Sony Bravia (a pre-shared key or a
//! pairing cookie, as a header), Livisi (a bearer token) and the Insteon hub
//! (HTTP Basic with the label credentials). Both keys sat in `extensions`,
//! parsed and unread, so every such request went out bare and the device
//! answered 401/403 — which reads on screen as a device that is broken
//! rather than one that has not been given its key.
//!
//! This module only READS the declarations. [`crate::protocol::http`] turns a
//! scheme into headers, and [`crate::spec::credentials`] reports what a
//! scheme needs so the credentials card asks for it.

use indexmap::IndexMap;

use super::types::{scalar_to_string, DeviceSpec, SpecCommand};

/// One entry of `auth_schemes:`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AuthScheme {
    /// `type: header` — each header is a template whose `{name}`s are filled
    /// from the stored credentials (or the command's own parameters).
    Header {
        headers: Vec<(String, String)>,
        description: Option<String>,
    },
    /// `type: http_basic` — `Authorization: Basic base64(user:password)`.
    /// Either half may be a literal (Livisi's published client id), a
    /// `{name}` template, or empty (Sony's PIN rides as the password of a
    /// nameless user).
    HttpBasic {
        username: String,
        password: String,
        description: Option<String>,
    },
}

impl AuthScheme {
    /// Every template this scheme fills, in the order they go on the wire.
    pub fn templates(&self) -> Vec<&str> {
        match self {
            AuthScheme::Header { headers, .. } => headers.iter().map(|(_, v)| v.as_str()).collect(),
            AuthScheme::HttpBasic {
                username, password, ..
            } => vec![username.as_str(), password.as_str()],
        }
    }

    /// The `{name}`s the scheme's templates reference, in first-use order.
    pub fn placeholders(&self) -> Vec<String> {
        let mut names: Vec<String> = Vec::new();
        for template in self.templates() {
            for name in placeholders(template) {
                if !names.contains(&name) {
                    names.push(name);
                }
            }
        }
        names
    }

    pub fn description(&self) -> Option<&str> {
        match self {
            AuthScheme::Header { description, .. } | AuthScheme::HttpBasic { description, .. } => {
                description.as_deref()
            }
        }
    }
}

/// The `{name}`s in one template. An unclosed brace is literal text, exactly
/// as the body and header renderers read it.
pub fn placeholders(template: &str) -> Vec<String> {
    let mut names = Vec::new();
    let mut rest = template;
    while let Some(start) = rest.find('{') {
        let tail = &rest[start..];
        let Some(end) = tail.find('}') else {
            break;
        };
        names.push(tail[1..end].to_string());
        rest = &tail[end + 1..];
    }
    names
}

/// The spec's `auth_schemes:`, in declared order. A scheme of a `type` this
/// crate does not implement, or one missing what its type needs, is left
/// out: a command naming only such schemes then fails to render, which is
/// the honest answer — it cannot be authenticated here.
pub fn auth_schemes(spec: &DeviceSpec) -> IndexMap<String, AuthScheme> {
    let mut out = IndexMap::new();
    let Some(schemes) = spec
        .extensions
        .get("auth_schemes")
        .and_then(|v| v.as_mapping())
    else {
        return out;
    };
    for (name, scheme) in schemes {
        let Some(name) = name.as_str() else { continue };
        let description = scheme
            .get("description")
            .and_then(|d| d.as_str())
            .map(str::to_string);
        let parsed = match scheme.get("type").and_then(|t| t.as_str()) {
            Some("header") => scheme
                .get("headers")
                .and_then(|h| h.as_mapping())
                .map(|headers| {
                    headers
                        .iter()
                        .filter_map(|(k, v)| Some((k.as_str()?.to_string(), scalar_to_string(v)?)))
                        .collect::<Vec<_>>()
                })
                .filter(|headers| !headers.is_empty())
                .map(|headers| AuthScheme::Header {
                    headers,
                    description,
                }),
            Some("http_basic") => {
                let half = |key: &str| scheme.get(key).and_then(scalar_to_string);
                match (half("username"), half("password")) {
                    (Some(username), Some(password)) => Some(AuthScheme::HttpBasic {
                        username,
                        password,
                        description,
                    }),
                    _ => None,
                }
            }
            _ => None,
        };
        if let Some(parsed) = parsed {
            out.insert(name.to_string(), parsed);
        }
    }
    out
}

/// The scheme names a command's `auth:` lists, in the order the spec prefers
/// them. Empty for a command that declares none — nearly all of them.
pub fn command_auth(command: &SpecCommand) -> Vec<String> {
    match command.extensions.get("auth") {
        Some(serde_yaml::Value::Sequence(names)) => names
            .iter()
            .filter_map(|n| n.as_str().map(str::to_string))
            .collect(),
        Some(serde_yaml::Value::String(name)) => vec![name.clone()],
        _ => Vec::new(),
    }
}
