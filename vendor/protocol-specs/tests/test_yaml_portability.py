"""A spec must mean the same thing to every YAML parser that reads it.

PyYAML reads an unquoted ``00e0`` as text. The app's parser follows YAML 1.2
and reads it as the number 0, so two short UUIDs became the same key and the
whole spec failed to load. The app's parser also ignores the ``<<`` merge key,
so a command that took its method and headers from an anchor lost them there.
"""

import re

import yaml
from _specs import DEVICES_DIR

EXPONENT = re.compile(r"[-+]?[0-9]+[eE][-+]?[0-9]+")


def ambiguous(text):
    return [
        (token.start_mark.line + 1, token.value)
        for token in yaml.scan(text, Loader=yaml.CSafeLoader)
        if isinstance(token, yaml.ScalarToken) and token.plain and EXPONENT.fullmatch(token.value)
    ]


def test_the_check_sees_an_unquoted_short_uuid():
    assert ambiguous("00e0: a\n'00e1': b\nc: 12e3\n") == [(1, "00e0"), (3, "12e3")]


def test_hex_that_looks_like_an_exponent_is_quoted():
    found = {
        path.name: hits
        for path in sorted(DEVICES_DIR.glob("*.yaml"))
        if re.search(r"[0-9][eE][-+]?[0-9]", text := path.read_text(encoding="utf-8")) and (hits := ambiguous(text))
    }
    assert not found, f"quote these values, or another parser reads a number: {found}"


def test_no_spec_uses_the_merge_key():
    found = [
        path.name
        for path in sorted(DEVICES_DIR.glob("*.yaml"))
        if re.search(r"(?m)(^|[{,-])\s*<<\s*:", path.read_text(encoding="utf-8"))
    ]
    assert not found, f"write the shared fields out in full, the app ignores `<<`: {found}"


# Field keys whose value is a byte count or position the app parses as a
# usize. JSON Schema accepts ``2.0`` as an integer, so schema validation lets
# it through; the app's parser refuses the float and the whole spec fails to
# load. ``offset`` and ``byte`` are left out on purpose -- they also name
# scale factors in reading formulas, where a fraction is correct. The
# lookbehind keeps ``heat_index`` and the like from matching ``index``.
FLOAT_FIELD = re.compile(
    r"""(?<![\w])["']?(?P<key>index|length)["']?\s*:\s*(?P<val>\d+\.\d+)\b"""
)


def test_byte_counting_fields_are_whole_numbers():
    found = {}
    for path in sorted(DEVICES_DIR.glob("*.yaml")):
        hits = [
            f"{m.group('key')}: {m.group('val')}"
            for m in FLOAT_FIELD.finditer(path.read_text(encoding="utf-8"))
        ]
        if hits:
            found[path.name] = hits
    assert not found, (
        "these count bytes or positions and must be written as whole numbers "
        f"-- a float like 2.0 passes schema but the app's parser refuses it: {found}"
    )


def test_the_whole_number_check_ignores_keys_that_merely_end_in_index():
    # A reading example that contains "heat_index":76.0 is not an offender.
    assert not FLOAT_FIELD.search('{"heat_index":76.0}')
    assert FLOAT_FIELD.search('{"index": 2.0}')
    assert FLOAT_FIELD.search("- index: 12.0")
