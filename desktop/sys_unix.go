//go:build !windows

package main

import (
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
)

const exeSuffix = ""

func hideWindow(*exec.Cmd) {}

// gently lets the player and other programs go first.
func gently(c *exec.Cmd) {
	if nice, err := exec.LookPath("nice"); err == nil {
		c.Args = append([]string{nice, "-n", "5", c.Path}, c.Args[1:]...)
		c.Path = nice
	}
}

func killWithParent() {}

func ipcName(tmp string) string { return filepath.Join(tmp, "ipc") }

func dialIPC(name string) (io.ReadWriteCloser, error) { return net.Dial("unix", name) }

func dataDir() string {
	d, err := os.UserConfigDir() // ~/Library/Application Support on a Mac
	if err != nil {
		d = os.TempDir()
	}
	return filepath.Join(d, "Yume")
}

func tools(appDir string) (string, []string) {
	if runtime.GOOS == "darwin" {
		res := filepath.Join(appDir, "..", "Resources")
		return filepath.Join(res, "mpv.app", "Contents", "MacOS", "mpv"), []string{filepath.Join(res, "whisper-server")}
	}
	return filepath.Join(appDir, "engine", "mpv"), []string{filepath.Join(appDir, "engine", "whisper-gpu"), filepath.Join(appDir, "engine", "whisper-server")}
}

func pickFile() string {
	if runtime.GOOS != "darwin" {
		return ""
	}
	out, err := exec.Command("osascript", "-e", "activate", "-e",
		`POSIX path of (choose file with prompt "Open video or IPTV playlist")`).Output()
	if err != nil {
		return ""
	}
	return strings.TrimSuffix(string(out), "\n")
}

func fatal(msg string) {
	fmt.Fprintln(os.Stderr, msg)
	if runtime.GOOS == "darwin" {
		exec.Command("osascript", "-e", "on run argv", "-e",
			`display alert "Yume" message (item 1 of argv)`, "-e", "end run", msg).Run()
	}
	os.Exit(1)
}

func memoryGB() float64 {
	if runtime.GOOS == "darwin" {
		out, _ := exec.Command("sysctl", "-n", "hw.memsize").Output()
		n, _ := strconv.ParseFloat(strings.TrimSpace(string(out)), 64)
		return n / (1 << 30)
	}
	b, _ := os.ReadFile("/proc/meminfo")
	f := strings.Fields(string(b))
	if len(f) < 2 {
		return 0
	}
	n, _ := strconv.ParseFloat(f[1], 64)
	return n / (1 << 20)
}

func onBattery() bool {
	if runtime.GOOS != "darwin" {
		return false
	}
	out, _ := exec.Command("pmset", "-g", "batt").Output()
	return strings.Contains(string(out), "Battery Power")
}

func brandWindow(int, <-chan struct{}) {}
