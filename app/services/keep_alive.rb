# frozen_string_literal: true

require "net/http"

# Keeps the free Render instance awake inside the windows in
# config/keep_alive.yml by requesting the app's own public URL every few
# minutes. The request has to leave and come back through Render's proxy to
# count as traffic, so it goes to APP_HOST rather than to localhost.
#
# It cannot wake a sleeping app - nothing runs while it sleeps - so an
# external cron does that a few times a day. Every boot, ping and external
# wake is recorded in keep_alive_events for the admin page.
class KeepAlive
  USER_AGENT = "Onera keep-alive"
  TIMEOUT = 15
  CHECK_EVERY = 60

  Window = Struct.new(:dates, :hours, keyword_init: true)

  class << self
    def config = @config ||= Rails.application.config_for(:keep_alive)

    def zone = ActiveSupport::TimeZone[config[:time_zone]]
    def interval = config[:interval_minutes].to_i.minutes

    def windows
      @windows ||= Array(config[:windows]).map do |window|
        open, close = window[:hours].to_s.split("-").map { |time| time.delete(":").to_i }
        Window.new(dates: Date.parse(window[:from].to_s)..Date.parse(window[:to].to_s), hours: open...close)
      end
    end

    def active?(at = Time.current)
      local = at.in_time_zone(zone)
      clock = (local.hour * 100) + local.min
      windows.any? { |window| window.dates.cover?(local.to_date) && window.hours.cover?(clock) }
    end

    def url
      host = ENV["APP_HOST"].presence
      host && "https://#{host}/up"
    end

    # Called once when the server boots. Records the boot, which after a sleep
    # is a wake, and starts the pinging thread if there is somewhere to ping.
    def start
      KeepAliveEvent.record("boot", detail: active? ? "inside a keep-alive window" : nil)
      KeepAliveEvent.prune!
      return if url.nil?

      Thread.new do
        Thread.current.name = "keep-alive"
        last = Time.current
        loop do
          sleep CHECK_EVERY
          next unless active? && Time.current - last >= interval

          last = Time.current
          Rails.application.executor.wrap { ping }
        end
      end
    end

    def ping(fetcher: method(:fetch))
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      status = fetcher.call(url)
      KeepAliveEvent.record("self_ping", ok: status == 200, status:, duration_ms: elapsed_ms(started))
    rescue StandardError => e
      KeepAliveEvent.record("self_ping", ok: false, duration_ms: elapsed_ms(started), detail: "#{e.class}: #{e.message}".first(250))
    end

    private

    def elapsed_ms(started) = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

    def fetch(target)
      uri = URI(target)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                                     open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.get(uri.request_uri, "User-Agent" => USER_AGENT)
      end
      response.code.to_i
    end
  end
end
