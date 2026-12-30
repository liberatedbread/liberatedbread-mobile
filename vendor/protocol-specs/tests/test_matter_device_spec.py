"""A Matter service type says "speaks Matter", not "is this product"."""

from catalogue import catalogue

TYPES = {"_matter._tcp.local.", "_matterc._udp.local."}


def mdns_methods(spec):
    discovery = spec["device"].get("discovery") or {}
    return [m["mdns"] for m in discovery.get("methods", []) if m.get("type") == "mdns"]


def test_the_generic_matter_spec_is_only_a_fallback():
    found = {
        m["service_type"]: m.get("platform_fallback")
        for m in mdns_methods(catalogue()["matter-device"])
    }
    assert found == dict.fromkeys(TYPES, True)


def test_no_other_spec_claims_every_matter_node():
    for name, spec in catalogue().items():
        if name == "matter-device":
            continue
        for method in mdns_methods(spec):
            if method.get("service_type") in TYPES:
                assert method.get("txt_match"), f"{name} claims every Matter node"
                assert not method.get("platform_fallback"), name
