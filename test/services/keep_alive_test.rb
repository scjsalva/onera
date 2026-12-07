# frozen_string_literal: true

require "test_helper"

class KeepAliveTest < ActiveSupport::TestCase
  def manila(text) = ActiveSupport::TimeZone["Asia/Manila"].parse(text)

  test "is active only inside a window, by Manila time, both dates included" do
    assert KeepAlive.active?(manila("2026-12-22 07:00"))
    assert KeepAlive.active?(manila("2027-01-10 22:59"))
    refute KeepAlive.active?(manila("2026-12-22 06:59"))
    refute KeepAlive.active?(manila("2027-01-10 23:00"))
    refute KeepAlive.active?(manila("2027-01-11 12:00"))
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

  test "forgets events older than sixty days" do
    KeepAliveEvent.create!(kind: "boot", created_at: 61.days.ago)
    KeepAliveEvent.create!(kind: "boot", created_at: 59.days.ago)

    KeepAliveEvent.prune!
    assert_equal 1, KeepAliveEvent.count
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
