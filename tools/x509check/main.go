// x509check verifies a certificate chain with Go's crypto/x509, the library that
// kube-apiserver, cert-manager and istiod use. The lab runs it next to
// `openssl verify` to show where the two libraries agree (and where they do not).
//
//	x509check -roots root.crt [-inter a.crt,b.crt] [-usage server|client|any] [-dns name] leaf.crt
//
// Exit 0 and "OK <chain>" when the chain verifies, exit 1 and "FAIL <error>" otherwise.
package main

import (
	"crypto/x509"
	"encoding/pem"
	"flag"
	"fmt"
	"os"
	"strings"
)

func load(path string) ([]*x509.Certificate, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var certs []*x509.Certificate
	for {
		var block *pem.Block
		block, data = pem.Decode(data)
		if block == nil {
			break
		}
		if block.Type != "CERTIFICATE" {
			continue
		}
		c, err := x509.ParseCertificate(block.Bytes)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", path, err)
		}
		certs = append(certs, c)
	}
	if len(certs) == 0 {
		return nil, fmt.Errorf("%s: no certificate found", path)
	}
	return certs, nil
}

func main() {
	roots := flag.String("roots", "", "PEM file with the trust anchors (any CA cert placed here is trusted as an anchor)")
	inter := flag.String("inter", "", "comma-separated PEM files with intermediates (untrusted, used for path building)")
	usage := flag.String("usage", "any", "required EKU: server, client or any")
	dns := flag.String("dns", "", "optional hostname to check against the SANs")
	flag.Parse()
	if *roots == "" || flag.NArg() != 1 {
		fmt.Fprintln(os.Stderr, "usage: x509check -roots root.crt [-inter a.crt,b.crt] [-usage server|client|any] [-dns name] leaf.crt")
		os.Exit(2)
	}
	fail := func(err error) {
		fmt.Println("FAIL", err)
		os.Exit(1)
	}

	opts := x509.VerifyOptions{Roots: x509.NewCertPool(), Intermediates: x509.NewCertPool(), DNSName: *dns}
	rc, err := load(*roots)
	if err != nil {
		fail(err)
	}
	for _, c := range rc {
		opts.Roots.AddCert(c)
	}
	if *inter != "" {
		for _, p := range strings.Split(*inter, ",") {
			ic, err := load(p)
			if err != nil {
				fail(err)
			}
			for _, c := range ic {
				opts.Intermediates.AddCert(c)
			}
		}
	}
	switch *usage {
	case "server":
		opts.KeyUsages = []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}
	case "client":
		opts.KeyUsages = []x509.ExtKeyUsage{x509.ExtKeyUsageClientAuth}
	case "any":
		opts.KeyUsages = []x509.ExtKeyUsage{x509.ExtKeyUsageAny}
	default:
		fail(fmt.Errorf("unknown -usage %q", *usage))
	}

	leaf, err := load(flag.Arg(0))
	if err != nil {
		fail(err)
	}
	// Extra certs in the leaf file (a "fullchain") are offered as intermediates, like a TLS server does.
	for _, c := range leaf[1:] {
		opts.Intermediates.AddCert(c)
	}
	chains, err := leaf[0].Verify(opts)
	if err != nil {
		fail(err)
	}
	var names []string
	for _, c := range chains[0] {
		names = append(names, c.Subject.CommonName)
	}
	fmt.Println("OK", strings.Join(names, " -> "))
}
