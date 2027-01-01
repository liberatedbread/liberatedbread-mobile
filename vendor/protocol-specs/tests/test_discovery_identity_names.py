"""Every field a UDP answer identifies a device by must have a name.

The app files a field under its ``key``, or else under the last part of a
``dialect:path`` source. A bare ``payload`` with no ``key`` has neither.
"""

from catalogue import catalogue


def unnamed(spec):
    for method in (spec["device"].get("discovery") or {}).get("methods") or []:
        mapping = (method.get("udp_broadcast") or {}).get("identity_mapping") or {}
        fields = list(mapping.get("stable_keys") or [])
        if mapping.get("display"):
            fields.append(mapping["display"])
        for field in fields:
            path = field["source"].partition(":")[2]
            if not (field.get("key") or path.rpartition(".")[2]):
                yield field["source"]


def test_every_udp_identity_field_has_a_name():
    found = {stem: hits for stem, spec in catalogue().items() if (hits := list(unnamed(spec)))}
    assert not found, f"add a `key`, or name the dialect as in `json:Data.Id`: {found}"
