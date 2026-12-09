# frozen_string_literal: true

require "test_helper"

class LiveRatesTest < ActiveSupport::TestCase
  setup do
    LiveRates.reset!
    Rails.configuration.x.live_rates = true
  end

  teardown do
    Rails.configuration.x.live_rates = false
    LiveRates.reset!
  end

  def payload(date, rates) = { "base" => "PHP", "date" => date.iso8601, "rates" => rates }

  test "stores fetched rates against the peso, the way the reference rates are held" do
    on = Date.new(2026, 11, 27)
    LiveRates.ensure!(on, fetcher: ->(_) { payload(on, "USD" => 0.016, "XXX" => 2) })

    row = ExchangeRate.find_by!(base_currency_code: "USD", quote_currency_code: "PHP", rate_date: on)
    assert_equal "frankfurter", row.source
    assert_equal BigDecimal("62.5"), row.rate
    assert_nil ExchangeRate.find_by(base_currency_code: "XXX")
    assert_equal BigDecimal("62.5"), ExchangeRateProvider.new(from: "USD", to: "PHP", on:).rate
  end

  test "refresh asks the feed again even when it was just checked, and says what it got" do
    friday = Date.new(2026, 11, 27)
    calls = 0
    fetcher = ->(_) { calls += 1; payload(friday, "USD" => 0.016) }

    LiveRates.ensure!(friday, fetcher:)
    assert_equal friday, LiveRates.refresh!(fetcher:)
    assert_equal 2, calls
    assert_nil LiveRates.refresh!(fetcher: ->(_) { raise Net::ReadTimeout })
  end

  test "a weekend is served by the last working day without fetching again" do
    friday = Date.new(2026, 11, 27)
    calls = 0
    fetcher = ->(_) { calls += 1; payload(friday, "USD" => 0.016) }

    LiveRates.ensure!(friday, fetcher:)
    LiveRates.reset!
    LiveRates.ensure!(friday + 2, fetcher:)

    assert_equal 1, calls
  end

  test "asks again for today once the recheck window has passed" do
    calls = 0
    fetcher = ->(_) { calls += 1; payload(Date.current - 3, "USD" => 0.016) }

    LiveRates.ensure!(Date.current, fetcher:)
    LiveRates.ensure!(Date.current, fetcher:)
    travel(LiveRates::RECHECK_AFTER + 1.minute) { LiveRates.ensure!(Date.current, fetcher:) }

    assert_equal 2, calls
  end

  test "never asks for a date in the future" do
    asked = nil
    LiveRates.ensure!(Date.current + 30, fetcher: ->(date) { asked = date; payload(date, "USD" => 0.016) })

    assert_equal Date.current, asked
  end

  test "keeps a rate already on file for that day" do
    on = Date.new(2026, 11, 27)
    ExchangeRate.create!(base_currency_code: "USD", quote_currency_code: "PHP", rate_date: on,
                         rate: 50, source: "manual")

    LiveRates.ensure!(on, fetcher: ->(_) { payload(on, "USD" => 0.016, "JPY" => 2.5) })

    assert_equal BigDecimal(50), ExchangeRate.find_by!(base_currency_code: "USD", rate_date: on).rate
    assert ExchangeRate.exists?(base_currency_code: "JPY", rate_date: on, source: "frankfurter")
  end

  test "an unreachable feed falls back to the table and is not retried straight away" do
    calls = 0
    fetcher = ->(_) { calls += 1; raise SocketError, "down" }

    LiveRates.ensure!(Date.current, fetcher:)
    LiveRates.ensure!(Date.current, fetcher:)

    assert_equal 1, calls
    assert ExchangeRateProvider.new(from: "USD", to: "PHP").rate.positive?
  end

  test "does nothing when switched off" do
    Rails.configuration.x.live_rates = false
    assert_nil LiveRates.ensure!(Date.current, fetcher: ->(_) { flunk "fetched while switched off" })
  end
end
