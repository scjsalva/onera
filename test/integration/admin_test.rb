# frozen_string_literal: true

require "test_helper"

class AdminTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(name: "John", username: User::ADMIN_USERNAME, email: "admin@example.com")
    @someone = create_user(name: "Someone", username: "someoneadm", email: "someone@example.com")
    KeepAliveEvent.record("boot")
    KeepAliveEvent.record("self_ping", ok: false, detail: "Net::ReadTimeout")
  end

  def sign_in_as(user)
    delete "/sign-out"
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: user.username, password: "password" } }
    get "/"
    patch "/email", params: { skip: "Not now" } if response.redirect?
  end

  test "the admin sees every page" do
    sign_in_as @admin

    get profile_path
    assert_match admin_root_path, response.body
    get admin_root_path
    assert_response :success
    assert_match "Neon", response.body
    get admin_users_path
    assert_match "someone@example.com", response.body
    get admin_keep_alive_path
    assert_match "Net::ReadTimeout", response.body
  end

  test "the admin schedules, removes and switches keep-awake" do
    sign_in_as @admin

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_at: "2026-12-10T08:00", ends_at: "2026-12-10T23:00" } }
    assert_redirected_to admin_keep_alive_path
    window = KeepAliveWindow.sole
    assert_equal Time.zone.parse("2026-12-10 08:00"), window.starts_at
    follow_redirect!
    assert_match "Thu 10 Dec, 8:00 AM – 11:00 PM", response.body

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_at: "2026-12-10T23:00", ends_at: "2026-12-10T08:00" } }
    assert_equal 1, KeepAliveWindow.count
    assert_equal "Ends at must be after the start", flash[:alert]

    patch admin_keep_alive_switch_path
    assert KeepAlive.on?
    patch admin_keep_alive_switch_path
    refute KeepAlive.on?

    delete admin_keep_alive_window_path(window)
    assert_empty KeepAliveWindow.all
  end

  test "the admin gets the latest exchange rates on demand" do
    sign_in_as @admin
    LiveRates.refresh_fetcher = ->(_) { { "date" => "2026-12-08", "rates" => { "USD" => 0.016 } } }

    post admin_refresh_exchange_rates_path
    assert_redirected_to admin_root_path
    assert_equal "Latest rates are from 8 Dec 2026.", flash[:notice]
    assert ExchangeRate.exists?(source: "frankfurter", base_currency_code: "USD", rate_date: "2026-12-08")

    LiveRates.refresh_fetcher = ->(_) { raise SocketError }
    post admin_refresh_exchange_rates_path
    assert_match "Couldn't reach", flash[:alert]
  ensure
    LiveRates.refresh_fetcher = nil
  end

  test "anyone else finds nothing there" do
    sign_in_as @someone

    get profile_path
    refute_match admin_root_path, response.body
    [ admin_root_path, admin_users_path, admin_keep_alive_path ].each do |path|
      get path
      assert_response :not_found
    end
    patch admin_keep_alive_switch_path
    assert_response :not_found
    refute KeepAlive.on?
    post admin_refresh_exchange_rates_path
    assert_response :not_found
  end

  test "a closed admin account is not an admin" do
    @admin.update_column(:archived_at, Time.current)
    refute @admin.admin?
  end
end
