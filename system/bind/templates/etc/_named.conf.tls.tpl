tls private-dns-tls {
    cert-file "/etc/bind/certs/tls.crt";
    key-file  "/etc/bind/certs/tls.key";
    ca-file   "/etc/bind/certs/ca.crt";    // verify CoreDNS client cert (mTLS)
};
