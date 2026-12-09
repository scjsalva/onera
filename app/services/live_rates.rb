# frozen_string_literal: true

require "net/http"

# Pulls the European Central Bank's reference rates from Frankfurter (free, no
# key) into exchange_rates, so every existing reader picks them up and a rate
# that was used stays on file.
#
# Fetched on demand, the first time a date is asked for, rather than on a
# schedule: the free host sleeps, so nothing scheduled would run. When the feed
# is unreachable the table's older rates are used, exactly as before.
class LiveRates
  ENDPOINT = "https://api.frankfurter.dev/v1"
  SOURCE = "frankfurter"
  PIVOT = ExchangeRateProvider::PIVOT_CODE

  # The ECB publishes on working days only, so a weekend or holiday is served
  # by the last working day's rates.
  FRESH_WITHIN = 4
  RECHECK_AFTER = 1.hour
  RETRY_AFTER_FAILURE = 10.minutes
  TIMEOUT = 3

  @checked = {}
  @lock = Mutex.new

  class << self
    def ensure!(on = Date.current, fetcher: method(:fetch))
      return unless Rails.configuration.x.live_rates

      date = [ on.to_date, Date.current ].min
      return if recently_checked?(date)

      ok = stored?(date) || store(fetcher.call(date))
      remember(date, ok ? RECHECK_AFTER : RETRY_AFTER_FAILURE)
    rescue StandardError => e
      Rails.logger.warn("[LiveRates] #{date}: #{e.class}: #{e.message}")
      remember(date, RETRY_AFTER_FAILURE)
    end

    # Asks the feed for its latest rates now, whatever was checked recently,
    # for the admin's button. Returns the date the feed published, or nil when
    # it couldn't be reached.
    def refresh!(fetcher: refresh_fetcher)
      payload = fetcher.call(Date.current)
      store(payload)
      remember(Date.current, RECHECK_AFTER)
      Date.parse(payload.fetch("date"))
    rescue StandardError => e
      Rails.logger.warn("[LiveRates] refresh: #{e.class}: #{e.message}")
      nil
    end

    # Lets the integration tests stand in for the feed.
    attr_writer :refresh_fetcher

    def reset! = @lock.synchronize { @checked.clear }

    private

    def refresh_fetcher = @refresh_fetcher || method(:fetch)

    def recently_checked?(date)
      @lock.synchronize { (until_time = @checked[date]) && until_time > Time.current }
    end

    def remember(date, duration)
      @lock.synchronize { @checked[date] = Time.current + duration }
    end

    # Today's rates may not be published yet when first asked for, so today is
    # asked again once the recheck window passes rather than counted as stored.
    def stored?(date)
      return false if date == Date.current

      ExchangeRate.where(source: SOURCE, quote_currency_code: PIVOT,
                         rate_date: (date - FRESH_WITHIN)..date).exists?
    end

    # Rates come back per peso and are stored the other way round, matching the
    # seeded reference rates, so the newest row for a pair is the one used.
    # Rows already on file for that day, typed in by hand included, are kept.
    def store(payload)
      rates = payload.fetch("rates")
      rate_date = Date.parse(payload.fetch("date"))
      known = Currency.pluck(:code).to_set
      now = Time.current

      rows = rates.filter_map do |code, per_peso|
        next unless known.include?(code) && per_peso.to_d.positive?

        { base_currency_code: code, quote_currency_code: PIVOT, rate_date:, source: SOURCE,
          rate: (BigDecimal(1) / per_peso.to_d).round(12), created_at: now, updated_at: now }
      end
      return false if rows.empty?

      ExchangeRate.insert_all(rows, unique_by: :index_exchange_rates_on_pair_and_date)
      true
    end

    def fetch(date)
      path = date == Date.current ? "latest" : date.iso8601
      uri = URI("#{ENDPOINT}/#{path}?base=#{PIVOT}")
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                                     open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.get(uri.request_uri)
      end
      raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
  end
end
