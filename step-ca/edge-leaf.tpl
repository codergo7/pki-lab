{
	"subject": {{ toJson .Subject }},
	"sans": {{ toJson .SANs }},
	"keyUsage": ["digitalSignature"],
	"extKeyUsage": ["serverAuth"],
	"crlDistributionPoints": ["https://ca.pki.lab:9000/1.0/crl"]
}
