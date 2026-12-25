// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The small Service Discovery Protocol exchange needed to find Bluetooth
//! Classic Serial Port Profile's RFCOMM channel.

use crate::error::ProtocolError;

const SERVICE_SEARCH_ATTRIBUTE_REQUEST: u8 = 0x06;
const SERVICE_SEARCH_ATTRIBUTE_RESPONSE: u8 = 0x07;
const ERROR_RESPONSE: u8 = 0x01;

fn malformed(reason: impl Into<String>) -> ProtocolError {
    ProtocolError::MalformedReply(reason.into())
}

/// Search SPP (UUID 0x1101) for its ProtocolDescriptorList (attribute 0x0004).
pub fn spp_search_attribute_request(transaction_id: u16) -> Vec<u8> {
    search_attribute_request(transaction_id, &[0x19, 0x11, 0x01])
}

/// The same search for any service: a UUID of the Bluetooth base in its
/// short form, which is how records spell those, and any other in full.
pub fn service_search_attribute_request(
    transaction_id: u16,
    service_uuid: &str,
) -> Result<Vec<u8>, ProtocolError> {
    const BASE: [u8; 12] = [0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5f, 0x9b, 0x34, 0xfb];
    let bytes = crate::spec::types::parse_hex_bytes(service_uuid)
        .filter(|b| b.len() == 16)
        .ok_or_else(|| malformed(format!("'{service_uuid}' is not a service UUID")))?;
    let element = if bytes[..2] == [0, 0] && bytes[4..] == BASE {
        vec![0x19, bytes[2], bytes[3]]
    } else {
        [&[0x1c], bytes.as_slice()].concat()
    };
    Ok(search_attribute_request(transaction_id, &element))
}

fn search_attribute_request(transaction_id: u16, service: &[u8]) -> Vec<u8> {
    let mut parameters = vec![0x35, service.len() as u8];
    parameters.extend_from_slice(service);
    // At most 255 bytes back; the attribute range is the one id; no
    // continuation.
    parameters.extend_from_slice(&[0x00, 0xff, 0x35, 0x03, 0x09, 0x00, 0x04, 0x00]);
    let mut request = vec![SERVICE_SEARCH_ATTRIBUTE_REQUEST];
    request.extend_from_slice(&transaction_id.to_be_bytes());
    request.extend_from_slice(&(parameters.len() as u16).to_be_bytes());
    request.extend(parameters);
    request
}

#[derive(Debug)]
struct Element {
    kind: u8,
    value: Vec<u8>,
    children: Vec<Element>,
}

impl Element {
    fn unsigned(&self) -> Option<u32> {
        match self.value.as_slice() {
            [a] => Some(u32::from(*a)),
            [a, b] => Some(u16::from_be_bytes([*a, *b]).into()),
            [a, b, c, d] => Some(u32::from_be_bytes([*a, *b, *c, *d])),
            _ => None,
        }
    }

    fn uuid(&self) -> Option<u32> {
        (self.kind == 3).then(|| self.unsigned()).flatten()
    }
}

/// Deeper nesting than any real record: a protocol descriptor list sits
/// three or four sequences down. The bound keeps a reply built of nothing
/// but sequence headers from recursing once per three bytes.
const MAX_DEPTH: usize = 16;

fn element(bytes: &[u8], offset: usize) -> Result<(Element, usize), ProtocolError> {
    element_at(bytes, offset, 0)
}

fn element_at(
    bytes: &[u8],
    offset: usize,
    depth: usize,
) -> Result<(Element, usize), ProtocolError> {
    if depth > MAX_DEPTH {
        return Err(malformed("SDP element nested too deeply"));
    }
    let header = *bytes
        .get(offset)
        .ok_or_else(|| malformed("short SDP element"))?;
    let kind = header >> 3;
    let descriptor = header & 7;
    if kind == 0 {
        return Ok((
            Element {
                kind,
                value: Vec::new(),
                children: Vec::new(),
            },
            offset + 1,
        ));
    }
    let mut offset = offset + 1;
    let mut size = 0usize;
    if descriptor <= 4 {
        size = 1 << descriptor;
    } else {
        let length_bytes = 1 << (descriptor - 5);
        let length = bytes
            .get(offset..offset + length_bytes)
            .ok_or_else(|| malformed("short SDP element length"))?;
        offset += length_bytes;
        for byte in length {
            size = (size << 8) | usize::from(*byte);
        }
    }
    let end = offset
        .checked_add(size)
        .filter(|end| *end <= bytes.len())
        .ok_or_else(|| malformed("truncated SDP element"))?;
    let value = bytes[offset..end].to_vec();
    let mut children = Vec::new();
    if kind == 6 || kind == 7 {
        let mut child = 0;
        while child < value.len() {
            let (element, next) = element_at(&value, child, depth + 1)?;
            children.push(element);
            child = next;
        }
    }
    Ok((
        Element {
            kind,
            value,
            children,
        },
        end,
    ))
}

fn rfcomm_channel(element: &Element) -> Option<u8> {
    let children = &element.children;
    if children.len() >= 2 && children[0].uuid() == Some(0x0003) {
        if let Some(channel @ 1..=30) = children[1].unsigned().and_then(|c| u8::try_from(c).ok()) {
            return Some(channel);
        }
    }
    children.iter().find_map(rfcomm_channel)
}

/// Extract the RFCOMM channel from a complete, uncontinued response. The PDU
/// carries an attribute-list byte count distinct from its attribute elements.
pub fn rfcomm_channel_from_sdp_response(bytes: &[u8]) -> Result<Option<u8>, ProtocolError> {
    if bytes.len() < 7 {
        return Err(malformed("short SDP response"));
    }
    match bytes[0] {
        ERROR_RESPONSE => return Err(malformed("the device rejected the SDP request")),
        SERVICE_SEARCH_ATTRIBUTE_RESPONSE => {}
        _ => return Err(malformed("not an SDP service-search-attribute response")),
    }
    let parameter_length = usize::from(u16::from_be_bytes([bytes[3], bytes[4]]));
    if parameter_length < 3 || bytes.len() != parameter_length + 5 {
        return Err(malformed("SDP response parameter length does not match"));
    }
    let attribute_length = usize::from(u16::from_be_bytes([bytes[5], bytes[6]]));
    if attribute_length + 3 != parameter_length {
        return Err(malformed("SDP attribute-list length does not match"));
    }
    let attributes_end = 7 + attribute_length;
    if bytes[attributes_end] != 0 {
        return Err(malformed("a continued SDP response is not one SPP record"));
    }
    if attribute_length == 0 {
        return Ok(None);
    }
    let attributes = &bytes[7..attributes_end];
    let (root, next) = element(attributes, 0)?;
    if next != attributes.len() {
        return Err(malformed("trailing bytes in the SDP attribute list"));
    }
    Ok(rfcomm_channel(&root))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nesting_past_any_real_record_is_refused_not_recursed() {
        let nested = |levels: usize| {
            let mut bytes = vec![0x08, 0x01];
            for _ in 0..levels {
                let mut outer = vec![0x35, bytes.len() as u8];
                outer.extend_from_slice(&bytes);
                bytes = outer;
            }
            bytes
        };
        assert!(element(&nested(MAX_DEPTH), 0).is_ok());
        assert!(element(&nested(MAX_DEPTH + 1), 0).is_err());
    }

    fn response(channel: u8, continued: bool) -> Vec<u8> {
        vec![
            0x07,
            0x00,
            0x01,
            0x00,
            0x18,
            0x00,
            0x15,
            0x35,
            0x13,
            0x35,
            0x11,
            0x09,
            0x00,
            0x04,
            0x35,
            0x0c,
            0x35,
            0x03,
            0x19,
            0x01,
            0x00,
            0x35,
            0x05,
            0x19,
            0x00,
            0x03,
            0x08,
            channel,
            u8::from(continued),
        ]
    }

    #[test]
    fn spp_request_uses_search_attribute_and_asks_for_protocol_descriptors() {
        assert_eq!(
            spp_search_attribute_request(1),
            vec![
                0x06, 0x00, 0x01, 0x00, 0x0d, 0x35, 0x03, 0x19, 0x11, 0x01, 0x00, 0xff, 0x35, 0x03,
                0x09, 0x00, 0x04, 0x00,
            ]
        );
    }

    #[test]
    fn a_vendor_service_is_searched_for_by_its_whole_uuid() {
        let spp = service_search_attribute_request(1, "00001101-0000-1000-8000-00805F9B34FB");
        assert_eq!(spp.unwrap(), spp_search_attribute_request(1));
        let own = "0ef0f502-f0ee-46c9-986c-54ed027807fb";
        let request = service_search_attribute_request(2, own).unwrap();
        assert_eq!(request[3..8], [0, 27, 0x35, 17, 0x1c]);
        assert_eq!(request[8..12], [0x0e, 0xf0, 0xf5, 0x02]);
        assert_eq!(request.len(), 5 + 27);
        assert!(service_search_attribute_request(1, "1101").is_err());
    }

    #[test]
    fn a_standards_shaped_response_yields_the_rfcomm_channel() {
        assert_eq!(
            rfcomm_channel_from_sdp_response(&response(7, false)).unwrap(),
            Some(7)
        );
        assert_eq!(
            rfcomm_channel_from_sdp_response(&response(0, false)).unwrap(),
            None
        );
    }

    #[test]
    fn incomplete_continued_and_error_responses_are_rejected() {
        assert!(rfcomm_channel_from_sdp_response(&response(5, true)).is_err());
        assert!(rfcomm_channel_from_sdp_response(&response(5, false)[..20]).is_err());
        assert!(rfcomm_channel_from_sdp_response(&[0x01, 0, 1, 0, 2, 0, 1]).is_err());
    }
}
