// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//! The regexes specs tell devices apart with.
//!
//! Upstream checks them with Python's `re`, so a spec may say what must NOT
//! be there (`(?!...)`), which the plain `regex` crate has no way to match.

use fancy_regex::{Regex, RegexBuilder};

/// Bounded, for a hostile pattern: a megabyte covers every matcher the
/// catalogue writes many times over.
const SIZE_LIMIT: usize = 1 << 20;
/// Steps before a match is given up on. A name is short, so an honest pattern
/// takes hundreds.
const BACKTRACK_LIMIT: usize = 100_000;

/// None for a pattern this build cannot match, which then matches nothing.
/// Matching fails, too, for one that runs past the limit.
pub fn compile(pattern: &str) -> Option<Regex> {
    RegexBuilder::new(pattern)
        .delegate_size_limit(SIZE_LIMIT)
        .delegate_dfa_size_limit(SIZE_LIMIT)
        .backtrack_limit(BACKTRACK_LIMIT)
        .build()
        .ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pattern_can_say_what_a_name_must_not_have() {
        // The SOLA level's, which tape measures share a prefix with.
        let re = compile("^(?!.*(SOLA_ME|METRON|SOLA_Cito|SOLA_120 BTC)).*SOLA_").unwrap();
        let matches = |name: &str| re.is_match(name).unwrap();
        assert!(matches("SOLA_RED 60"));
        assert!(!matches("SOLA_METRON 80"));
        assert!(!matches("SOLA_Cito"));
        assert!(!matches("Other"));
    }

    #[test]
    fn a_hostile_pattern_is_given_up_on() {
        assert!(compile(r"\w{5000}{5000}").is_none());
        let slow = compile(r"^(?=a)(a|a)*\1b$");
        let name = "a".repeat(40);
        assert!(!slow.is_some_and(|re| re.is_match(&name).unwrap_or(false)));
    }
}
