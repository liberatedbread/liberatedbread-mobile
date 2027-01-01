"""Check the Vestaboard character table and the example grids."""

import json
import string
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/vestaboard.yaml").read_text(encoding="utf-8")
)
CHARACTERS = SPEC["protocol_details"]["characters"]


def test_character_table() -> None:
    """Letters, the odd digit order, and no code listed twice or as unused."""
    table = CHARACTERS["table"]
    assert [table[c] for c in string.ascii_uppercase] == list(range(1, 27))
    assert [table[c] for c in "1234567890"] == list(range(27, 37))
    codes = [*table.values(), 62, *CHARACTERS["colors"], *CHARACTERS["unused"]]
    assert sorted(codes) == list(range(71))


def test_example_grids_spell_hello_on_a_note() -> None:
    """Both example bodies are Note-sized grids with HELLO in the middle row."""
    size = SPEC["protocol_details"]["layout"]["note"]
    plain = json.loads(SPEC["commands"]["write_board"]["example_body"])
    animated = json.loads(SPEC["commands"]["write_board_animated"]["example_body"])["characters"]
    letters = {code: char for char, code in CHARACTERS["table"].items()}
    for grid in (plain, animated):
        assert [len(row) for row in grid] == [size["columns"]] * size["rows"]
        assert "".join(letters[code] for code in grid[1]).strip() == "HELLO"
