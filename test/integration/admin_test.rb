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

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_on: "2026-12-20", ends_on: "2027-01-10", opens_at: "08:00", closes_at: "23:00" } }
    assert_redirected_to admin_keep_alive_path
    window = KeepAliveWindow.sole
    assert_equal [ Date.new(2026, 12, 20), "08:00" ], [ window.starts_on, window.opens_at ]
    follow_redirect!
    assert_match "Sun 20 Dec – Sun 10 Jan · 8:00 AM – 11:00 PM", response.body

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_on: "2026-12-20", ends_on: "2026-12-20", opens_at: "06:00", closes_at: "23:00" } }
    assert_equal 1, KeepAliveWindow.count
    assert_equal "Opens at can't be before 7:00 AM, when GitHub wakes the app", flash[:alert]

    patch admin_keep_alive_switch_path
    assert KeepAlive.on?
    follow_redirect!
    assert_match "Not used while Keep awake is on", response.body
    assert_select "fieldset[disabled]"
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

  test "the admin revokes and restores someone's access" do
    sign_in_as @admin
    get admin_user_path(@someone)
    assert_match "Revoke access", response.body

    patch access_admin_user_path(@someone)
    assert @someone.reload.revoked?
    delete "/sign-out"
    get "/sign-in"
    token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
    post "/sign-in", params: { authenticity_token: token, user: { login: @someone.username, password: "password" } }
    assert_equal "Your access to Onera has been revoked.", flash[:alert]
    get "/"
    assert_redirected_to "/sign-in"

    sign_in_as @admin
    patch access_admin_user_path(@someone)
    refute @someone.reload.revoked?
    sign_in_as @someone
    assert_response :success
  end

  test "revoking signs someone out of a session they already have" do
    sign_in_as @someone
    get "/"
    assert_response :success

    @someone.update!(revoked_at: Time.current)
    get "/"
    assert_redirected_to "/sign-in"
  end

  test "the admin anonymizes someone, but not themselves" do
    sign_in_as @admin

    post anonymize_admin_user_path(@someone)
    @someone.reload
    assert @someone.archived?
    assert_match(/\ARemoved person \d+\z/, @someone.name)
    assert_match(/\Aremoved-\d+\z/, @someone.username)
    refute_match "someone@example.com", @someone.email

    post anonymize_admin_user_path(@admin)
    patch access_admin_user_path(@admin)
    refute @admin.reload.archived?
    refute @admin.revoked?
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
    post anonymize_admin_user_path(@admin)
    assert_response :not_found
    refute @admin.reload.archived?
  end

  test "a closed admin account is not an admin" do
    @admin.update_column(:archived_at, Time.current)
    refute @admin.admin?
  end
end
