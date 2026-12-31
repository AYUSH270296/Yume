package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// The server behaves like Hugging Face: a redirect with the checksum, then ranges. It also breaks now and then.
func TestDownload(t *testing.T) {
	data := make([]byte, 5*chunkSize+12345)
	rand.New(rand.NewSource(1)).Read(data)
	sum := sha256.Sum256(data)
	var served, calls atomic.Int64
	good := true
	mux := http.NewServeMux()
	mux.HandleFunc("/m", func(w http.ResponseWriter, r *http.Request) {
		tag := hex.EncodeToString(sum[:])
		if !good {
			tag = strings.Repeat("0", 64)
		}
		w.Header().Set("X-Linked-Etag", `"`+tag+`"`)
		http.Redirect(w, r, "/s", http.StatusFound)
	})
	mux.HandleFunc("/s", func(w http.ResponseWriter, r *http.Request) {
		if calls.Add(1) == 3 {
			http.Error(w, "busy", http.StatusServiceUnavailable)
			return
		}
		rec := httptest.NewRecorder()
		http.ServeContent(rec, r, "", time.Time{}, bytes.NewReader(data))
		served.Add(int64(rec.Body.Len()))
		for k, v := range rec.Header() {
			w.Header()[k] = v
		}
		w.WriteHeader(rec.Code)
		b := rec.Body.Bytes()
		for i := 0; i < len(b); i += 1 << 20 { // about 100 MB a second
			w.Write(b[i:min(i+1<<20, len(b))])
			time.Sleep(10 * time.Millisecond)
		}
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()
	dst := filepath.Join(t.TempDir(), "model.bin")

	ctx, cancel := context.WithCancel(context.Background())
	err := fetchFile(ctx, srv.URL+"/m", dst, func(p int) {
		if p >= 75 {
			cancel() // the viewer changes the channel
		}
	})
	if err == nil {
		t.Fatal("should have been interrupted")
	}
	served.Store(0)
	first := -1
	if err := fetchFile(context.Background(), srv.URL+"/m", dst, func(p int) {
		if first < 0 {
			first = p
		}
	}); err != nil {
		t.Fatal(err)
	}
	t.Logf("went on at %d%%, fetched %d of %d bytes", first, served.Load(), len(data))
	if first < 20 || served.Load() >= int64(len(data)) {
		t.Error("started from the beginning again")
	}
	if b, _ := os.ReadFile(dst); !bytes.Equal(b, data) {
		t.Error("the file is wrong")
	}
	if _, err := os.Stat(dst + ".part.done"); err == nil {
		t.Error("left something behind")
	}

	os.Remove(dst)
	good = false
	if err := fetchFile(context.Background(), srv.URL+"/m", dst, func(int) {}); err == nil || !strings.Contains(err.Error(), "damaged") {
		t.Error("accepted a damaged file:", err)
	}
	if _, err := os.Stat(dst); err == nil {
		t.Error("kept a damaged file")
	}
}
