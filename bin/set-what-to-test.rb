#!/usr/bin/env ruby
# Sets What to Test on a TestFlight build once App Store Connect has processed it.
# Usage: set-what-to-test.rb <bundle-id> <version> <build-number> < notes
# Needs APPLE_API_KEY, APPLE_API_ISSUER and APPLE_API_KEY_PATH. Waits up to WAIT_MINUTES (30).
require "json"
require "net/http"
require "openssl"
require "base64"

bundle_id, version, build_number = ARGV
notes = $stdin.read.strip
abort "usage: set-what-to-test.rb <bundle-id> <version> <build-number> < notes" unless build_number
abort "no notes" if notes.empty?

def b64(s) = Base64.urlsafe_encode64(s, padding: false)

def token
  key = OpenSSL::PKey::EC.new(File.read(ENV.fetch("APPLE_API_KEY_PATH")))
  head = b64({ alg: "ES256", kid: ENV.fetch("APPLE_API_KEY"), typ: "JWT" }.to_json)
  body = b64({ iss: ENV.fetch("APPLE_API_ISSUER"), iat: Time.now.to_i, exp: Time.now.to_i + 1200, aud: "appstoreconnect-v1" }.to_json)
  der = key.sign("SHA256", "#{head}.#{body}")
  raw = OpenSSL::ASN1.decode(der).value.map { |i| i.value.to_s(2).rjust(32, "\0") }.join
  "#{head}.#{body}.#{b64(raw)}"
end

def api(method, path, body = nil)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  req = Net::HTTP.const_get(method.capitalize).new(uri, "Authorization" => "Bearer #{token}", "Content-Type" => "application/json")
  req.body = body.to_json if body
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
  abort "#{method} #{uri.path}: #{res.code} #{res.body}" unless res.is_a?(Net::HTTPSuccess)
  JSON.parse(res.body)
end

app = api("get", "/v1/apps?filter[bundleId]=#{bundle_id}")["data"].first or abort "no app #{bundle_id}"
query = "/v1/builds?filter[app]=#{app["id"]}&filter[version]=#{build_number}&filter[preReleaseVersion.version]=#{version}"
deadline = Time.now + Integer(ENV.fetch("WAIT_MINUTES", "30")) * 60
build = nil
loop do
  build = api("get", query)["data"].first
  state = build&.dig("attributes", "processingState")
  break if state == "VALID"
  abort "build #{version} (#{build_number}) is #{state}" if %w[FAILED INVALID].include?(state)
  abort "build #{version} (#{build_number}) is still #{state || "missing"}" if Time.now > deadline
  puts "build #{version} (#{build_number}): #{state || "not listed yet"}"
  sleep 30
end

local = api("get", "/v1/builds/#{build["id"]}/betaBuildLocalizations")["data"].find { |l| l.dig("attributes", "locale") == "en-US" }
if local
  api("patch", "/v1/betaBuildLocalizations/#{local["id"]}",
      { data: { type: "betaBuildLocalizations", id: local["id"], attributes: { whatsNew: notes } } })
else
  api("post", "/v1/betaBuildLocalizations",
      { data: { type: "betaBuildLocalizations", attributes: { locale: "en-US", whatsNew: notes },
                relationships: { build: { data: { type: "builds", id: build["id"] } } } } })
end
puts "What to Test set on #{version} (#{build_number})"
