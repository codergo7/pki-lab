{
	"root": "/home/step/certs/root_ca.crt",
	"crt": "/home/step/certs/intermediate_ca.crt",
	"key": "/home/step/secrets/intermediate_ca_key",
	"address": ":9000",
	"dnsNames": ["ca.pki.lab"],
	"logger": { "format": "text" },
	"db": { "type": "badgerv2", "dataSource": "/home/step/db" },
	"crl": { "enabled": true, "generateOnRevoke": true, "cacheDuration": "1h", "idpURL": "https://ca.pki.lab:9000/1.0/crl" },
	"authority": {
		"claims": {
			"minTLSCertDuration": "5m",
			"maxTLSCertDuration": "24h",
			"defaultTLSCertDuration": "${EDGE_CERT_DURATION}"
		},
		"provisioners": [
			{
				"type": "ACME",
				"name": "acme",
				"challenges": ["http-01"],
				"options": { "x509": { "templateFile": "/home/step/templates/edge-leaf.tpl" } }
			}
		]
	},
	"tls": {
		"minVersion": 1.2,
		"maxVersion": 1.3,
		"renegotiation": false
	}
}
