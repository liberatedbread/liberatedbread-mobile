#!/usr/bin/env python3
"""Cross-check RE agent results and vote on the best spec to merge.

Each agent produces a candidate device spec and protocol doc.  This module:
1. Loads all agent results for a given target.
2. Sends each agent's output to the OTHER agents for review (cross-checking).
3. Collects votes on which spec is most complete/accurate.
4. If a winner gets enough votes, auto-merges it into the main branch.
"""

import json
import logging
import re
import shutil
import subprocess
import sys
import textwrap
from dataclasses import dataclass, asdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

# The spec validator lives one directory up, beside this package.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from config import DEFAULT_OPENAI_BASE_URL, ModelConfig
from _specs import load_schema
from re_agents import DOC_CANDIDATES, SPEC_CANDIDATES, _call_anthropic, _call_openai
from validate_specs import load_and_check, make_validator

log = logging.getLogger("merge_voter")


@dataclass
class Vote:
    voter: str        # agent name that cast this vote
    candidate: str    # agent name whose spec is being voted on
    score: int        # 1-10
    reasoning: str
    issues: list[str]
    clean_room_pass: bool = False


@dataclass
class MergeDecision:
    target_id: str
    winner: str           # agent name with best spec
    total_votes: int      # votes cast for the winner
    avg_score: float
    merged: bool
    merge_branch: str
    votes: list[Vote]
    timestamp: str


def _load_candidates(root_dir: Path, target_id: str,
                     subdir: str, extension: str) -> dict[str, str]:
    """Load candidate files from a subdirectory.

    Args:
        subdir: Relative path under root_dir (e.g. SPEC_CANDIDATES).
        extension: File extension including dot (e.g. ".yaml").
    """
    candidates: dict[str, str] = {}
    candidates_dir = root_dir / subdir
    if not candidates_dir.exists():
        return candidates
    for f in candidates_dir.glob(f"{target_id}_*{extension}"):
        agent_name = f.stem.replace(f"{target_id}_", "")
        candidates[agent_name] = f.read_text()
    return candidates


def _build_review_prompt(target_id: str, candidate_agent: str,
                         spec_yaml: str, protocol_doc: str,
                         all_specs: dict[str, str]) -> str:
    """Build the prompt for a reviewer agent to score a candidate."""
    other_specs = ""
    for name, spec in all_specs.items():
        if name != candidate_agent:
            other_specs += f"\n### {name}'s spec (for comparison)\n```yaml\n{spec[:3000]}\n```\n"

    return textwrap.dedent(f"""\
    # Review Task: Evaluate RE Spec for {target_id}

    You are reviewing the reverse-engineering output from agent "{candidate_agent}".
    Score it on completeness, accuracy, and usefulness.

    ## Candidate Spec (by {candidate_agent})
    ```yaml
    {spec_yaml[:5000]}
    ```

    ## Candidate Protocol Doc (by {candidate_agent})
    ```markdown
    {protocol_doc[:5000]}
    ```

    ## Other Agents' Specs (for comparison)
    {other_specs}

    ## Scoring Criteria
    1. **Completeness** (1-10): Are all GATT services/characteristics documented?
    2. **Accuracy** (1-10): Are UUIDs, opcodes, and formats correct and well-evidenced?
    3. **Usefulness** (1-10): Could someone build a replacement app from this spec?
    4. **Clean-room compliance** (pass/fail): No vendor source code or UI copy?

    ## Required Output Format (JSON only)
    ```json
    {{
      "score": <1-10 overall>,
      "reasoning": "<2-3 sentences>",
      "issues": ["<issue 1>", "<issue 2>"],
      "clean_room_pass": true
    }}
    ```
    Return ONLY the JSON block above, nothing else.
    """)


def _parse_vote_json(text: str) -> Optional[dict]:
    """Extract and parse JSON from a model response."""
    # Try fenced ```json block first
    match = re.search(r"```json\s*\n(.*?)```", text, re.DOTALL)
    if match:
        try:
            return json.loads(match.group(1))
        except json.JSONDecodeError:
            pass
    # Try parsing the whole response as JSON
    try:
        return json.loads(text.strip())
    except json.JSONDecodeError:
        pass
    # Try finding any JSON object containing "score"
    match = re.search(r"\{[^{}]*\"score\"[^{}]*\}", text, re.DOTALL)
    if match:
        try:
            return json.loads(match.group(0))
        except json.JSONDecodeError:
            pass
    log.warning("Could not parse vote JSON from response: %s", text[:200])
    return None


def _call_reviewer(
    reviewer_name: str,
    prompt: str,
    model: str,
    api_key: str,
    base_url: str = "",
) -> Optional[dict]:
    """Call a reviewer model and parse its vote."""
    system = "You are a code reviewer specializing in BLE/Bluetooth protocol specifications. Return only valid JSON."

    try:
        if reviewer_name == "claude":
            text, _ = _call_anthropic(system, prompt, model, api_key)
        else:
            url = base_url or DEFAULT_OPENAI_BASE_URL
            text, _ = _call_openai(system, prompt, model, api_key, url)
    except Exception as exc:
        log.warning("Reviewer %s failed: %s", reviewer_name, exc)
        return None

    return _parse_vote_json(text)


def _vote_from_review(voter: str, candidate: str, review: object) -> Optional[Vote]:
    """Turn a reviewer's JSON into a vote, or None if it is not a usable one."""
    try:
        return Vote(
            voter=voter,
            candidate=candidate,
            score=int(review["score"]),
            reasoning=str(review.get("reasoning", "")),
            issues=list(review.get("issues") or []),
            clean_room_pass=review.get("clean_room_pass") is True,
        )
    except (AttributeError, KeyError, TypeError, ValueError) as exc:
        log.warning("Ignoring malformed review of %s by %s: %r", candidate, voter, exc)
        return None


def _pick_winner(votes: list[Vote]) -> tuple[str, float, int]:
    """Return (candidate, average score, votes for it), or ("", 0.0, 0).

    The best average wins, then the most votes. A candidate that any reviewer
    did not pass on clean-room compliance cannot win.
    """
    scores: dict[str, list[int]] = {}
    for v in votes:
        scores.setdefault(v.candidate, []).append(v.score)
    for v in votes:
        if not v.clean_room_pass and scores.pop(v.candidate, None):
            log.warning("%s is out: %s did not pass it on clean-room compliance",
                        v.candidate, v.voter)

    best = ("", 0.0, 0)
    for candidate, given in scores.items():
        avg = sum(given) / len(given)
        if (avg, len(given)) > best[1:]:
            best = (candidate, avg, len(given))
    return best


def cross_check_and_vote(
    target_id: str,
    root_dir: Path,
    models: ModelConfig,
) -> MergeDecision:
    """Have each agent review the others' specs and vote."""
    specs = _load_candidates(root_dir, target_id, SPEC_CANDIDATES, ".yaml")
    docs = _load_candidates(root_dir, target_id, DOC_CANDIDATES, ".md")

    if not specs:
        log.warning("No candidate specs found for %s", target_id)
        return MergeDecision(
            target_id=target_id, winner="", total_votes=0, avg_score=0.0,
            merged=False, merge_branch="", votes=[],
            timestamp=datetime.now(timezone.utc).isoformat(),
        )

    reviewers = {name: (model, key, url) for name, model, key, url in models.agent_configs()}

    all_votes: list[Vote] = []

    for candidate_name in specs:
        spec_yaml = specs.get(candidate_name, "")
        protocol_doc = docs.get(candidate_name, "")

        for reviewer_name, (model, api_key, base_url) in reviewers.items():
            if reviewer_name == candidate_name:
                continue
            if not api_key and reviewer_name != "local-qwen":
                continue

            prompt = _build_review_prompt(target_id, candidate_name, spec_yaml, protocol_doc, specs)
            vote_data = _call_reviewer(reviewer_name, prompt, model, api_key, base_url)

            vote = _vote_from_review(reviewer_name, candidate_name, vote_data) if vote_data else None
            if vote:
                all_votes.append(vote)
                log.info("Vote: %s gives %s score=%d", reviewer_name, candidate_name, vote.score)

    best_candidate, best_avg, best_vote_count = _pick_winner(all_votes)
    if not best_candidate and all_votes:
        log.warning("No candidate is fit to merge for %s", target_id)

    return MergeDecision(
        target_id=target_id,
        winner=best_candidate,
        total_votes=best_vote_count,
        avg_score=best_avg,
        merged=False,
        merge_branch="",
        votes=all_votes,
        timestamp=datetime.now(timezone.utc).isoformat(),
    )


def auto_merge_winner(
    decision: MergeDecision,
    root_dir: Path,
    min_votes: int = 2,
    min_score: float = 5.0,
) -> MergeDecision:
    """If the winner meets thresholds, copy their spec into the final locations and commit."""
    if not decision.winner:
        log.info("No winner for %s — skipping merge", decision.target_id)
        return decision

    if decision.total_votes < min_votes:
        log.info("Not enough votes (%d < %d) for %s — skipping merge",
                 decision.total_votes, min_votes, decision.target_id)
        return decision

    if decision.avg_score < min_score:
        log.info("Score too low (%.1f < %.1f) for %s — skipping merge",
                 decision.avg_score, min_score, decision.target_id)
        return decision

    stem = f"{decision.target_id}_{decision.winner}"
    src_spec = root_dir / SPEC_CANDIDATES / f"{stem}.yaml"
    dst_spec = root_dir / "device-specs" / "devices" / f"{decision.target_id}.yaml"
    src_doc = root_dir / DOC_CANDIDATES / f"{stem}.md"
    dst_doc = root_dir / "docs" / "devices" / f"{decision.target_id}.md"

    refusal = _reason_not_to_merge(src_spec, dst_spec, dst_doc)
    if refusal:
        log.error("Not merging %s: %s", decision.target_id, refusal)
    else:
        dst_spec.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_spec, dst_spec)
        files = [str(dst_spec.relative_to(root_dir))]
        if src_doc.exists():
            shutil.copy2(src_doc, dst_doc)
            files.append(str(dst_doc.relative_to(root_dir)))
        _commit_on_branch(decision, root_dir, files)

    # Save the vote decision as metadata, now that `merged` is known.
    decision_dir = root_dir / "workspace" / "apk-monitor" / "decisions"
    decision_dir.mkdir(parents=True, exist_ok=True)
    with open(decision_dir / f"{decision.target_id}.json", "w") as f:
        json.dump(asdict(decision), f, indent=2, default=str)

    return decision


def _reason_not_to_merge(src_spec: Path, dst_spec: Path, dst_doc: Path) -> str:
    """Why the winning spec must not go into the catalogue, or "" if it may."""
    if not src_spec.exists():
        return f"no candidate spec at {src_spec}"
    for existing in (dst_spec, dst_doc):
        if existing.exists():
            return f"{existing} already exists"
    _, errors = load_and_check(src_spec, make_validator(load_schema()))
    if errors:
        return "the spec does not validate:\n  " + "\n  ".join(errors)
    return ""


def _commit_on_branch(decision: MergeDecision, root_dir: Path, files: list[str]) -> None:
    """Commit *files*, and nothing else, on a new branch. Then go back."""
    branch = f"re-merged/{decision.target_id}/{datetime.now(timezone.utc).strftime('%Y%m%d')}"
    message = (
        f"Add RE spec for {decision.target_id} "
        f"(winner: {decision.winner}, "
        f"score: {decision.avg_score:.1f}/{decision.total_votes} votes)"
    )

    def git(*args: str) -> None:
        subprocess.run(["git", *args], cwd=root_dir, capture_output=True, text=True, check=True)

    try:
        git("checkout", "-b", branch)
        try:
            git("add", "--", *files)
            git("commit", "-m", message, "--", *files)
            decision.merged = True
            decision.merge_branch = branch
            log.info("Merged spec for %s on branch %s", decision.target_id, branch)
        finally:
            # The next target must not branch from this one.
            git("checkout", "-")
    except subprocess.CalledProcessError as exc:
        log.error("%s failed for %s: %s", " ".join(exc.cmd[:2]), decision.target_id, exc.stderr)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")

    if len(sys.argv) < 2:
        print("Usage: merge_voter.py <target_id>")
        sys.exit(1)

    target_id = sys.argv[1]
    root = Path(__file__).resolve().parents[2]

    from config import load_config
    cfg = load_config()
    mc = ModelConfig.from_cfg(cfg)

    decision = cross_check_and_vote(target_id=target_id, root_dir=root, models=mc)
    decision = auto_merge_winner(decision, root)
    print(json.dumps(asdict(decision), indent=2, default=str))
