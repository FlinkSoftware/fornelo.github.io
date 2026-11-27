# The site as an image (README.md, "Where it runs"): Jekyll builds it, an unprivileged nginx serves it on port 8080.
# TLS, the host name and the redirect from www are whoever is in front's (Caddy on the compose server); everything
# about the site itself — its headers, caching, compression, its 404 page and what it logs — is in server/.
#
#   docker build -t fornelo/website .
#   docker run --rm -p 8080:8080 fornelo/website         # http://localhost:8080
#
# What is built is what git has: CSS, JavaScript, fonts and images are committed (npm run build), so no Node here.

FROM ruby:3.3-alpine AS build
# eventmachine, http_parser.rb and ffi (Jekyll's livereload and file watcher) have no prebuilt gem in the lock
RUN apk add --no-cache build-base
WORKDIR /site
COPY Gemfile Gemfile.lock ./
RUN bundle config set --local frozen true && bundle install --jobs 4
COPY _config.yml ./
COPY docs docs
COPY scripts/check-self-contained.rb scripts/
# Without a UTF-8 locale Ruby reads the texts as ASCII and the build stops at the first é
ENV LANG=C.UTF-8 JEKYLL_ENV=production
RUN bundle exec jekyll build --destination /out \
 && ruby scripts/check-self-contained.rb /out

FROM nginxinc/nginx-unprivileged:1.30-alpine
# The site's configuration is a template for one setting, WEBSITE_NOINDEX. The image's entrypoint writes it out at
# start — into /tmp, so the container runs on a read-only root filesystem with nothing but /tmp writable.
ENV WEBSITE_NOINDEX=false \
    NGINX_ENVSUBST_FILTER=^WEBSITE_ \
    NGINX_ENVSUBST_OUTPUT_DIR=/tmp
COPY server/nginx.conf /etc/nginx/nginx.conf
COPY server/website.conf.template /etc/nginx/templates/website.conf.template
COPY --from=build /out /srv/website
EXPOSE 8080
# Healthy within a second of starting, so that replacing the container is not a ten-second wait for the first check
HEALTHCHECK --interval=10s --timeout=5s --retries=5 --start-period=10s --start-interval=1s \
  CMD wget -q -O /dev/null http://localhost:8080/healthz || exit 1
