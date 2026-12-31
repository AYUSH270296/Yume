package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"sync"
	"time"
)

// MPV talks to the player over its JSON IPC connection.
type MPV struct {
	conn   io.ReadWriteCloser
	mu     sync.Mutex
	nextID int
	wait   map[int]chan reply
	events chan event
	closed chan struct{}
}

type reply struct {
	Error string          `json:"error"`
	Data  json.RawMessage `json:"data"`
}

type event struct {
	Event  string   `json:"event"`
	Args   []string `json:"args"`
	Reason string   `json:"reason"`
}

func newMPV(c io.ReadWriteCloser) *MPV {
	m := &MPV{conn: c, wait: map[int]chan reply{}, events: make(chan event, 256), closed: make(chan struct{})}
	go m.read()
	return m
}

func (m *MPV) read() {
	defer close(m.closed)
	r := bufio.NewReaderSize(m.conn, 1<<16)
	for {
		line, err := r.ReadBytes('\n')
		if err != nil {
			return
		}
		var msg struct {
			event
			reply
			ID *int `json:"request_id"`
		}
		if json.Unmarshal(line, &msg) != nil {
			continue
		}
		if msg.Event != "" {
			select {
			case m.events <- msg.event:
			default:
			}
			continue
		}
		if msg.ID == nil {
			continue
		}
		m.mu.Lock()
		ch := m.wait[*msg.ID]
		delete(m.wait, *msg.ID)
		m.mu.Unlock()
		if ch != nil {
			ch <- msg.reply
		}
	}
}

func (m *MPV) callTimeout(d time.Duration, args ...any) (json.RawMessage, error) {
	ch := make(chan reply, 1)
	m.mu.Lock()
	m.nextID++
	id := m.nextID
	m.wait[id] = ch
	b, _ := json.Marshal(map[string]any{"command": args, "request_id": id, "async": true})
	_, err := m.conn.Write(append(b, '\n'))
	m.mu.Unlock()
	if err != nil {
		return nil, err
	}
	select {
	case r := <-ch:
		if r.Error != "success" {
			return nil, errors.New(r.Error)
		}
		return r.Data, nil
	case <-m.closed:
		return nil, io.EOF
	case <-time.After(d):
		m.mu.Lock()
		delete(m.wait, id)
		m.mu.Unlock()
		return nil, errors.New("player did not answer")
	}
}

func (m *MPV) call(args ...any) error {
	_, err := m.callTimeout(10*time.Second, args...)
	return err
}

func (m *MPV) get(name string, out any) error {
	d, err := m.callTimeout(10*time.Second, "get_property", name)
	if err != nil {
		return err
	}
	return json.Unmarshal(d, out)
}

func (m *MPV) str(name string) string  { var s string; m.get(name, &s); return s }
func (m *MPV) flag(name string) bool   { var b bool; m.get(name, &b); return b }
func (m *MPV) num(name string) float64 { var f float64; m.get(name, &f); return f }
func (m *MPV) set(name string, v any)  { m.call("set_property", name, v) }
func (m *MPV) osd(text string)         { m.call("script-message-to", "yume", "toast", text) }
func (m *MPV) note(text string)        { m.call("script-message-to", "yume", "note", text) }
