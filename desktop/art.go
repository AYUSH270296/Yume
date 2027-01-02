package main

import (
	"os"
	"path/filepath"
)

// ownPicture is where a start picture chosen by the viewer is kept.
func ownPicture(dir string) string {
	for _, e := range []string{".png", ".jpg"} {
		if p := filepath.Join(dir, "start"+e); fileExists(p) {
			return p
		}
	}
	return ""
}

func fileExists(p string) bool { st, err := os.Stat(p); return err == nil && !st.IsDir() }
