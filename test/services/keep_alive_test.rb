# frozen_string_literal: true

require "test_helper"

class KeepAliveTest < ActiveSupport::TestCase
  def manila(text) = ActiveSupport::TimeZone["Asia/Manila"].parse(text)

  def window(**attributes) = KeepAliveWindow.create!(starts_on: "2026-12-20", ends_on: "2027-01-10", opens_at: "08:00", closes_at: "23:00", **attributes)

  test "is active during the hours on the days of a window, opening included and closing not" do
    window

    assert KeepAlive.active?(manila("2026-12-20 08:00"))
    assert KeepAlive.active?(manila("2027-01-10 22:59"))
    refute KeepAlive.active?(manila("2026-12-22 02:00"))
    refute KeepAlive.active?(manila("2026-12-22 23:00"))
    refute KeepAlive.active?(manila("2026-12-19 12:00"))
    refute KeepAlive.active?(manila("2027-01-11 12:00"))
  end

  test "is active any time while switched on, until switched off" do
    at = manila("2026-12-15 12:00")

    refute KeepAlive.active?(at)
    KeepAliveEvent.record("switched_on")
    assert KeepAlive.active?(at)
    KeepAliveEvent.record("switched_off")
    refute KeepAlive.active?(at)
  end

  test "a window opens at 7:00 or later, closes after it opens, and doesn't end before it starts" do
    early = KeepAliveWindow.new(starts_on: "2026-12-10", ends_on: "2026-12-09", opens_at: "06:45", closes_at: "06:00")
    refute early.valid?
    assert early.errors.added?(:opens_at, "can't be before 7:00 AM, when GitHub wakes the app")
    assert early.errors.added?(:closes_at, "must be after the opening time")
    assert early.errors.added?(:ends_on, "can't be before the first day")
    refute KeepAliveWindow.new(starts_on: "2026-12-10", ends_on: "2026-12-10", opens_at: "8am", closes_at: "23:00").valid?
  end

  test "knows when it next opens, and only unfinished ones are upcoming" do
    done = window(starts_on: "2026-12-01", ends_on: "2026-12-01")
    later = window

    assert_equal [ later ], KeepAliveWindow.upcoming(Date.new(2026, 12, 9)).to_a
    assert_equal manila("2026-12-20 08:00"), later.next_opening(manila("2026-12-09 12:00"))
    assert_equal manila("2026-12-23 08:00"), later.next_opening(manila("2026-12-22 09:00"))
    assert_equal manila("2026-12-22 08:00"), later.next_opening(manila("2026-12-22 02:00"))
    assert_nil later.next_opening(manila("2027-01-10 09:00"))
    assert_nil done.next_opening(manila("2026-12-09 12:00"))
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
