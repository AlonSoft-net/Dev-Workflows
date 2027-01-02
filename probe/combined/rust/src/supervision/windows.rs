//! A tree in a job object its root is created in, through PROC_THREAD_ATTRIBUTE_JOB_LIST, so every process it starts is
//! in the job from its first instruction. std::process can't pass the attribute, so the probe calls CreateProcessW.

use super::{Ending, Tree};
use std::ffi::c_void;
use std::os::windows::ffi::OsStrExt;
use std::path::Path;
use std::time::Duration;
use windows_sys::Win32::Foundation::{CloseHandle, FILETIME, HANDLE, WAIT_OBJECT_0};
use windows_sys::Win32::System::JobObjects::{
    CreateJobObjectW, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, JOBOBJECT_BASIC_ACCOUNTING_INFORMATION,
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JobObjectBasicAccountingInformation, JobObjectExtendedLimitInformation,
    QueryInformationJobObject, SetInformationJobObject, TerminateJobObject,
};
use windows_sys::Win32::System::Threading::{
    CreateProcessW, DeleteProcThreadAttributeList, EXTENDED_STARTUPINFO_PRESENT, GetCurrentProcess,
    GetExitCodeProcess, GetProcessTimes, InitializeProcThreadAttributeList, PROC_THREAD_ATTRIBUTE_JOB_LIST,
    PROCESS_INFORMATION, STARTUPINFOEXW, UpdateProcThreadAttribute, WaitForSingleObject,
};

pub struct Job {
    handle: HANDLE,
    process: HANDLE,
}

fn last_error(call: &str) -> String {
    format!("{call}: {}", std::io::Error::last_os_error())
}

fn wide(text: &str) -> Vec<u16> {
    std::ffi::OsStr::new(text).encode_wide().chain(Some(0)).collect()
}

pub fn start(this: &Path) -> Result<Job, String> {
    unsafe {
        let handle = CreateJobObjectW(std::ptr::null(), std::ptr::null());
        if handle.is_null() {
            return Err(last_error("CreateJobObjectW"));
        }
        let mut limits: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if SetInformationJobObject(
            handle,
            JobObjectExtendedLimitInformation,
            (&limits as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
            size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
        ) == 0
        {
            return Err(last_error("SetInformationJobObject"));
        }

        let mut size = 0usize;
        InitializeProcThreadAttributeList(std::ptr::null_mut(), 1, 0, &mut size);
        let mut list = vec![0u8; size];
        if InitializeProcThreadAttributeList(list.as_mut_ptr().cast(), 1, 0, &mut size) == 0 {
            return Err(last_error("InitializeProcThreadAttributeList"));
        }
        let jobs = [handle];
        let updated = UpdateProcThreadAttribute(
            list.as_mut_ptr().cast(),
            0,
            PROC_THREAD_ATTRIBUTE_JOB_LIST as usize,
            jobs.as_ptr().cast::<c_void>(),
            size_of::<HANDLE>(),
            std::ptr::null_mut(),
            std::ptr::null(),
        );
        if updated == 0 {
            let error = last_error("UpdateProcThreadAttribute");
            DeleteProcThreadAttributeList(list.as_mut_ptr().cast());
            return Err(error);
        }

        let mut startup: STARTUPINFOEXW = std::mem::zeroed();
        startup.StartupInfo.cb = size_of::<STARTUPINFOEXW>() as u32;
        startup.lpAttributeList = list.as_mut_ptr().cast();
        let path = this.to_string_lossy();
        let application = wide(&path);
        let mut command_line = wide(&format!("\"{path}\" tree"));
        let mut information: PROCESS_INFORMATION = std::mem::zeroed();
        let created = CreateProcessW(
            application.as_ptr(),
            command_line.as_mut_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            0,
            EXTENDED_STARTUPINFO_PRESENT,
            std::ptr::null(),
            std::ptr::null(),
            &startup.StartupInfo,
            &mut information,
        );
        let error = last_error("CreateProcessW");
        DeleteProcThreadAttributeList(list.as_mut_ptr().cast());
        if created == 0 {
            return Err(error);
        }
        CloseHandle(information.hThread);
        Ok(Job { handle, process: information.hProcess })
    }
}

impl Job {
    fn read(&self) -> Result<(JOBOBJECT_BASIC_ACCOUNTING_INFORMATION, JOBOBJECT_EXTENDED_LIMIT_INFORMATION), String> {
        unsafe {
            let mut accounting: JOBOBJECT_BASIC_ACCOUNTING_INFORMATION = std::mem::zeroed();
            let mut extended: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
            if QueryInformationJobObject(
                self.handle,
                JobObjectBasicAccountingInformation,
                (&mut accounting as *mut JOBOBJECT_BASIC_ACCOUNTING_INFORMATION).cast(),
                size_of::<JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>() as u32,
                std::ptr::null_mut(),
            ) == 0
            {
                return Err(last_error("the job's accounting"));
            }
            if QueryInformationJobObject(
                self.handle,
                JobObjectExtendedLimitInformation,
                (&mut extended as *mut JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
                size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
                std::ptr::null_mut(),
            ) == 0
            {
                return Err(last_error("the job's limits"));
            }
            Ok((accounting, extended))
        }
    }
}

fn hundreds_of_nanoseconds(count: i64) -> Duration {
    Duration::from_nanos(count as u64 * 100)
}

impl Tree for Job {
    /// The job's processor time and its peak committed memory, as the engine's C# runner reads them.
    fn usage(&self) -> Result<(Duration, u64), String> {
        let (accounting, extended) = self.read()?;
        Ok((
            hundreds_of_nanoseconds(accounting.TotalUserTime + accounting.TotalKernelTime),
            extended.PeakJobMemoryUsed as u64,
        ))
    }

    fn stop(&self) -> Result<bool, String> {
        Ok(false)
    }

    fn end(&mut self) -> Result<Ending, String> {
        unsafe {
            if TerminateJobObject(self.handle, 1) == 0 {
                return Err(last_error("TerminateJobObject"));
            }
            let event = WaitForSingleObject(self.process, 5000);
            if event != WAIT_OBJECT_0 {
                return Err(format!("waiting for the tree's root: {event}, {}", std::io::Error::last_os_error()));
            }
            let mut code = 0u32;
            if GetExitCodeProcess(self.process, &mut code) == 0 {
                return Err(last_error("GetExitCodeProcess"));
            }
            let (accounting, extended) = self.read()?;
            Ok(Ending {
                exit_code: code as i32,
                processor: hundreds_of_nanoseconds(accounting.TotalUserTime + accounting.TotalKernelTime),
                peak_memory: extended.PeakJobMemoryUsed as u64,
                reaped_max_rss: None,
            })
        }
    }

    fn remaining(&self) -> Result<usize, String> {
        self.read().map(|(accounting, _)| accounting.ActiveProcesses as usize)
    }

    fn accounting(&self) -> &'static str {
        "job object"
    }
}

pub fn ignore_stop_signal() {}

pub fn own_processor_time() -> Duration {
    let time = |filetime: FILETIME| (u64::from(filetime.dwHighDateTime) << 32) | u64::from(filetime.dwLowDateTime);
    unsafe {
        let zero = FILETIME { dwLowDateTime: 0, dwHighDateTime: 0 };
        let (mut creation, mut exit, mut kernel, mut user) = (zero, zero, zero, zero);
        GetProcessTimes(GetCurrentProcess(), &mut creation, &mut exit, &mut kernel, &mut user);
        Duration::from_nanos((time(kernel) + time(user)) * 100)
    }
}

/// Windows has no group to forward a stop to: the job is ended, as the engine's C# runner ends it.
pub fn stop_by_own_signal(_run: &Job) -> Result<(bool, bool), String> {
    Ok((false, false))
}
