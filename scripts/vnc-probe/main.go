// Command vnc-probe opens the sandbox desktop WebSocket by hand and prints the
// RFB greeting the VNC server sends, to prove the relay works end to end
// without a browser. Standard library only.
//
//	go run ./scripts/vnc-probe http://localhost:8080/api/sandboxes/<id>/vnc
package main

import (
	"bufio"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"time"
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: vnc-probe http://HOST[:PORT]/api/sandboxes/ID/vnc")
		os.Exit(2)
	}
	if err := probe(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, "FAIL:", err)
		os.Exit(1)
	}
}

func probe(target string) error {
	u, err := url.Parse(target)
	if err != nil {
		return err
	}
	host := u.Host
	if u.Port() == "" {
		host = net.JoinHostPort(u.Hostname(), "80")
	}
	conn, err := net.DialTimeout("tcp", host, 10*time.Second)
	if err != nil {
		return err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(60 * time.Second))

	key := make([]byte, 16)
	_, _ = rand.Read(key)
	request, _ := http.NewRequest(http.MethodGet, target, nil)
	request.Header = http.Header{
		"Connection":             {"Upgrade"},
		"Upgrade":                {"websocket"},
		"Sec-WebSocket-Version":  {"13"},
		"Sec-WebSocket-Key":      {base64.StdEncoding.EncodeToString(key)},
		"Sec-WebSocket-Protocol": {"binary"},
	}
	if err := request.Write(conn); err != nil {
		return err
	}
	reader := bufio.NewReader(conn)
	response, err := http.ReadResponse(reader, request)
	if err != nil {
		return err
	}
	fmt.Println("handshake:", response.Status)
	if response.StatusCode != http.StatusSwitchingProtocols {
		body, _ := io.ReadAll(io.LimitReader(response.Body, 1024))
		return fmt.Errorf("no upgrade: %s", body)
	}

	// One server frame: FIN/opcode, then a length. Server frames are unmasked.
	header := make([]byte, 2)
	if _, err := io.ReadFull(reader, header); err != nil {
		return err
	}
	length := uint64(header[1] & 0x7f)
	switch length {
	case 126:
		var n uint16
		if err := binary.Read(reader, binary.BigEndian, &n); err != nil {
			return err
		}
		length = uint64(n)
	case 127:
		if err := binary.Read(reader, binary.BigEndian, &length); err != nil {
			return err
		}
	}
	payload := make([]byte, length)
	if _, err := io.ReadFull(reader, payload); err != nil {
		return err
	}
	fmt.Printf("first frame: opcode=%d payload=%q\n", header[0]&0x0f, payload)
	if len(payload) < 3 || string(payload[:3]) != "RFB" {
		return fmt.Errorf("payload is not an RFB greeting")
	}
	fmt.Println("OK: VNC server reached through the kagent controller")
	return nil
}
