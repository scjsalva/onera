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

  test "the admin schedules, removes and suspends keep-alive" do
    sign_in_as @admin

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_on: "2026-12-10", ends_on: "2026-12-10",
                                                                       opens_at: "08:00", closes_at: "23:00" } }
    assert_redirected_to admin_keep_alive_path
    window = KeepAliveWindow.sole
    follow_redirect!
    assert_match "10 Dec 2026 – 10 Dec 2026, 08:00–23:00", response.body

    post admin_keep_alive_windows_path, params: { keep_alive_window: { starts_on: "2026-12-10", ends_on: "2026-12-10",
                                                                       opens_at: "23:00", closes_at: "08:00" } }
    assert_equal 1, KeepAliveWindow.count
    assert_equal "Closes at must be after the opening time", flash[:alert]

    patch admin_keep_alive_switch_path
    assert KeepAlive.suspended?
    patch admin_keep_alive_switch_path
    refute KeepAlive.suspended?

    delete admin_keep_alive_window_path(window)
    assert_empty KeepAliveWindow.all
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
    refute KeepAlive.suspended?
  end

  test "a closed admin account is not an admin" do
    @admin.update_column(:archived_at, Time.current)
    refute @admin.admin?
  end
end
