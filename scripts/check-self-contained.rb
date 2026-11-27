# Fails when the built site would make a visitor's browser ask another host for anything: the privacy statement
# says the fonts, images, videos and scripts come from the site itself, and a browser that fetches from someone
# else hands that party the visitor's address. Run on Jekyll's output by the Dockerfile, so an image of a site
# that does is never built; the Content-Security-Policy in server/website.conf.template is the same rule, told to
# the browser.
#
#   ruby scripts/check-self-contained.rb _site
#
# A link the visitor follows (<a href>) is not a load, and neither are the addresses a page only states: canonical,
# alternate, Open Graph, the structured data. dns-prefetch may name the app, which is ours.
require "yaml"

site_dir = ARGV.fetch(0) { abort "usage: check-self-contained.rb <built site>" }
config = YAML.safe_load(File.read(File.join(__dir__, "..", "_config.yml")))
own_hosts = [config.fetch("url"), config.fetch("app_url")].map { |url| url[%r{\A[a-z]+://([^/]+)}, 1] }

# Attributes whose address the browser fetches by itself.
LOADING_ATTRIBUTES = %w[src srcset poster data action formaction background ping manifest].freeze
STATED_LINKS = %w[canonical alternate].freeze

def external?(address)
  address = address.strip
  address.match?(%r{\A(?:[a-z][a-z0-9+.-]*:)?//}i) && !address.match?(/\A(?:data|blob|about):/i)
end

problems = []
report = ->(file, what) { problems << "#{file}: #{what}" }

Dir.glob(File.join(site_dir, "**", "*")).select { |path| File.file?(path) }.sort.each do |path|
  file = path.delete_prefix(site_dir).delete_prefix("/")
  case File.extname(path)
  when ".html"
    html = File.read(path, encoding: "UTF-8")
    html.scan(/<([a-z][a-z0-9]*)\b([^>]*)>/im) do |tag, attributes|
      tag = tag.downcase
      next if tag == "a"

      values = attributes.scan(/([a-z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/im)
                         .to_h { |name, *value| [name.downcase, value.compact.first.to_s] }
      LOADING_ATTRIBUTES.each do |name|
        # srcset is a list of "address width"; one external entry is enough
        values[name].to_s.split(",").each do |entry|
          report.call(file, "<#{tag} #{name}> loads #{entry.strip}") if external?(entry)
        end
      end
      next unless tag == "link" && values["href"] && external?(values["href"])

      rel = values["rel"].to_s.downcase.split
      next if (rel - STATED_LINKS).empty? && !rel.empty?
      next if rel == ["dns-prefetch"] && own_hosts.include?(values["href"][%r{//([^/]+)}, 1])

      report.call(file, "<link rel=\"#{values['rel']}\"> loads #{values['href']}")
    end
    html.scan(/<style\b[^>]*>(.*?)<\/style>/im).flatten.each do |css|
      css.scan(/url\(\s*["']?([^"')]+)/i).flatten.each { |address| report.call(file, "inline CSS loads #{address}") if external?(address) }
      report.call(file, "inline CSS imports a stylesheet") if css.match?(/@import/i)
    end
  when ".css"
    css = File.read(path, encoding: "UTF-8")
    css.scan(/url\(\s*["']?([^"')]+)/i).flatten.each { |address| report.call(file, "loads #{address}") if external?(address) }
    report.call(file, "imports a stylesheet") if css.match?(/@import/i)
  when ".js"
    script = File.read(path, encoding: "UTF-8")
    script.scan(%r{["'`]((?:https?:|wss?:)?//[^"'`\s]+)}i).flatten.each { |address| report.call(file, "names #{address}") }
    %w[fetch( XMLHttpRequest sendBeacon WebSocket EventSource importScripts].each do |call|
      report.call(file, "uses #{call.delete('(')}") if script.include?(call)
    end
  end
end

abort "The built site is not self-contained:\n  #{problems.join("\n  ")}" unless problems.empty?
puts "self-contained: nothing in #{site_dir} is loaded from another host"
