package main

import (
	"context"
	"io"
	"net/http"
	"os"
	"regexp"
	"strings"
	"time"
)

type Channel struct{ Name, Group, URL, UserAgent, Referrer string }

var (
	attrGroup = regexp.MustCompile(`group-title="([^"]*)"`)
	extName   = regexp.MustCompile(`^#EXTINF:(?:[^,"]|"[^"]*")*,`)
)

func parseM3U(text string) []Channel {
	var list []Channel
	var c Channel
	for _, line := range strings.Split(strings.TrimPrefix(text, "\ufeff"), "\n") {
		line = strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(line, "#EXTINF"):
			c.Name = strings.TrimSpace(extName.ReplaceAllString(line, ""))
			if g := attrGroup.FindStringSubmatch(line); g != nil {
				c.Group = g[1]
			}
		case strings.HasPrefix(line, "#EXTGRP:"):
			c.Group = strings.TrimSpace(line[8:])
		case strings.HasPrefix(line, "#EXTVLCOPT:http-user-agent="):
			c.UserAgent = line[len("#EXTVLCOPT:http-user-agent="):]
		case strings.HasPrefix(line, "#EXTVLCOPT:http-referrer="):
			c.Referrer = line[len("#EXTVLCOPT:http-referrer="):]
		case line == "" || strings.HasPrefix(line, "#"):
		default:
			// Only network streams: a downloaded playlist must not open local files.
			if i := strings.Index(line, "://"); i > 0 && !strings.EqualFold(line[:i], "file") {
				c.URL = line
				if c.Name == "" {
					c.Name = line
				}
				if c.Group == "" {
					c.Group = "Other"
				}
				list = append(list, c)
			}
			c = Channel{}
		}
	}
	return list
}

// isChannelList tells an IPTV channel list from the manifest of a single HLS stream.
func isChannelList(t string) bool {
	return strings.Contains(t, "#EXTINF") && !strings.Contains(t, "#EXT-X-TARGETDURATION") && !strings.Contains(t, "#EXT-X-STREAM-INF")
}

func looksRemote(s string) bool {
	l := strings.ToLower(s)
	return strings.HasPrefix(l, "http://") || strings.HasPrefix(l, "https://")
}

// readList returns the text if src is an M3U file or link, and "" for anything else.
func readList(src string) (string, error) {
	var r io.ReadCloser
	if looksRemote(src) {
		ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
		defer cancel()
		req, err := http.NewRequestWithContext(ctx, "GET", src, nil)
		if err != nil {
			return "", err
		}
		req.Header.Set("User-Agent", "VLC/3.0.20 LibVLC/3.0.20")
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			return "", err
		}
		r = resp.Body
	} else {
		f, err := os.Open(src)
		if err != nil {
			return "", err
		}
		r = f
	}
	defer r.Close()
	head := make([]byte, 64)
	n, _ := io.ReadFull(r, head)
	h := strings.TrimSpace(strings.TrimPrefix(string(head[:n]), "\ufeff"))
	if !strings.HasPrefix(h, "#EXT") {
		return "", nil
	}
	rest, err := io.ReadAll(io.LimitReader(r, 100<<20))
	return string(head[:n]) + string(rest), err
}
