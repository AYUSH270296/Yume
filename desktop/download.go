package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	chunkSize = 8 << 20
	streams   = 4 // several connections are often much faster than one
)

var downloading sync.Map // one download per file at a time

// download fetches a model in pieces. When it is interrupted, for example by another channel, a lost
// connection or closing the app, it goes on later from where it was.
func download(ctx context.Context, dir, file string, progress func(int)) error {
	if file == japaneseModel {
		return downloadJapanese(ctx, dir, progress)
	}
	return fetchFile(ctx, modelURL+file, filepath.Join(dir, file), progress)
}

func fetchFile(ctx context.Context, url, dst string, progress func(int)) error {
	lock, _ := downloading.LoadOrStore(dst, &sync.Mutex{})
	lock.(*sync.Mutex).Lock()
	defer lock.(*sync.Mutex).Unlock()
	if _, err := os.Stat(dst); err == nil {
		return nil
	}
	// The first answer (before the redirect to storage) carries the official SHA-256.
	want := ""
	client := &http.Client{CheckRedirect: func(r *http.Request, _ []*http.Request) error {
		if r.Response != nil {
			if e := strings.Trim(r.Response.Header.Get("X-Linked-Etag"), `"`); len(e) == 64 {
				want = e
			}
		}
		return nil
	}}
	req, _ := http.NewRequestWithContext(ctx, "GET", url, nil)
	req.Header.Set("Range", "bytes=0-0")
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	resp.Body.Close()
	_, total, _ := strings.Cut(resp.Header.Get("Content-Range"), "/")
	size, _ := strconv.ParseInt(total, 10, 64)
	if resp.StatusCode != http.StatusPartialContent || size <= 0 {
		return fmt.Errorf("download server said %s", resp.Status)
	}

	// name.part holds the data, name.part.done one mark for each finished piece.
	part, marks := dst+".part", dst+".part.done"
	count := int((size + chunkSize - 1) / chunkSize)
	stamp := fmt.Sprintf("%s %d\n", want, size)
	done := make([]byte, count)
	if b, err := os.ReadFile(marks); err == nil && len(b) == len(stamp)+count && string(b[:len(stamp)]) == stamp {
		copy(done, b[len(stamp):])
	} else {
		os.Remove(part)
	}
	f, err := os.OpenFile(part, os.O_RDWR|os.O_CREATE, 0o644)
	if err != nil {
		return err
	}
	defer f.Close()
	if err := f.Truncate(size); err != nil {
		return err
	}

	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	var mu sync.Mutex
	var failed error
	var have int64
	length := func(i int) int64 { return min(chunkSize, size-int64(i)*chunkSize) }
	todo := make(chan int, count)
	for i, d := range done {
		if d == 1 {
			have += length(i)
		} else {
			todo <- i
		}
	}
	close(todo)
	last := -1
	add := func(n int64) { // with the lock held
		have += n
		if p := int(have * 100 / size); p != last {
			last = p
			progress(p)
		}
	}
	mu.Lock()
	add(0)
	mu.Unlock()
	piece := func(i int) error {
		var got int64
		err := func() error {
			ctx, stop := context.WithCancel(ctx)
			defer stop()
			idle := time.AfterFunc(30*time.Second, stop) // a dead connection must not hold things up
			defer idle.Stop()
			req, _ := http.NewRequestWithContext(ctx, "GET", url, nil)
			from := int64(i) * chunkSize
			req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", from, from+length(i)-1))
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				return err
			}
			defer resp.Body.Close()
			if resp.StatusCode != http.StatusPartialContent {
				return fmt.Errorf("download server said %s", resp.Status)
			}
			buf := make([]byte, 128<<10)
			for got < length(i) {
				n, err := resp.Body.Read(buf[:min(int64(len(buf)), length(i)-got)])
				if n > 0 {
					idle.Reset(30 * time.Second)
					if _, err := f.WriteAt(buf[:n], from+got); err != nil {
						return err
					}
					got += int64(n)
					mu.Lock()
					add(int64(n))
					mu.Unlock()
				}
				if err != nil && got < length(i) {
					return err
				}
			}
			return nil
		}()
		mu.Lock()
		defer mu.Unlock()
		if err != nil {
			add(-got)
			return err
		}
		done[i] = 1
		return os.WriteFile(marks, append([]byte(stamp), done...), 0o644)
	}
	var wg sync.WaitGroup
	for range streams {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range todo {
				var err error
				for try := range 6 {
					if err = piece(i); err == nil || ctx.Err() != nil {
						break
					}
					select {
					case <-ctx.Done():
					case <-time.After(time.Duration(try+1) * 2 * time.Second):
					}
				}
				if err != nil {
					mu.Lock()
					if failed == nil {
						failed = err
					}
					mu.Unlock()
					cancel()
					return
				}
			}
		}()
	}
	wg.Wait()
	if failed != nil {
		return failed
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if want != "" {
		h := sha256.New()
		if _, err := io.Copy(h, io.NewSectionReader(f, 0, size)); err != nil {
			return err
		}
		if hex.EncodeToString(h.Sum(nil)) != want {
			f.Close()
			os.Remove(part)
			os.Remove(marks)
			return errors.New("the download was damaged, please try again")
		}
	}
	if err := f.Close(); err != nil {
		return err
	}
	if err := os.Rename(part, dst); err != nil {
		return err
	}
	os.Remove(marks)
	return nil
}

func (a *App) have(model string) bool {
	if model == japaneseModel {
		return haveJapanese(a.models)
	}
	_, err := os.Stat(filepath.Join(a.models, model))
	return err == nil
}

// fetchLoop gets the speech model on its own, from the moment Yume opens. It does not care what is
// playing, or whether anything is, and it goes on after a lost connection.
func (a *App) fetchLoop() {
	ctx, cancel := context.WithCancel(context.Background())
	go func() { <-a.quit; cancel() }()
	for ctx.Err() == nil {
		a.mu.Lock()
		on := a.cfg.Subs
		a.mu.Unlock()
		model := a.modelFor(false)
		if !on || a.have(model) {
			select {
			case <-ctx.Done():
			case <-time.After(time.Second):
			}
			continue
		}
		size := ""
		for _, m := range models {
			if m.File == model {
				size, _, _ = strings.Cut(m.Label[strings.Index(m.Label, "- ")+2:], ",")
			}
		}
		shown := -10
		err := download(ctx, a.models, model, func(p int) {
			text := fmt.Sprintf("Getting the speech model: %d%% of %s", p, size)
			a.mpv.call("script-message-to", "yume", "fetch", text+" (one time only)")
			if p/10 != shown/10 { // over a video, only now and then
				shown = p
				a.mpv.call("script-message-to", "yume", "fetching", text+". You can watch meanwhile; subtitles follow.")
			}
		})
		a.mpv.call("script-message-to", "yume", "fetch", "")
		if err != nil && ctx.Err() == nil {
			fmt.Fprintln(a.log, "model:", err)
			a.mpv.call("script-message-to", "yume", "fetch", "The speech model could not be downloaded yet. Trying again... ("+err.Error()+")")
			select {
			case <-ctx.Done():
			case <-time.After(15 * time.Second):
			}
		} else if err == nil {
			fmt.Fprintln(a.log, "model is here:", model)
		}
	}
}
