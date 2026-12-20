//! A flight controller's USB serial port on Windows (`serial.rs` has the
//! Linux one): a COM port opened for this alone, with reads that never wait.

use std::collections::HashMap;
use std::ffi::OsStr;
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use windows_sys::core::GUID;
use windows_sys::Win32::Devices::Communication::{
    ClearCommError, GetCommState, PurgeComm, SetCommState, SetCommTimeouts, COMMTIMEOUTS, COMSTAT, DCB,
    NOPARITY, ONESTOPBIT, PURGE_RXCLEAR, PURGE_TXCLEAR,
};
use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
    SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInfo, SetupDiGetClassDevsW, SetupDiGetDeviceRegistryPropertyW,
    SetupDiOpenDevRegKey, DICS_FLAG_GLOBAL, DIGCF_DEVICEINTERFACE, DIGCF_PRESENT, DIREG_DEV, SPDRP_HARDWAREID,
    SP_DEVINFO_DATA,
};
use windows_sys::Win32::Foundation::{CloseHandle, GENERIC_READ, GENERIC_WRITE, HANDLE, INVALID_HANDLE_VALUE};
use windows_sys::Win32::Storage::FileSystem::{CreateFileW, ReadFile, WriteFile, OPEN_EXISTING};
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegEnumValueW, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_LOCAL_MACHINE, KEY_READ,
};

/// Serial ports (`GUID_DEVINTERFACE_COMPORT`).
const COM_PORTS: GUID = GUID {
    data1: 0x86E0D1E0,
    data2: 0x8089,
    data3: 0x11D0,
    data4: [0x9C, 0xE4, 0x08, 0x00, 0x3E, 0x30, 0x1F, 0x73],
};
/// STM32's USB virtual COM port, which Betaflight boards show as.
const STM_VCP: &str = "VID_0483&PID_5740";

/// One lock for each board, held by whoever has its port open (the
/// receiver bridge while it reads, hardware in the loop while it opens it),
/// so that a board changes hands only once the last holder has let go.
pub(crate) fn board_lock(path: &Path) -> Arc<Mutex<()>> {
    static LOCKS: Mutex<Option<HashMap<PathBuf, Arc<Mutex<()>>>>> = Mutex::new(None);
    LOCKS
        .lock()
        .unwrap()
        .get_or_insert_with(HashMap::new)
        .entry(path.to_owned())
        .or_default()
        .clone()
}

fn wide(s: &str) -> Vec<u16> {
    OsStr::new(s).encode_wide().chain(Some(0)).collect()
}

fn from_wide(w: &[u16]) -> String {
    let end = w.iter().position(|&c| c == 0).unwrap_or(w.len());
    String::from_utf16_lossy(&w[..end])
}

/// The COM ports a Betaflight board may be on: those of STM32 virtual COM
/// ports first (as Betaflight's are), then any other serial port, in
/// case the system does not say whose a port is (whether it is a board is
/// found out by asking it).
pub(crate) fn betaflight_boards() -> Vec<PathBuf> {
    let mut stm = Vec::new();
    // SAFETY: SetupAPI calls with buffers of the sizes given; the device
    // list is destroyed and each key closed.
    unsafe {
        let set = SetupDiGetClassDevsW(&COM_PORTS, std::ptr::null(), std::ptr::null_mut(), DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
        if set as isize != -1 {
            let mut index = 0;
            loop {
                let mut info: SP_DEVINFO_DATA = std::mem::zeroed();
                info.cbSize = std::mem::size_of::<SP_DEVINFO_DATA>() as u32;
                if SetupDiEnumDeviceInfo(set, index, &mut info) == 0 {
                    break;
                }
                index += 1;
                let mut ids = [0u16; 512];
                let ok = SetupDiGetDeviceRegistryPropertyW(
                    set,
                    &info,
                    SPDRP_HARDWAREID,
                    std::ptr::null_mut(),
                    ids.as_mut_ptr().cast(),
                    std::mem::size_of_val(&ids) as u32,
                    std::ptr::null_mut(),
                );
                if ok == 0 || !String::from_utf16_lossy(&ids).to_uppercase().contains(STM_VCP) {
                    continue;
                }
                let key = SetupDiOpenDevRegKey(set, &info, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ);
                if key as isize == -1 {
                    continue;
                }
                let mut name = [0u16; 64];
                let mut size = std::mem::size_of_val(&name) as u32;
                let value = wide("PortName");
                if RegQueryValueExW(key, value.as_ptr(), std::ptr::null(), std::ptr::null_mut(), name.as_mut_ptr().cast(), &mut size) == 0 {
                    stm.push(PathBuf::from(from_wide(&name)));
                }
                RegCloseKey(key);
            }
            SetupDiDestroyDeviceInfoList(set);
        }
    }
    stm.sort();
    let mut others: Vec<PathBuf> = all_ports().into_iter().filter(|p| !stm.contains(p)).collect();
    others.sort();
    stm.extend(others);
    stm
}

/// Every serial port the system lists.
fn all_ports() -> Vec<PathBuf> {
    let mut ports = Vec::new();
    // SAFETY: registry calls with buffers of the sizes given; the key is
    // closed.
    unsafe {
        let mut key: HKEY = std::ptr::null_mut();
        let path = wide("HARDWARE\\DEVICEMAP\\SERIALCOMM");
        if RegOpenKeyExW(HKEY_LOCAL_MACHINE, path.as_ptr(), 0, KEY_READ, &mut key) != 0 {
            return ports;
        }
        for index in 0.. {
            let mut name = [0u16; 256];
            let mut name_len = name.len() as u32;
            let mut data = [0u16; 64];
            let mut data_len = std::mem::size_of_val(&data) as u32;
            let r = RegEnumValueW(
                key,
                index,
                name.as_mut_ptr(),
                &mut name_len,
                std::ptr::null(),
                std::ptr::null_mut(),
                data.as_mut_ptr().cast(),
                &mut data_len,
            );
            if r != 0 {
                break;
            }
            ports.push(PathBuf::from(from_wide(&data)));
        }
        RegCloseKey(key);
    }
    ports
}

/// A COM port opened for this alone.
pub(crate) struct Port {
    handle: HANDLE,
}

// SAFETY: the handle is only used through `&self`, and Windows serial
// handles may be used from any thread.
unsafe impl Send for Port {}

impl Port {
    /// Opened with reads that give up after `wait` (nothing: they never
    /// wait).
    #[allow(dead_code)]
    pub(crate) fn open(path: &Path, wait: Duration) -> Option<Port> {
        Self::open_with(path, wait)
    }

    /// Opened for a loop that must never be held up: reads never wait, and
    /// no one else can open it meanwhile (on Windows a COM port always is).
    pub(crate) fn open_exclusive(path: &Path) -> Option<Port> {
        Self::open_with(path, Duration::ZERO)
    }

    fn open_with(path: &Path, wait: Duration) -> Option<Port> {
        let name = path.to_str()?;
        // COM10 and up need the device path; it does for any.
        let device = if name.starts_with("\\\\") { name.to_owned() } else { format!("\\\\.\\{name}") };
        let device = wide(&device);
        // SAFETY: plain Win32 calls with valid, initialised arguments; every
        // failure is checked and the handle closed on it.
        unsafe {
            let handle = CreateFileW(
                device.as_ptr(),
                GENERIC_READ | GENERIC_WRITE,
                0,
                std::ptr::null(),
                OPEN_EXISTING,
                0,
                std::ptr::null_mut(),
            );
            if handle == INVALID_HANDLE_VALUE {
                return None;
            }
            let port = Port { handle };
            let mut dcb: DCB = std::mem::zeroed();
            dcb.DCBlength = std::mem::size_of::<DCB>() as u32;
            if GetCommState(handle, &mut dcb) == 0 {
                return None;
            }
            dcb.BaudRate = 115_200;
            dcb.ByteSize = 8;
            dcb.Parity = NOPARITY;
            dcb.StopBits = ONESTOPBIT;
            // fBinary (bit 0) on; fDtrControl (bits 4 and 5) enabled: some
            // USB serial stacks send nothing until the host raises DTR; the
            // rest (parity checks, flow control, XON/XOFF) off.
            dcb._bitfield = 1 | (1 << 4);
            if SetCommState(handle, &dcb) == 0 {
                return None;
            }
            // Reads return what has come at once, or after `wait` at most.
            let timeouts = COMMTIMEOUTS {
                ReadIntervalTimeout: u32::MAX,
                ReadTotalTimeoutMultiplier: if wait.is_zero() { 0 } else { u32::MAX },
                ReadTotalTimeoutConstant: wait.as_millis().min(u32::MAX as u128 - 1) as u32,
                WriteTotalTimeoutMultiplier: 0,
                WriteTotalTimeoutConstant: 20,
            };
            if SetCommTimeouts(handle, &timeouts) == 0 {
                return None;
            }
            PurgeComm(handle, PURGE_RXCLEAR | PURGE_TXCLEAR);
            Some(port)
        }
    }

    /// Bytes read into `buf`: none if nothing came in time, `None` if the
    /// port is gone.
    pub(crate) fn read(&self, buf: &mut [u8]) -> Option<usize> {
        let mut n = 0u32;
        // SAFETY: `buf` is valid for `buf.len()` bytes; no overlapped I/O.
        let ok = unsafe { ReadFile(self.handle, buf.as_mut_ptr(), buf.len() as u32, &mut n, std::ptr::null_mut()) };
        (ok != 0).then_some(n as usize)
    }

    /// False if the port is gone.
    pub(crate) fn write(&self, bytes: &[u8]) -> bool {
        self.write_some(bytes).is_some()
    }

    /// How many of `bytes` the port took; `None` if it is gone.
    pub(crate) fn write_some(&self, bytes: &[u8]) -> Option<usize> {
        let mut n = 0u32;
        // SAFETY: `bytes` is valid for `bytes.len()` bytes; no overlapped I/O.
        let ok = unsafe { WriteFile(self.handle, bytes.as_ptr(), bytes.len() as u32, &mut n, std::ptr::null_mut()) };
        (ok != 0).then_some(n as usize)
    }

    /// Whether something comes to be read within `limit`: the driver's
    /// count of bytes waiting, looked at until then.
    pub(crate) fn wait_readable(&self, limit: Duration) -> bool {
        let until = Instant::now() + limit;
        loop {
            let mut errors = 0u32;
            // SAFETY: valid handle and out-pointers.
            let mut stat: COMSTAT = unsafe { std::mem::zeroed() };
            if unsafe { ClearCommError(self.handle, &mut errors, &mut stat) } == 0 {
                return false;
            }
            if stat.cbInQue > 0 {
                return true;
            }
            if Instant::now() >= until {
                return false;
            }
            std::hint::spin_loop();
        }
    }

    /// Everything that arrives within `wait`.
    pub(crate) fn gather(&self, wait: Duration) -> Vec<u8> {
        let until = Instant::now() + wait;
        let mut out = Vec::new();
        let mut buf = [0u8; 512];
        while Instant::now() < until {
            match self.read(&mut buf) {
                Some(0) => std::thread::sleep(Duration::from_micros(500)),
                Some(n) => out.extend_from_slice(&buf[..n]),
                None => break,
            }
        }
        out
    }
}

impl Drop for Port {
    fn drop(&mut self) {
        // SAFETY: the handle is ours and is closed once.
        unsafe {
            CloseHandle(self.handle);
        }
    }
}
