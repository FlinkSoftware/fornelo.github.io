#!/bin/sh
# Builds the site's image (Dockerfile) and asks a container of it what a visitor would: a page, a legal page, a
# font, a page that is not there. Checks what comes back — the headers, the caching, the compression, the site's
# own 404 page, the whole site kept out of search engines when WEBSITE_NOINDEX says so — and reads what the
# container logged: what was asked, and nothing about who asked. The container runs the way a cluster would run
# it: read-only root filesystem, only /tmp writable, no capabilities.
#
# Needs docker and curl. Used by .github/workflows/build.yml; run it after changing server/ or the Dockerfile.
#
# Usage: scripts/test-image.sh [image]   (an image that is already built; default: build one from this checkout)
set -eu

cd "$(dirname "$0")/.."
image="${1:-}"
if [ -z "$image" ]; then
  image="fornelo-website-test:$$"
  echo "==> building $image"
  docker build --quiet -t "$image" . > /dev/null
  built=1
fi
name="fornelo-website-test-$$"
work=$(mktemp -d)
cleanup() {
  docker rm -f "$name" > /dev/null 2>&1 || true
  [ -z "${built:-}" ] || docker rmi "$image" > /dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

failed=0
fail() {
  echo "FAIL: $1" >&2
  failed=1
}

# A file named the way a fingerprinted one would be: the site has none yet, and the rule for them has to hold.
echo 'console.log("fingerprinted")' > "$work/app.0123abcd.js"
chmod 0644 "$work/app.0123abcd.js"

# Everything a request below says about its sender starts with this, so one search of the log finds any of it.
mark=5ec2e7

start() { # the value of WEBSITE_NOINDEX
  docker rm -f "$name" > /dev/null 2>&1 || true
  docker run -d --name "$name" -p 127.0.0.1::8080 -e WEBSITE_NOINDEX="$1" \
    --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges \
    -v "$work/app.0123abcd.js:/srv/website/js/app.0123abcd.js:ro" "$image" > /dev/null
  base="http://$(docker port "$name" 8080/tcp | head -n 1)"
  tries=0
  until curl -fsS -o /dev/null "$base/healthz" 2> /dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ]; then
      docker logs "$name" >&2
      echo "the container did not start" >&2
      exit 1
    fi
    sleep 0.2
  done
}

# Asks for a path the way the proxy in front would pass a browser's request on: headers to $work/headers (lower
# case, without carriage returns), the body to $work/body.
ask() { # path, further curl arguments
  path=$1
  shift
  curl -sS -o "$work/body" -D "$work/raw" \
    -H "User-Agent: $mark-browser" -H "Referer: https://$mark-referrer.example/" -H "X-Forwarded-For: 203.0.113.77" \
    -H "Via: 1.1 Caddy" -H "Cookie: session=$mark-cookie" "$@" "$base$path"
  tr -d '\r' < "$work/raw" | tr 'A-Z' 'a-z' > "$work/headers"
}
status() { sed -n '1s/^[^ ]* \([0-9]*\).*/\1/p' "$work/headers"; }
header() { sed -n "s/^$1: //p" "$work/headers" | head -n 1; }
expect_status() { [ "$(status)" = "$1" ] || fail "$2: status $(status), expected $1"; }
expect_header() { # name, value, what
  [ "$(header "$1")" = "$2" ] || fail "$3: $1 is '$(header "$1")', expected '$2'"
}
expect_security_headers() {
  expect_header x-frame-options sameorigin "$1"
  expect_header x-content-type-options nosniff "$1"
  expect_header referrer-policy strict-origin-when-cross-origin "$1"
  expect_header strict-transport-security "max-age=31536000; includesubdomains" "$1"
  case "$(header content-security-policy)" in
    "default-src 'self';"*) ;;
    *) fail "$1: no Content-Security-Policy" ;;
  esac
  [ -z "$(header server | grep '/' || true)" ] || fail "$1: the Server header names a version"
}

# --- The site as it is served for real: indexable ---------------------------------------------------------------
start false

ask /
expect_status 200 "the home page"
expect_header content-type "text/html; charset=utf-8" "the home page"
expect_header cache-control no-cache "the home page"
expect_security_headers "the home page"
[ -z "$(header x-robots-tag)" ] || fail "the home page: X-Robots-Tag '$(header x-robots-tag)' without WEBSITE_NOINDEX"
grep -q '<html lang="nl"' "$work/body" || fail "the home page is not the Dutch home page"

ask /en/
expect_status 200 "the English home page"

ask / --compressed
expect_header content-encoding gzip "the home page, to a browser that takes gzip through a proxy"
expect_header vary accept-encoding "the compressed home page"

for page in /privacy /voorwaarden /herroepingsformulier /veelgestelde-vragen /en/faq; do
  ask "$page"
  expect_status 200 "$page"
  expect_header content-type "text/html; charset=utf-8" "$page"
  expect_header cache-control no-cache "$page"
done

# The addresses as they were until December 2026, which the apps and the mails still link to
ask "/privacy/?from=app"
expect_status 301 "/privacy/ with its old slash"
expect_header location "/privacy?from=app" "/privacy/ with its old slash"
ask /en/faq/
expect_status 301 "/en/faq/ with its old slash"
expect_header location /en/faq "/en/faq/ with its old slash"
ask /no-such-page/
expect_status 404 "a page that is not there, with a slash"

ask /fonts/karla.woff2
expect_status 200 "a font"
expect_header content-type font/woff2 "a font"
expect_header cache-control "public, max-age=86400" "a font"
expect_security_headers "a font"

ask /images/logo-mark.svg
expect_header cache-control "public, max-age=86400" "an image"

ask /js/app.js
expect_header cache-control no-cache "app.js, whose name does not change with its content"

ask /js/app.0123abcd.js
expect_status 200 "a fingerprinted file"
expect_header cache-control "public, max-age=31536000, immutable" "a fingerprinted file"

ask /site.webmanifest
expect_header content-type application/manifest+json "the manifest"

ask /robots.txt
expect_status 200 "robots.txt"
grep -q '^Allow: /' "$work/body" || fail "robots.txt does not allow crawling"

ask /video/scan-nl.mp4 -H "Range: bytes=0-99"
expect_status 206 "a part of a video"

ask "/no-such-page?email=$mark-query@example.com"
expect_status 404 "a page that is not there"
expect_header content-type "text/html; charset=utf-8" "the 404 page"
expect_header cache-control no-cache "the 404 page"
expect_security_headers "the 404 page"
grep -q 'Pagina niet gevonden' "$work/body" || fail "a page that is not there does not get the site's own 404 page"

ask /fonts/no-such-font.woff2
expect_status 404 "a font that is not there"
expect_header cache-control no-cache "a font that is not there"

ask / -X POST -d "name=$mark-form"
expect_status 405 "a POST"

curl -fsS -o /dev/null "$base/healthz"

# --- What the container wrote about all that ---------------------------------------------------------------------
docker logs "$name" > "$work/log" 2>&1
grep '^{' "$work/log" > "$work/access" || true
if grep -q "$mark" "$work/log"; then
  fail "the log names the browser, the referrer, a cookie, a query string or a form: $(grep -m 1 "$mark" "$work/log")"
fi
# Searched without the timestamp, whose colons would pass for an IPv6 address.
sed 's/"@timestamp":"[^"]*",//' "$work/access" > "$work/access-without-time"
if grep -Eq '([0-9]{1,3}\.){3}[0-9]{1,3}|[0-9a-f]*:[0-9a-f]*:[0-9a-f:]+' "$work/access-without-time"; then
  fail "the access log holds an address: $(grep -Em 1 '([0-9]{1,3}\.){3}[0-9]{1,3}|[0-9a-f]*:[0-9a-f]*:[0-9a-f:]+' "$work/access-without-time")"
fi
grep -q '"method":"GET","path":"/privacy","status":200' "$work/access" || fail "the access log does not say /privacy was read"
grep -q '"path":"/no-such-page?\*\*\*","status":404' "$work/access" || fail "the access log does not say which page was not there, with its query string masked"
grep -q '"method":"POST","path":"/","status":405' "$work/access" || fail "the access log does not have the refused POST"
if grep -q '/healthz' "$work/access"; then
  fail "the probe's /healthz is logged"
fi
if grep -Ev '^\{"@timestamp":"[^"]+","log\.level":"info","method":"[A-Z]+","path":"[^"]*","status":[0-9]+,"bytes":[0-9]+,"duration":[0-9.]+\}$' "$work/access" | grep -q .; then
  fail "an access log line has more than time, method, path, status, bytes and duration"
fi
if grep -v '^{' "$work/log" | grep -Ev '^(/docker-entrypoint\.sh|[0-9a-z-]+\.(sh|envsh)): ' | grep -q .; then
  fail "the container wrote something that is neither the entrypoint's nor an access line: $(grep -v '^{' "$work/log" | grep -Ev '^(/docker-entrypoint\.sh|[0-9a-z-]+\.(sh|envsh)): ' | head -n 1)"
fi

# --- A test host: the whole site out of search engines ------------------------------------------------------------
start true
for path in / /privacy /fonts/karla.woff2 /robots.txt /sitemap.xml /no-such-page; do
  ask "$path"
  expect_header x-robots-tag "noindex, nofollow" "$path with WEBSITE_NOINDEX=true"
done
ask /robots.txt
grep -q '^Allow: /' "$work/body" || fail "with WEBSITE_NOINDEX=true robots.txt keeps a crawler from seeing the header"

if [ "$failed" -ne 0 ]; then
  exit 1
fi
echo "the image serves the site, with its headers, its 404 page and a log that names no visitor"
