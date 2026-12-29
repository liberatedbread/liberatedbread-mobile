# DENALI CANsmart / HEX ezCAN (USB)

> **Status**: Identify-only (not tested on hardware here)
> **Protocol**: USB HID, short request and reply packets
> **Manufacturer**: HEX Innovate / DENALI Electronics
> **Manufacturer Status**: Active

## Overview

These boxes wire lights, horns and heated gear into a motorcycle and switch four 12 V
circuits from the bike's own controls. CANsmart and ezCAN are the same platform and
speak the same protocol.

Over USB you can read the serial number, versions, voltages, temperature and the current
on each circuit, with no account.

You can also switch circuits by hand, set each electronic fuse, choose what each circuit
does and set light brightness. **No write has been tried on a real controller**, so save
the setup before changing it. Firmware updates are left out, and the spec lists the
commands a client should refuse.

Everything here comes from the vendor's macOS apps. No real exchange has been recorded.

!!! warning "Brake light, turn signals and horn"
    A circuit can be the bike's brake light, a turn signal or the horn. Switching a
    circuit by hand, writing the roles and turning rules on or off can all leave one of
    those off, with nothing on the bike to show it. The spec marks those commands
    advanced. Do it only with the bike parked, send "all circuits back to normal" when you
    finish, and check the brake light, turn signals and horn before riding.

Machine-readable spec: `device-specs/devices/denali-cansmart.yaml`.

## Connecting

Look for the USB HID device `1C40:044A`. It is not a serial port.

Each USB report holds `01`, the data length, the part number (from 1), the number of
parts, then the data. Fill the rest with zeros.

## Packets

| | First byte | Then |
|---|---|---|
| Request | `53` | total length, command, data, checksum |
| Reply | `4D` | total length, same command, data, checksum |

The length counts every byte. The checksum is all the earlier bytes XORed together. A
reply with command `FF` is an error.

| Read | Send |
|---|---|
| Serial | `53 04 04 53` |
| Versions | `53 04 14 43` |
| Versions newer | `53 04 15 42` |
| Stored info | `53 05 1A 1F 53` |
| Battery voltage | `53 05 12 00 44` |
| Temperature | `53 04 1E 49` |
| Average current | `53 05 A4 00 F2` |
| Peak current | `53 05 A6 00 F0` |
| Fuse state | `53 05 A5 00 F3` |
| Fuse limit | `53 05 A8 00 FE` |
| Can active | `53 04 0F 58` |
| Circuit roles | `53 04 0E 59` |
| Rule 0 | `53 05 4B 00 1D` |

For circuits 1 to 3, change the fourth byte and work out the checksum again.

## Readings

- **Voltage:** the input number, then millivolts (32-bit). Inputs are 0 battery, 4 CAN
  connector, 7 horn, 8 ignition, 9 brake, 10 high beam, 11 left turn and 12 right turn.
- **Current:** the circuit number, then milliamps (32-bit).
- **Temperature:** hundredths of a degree Celsius (16-bit, signed).

All of these are low byte first. The serial number is high byte first.

## Switching a circuit by hand

| Circuit 0 | Send |
|---|---|
| On | `53 0A AF 01 00 64 01 02 00 90` |
| Off | `53 0A AF 01 00 00 01 02 00 F4` |
| Back to normal | `53 0A AF 00 00 00 01 02 00 F5` |

For every circuit at once, use `FF` as the circuit. A circuit stays under manual control
until you give it back. `64` is the power, probably a percentage.

## Electronic fuses

A limit is 1 to 25 A in whole amps, and takes three commands in this order:

1. `A1`, circuit, amps × 5
2. `A2`, circuit, amps
3. `A3`, circuit, amps × 800000 (32-bit, low byte first)

Read it back with `A8`. The second number is the limit in milliamps. `A0` and the circuit
resets a tripped fuse. The manual does that by turning the ignition off and on.

The manual rates a circuit for 15 A continuous and the whole unit for 30 A. It suggests a
fuse 30% above what the accessory draws. The fuse protects the wiring, so the wire must be able to
carry the limit.

## Choosing what a circuit does

Each output has a role, such as a light pair, brake light, horn, heated gear or
accessory. The spec lists them. Command `0E` reads all 32 roles and `0D` writes them back.

The role alone is not enough. The controller follows a list of rules, and each rule says
which circuits it drives. The vendor's app does this:

1. Write the roles.
2. Clear the outputs of every rule (`4C`). This affects **all four circuits**.
3. Turn on the rules each circuit's role needs (`4E`).

So a client that changes one circuit has to set up all four again.

**Rule numbers change with the bike and the data version.** The spec has a table for data
versions 98 to 113. Refuse any other version, because the same number can be a different rule.
The table covers accessories, horns, brake lights and light pairs. Heated gear, turn
signals, ezBUS and add-on lights need more steps that are not worked out.

## Light brightness

Each light pair has a low-beam rule and a high-beam rule. Each one holds a day percentage and a
night percentage. The app starts at 50 and 20 on low beam, and 100 on high beam.

Set it with `4C`, `01`, the rule, `08`, day, night, `00`, `02`. If the last two bytes
were different when you read the rule, keep them.

## Not known

Whether the writes work as described on a real controller.

The USB report size, which version number is the main firmware, what the fuse states
mean, and whether first-generation units work the same way.

## References

- [HEX ezCAN software and manual](https://hexezcan.com/software/)
- [DENALI CANsmart software](https://denalielectronics.com/pages/cansmart-software)
