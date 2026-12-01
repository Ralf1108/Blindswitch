module github.com/Ralf1108/Blindswitch

go 1.27

// The oldest Go that builds the relay without known security holes (net/http, crypto/x509):
// an older local Go downloads at least this one. CI and release take the newest 1.27.x.
toolchain go1.27.4

require github.com/coder/websocket v1.8.15
