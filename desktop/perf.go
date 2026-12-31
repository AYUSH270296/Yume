package main

import (
	"fmt"
	"path/filepath"
	"runtime"
	"strings"

	"golang.org/x/sys/cpu"
)

// Yume fits itself to the computer. What it finds out at the start is kept here; how fast the
// graphics card and processor really are is measured with the first subtitles (see startBest).
type machine struct {
	ram      float64 // gigabytes
	cores    int
	modern   bool // processor has AVX2, as nearly all since 2013
	portable bool // running on battery at the start
}

func (m machine) String() string {
	return fmt.Sprintf("%.1f GB memory, %d threads, AVX2 %v, battery %v", m.ram, m.cores, m.modern, m.portable)
}

func look() machine {
	return machine{ram: memoryGB(), cores: runtime.NumCPU(), modern: cpu.X86.HasAVX2 && cpu.X86.HasFMA && cpu.X86.HasBMI2, portable: onBattery()}
}

var powers = [][2]string{
	{"auto", "Automatic - fits this computer"},
	{"light", "Light - cool and quiet, for older computers and battery"},
	{"balanced", "Balanced"},
	{"max", "Maximum - best quality, uses everything"},
}

// power is the level in use: light, balanced or max. Call it with the lock held.
func (a *App) power() string {
	if a.cfg.Power != "auto" {
		return a.cfg.Power
	}
	if a.pc.ram < 5 || a.pc.cores <= 2 || !a.pc.modern || a.battery {
		return "light"
	}
	return "balanced"
}

// ahead is how many seconds of subtitles are prepared before the engine rests. Making hours of
// them in one go would only heat the computer.
func (a *App) ahead() float64 {
	switch a.power() {
	case "light":
		return 4 * 60
	case "max":
		return 1e9
	}
	return 15 * 60
}

// threads leaves room for the player and everything else that is running.
func (a *App) threads() int {
	n := a.pc.cores / 2
	switch a.power() {
	case "light":
		n = max(a.pc.cores/3, min(a.pc.cores/2, 2))
	case "max":
		n = a.pc.cores * 3 / 4
	}
	if runtime.GOOS == "darwin" { // there the processor makes the subtitles, and often draws the video as well
		n = min(n, a.pc.cores*3/8)
	}
	return max(1, min(n, 10))
}

// roomFor tells whether a model fits in memory without pushing other programs out.
func (a *App) roomFor(model string) bool {
	need := map[string]float64{fastModel: 1.5, smallModel: 3.5, goodModel: 5.5, bestModel: 11}[model]
	return a.pc.ram == 0 || a.pc.ram >= need
}

// usable leaves out engines that this processor cannot run.
func (a *App) usable(engine string) bool {
	basic := strings.Contains(filepath.Base(engine), "basic")
	return basic != a.pc.modern
}
