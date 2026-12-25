//! Which of the serial ports plugged in may be a flight controller's, told
//! from what the system says of each without opening any: nothing is ever
//! sent to a port that is not one of these (a 3D printer, a modem, a
//! Bluetooth port), unless the pilot names it outright.
//!
//! `serial.rs` and `serial_windows.rs` list the ports; the choosing is here,
//! where it can be tested on any system with made-up lists.

use std::path::PathBuf;

/// The USB vendor and product numbers Betaflight boards show as serial
/// ports with:
///   - 0483:5740, STMicroelectronics' virtual COM port: every STM32 board
///     (F4, F7, H7, G4), which is nearly all of them;
///   - 2e3c:5740, Artery's: the AT32 boards (AT32F435 and the like);
///   - 314b:5740, Geehy's: the APM32 boards (APM32F405 and the like).
/// Other things show the first as well (a radio in its serial mode, some 3D
/// printers), so where the system also gives the device's own name, that
/// must say Betaflight too (`plausible_boards`).
pub(crate) const BOARD_IDS: [(u16, u16); 3] = [(0x0483, 0x5740), (0x2E3C, 0x5740), (0x314B, 0x5740)];

/// A serial port as the system describes it.
#[derive(Clone, Debug, Default, PartialEq)]
pub(crate) struct UsbPort {
    pub path: PathBuf,
    /// The USB vendor and product numbers of the device it is on; `None`
    /// for a port that is not a USB device's (Bluetooth, built in), or
    /// whose device the system does not tell.
    pub usb: Option<(u16, u16)>,
    /// What the device calls its maker and itself, where the system passes
    /// that on.
    pub vendor: Option<String>,
    pub product: Option<String>,
    /// The device's serial number (a Betaflight board's is its processor's).
    pub serial: Option<String>,
}

/// A port that may be a flight controller's.
#[derive(Clone, Debug, PartialEq)]
pub struct Board {
    /// What to open.
    pub path: PathBuf,
    /// What tells this board from another wherever it is plugged in: made
    /// of its serial number where the system gives one.
    pub id: String,
    /// For the pilot: what it is and where.
    pub label: String,
}

/// Whether the device may be a Betaflight board, by its numbers and, where
/// it has them, its names.
fn plausible(port: &UsbPort) -> bool {
    let Some(usb) = port.usb else { return false };
    if !BOARD_IDS.contains(&usb) {
        return false;
    }
    let names: Vec<String> = [&port.vendor, &port.product].into_iter().flatten().map(|n| n.to_lowercase()).collect();
    names.is_empty() || names.iter().any(|n| n.contains("betaflight"))
}

/// Of `ports`, those that may be a Betaflight board's, in a steady order.
/// A port with no USB numbers is never one, nor one with other numbers than
/// `BOARD_IDS`, nor one that names itself and not as Betaflight.
pub(crate) fn plausible_boards(ports: &[UsbPort]) -> Vec<Board> {
    let mut boards: Vec<Board> = ports
        .iter()
        .filter(|p| plausible(p))
        .map(|p| {
            let (vendor, product) = p.usb.unwrap_or_default();
            let port = p.path.display().to_string();
            let name = p.product.clone().unwrap_or_else(|| format!("USB {vendor:04x}:{product:04x}"));
            match &p.serial {
                Some(serial) => Board {
                    path: p.path.clone(),
                    id: format!("{vendor:04x}:{product:04x}:{serial}"),
                    label: format!("{name} {serial} on {port}"),
                },
                // Nothing but its port to know it by.
                None => Board { path: p.path.clone(), id: port.clone(), label: format!("{name} on {port}") },
            }
        })
        .collect();
    boards.sort_by(|a, b| a.path.cmp(&b.path));
    boards
}

/// A board under Linux's `/dev/serial/by-id`, whose names are made of the
/// device's maker, name and serial number
/// (`usb-Betaflight_Betaflight_STM32F405_3068356B3031-if00`): that name is
/// what it is known by, wherever it is plugged in. `port` is the device it
/// leads to (`ttyACM0`), for the pilot.
pub(crate) fn board_by_id(path: PathBuf, port: Option<&str>) -> Option<Board> {
    let id = path.file_name()?.to_str()?.to_owned();
    if !id.to_lowercase().contains("betaflight") {
        return None;
    }
    let name = id.strip_prefix("usb-").unwrap_or(&id);
    let name = name.rsplit_once("-if").map_or(name, |(name, _)| name).replace('_', " ");
    let label = match port {
        Some(port) => format!("{name} on {port}"),
        None => name,
    };
    Some(Board { path, id, label })
}

/// The vendor and product numbers in a Windows hardware or instance id
/// (`USB\VID_0483&PID_5740&REV_0200`).
pub(crate) fn windows_usb_id(id: &str) -> Option<(u16, u16)> {
    let id = id.to_uppercase();
    let number = |key: &str| {
        let at = id.find(key)? + key.len();
        u16::from_str_radix(id.get(at..at + 4)?, 16).ok()
    };
    id.starts_with("USB\\").then_some(())?;
    Some((number("VID_")?, number("PID_")?))
}

/// The serial number in a Windows device instance id
/// (`USB\VID_0483&PID_5740\3068356B3031`). Windows makes one up for a
/// device that has none, with `&` in it, the same only on the same socket:
/// that is not one.
pub(crate) fn windows_serial(instance: &str) -> Option<String> {
    let serial = instance.rsplit('\\').next()?;
    (instance.matches('\\').count() == 2 && !serial.is_empty() && !serial.contains('&')).then(|| serial.to_owned())
}

/// The serial ports of USB devices in what macOS's
/// `ioreg -r -c IOUSBHostDevice -l -w 0` prints: each USB device with its
/// numbers and names, and somewhere under it the device file of its serial
/// port, if it has one.
pub(crate) fn ports_in_ioreg(listing: &str) -> Vec<UsbPort> {
    // The USB devices the line being read lies under, by how far in each
    // is printed (a device behind a hub lies under the hub).
    let mut above: Vec<(usize, UsbPort)> = Vec::new();
    // Whether the properties being read are a USB device's own (those of
    // what lies under it have numbers of their own kinds).
    let mut own = false;
    let mut ports = Vec::new();
    for line in listing.lines() {
        if let Some(depth) = line.find("+-o ") {
            while above.last().is_some_and(|(d, _)| *d >= depth) {
                above.pop();
            }
            own = line.contains("<class IOUSBHostDevice") || line.contains("<class IOUSBDevice");
            if own {
                above.push((depth, UsbPort::default()));
            }
            continue;
        }
        let Some((key, value)) = line.trim_start_matches(['|', ' ']).split_once(" = ") else { continue };
        let key = key.trim().trim_matches('"');
        let value = value.trim();
        let text = || value.trim_matches('"').trim().to_owned();
        let Some((_, device)) = above.last_mut() else { continue };
        match key {
            "idVendor" if own => device.usb = Some((value.parse().unwrap_or(0), device.usb.map_or(0, |u| u.1))),
            "idProduct" if own => device.usb = Some((device.usb.map_or(0, |u| u.0), value.parse().unwrap_or(0))),
            "USB Vendor Name" if own => device.vendor = Some(text()),
            "USB Product Name" if own => device.product = Some(text()),
            "USB Serial Number" if own => device.serial = Some(text()),
            "IOCalloutDevice" => ports.push(UsbPort { path: PathBuf::from(text()), ..device.clone() }),
            _ => {}
        }
    }
    ports
}

#[cfg(test)]
mod tests {
    use super::*;

    fn port(path: &str, usb: Option<(u16, u16)>, product: Option<&str>, serial: Option<&str>) -> UsbPort {
        UsbPort {
            path: path.into(),
            usb,
            vendor: None,
            product: product.map(str::to_owned),
            serial: serial.map(str::to_owned),
        }
    }

    #[test]
    fn only_ports_that_may_be_a_board_are_chosen() {
        let ports = [
            // A Bluetooth port and a built-in one: no USB numbers.
            port("/dev/cu.Bluetooth-Incoming-Port", None, None, None),
            port("COM1", None, None, None),
            // A printer on an Arduino, one on a CH340, a modem.
            port("COM7", Some((0x2341, 0x0042)), None, None),
            port("/dev/cu.usbserial-1420", Some((0x1A86, 0x7523)), Some("USB Serial"), None),
            port("/dev/cu.usbmodem5", Some((0x12D1, 0x1506)), Some("HUAWEI Mobile"), None),
            // A printer on an STM32, which says what it is.
            port("/dev/cu.usbmodem3", Some((0x0483, 0x5740)), Some("Marlin USB Device"), Some("205A")),
            // Boards: an STM32 one that names itself, an AT32 and an APM32
            // of which the system gives the numbers alone.
            port("/dev/cu.usbmodem2", Some((0x0483, 0x5740)), Some("Betaflight STM32F405"), Some("3068356B3031")),
            port("COM4", Some((0x2E3C, 0x5740)), None, Some("0123")),
            port("COM3", Some((0x314B, 0x5740)), None, None),
        ];
        let boards = plausible_boards(&ports);
        let paths: Vec<_> = boards.iter().map(|b| b.path.to_str().unwrap()).collect();
        assert_eq!(paths, ["/dev/cu.usbmodem2", "COM3", "COM4"]);
        assert_eq!(boards[0].id, "0483:5740:3068356B3031");
        assert_eq!(boards[0].label, "Betaflight STM32F405 3068356B3031 on /dev/cu.usbmodem2");
        // Without a serial number its port is all there is to know it by.
        assert_eq!(boards[1].id, "COM3");
        assert_eq!(boards[2].label, "USB 2e3c:5740 0123 on COM4");
        assert!(plausible_boards(&[]).is_empty());
        // The maker's name saying Betaflight is enough.
        let by_maker = UsbPort { vendor: Some("Betaflight".into()), ..port("p", Some((0x0483, 0x5740)), Some("STM32F405"), None) };
        assert_eq!(plausible_boards(&[by_maker]).len(), 1);
    }

    #[test]
    fn a_linux_board_is_known_by_its_name_under_by_id() {
        let board = board_by_id("/dev/serial/by-id/usb-Betaflight_Betaflight_STM32F405_3068356B3031-if00".into(), Some("ttyACM0")).unwrap();
        assert_eq!(board.id, "usb-Betaflight_Betaflight_STM32F405_3068356B3031-if00");
        assert_eq!(board.label, "Betaflight Betaflight STM32F405 3068356B3031 on ttyACM0");
        assert_eq!(board_by_id("/dev/serial/by-id/usb-Prusa_Research_Original_Prusa_i3_MK3-if00".into(), None), None);
        assert_eq!(board_by_id("/dev/serial/by-id/usb-1a86_USB_Serial-if00-port0".into(), None), None);
    }

    #[test]
    fn windows_ids_are_read() {
        assert_eq!(windows_usb_id("USB\\VID_0483&PID_5740&REV_0200"), Some((0x0483, 0x5740)));
        assert_eq!(windows_usb_id("usb\\vid_2e3c&pid_5740"), Some((0x2E3C, 0x5740)));
        // A Bluetooth port, a built-in one, and rubbish.
        assert_eq!(windows_usb_id("BTHENUM\\{00001101-0000-1000-8000-00805F9B34FB}_VID&0001000F_PID&1200"), None);
        assert_eq!(windows_usb_id("ACPI\\PNP0501"), None);
        assert_eq!(windows_usb_id("USB\\VID_04"), None);
        assert_eq!(windows_serial("USB\\VID_0483&PID_5740\\3068356B3031").as_deref(), Some("3068356B3031"));
        assert_eq!(windows_serial("USB\\VID_0483&PID_5740\\6&2A9E2B2&0&2"), None);
        assert_eq!(windows_serial("ACPI\\PNP0501"), None);
    }

    #[test]
    fn a_macs_listing_gives_each_serial_port_its_usb_device() {
        // As `ioreg -r -c IOUSBHostDevice -l -w 0` prints them, cut short: a
        // board, a hub with a printer behind it, and a mouse.
        let listing = r#"
+-o Betaflight STM32F405@14100000  <class IOUSBHostDevice, id 0x100000a1b, registered, matched, active, busy 0 (5 ms), retain 30>
  | {
  |   "sessionID" = 1234567890
  |   "idProduct" = 22336
  |   "USB Product Name" = "Betaflight STM32F405"
  |   "idVendor" = 1155
  |   "USB Vendor Name" = "Betaflight"
  |   "USB Serial Number" = "3068356B3031"
  | }
  |
  +-o AppleUSBHostCompositeDevice  <class AppleUSBHostCompositeDevice, id 0x100000a20, !registered, !matched, active, busy 0, retain 5>
  |   {
  |     "IOProbeScore" = 50000
  |   }
  |
  +-o IOUSBHostInterface@1  <class IOUSBHostInterface, id 0x100000a22, registered, matched, active, busy 0 (2 ms), retain 8>
    | {
    |   "idProduct" = 99
    |   "idVendor" = 98
    | }
    |
    +-o AppleUSBACMData  <class AppleUSBACMData, id 0x100000a27, registered, matched, active, busy 0 (0 ms), retain 7>
      | {
      |   "IOClass" = "AppleUSBACMData"
      | }
      |
      +-o IOSerialBSDClient  <class IOSerialBSDClient, id 0x100000a2a, registered, matched, active, busy 0 (0 ms), retain 5>
          {
            "IOTTYBaseName" = "usbmodem"
            "IOCalloutDevice" = "/dev/cu.usbmodem0x80000001"
            "IODialinDevice" = "/dev/tty.usbmodem0x80000001"
          }

+-o USB2.0 Hub@14200000  <class IOUSBHostDevice, id 0x100000b00, registered, matched, active, busy 0 (1 ms), retain 20>
  | {
  |   "idProduct" = 1544
  |   "idVendor" = 1507
  |   "USB Product Name" = "USB2.0 Hub"
  | }
  |
  +-o AppleUSB20Hub@14200000  <class AppleUSB20Hub, id 0x100000b05, registered, matched, active, busy 0 (0 ms), retain 10>
    +-o AppleUSB20HubPort@14210000  <class AppleUSB20HubPort, id 0x100000b06, registered, matched, active, busy 0 (0 ms), retain 8>
      +-o Marlin USB Device@14210000  <class IOUSBHostDevice, id 0x100000b10, registered, matched, active, busy 0 (3 ms), retain 30>
        | {
        |   "idProduct" = 22336
        |   "idVendor" = 1155
        |   "USB Product Name" = "Marlin USB Device"
        | }
        |
        +-o IOUSBHostInterface@1  <class IOUSBHostInterface, id 0x100000b14, registered, matched, active, busy 0 (2 ms), retain 8>
          +-o AppleUSBACMData  <class AppleUSBACMData, id 0x100000b17, registered, matched, active, busy 0 (0 ms), retain 7>
            +-o IOSerialBSDClient  <class IOSerialBSDClient, id 0x100000b1a, registered, matched, active, busy 0 (0 ms), retain 5>
                {
                  "IOCalloutDevice" = "/dev/cu.usbmodem142101"
                }

+-o USB Optical Mouse@14300000  <class IOUSBHostDevice, id 0x100000c00, registered, matched, active, busy 0 (1 ms), retain 20>
    {
      "idProduct" = 49271
      "idVendor" = 1133
    }
"#;
        let ports = ports_in_ioreg(listing);
        assert_eq!(ports.len(), 2);
        assert_eq!(ports[0].path, PathBuf::from("/dev/cu.usbmodem0x80000001"));
        assert_eq!(ports[0].usb, Some((0x0483, 0x5740)), "its own numbers, not its interface's");
        assert_eq!(ports[0].product.as_deref(), Some("Betaflight STM32F405"));
        assert_eq!(ports[0].serial.as_deref(), Some("3068356B3031"));
        assert_eq!(ports[1].path, PathBuf::from("/dev/cu.usbmodem142101"));
        assert_eq!(ports[1].product.as_deref(), Some("Marlin USB Device"), "the printer's, not the hub's");
        // Only the board is spoken to.
        let boards = plausible_boards(&ports);
        assert_eq!(boards.len(), 1);
        assert_eq!(boards[0].path, PathBuf::from("/dev/cu.usbmodem0x80000001"));
        assert_eq!(boards[0].id, "0483:5740:3068356B3031");
        assert!(ports_in_ioreg("").is_empty());
    }
}
