package aidns

import (
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"sync"
	"time"
)

// MakeNXDomainReply builds an RFC 1035 NXDOMAIN reply echoing the single question.
func MakeNXDomainReply(packet []byte) ([]byte, bool) {
	if len(packet) < 12 {
		return nil, false
	}
	qdCount := binary.BigEndian.Uint16(packet[4:6])
	flags := binary.BigEndian.Uint16(packet[2:4])
	if qdCount != 1 || (flags&0x8000) != 0 {
		return nil, false
	}
	idx := 12
	for idx < len(packet) && packet[idx] != 0 {
		labelLen := int(packet[idx])
		if labelLen > 63 {
			return nil, false
		}
		idx += labelLen + 1
	}
	end := idx + 5
	if end < 12 || end > len(packet) {
		return nil, false
	}
	rd := flags & 0x0100
	rFlags := uint16(0x8483) | rd
	out := make([]byte, 12, end)
	out[0], out[1] = packet[0], packet[1]
	binary.BigEndian.PutUint16(out[2:4], rFlags)
	binary.BigEndian.PutUint16(out[4:6], 1)
	out = append(out, packet[12:end]...) // #nosec G602 -- bounded by 12 <= end <= len(packet)
	return out, true
}

func forwardUDP(upstream string, query []byte, timeout time.Duration) ([]byte, bool) {
	conn, err := net.DialTimeout("udp4", upstream, timeout)
	if err != nil {
		return nil, false
	}
	defer func() { _ = conn.Close() }()
	_ = conn.SetDeadline(time.Now().Add(timeout))
	if _, err := conn.Write(query); err != nil {
		return nil, false
	}
	buf := make([]byte, 4096)
	n, err := conn.Read(buf)
	if err != nil || n < 12 {
		return nil, false
	}
	return buf[:n], true
}

func frameTCPDNS(msg []byte) ([]byte, bool) {
	n := len(msg)
	if n < 12 || n > 65535 {
		return nil, false
	}
	framed := make([]byte, 2+n)
	framed[0] = byte((n >> 8) & 0xFF) // #nosec G115 -- n is bounded to [12, 65535]
	framed[1] = byte(n & 0xFF)        // #nosec G115 -- n is bounded to [12, 65535]
	copy(framed[2:], msg)
	return framed, true
}

func forwardTCP(upstream string, query []byte, timeout time.Duration) ([]byte, bool) {
	framed, ok := frameTCPDNS(query)
	if !ok {
		return nil, false
	}
	conn, err := net.DialTimeout("tcp4", upstream, timeout)
	if err != nil {
		return nil, false
	}
	defer func() { _ = conn.Close() }()
	_ = conn.SetDeadline(time.Now().Add(timeout))
	if _, err := conn.Write(framed); err != nil {
		return nil, false
	}
	var lenBuf [2]byte
	if _, err := io.ReadFull(conn, lenBuf[:]); err != nil {
		return nil, false
	}
	respLen := int(binary.BigEndian.Uint16(lenBuf[:]))
	if respLen < 12 || respLen > 65535 {
		return nil, false
	}
	resp := make([]byte, respLen)
	if _, err := io.ReadFull(conn, resp); err != nil {
		return nil, false
	}
	return resp, true
}

// Serve runs the AI Kill-Switch DNS forwarder on UDP and TCP until ctx is canceled.
// If the upstream fails to respond within timeout, clients receive NXDOMAIN.
func Serve(ctx context.Context, listenAddr, upstreamAddr string, udpTimeout, tcpTimeout time.Duration) error {
	if udpTimeout <= 0 {
		udpTimeout = 750 * time.Millisecond
	}
	if tcpTimeout <= 0 {
		tcpTimeout = 1500 * time.Millisecond
	}

	udpConn, err := net.ListenPacket("udp4", listenAddr)
	if err != nil {
		return fmt.Errorf("не удалось открыть UDP %s: %w", listenAddr, err)
	}
	tcpLn, err := net.Listen("tcp4", listenAddr)
	if err != nil {
		_ = udpConn.Close()
		return fmt.Errorf("не удалось открыть TCP %s: %w", listenAddr, err)
	}

	go func() {
		<-ctx.Done()
		_ = udpConn.Close()
		_ = tcpLn.Close()
	}()

	var wg sync.WaitGroup
	udpSem := make(chan struct{}, 32)
	tcpSem := make(chan struct{}, 32)
	tcpClientDeadline := tcpTimeout + 500*time.Millisecond
	if tcpClientDeadline < 2*time.Second {
		tcpClientDeadline = 2 * time.Second
	}

	wg.Add(1)
	go func() {
		defer wg.Done()
		buf := make([]byte, 4096)
		for {
			n, addr, rerr := udpConn.ReadFrom(buf)
			if rerr != nil {
				return
			}
			if n < 12 {
				continue
			}
			query := append([]byte(nil), buf[:n]...)
			select {
			case udpSem <- struct{}{}:
			case <-ctx.Done():
				return
			}
			wg.Add(1)
			go func(q []byte, client net.Addr) {
				defer wg.Done()
				defer func() { <-udpSem }()
				deny, ok := MakeNXDomainReply(q)
				if !ok {
					return
				}
				reply, fwdOk := forwardUDP(upstreamAddr, q, udpTimeout)
				if !fwdOk {
					reply = deny
				}
				_, _ = udpConn.WriteTo(reply, client)
			}(query, addr)
		}
	}()

	wg.Add(1)
	go func() {
		defer wg.Done()
		for {
			c, aerr := tcpLn.Accept()
			if aerr != nil {
				return
			}
			select {
			case tcpSem <- struct{}{}:
			case <-ctx.Done():
				_ = c.Close()
				return
			}
			wg.Add(1)
			go func(conn net.Conn) {
				defer wg.Done()
				defer func() { <-tcpSem }()
				defer func() { _ = conn.Close() }()
				_ = conn.SetDeadline(time.Now().Add(tcpClientDeadline))
				var lenBuf [2]byte
				if _, err := io.ReadFull(conn, lenBuf[:]); err != nil {
					return
				}
				msgLen := int(binary.BigEndian.Uint16(lenBuf[:]))
				if msgLen < 12 || msgLen > 65535 {
					return
				}
				q := make([]byte, msgLen)
				if _, err := io.ReadFull(conn, q); err != nil {
					return
				}
				deny, ok := MakeNXDomainReply(q)
				if !ok {
					return
				}
				reply, fwdOk := forwardTCP(upstreamAddr, q, tcpTimeout)
				if !fwdOk {
					reply = deny
				}
				framed, ok := frameTCPDNS(reply)
				if !ok {
					return
				}
				_, _ = conn.Write(framed)
			}(c)
		}
	}()

	wg.Wait()
	return nil
}
