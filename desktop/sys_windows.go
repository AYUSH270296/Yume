package main

import (
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

const exeSuffix = ".exe"

func hideWindow(c *exec.Cmd) {
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
}

// gently lets the player and other programs go first.
func gently(c *exec.Cmd) {
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000 | windows.BELOW_NORMAL_PRIORITY_CLASS}
}

// efficient asks Windows to run a program on the cool cores at a modest speed ("efficiency mode").
func efficient(pid int, on bool) {
	h, err := windows.OpenProcess(0x0200, false, uint32(pid)) // may set information
	if err != nil {
		return
	}
	defer windows.CloseHandle(h)
	s := struct{ version, control, state uint32 }{1, 1, 0} // execution speed
	if on {
		s.state = 1
	}
	setProcessInformation.Call(uintptr(h), 4, uintptr(unsafe.Pointer(&s)), unsafe.Sizeof(s)) // power throttling
}

var setProcessInformation = windows.NewLazySystemDLL("kernel32.dll").NewProc("SetProcessInformation")

// killWithParent makes Windows close the player and speech engine if this app dies.
func killWithParent() {
	job, err := windows.CreateJobObject(nil, nil)
	if err != nil {
		return
	}
	var info windows.JOBOBJECT_EXTENDED_LIMIT_INFORMATION
	info.BasicLimitInformation.LimitFlags = windows.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
	windows.SetInformationJobObject(job, windows.JobObjectExtendedLimitInformation, uintptr(unsafe.Pointer(&info)), uint32(unsafe.Sizeof(info)))
	windows.AssignProcessToJobObject(job, windows.CurrentProcess())
}

func dialIPC(name string) (io.ReadWriteCloser, error) {
	// Overlapped mode lets us read and write the pipe at the same time.
	f, err := os.OpenFile(name, os.O_RDWR|windows.O_FILE_FLAG_OVERLAPPED, 0)
	if err != nil {
		return nil, err
	}
	return pipeConn{f}, nil
}

// pipeConn copes with empty messages, which Go reports as the end of the file.
// A pipe that is really closed keeps reporting the end, so only believe it after a while.
type pipeConn struct{ *os.File }

func (p pipeConn) Read(b []byte) (n int, err error) {
	for i := 0; i < 25; i++ {
		if n, err = p.File.Read(b); n > 0 || err != io.EOF {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	return
}

func dataDir() string {
	d, err := os.UserCacheDir() // %LocalAppData%
	if err != nil {
		d = os.TempDir()
	}
	return filepath.Join(d, "Yume")
}

func tools(appDir string) (string, []string) {
	e := appDir
	return filepath.Join(e, "yume-player.exe"), []string{filepath.Join(e, "whisper-gpu.exe"), filepath.Join(e, "whisper-server.exe"), filepath.Join(e, "whisper-basic.exe")}
}

type openFileName struct {
	size                      uint32
	owner, instance           uintptr
	filter, customFilter      *uint16
	maxCustom, filterIndex    uint32
	file                      *uint16
	maxFile                   uint32
	fileTitle                 *uint16
	maxFileTitle              uint32
	initialDir, title         *uint16
	flags                     uint32
	fileOffset, fileExtension uint16
	defExt                    *uint16
	custData, hook            uintptr
	template                  *uint16
	reserved                  uintptr
	reserved2, flagsEx        uint32
}

func pickFile() string {
	buf := make([]uint16, 32768)
	filter, _ := syscall.UTF16FromString("All files")
	pat, _ := syscall.UTF16FromString("*.*")
	filter = append(append(filter, pat...), 0)
	title, _ := syscall.UTF16PtrFromString("Open video or IPTV playlist")
	owner, _, _ := windows.NewLazySystemDLL("user32.dll").NewProc("GetForegroundWindow").Call()
	o := openFileName{owner: owner, filter: &filter[0], file: &buf[0], maxFile: uint32(len(buf)), title: title, flags: 0x00080000 | 0x1000 | 0x8}
	o.size = uint32(unsafe.Sizeof(o))
	ok, _, _ := windows.NewLazySystemDLL("comdlg32.dll").NewProc("GetOpenFileNameW").Call(uintptr(unsafe.Pointer(&o)))
	if ok == 0 {
		return ""
	}
	return syscall.UTF16ToString(buf)
}

func fatal(msg string) {
	t, _ := syscall.UTF16PtrFromString(msg)
	c, _ := syscall.UTF16PtrFromString("Yume")
	windows.MessageBox(0, t, c, 0x10)
	os.Exit(1)
}

func memoryGB() float64 {
	var m struct {
		length, load                                                       uint32
		total, free, pageTotal, pageFree, virtualTotal, virtualFree, extra uint64
	}
	m.length = uint32(unsafe.Sizeof(m))
	if ok, _, _ := windows.NewLazySystemDLL("kernel32.dll").NewProc("GlobalMemoryStatusEx").Call(uintptr(unsafe.Pointer(&m))); ok == 0 {
		return 0
	}
	return float64(m.total) / (1 << 30)
}

func onBattery() bool {
	var s struct {
		line, flag, percent, saver byte
		left, full                 uint32
	}
	ok, _, _ := windows.NewLazySystemDLL("kernel32.dll").NewProc("GetSystemPowerStatus").Call(uintptr(unsafe.Pointer(&s)))
	return ok != 0 && s.line == 0
}
