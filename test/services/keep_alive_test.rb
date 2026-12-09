# frozen_string_literal: true

require "test_helper"

class KeepAliveTest < ActiveSupport::TestCase
  def manila(text) = ActiveSupport::TimeZone["Asia/Manila"].parse(text)

  test "is active inside a window, start included and end not" do
    KeepAliveWindow.create!(starts_at: manila("2026-12-22 07:00"), ends_at: manila("2027-01-10 23:00"))

    assert KeepAlive.active?(manila("2026-12-22 07:00"))
    assert KeepAlive.active?(manila("2026-12-31 03:00"))
    refute KeepAlive.active?(manila("2026-12-22 06:59"))
    refute KeepAlive.active?(manila("2027-01-10 23:00"))
  end

  test "is active any time while switched on, until switched off" do
    at = manila("2026-12-15 12:00")

    refute KeepAlive.active?(at)
    KeepAliveEvent.record("switched_on")
    assert KeepAlive.active?(at)
    KeepAliveEvent.record("switched_off")
    refute KeepAlive.active?(at)
  end

  test "a window has to end after it starts, and only unfinished ones are upcoming" do
    window = KeepAliveWindow.new(starts_at: manila("2026-12-10 23:00"), ends_at: manila("2026-12-10 08:00"))
    refute window.valid?
    assert window.errors.added?(:ends_at, "must be after the start")

    done = KeepAliveWindow.create!(starts_at: manila("2026-12-01 08:00"), ends_at: manila("2026-12-01 23:00"))
    later = KeepAliveWindow.create!(starts_at: manila("2026-12-22 07:00"), ends_at: manila("2027-01-10 23:00"))
    assert_equal [ later ], KeepAliveWindow.upcoming(manila("2026-12-09 12:00")).to_a
    refute_includes KeepAliveWindow.upcoming(manila("2026-12-09 12:00")), done
  end

  test "records each ping, failed ones included" do
    with_host("onera.example") do
      KeepAlive.ping(fetcher: ->(url) { assert_equal "https://onera.example/up", url; 200 })
      KeepAlive.ping(fetcher: ->(_) { 503 })
      KeepAlive.ping(fetcher: ->(_) { raise Net::ReadTimeout })
    end

    assert_equal [ true, false, false ], KeepAliveEvent.order(:id).pluck(:ok)
    assert_match "ReadTimeout", KeepAliveEvent.order(:id).last.detail
  end

  test "records the boot, and starts nothing without a host to ping, saying so" do
    with_host(nil) do
      assert_difference -> { KeepAliveEvent.where(kind: "boot").count }, 1 do
        assert_nil KeepAlive.start
      end
    end
    assert_equal "no address to ping itself at", KeepAliveEvent.last.detail
  end

  test "pings Render's own hostname when APP_HOST isn't set" do
    with_host(nil, render: "onera-abc.onrender.com") do
      assert_equal "https://onera-abc.onrender.com/up", KeepAlive.url
    end
    with_host("onera.example", render: "onera-abc.onrender.com") do
      assert_equal "https://onera.example/up", KeepAlive.url
    end
  end

  test "forgets events older than sixty days, but not the switch" do
    KeepAliveEvent.create!(kind: "boot", created_at: 61.days.ago)
    KeepAliveEvent.create!(kind: "boot", created_at: 59.days.ago)
    KeepAliveEvent.create!(kind: "switched_on", created_at: 61.days.ago)

    KeepAliveEvent.prune!
    assert_equal 2, KeepAliveEvent.count
    assert KeepAlive.on?
  end

  private

  def with_host(host, render: nil)
    previous = ENV.values_at("APP_HOST", "RENDER_EXTERNAL_HOSTNAME")
    ENV["APP_HOST"] = host
    ENV["RENDER_EXTERNAL_HOSTNAME"] = render
    yield
  ensure
    ENV["APP_HOST"], ENV["RENDER_EXTERNAL_HOSTNAME"] = previous
  end
end
