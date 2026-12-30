"""Tests for merge_voter.py — vote parsing, scoring, merge thresholds."""

import json
import logging
import subprocess

import pytest

from _specs import DEVICE_SPECS_DIR
from merge_voter import (
    MergeDecision,
    Vote,
    _load_candidates,
    _parse_vote_json,
    _pick_winner,
    _vote_from_review,
    auto_merge_winner,
)
from re_agents import DOC_CANDIDATES, SPEC_CANDIDATES

VALID_SPEC = (DEVICE_SPECS_DIR / "examples" / "example-bulb.yaml").read_text(encoding="utf-8")


class TestParseVoteJson:
    def test_fenced_json(self):
        text = 'Some preamble\n```json\n{"score": 7, "reasoning": "good", "issues": []}\n```\nend'
        result = _parse_vote_json(text)
        assert result is not None
        assert result["score"] == 7

    def test_bare_json(self):
        text = '{"score": 5, "reasoning": "ok", "issues": ["missing UUIDs"]}'
        result = _parse_vote_json(text)
        assert result is not None
        assert result["score"] == 5

    def test_json_with_whitespace(self):
        text = '  \n  {"score": 8, "reasoning": "great", "issues": []}  \n  '
        result = _parse_vote_json(text)
        assert result is not None
        assert result["score"] == 8

    def test_garbage_returns_none(self):
        result = _parse_vote_json("This is not JSON at all, just rambling text.")
        assert result is None

    def test_embedded_json_with_score(self):
        text = 'Here is my review: {"score": 6, "reasoning": "decent", "issues": []} hope it helps'
        result = _parse_vote_json(text)
        assert result is not None
        assert result["score"] == 6

    def test_empty_string(self):
        assert _parse_vote_json("") is None

    def test_unparseable_logs_warning(self, caplog):
        with caplog.at_level(logging.WARNING, logger="merge_voter"):
            _parse_vote_json("This is not JSON at all, just rambling text.")
        assert any("Could not parse vote JSON" in r.message for r in caplog.records)


class TestLoadCandidates:
    def test_loads_yaml_specs(self, tmp_root):
        candidates_dir = tmp_root / SPEC_CANDIDATES
        (candidates_dir / "my-device_claude.yaml").write_text("spec: claude")
        (candidates_dir / "my-device_openai.yaml").write_text("spec: openai")

        result = _load_candidates(tmp_root, "my-device", SPEC_CANDIDATES, ".yaml")
        assert result == {"claude": "spec: claude", "openai": "spec: openai"}

    def test_loads_md_docs(self, tmp_root):
        docs_dir = tmp_root / DOC_CANDIDATES
        (docs_dir / "my-device_claude.md").write_text("# Claude doc")

        result = _load_candidates(tmp_root, "my-device", DOC_CANDIDATES, ".md")
        assert result == {"claude": "# Claude doc"}

    def test_missing_dir_returns_empty(self, tmp_root):
        result = _load_candidates(tmp_root, "no-device", "nonexistent/dir", ".yaml")
        assert result == {}

    def test_no_matching_files(self, tmp_root):
        result = _load_candidates(tmp_root, "no-device", SPEC_CANDIDATES, ".yaml")
        assert result == {}


def _votes(candidate, *scores, clean=True):
    return [Vote(f"voter{i}", candidate, s, "", [], clean) for i, s in enumerate(scores)]


class TestPickWinner:
    def test_higher_vote_count_wins_tie(self):
        assert _pick_winner(_votes("claude", 7, 7) + _votes("openai", 7, 7, 7)) == ("openai", 7.0, 3)

    def test_higher_score_beats_more_votes(self):
        assert _pick_winner(_votes("claude", 9, 9) + _votes("openai", 7, 7, 7)) == ("claude", 9.0, 2)

    def test_one_clean_room_failure_disqualifies(self):
        votes = _votes("claude", 9) + _votes("claude", 9, clean=False) + _votes("openai", 5)
        assert _pick_winner(votes) == ("openai", 5.0, 1)

    def test_nobody_passes(self):
        assert _pick_winner(_votes("claude", 9, clean=False)) == ("", 0.0, 0)


class TestVoteFromReview:
    def test_reads_a_review(self):
        vote = _vote_from_review("openai", "claude", {"score": 8, "clean_room_pass": True})
        assert (vote.score, vote.clean_room_pass) == (8, True)

    @pytest.mark.parametrize("answer", [None, "true", 1, False])
    def test_only_a_plain_true_passes_clean_room(self, answer):
        review = {"score": 8, "clean_room_pass": answer}
        assert not _vote_from_review("openai", "claude", review).clean_room_pass

    @pytest.mark.parametrize("review", [{"score": "8/10"}, [1, 2], {}, {"score": None}])
    def test_a_malformed_review_is_no_vote(self, review):
        assert _vote_from_review("openai", "claude", review) is None


class TestAutoMergeWinner:
    def _make_decision(self, winner="claude", total_votes=3, avg_score=7.0) -> MergeDecision:
        return MergeDecision(
            target_id="test-device",
            winner=winner,
            total_votes=total_votes,
            avg_score=avg_score,
            merged=False,
            merge_branch="",
            votes=[
                Vote(voter="openai", candidate="claude", score=7, reasoning="good", issues=[]),
                Vote(voter="local-qwen", candidate="claude", score=7, reasoning="good", issues=[]),
            ],
            timestamp="2025-01-01T00:00:00Z",
        )

    def test_no_winner_skips(self, tmp_root):
        d = self._make_decision(winner="")
        result = auto_merge_winner(d, tmp_root)
        assert not result.merged

    def test_insufficient_votes_skips(self, tmp_root):
        d = self._make_decision(total_votes=1)
        result = auto_merge_winner(d, tmp_root, min_votes=2)
        assert not result.merged

    def test_low_score_skips(self, tmp_root):
        d = self._make_decision(avg_score=3.0)
        result = auto_merge_winner(d, tmp_root, min_score=5.0)
        assert not result.merged

    @pytest.fixture
    def repo(self, tmp_root):
        """tmp_root as a git repository, with an unrelated change staged."""
        def git(*args):
            return subprocess.run(
                ["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                cwd=tmp_root, check=True, capture_output=True, text=True,
            ).stdout.strip()

        git("init", "-q", "-b", "main")
        git("config", "user.name", "t")
        git("config", "user.email", "t@example.com")
        git("commit", "-q", "--allow-empty", "-m", "start")
        (tmp_root / "unrelated.txt").write_text("mine")
        git("add", "unrelated.txt")
        return git

    def test_commits_only_the_winner_and_returns(self, tmp_root, repo):
        (tmp_root / SPEC_CANDIDATES / "test-device_claude.yaml").write_text(VALID_SPEC)

        result = auto_merge_winner(self._make_decision(), tmp_root)

        assert result.merged
        assert repo("branch", "--show-current") == "main"
        changed = repo("show", "--format=", "--name-only", result.merge_branch)
        assert changed == "device-specs/devices/test-device.yaml"
        assert repo("diff", "--cached", "--name-only") == "unrelated.txt"
        saved = tmp_root / "workspace" / "apk-monitor" / "decisions" / "test-device.json"
        assert json.loads(saved.read_text())["merged"] is True

    def test_an_invalid_spec_is_refused(self, tmp_root, repo):
        (tmp_root / SPEC_CANDIDATES / "test-device_claude.yaml").write_text("spec: winner")
        assert not auto_merge_winner(self._make_decision(), tmp_root).merged
        assert not (tmp_root / "device-specs" / "devices" / "test-device.yaml").exists()

    def test_an_existing_spec_is_never_overwritten(self, tmp_root, repo):
        (tmp_root / SPEC_CANDIDATES / "test-device_claude.yaml").write_text(VALID_SPEC)
        existing = tmp_root / "device-specs" / "devices" / "test-device.yaml"
        existing.write_text("hand-written")
        assert not auto_merge_winner(self._make_decision(), tmp_root).merged
        assert existing.read_text() == "hand-written"
