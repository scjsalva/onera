# frozen_string_literal: true

module KeepAliveHelper
  def keep_alive_moment(time) = time.strftime("%a %-d %b, %-l:%M %p")

  def keep_alive_clock(text) = Time.zone.parse(text).strftime("%-l:%M %p")

  # "Sun 20 Dec – Sun 10 Jan · 8:00 AM – 11:00 PM", one date for a single day.
  def keep_alive_span(window)
    days = [ window.starts_on, window.ends_on ].uniq.map { it.strftime("%a %-d %b") }.join(" – ")
    "#{days} · #{keep_alive_clock(window.opens_at)} – #{keep_alive_clock(window.closes_at)}"
  end
end
