# frozen_string_literal: true

# /up, as Rails' own health check, plus a note of each external wake so the
# admin page can show whether the cron is arriving. Render's own health checks
# and the app's self-pings hit this too and are not recorded.
class HealthController < ActionController::Base
  EXTERNAL = /cron-job\.org/i

  def show
    KeepAliveEvent.record("external", detail: request.user_agent.to_s.first(250)) if request.user_agent.to_s.match?(EXTERNAL)
    render html: "<!DOCTYPE html><html><body style=\"background-color: green\"></body></html>".html_safe
  end
end
