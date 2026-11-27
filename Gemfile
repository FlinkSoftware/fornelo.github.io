source "https://rubygems.org"

# Jekyll by itself, at the version the site was written for. Not the github-pages gem: it brings a theme, a feed
# and jekyll-github-metadata, which wants to know the GitHub repository while building — and the site is not on
# GitHub Pages (README.md, "Where it runs").
gem "jekyll", "~> 3.9.5"
# Jekyll 3.9 reads Markdown as GFM and leaves the parser to the site
gem "kramdown-parser-gfm"

group :jekyll_plugins do
  gem "jekyll-seo-tag"
end

# Ruby 3 no longer ships webrick, which `jekyll serve` needs
gem "webrick"
