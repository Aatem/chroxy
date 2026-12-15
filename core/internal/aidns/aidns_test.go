package aidns

import (
	"context"
	"encoding/binary"
	"io"
	"net"
	"testing"
	"time"
)

func buildTestDNSQuery(id uint16, qname []byte) []byte {
	pkt := make([]byte, 12+len(qname)+4)
	binary.BigEndian.PutUint16(pkt[0:2], id)
	binary.BigEndian.PutUint16(pkt[2:4], 0x0100) // RD=1
	binary.BigEndian.PutUint16(pkt[4:6], 1)      // QDCOUNT=1
	copy(pkt[12:], qname)
	binary.BigEndian.PutUint16(pkt[12+len(qname):14+len(qname)], 1) // QTYPE=A
	binary.BigEndian.PutUint16(pkt[14+len(qname):16+len(qname)], 1) // QCLASS=IN
	return pkt
}

func TestMakeNXDomainReply(t *testing.T) {
	q := buildTestDNSQuery(0x1234, []byte{6, 'c', 'l', 'a', 'u', 'd', 'e', 2, 'a', 'i', 0})
	reply, ok := MakeNXDomainReply(q)
	if !ok {
		t.Fatalf("expected valid NXDOMAIN reply")
	}
	if binary.BigEndian.Uint16(reply[0:2]) != 0x1234 {
		t.Errorf("ID mismatch")
	}
	flags := binary.BigEndian.Uint16(reply[2:4])
	if flags&0x000F != 3 { // RCODE=3 (NXDOMAIN)
		t.Errorf("expected RCODE=3 (NXDOMAIN), got flags=0x%04x", flags)
	}
	if _, ok := MakeNXDomainReply([]byte{1, 2, 3}); ok {
		t.Errorf("expected short packet to fail")
	}
}

func TestServeUDPFallbackAndTCPForward(t *testing.T) {
	// Pick a free port by probing udp4 & tcp4.
	probeLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("probe listen: %v", err)
	}
	listenAddr := probeLn.Addr().String()
	_ = probeLn.Close()

	// Pick a dead upstream address (closed port) to test NXDOMAIN fallback over UDP & TCP.
	deadLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("dead listen: %v", err)
	}
	deadUpstream := deadLn.Addr().String()
	_ = deadLn.Close()

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() {
		done <- Serve(ctx, listenAddr, deadUpstream, 80*time.Millisecond, 80*time.Millisecond)
	}()
	time.Sleep(50 * time.Millisecond)

	q := buildTestDNSQuery(0xABCD, []byte{6, 'c', 'l', 'a', 'u', 'd', 'e', 2, 'a', 'i', 0})

	// 1. UDP NXDOMAIN fallback
	uConn, err := net.DialTimeout("udp4", listenAddr, time.Second)
	if err != nil {
		cancel()
		t.Fatalf("dial udp: %v", err)
	}
	_ = uConn.SetDeadline(time.Now().Add(time.Second))
	if _, err := uConn.Write(q); err != nil {
		t.Fatalf("write udp: %v", err)
	}
	uBuf := make([]byte, 512)
	n, err := uConn.Read(uBuf)
	_ = uConn.Close()
	if err != nil || n < 12 {
		t.Fatalf("read udp reply: n=%d err=%v", n, err)
	}
	if binary.BigEndian.Uint16(uBuf[2:4])&0x000F != 3 {
		t.Errorf("expected UDP NXDOMAIN RCODE=3, got 0x%04x", binary.BigEndian.Uint16(uBuf[2:4]))
	}

	// 2. TCP NXDOMAIN fallback
	tConn, err := net.DialTimeout("tcp4", listenAddr, time.Second)
	if err != nil {
		cancel()
		t.Fatalf("dial tcp: %v", err)
	}
	_ = tConn.SetDeadline(time.Now().Add(time.Second))
	framed := make([]byte, 2+len(q))
	binary.BigEndian.PutUint16(framed[:2], uint16(len(q)))
	copy(framed[2:], q)
	if _, err := tConn.Write(framed); err != nil {
		t.Fatalf("write tcp: %v", err)
	}
	var lenBuf [2]byte
	if _, err := io.ReadFull(tConn, lenBuf[:]); err != nil {
		t.Fatalf("read tcp len: %v", err)
	}
	resp := make([]byte, binary.BigEndian.Uint16(lenBuf[:]))
	if _, err := io.ReadFull(tConn, resp); err != nil {
		t.Fatalf("read tcp body: %v", err)
	}
	_ = tConn.Close()
	if binary.BigEndian.Uint16(resp[2:4])&0x000F != 3 {
		t.Errorf("expected TCP NXDOMAIN RCODE=3, got 0x%04x", binary.BigEndian.Uint16(resp[2:4]))
	}

	cancel()
	if err := <-done; err != nil {
		t.Fatalf("Serve returned error: %v", err)
	}
}

func buildMockNoErrorReply(query []byte) []byte {
	// Echo query with QR=1, RA=1, RCODE=0 (NOERROR), ANCOUNT=1 with fakeip 198.19.0.42.
	out := make([]byte, 0, len(query)+16)
	out = append(out, query...)
	binary.BigEndian.PutUint16(out[2:4], 0x8180)
	binary.BigEndian.PutUint16(out[6:8], 1) // ANCOUNT=1
	// Pointer to QNAME at offset 12, TYPE=A, CLASS=IN, TTL=60, RDLENGTH=4, RDATA=198.19.0.42
	out = append(out, 0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x3C, 0x00, 0x04, 198, 19, 0, 42)
	return out
}

func TestServeForwardsUDPAndTCPToLiveUpstream(t *testing.T) {
	// Start mock UDP+TCP upstream DNS responder on the same port.
	upTCP, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("upstream tcp listen: %v", err)
	}
	defer func() { _ = upTCP.Close() }()
	upstreamAddr := upTCP.Addr().String()

	upUDP, err := net.ListenPacket("udp4", upstreamAddr)
	if err != nil {
		t.Fatalf("upstream udp listen: %v", err)
	}
	defer func() { _ = upUDP.Close() }()

	go func() {
		buf := make([]byte, 4096)
		for {
			n, addr, rerr := upUDP.ReadFrom(buf)
			if rerr != nil {
				return
			}
			_, _ = upUDP.WriteTo(buildMockNoErrorReply(buf[:n]), addr)
		}
	}()
	go func() {
		for {
			c, aerr := upTCP.Accept()
			if aerr != nil {
				return
			}
			go func(conn net.Conn) {
				defer func() { _ = conn.Close() }()
				var lb [2]byte
				if _, err := io.ReadFull(conn, lb[:]); err != nil {
					return
				}
				q := make([]byte, binary.BigEndian.Uint16(lb[:]))
				if _, err := io.ReadFull(conn, q); err != nil {
					return
				}
				rep := buildMockNoErrorReply(q)
				framed, ok := frameTCPDNS(rep)
				if ok {
					_, _ = conn.Write(framed)
				}
			}(c)
		}
	}()

	probeLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("probe listen: %v", err)
	}
	listenAddr := probeLn.Addr().String()
	_ = probeLn.Close()

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() {
		done <- Serve(ctx, listenAddr, upstreamAddr, 500*time.Millisecond, 500*time.Millisecond)
	}()
	time.Sleep(50 * time.Millisecond)

	q := buildTestDNSQuery(0x55AA, []byte{6, 'c', 'l', 'a', 'u', 'd', 'e', 2, 'a', 'i', 0})

	// 1. Live UDP forward -> expect NOERROR (RCODE=0) and 198.19.0.42
	uConn, err := net.DialTimeout("udp4", listenAddr, time.Second)
	if err != nil {
		cancel()
		t.Fatalf("dial udp: %v", err)
	}
	_ = uConn.SetDeadline(time.Now().Add(time.Second))
	if _, err := uConn.Write(q); err != nil {
		t.Fatalf("write udp: %v", err)
	}
	uBuf := make([]byte, 512)
	n, err := uConn.Read(uBuf)
	_ = uConn.Close()
	if err != nil || n < len(q)+16 {
		t.Fatalf("read udp forward reply: n=%d err=%v", n, err)
	}
	if binary.BigEndian.Uint16(uBuf[2:4])&0x000F != 0 {
		t.Errorf("expected UDP NOERROR (0), got flags=0x%04x", binary.BigEndian.Uint16(uBuf[2:4]))
	}
	if uBuf[n-4] != 198 || uBuf[n-3] != 19 || uBuf[n-2] != 0 || uBuf[n-1] != 42 {
		t.Errorf("unexpected UDP forwarded IP: %v", uBuf[n-4:n])
	}

	// 2. Live TCP forward -> expect NOERROR (RCODE=0) and 198.19.0.42
	tConn, err := net.DialTimeout("tcp4", listenAddr, time.Second)
	if err != nil {
		cancel()
		t.Fatalf("dial tcp: %v", err)
	}
	_ = tConn.SetDeadline(time.Now().Add(time.Second))
	framed, _ := frameTCPDNS(q)
	if _, err := tConn.Write(framed); err != nil {
		t.Fatalf("write tcp: %v", err)
	}
	var lenBuf [2]byte
	if _, err := io.ReadFull(tConn, lenBuf[:]); err != nil {
		t.Fatalf("read tcp len: %v", err)
	}
	resp := make([]byte, binary.BigEndian.Uint16(lenBuf[:]))
	if _, err := io.ReadFull(tConn, resp); err != nil {
		t.Fatalf("read tcp body: %v", err)
	}
	_ = tConn.Close()
	if binary.BigEndian.Uint16(resp[2:4])&0x000F != 0 {
		t.Errorf("expected TCP NOERROR (0), got flags=0x%04x", binary.BigEndian.Uint16(resp[2:4]))
	}
	if resp[len(resp)-4] != 198 || resp[len(resp)-3] != 19 || resp[len(resp)-2] != 0 || resp[len(resp)-1] != 42 {
		t.Errorf("unexpected TCP forwarded IP: %v", resp[len(resp)-4:])
	}

	cancel()
	if err := <-done; err != nil {
		t.Fatalf("Serve returned error: %v", err)
	}
}
