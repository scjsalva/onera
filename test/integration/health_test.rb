# frozen_string_literal: true

require "test_helper"

class HealthTest < ActionDispatch::IntegrationTest
  test "answers, and notes the external cron's visits but nobody else's" do
    get "/up", headers: { "User-Agent" => "Mozilla/5.0 (compatible; cron-job.org; http://cron-job.org/abuse/)" }
    assert_response :success
    get "/up", headers: { "User-Agent" => "Render/1.0" }
    get "/up", headers: { "User-Agent" => KeepAlive::USER_AGENT }

    assert_equal [ "external" ], KeepAliveEvent.pluck(:kind)
  end
end
