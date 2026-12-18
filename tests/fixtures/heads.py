# SPDX-License-Identifier: Apache-2.0
"""Each case is (name, exact bytes, expected Decision). No socket IO."""

CRLF = b"\r\n"
H = b"Host: localhost:8080"


def head(target=b"/", fields=(H,), verb=b"GET", version=b"HTTP/1.1"):
    request = b" ".join((verb, target, version))
    return CRLF.join((request, *fields, b"", b""))


def padded(size):
    base = head(fields=(H, b"X: "))
    return head(fields=(H, b"X: " + b"a" * (size - len(base))))


def reject(reason):
    return ("Reject", reason)


def echo(value):
    return ("Accept", "Echo", value)


HOME = ("Accept", "Home")
MISS = ("Accept", "Missing")

CASES = [
    ("home", head(), HOME),
    ("style", head(b"/style.css"), ("Accept", "Style")),
    ("logo", head(b"/logo.svg"), ("Accept", "Logo")),
    ("health", head(b"/healthz"), ("Accept", "Health")),
    ("unknown", head(b"/other"), MISS),
    ("host-case", head(fields=(b"hOsT:\tweb.example ",)), HOME),
    ("zero", head(fields=(H, b"content-length: 0\t")), HOME),

    ("empty", head(b"/echo?q="), echo(b"")),
    ("entities", head(b"/echo?q=%26%3C%3E%22%27"), echo(b"&<>\"'")),
    ("plus", head(b"/echo?q=a+b%2Bc"), echo(b"a b+c")),
    ("once", head(b"/echo?q=%253C"), echo(b"%3C")),
    ("utf8", head(b"/echo?q=%C3%A9"), echo(b"\xc3\xa9")),

    ("method", head(verb=b"POST"), reject("BadMethod")),
    ("version", head(version=b"HTTP/1.0"), reject("BadVersion")),
    ("double-space", head(b" /"), reject("BadRequestLine")),
    ("absolute", head(b"http://x/"), reject("BadPath")),
    ("dot", head(b"/a/../b"), reject("BadPath")),
    ("encoded-dot", head(b"/%2e%2e/x"), reject("BadPath")),
    ("backslash", head(b"/a\\b"), reject("BadPath")),

    ("no-query", head(b"/echo"), reject("BadQuery")),
    ("two-values", head(b"/echo?q=a&q=b"), reject("BadQuery")),
    ("short-escape", head(b"/echo?q=%a"), reject("BadQuery")),
    ("nonhex", head(b"/echo?q=%GG"), reject("BadQuery")),
    ("overlong", head(b"/echo?q=%C0%AF"), reject("BadUtf8")),
    ("surrogate", head(b"/echo?q=%ED%A0%80"), reject("BadUtf8")),
    ("nul", head(b"/echo?q=%00"), reject("BadQuery")),

    ("no-host", head(fields=()), reject("MissingHost")),
    ("two-hosts", head(fields=(H, b"HOST: x")), reject("DuplicateHost")),
    ("empty-host", head(fields=(b"Host: ",)), reject("BadHost")),
    ("bad-port", head(fields=(b"Host: x:65536",)), reject("BadHost")),
    ("host-space", head(fields=(b"Host : x",)), reject("BadHeader")),
    ("fold", head(fields=(H, b"\tmore")), reject("BadHeader")),
    ("ctl", head(fields=(H, b"X: \x00")), reject("BadHeader")),

    ("lf", head().replace(CRLF, b"\n"), reject("BadFraming")),
    ("truncated", head()[:-1], reject("BadFraming")),
    ("second", head() + head(), reject("TrailingBytes")),

    ("te", head(fields=(H, b"Transfer-Encoding: chunked")),
     reject("TransferEncoding")),
    ("te-cl", head(fields=(H, b"Content-Length: 0",
                           b"TRANSFER-ENCODING: x")),
     reject("TransferEncoding")),
    ("cl", head(fields=(H, b"Content-Length: 1")),
     reject("BadLength")),
    ("zeros", head(fields=(H, b"Content-Length: 00")),
     reject("BadLength")),
    ("list", head(fields=(H, b"Content-Length: 0,0")),
     reject("BadLength")),
    ("cl-cl", head(fields=(H, b"Content-Length: 0",
                           b"CONTENT-LENGTH: 0")),
     reject("DuplicateLength")),

    ("head-max", padded(8192), HOME),
    ("head-over", padded(8193), reject("HeadTooLarge")),
    ("target-max", head(b"/" + b"a" * 2047), MISS),
    ("target-over", head(b"/" + b"a" * 2048),
     reject("TargetTooLong")),
    ("fields-max", head(fields=(H,) + (b"X: a",) * 31), HOME),
    ("fields-over", head(fields=(H,) + (b"X: a",) * 32),
     reject("TooManyHeaders")),
    ("echo-max", head(b"/echo?q=" + b"%61" * 512),
     echo(b"a" * 512)),
    ("echo-over", head(b"/echo?q=" + b"a" * 513),
     reject("QueryTooLong")),
]
