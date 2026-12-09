# frozen_string_literal: true

require "test_helper"

class KeepAliveTest < ActiveSupport::TestCase
  def manila(text) = ActiveSupport::TimeZone["Asia/Manila"].parse(text)

  test "is active only inside a window, by Manila time, both dates included" do
    KeepAliveWindow.create!(starts_on: "2026-12-22", ends_on: "2027-01-10", opens_at: "07:00", closes_at: "23:00")

    assert KeepAlive.active?(manila("2026-12-22 07:00"))
    assert KeepAlive.active?(manila("2027-01-10 22:59"))
    refute KeepAlive.active?(manila("2026-12-22 06:59"))
    refute KeepAlive.active?(manila("2027-01-10 23:00"))
    refute KeepAlive.active?(manila("2027-01-11 12:00"))
  end

  test "is never active while suspended, until resumed" do
    KeepAliveWindow.create!(starts_on: "2026-12-10", ends_on: "2026-12-10", opens_at: "08:00", closes_at: "23:00")
    at = manila("2026-12-10 12:00")

    KeepAliveEvent.record("suspended")
    refute KeepAlive.active?(at)
    KeepAliveEvent.record("resumed")
    assert KeepAlive.active?(at)
  end

  test "a window has to close after it opens and end after it starts" do
    window = KeepAliveWindow.new(starts_on: "2026-12-10", ends_on: "2026-12-09", opens_at: "23:00", closes_at: "08:00")

    refute window.valid?
    assert window.errors.added?(:ends_on, "can't be before the start")
    assert window.errors.added?(:closes_at, "must be after the opening time")
    refute KeepAliveWindow.new(starts_on: "2026-12-10", ends_on: "2026-12-10", opens_at: "8am", closes_at: "23:00").valid?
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

  test "records the boot, and starts nothing without a host to ping" do
    with_host(nil) do
      assert_difference -> { KeepAliveEvent.where(kind: "boot").count }, 1 do
        assert_nil KeepAlive.start
      end
    end
  end

  test "forgets events older than sixty days, but not the suspend switch" do
    KeepAliveEvent.create!(kind: "boot", created_at: 61.days.ago)
    KeepAliveEvent.create!(kind: "boot", created_at: 59.days.ago)
    KeepAliveEvent.create!(kind: "suspended", created_at: 61.days.ago)

    KeepAliveEvent.prune!
    assert_equal 2, KeepAliveEvent.count
    assert KeepAlive.suspended?
  end

  private

  def with_host(host)
    previous = ENV["APP_HOST"]
    ENV["APP_HOST"] = host
    yield
  ensure
    ENV["APP_HOST"] = previous
  end
end
